import os, glob, csv, collections, math
import numpy as np, h5py
from scipy.io import loadmat
w=r'C:\Users\Heictor\.notion-job-runner\work'
root=os.path.join(w,'uavcost','matlab_head_v1','full')
bench=glob.glob(os.path.join(w,'njrb','**','KBS_Route_Benchmark.csv'),recursive=True)
assert len(bench)==1
expected={}
with open(bench[0],newline='',encoding='utf-8-sig') as f:
 for r in csv.DictReader(f):
  if r['Method']=='HardSINRAStar' and float(r['Threshold_dB'])==5 and float(r['Length_m'])>=100 and str(r['Success']).lower() in ('1','true'):
   expected[(r['CaseID'],int(float(r['PairID'])))]=float(r['Length_m'])
files=glob.glob(os.path.join(root,'*__P*.mat')); observed={}; errors=[]; counts=collections.Counter(); cache={}
for f in files:
 try:
  r=loadmat(f,squeeze_me=True,struct_as_record=False)['rec']; key=(str(r.caseid),int(r.pair))
  if key in observed: raise ValueError('duplicate pair')
  observed[key]=True
  if str(r.status)!='ok': raise ValueError('record not ok: '+str(getattr(r,'error',''))[:160])
  if key not in expected: raise ValueError('pair not in benchmark population')
  if int(r.iterations)!=14 or str(r.mode)!='full': raise ValueError('wrong run mode/iterations')
  L0=expected[key]
  if not math.isclose(float(r.L0),L0,rel_tol=1e-9,abs_tol=0.001): raise ValueError('wrong benchmark length')
  if not math.isclose(float(r.baselineLengthRatio),1,rel_tol=1e-6,abs_tol=1e-6): raise ValueError('baseline mismatch')
  path=np.atleast_2d(r.path).astype(int); base=np.atleast_2d(r.baselinePath).astype(int); dep=np.atleast_2d(r.depositedPath).astype(int)
  if path.shape[1]!=3 or not np.array_equal(path[0],dep[0]) or not np.array_equal(path[-1],dep[-1]) or not np.array_equal(base[[0,-1]],dep[[0,-1]]): raise ValueError('endpoint mismatch')
  delta=np.diff(path,axis=0)
  if not np.all(np.max(np.abs(delta),axis=1)==1): raise ValueError('non-neighbour step')
  L=float(np.sqrt(np.sum((delta*np.array([10.,10.,2.]))**2,axis=1)).sum())
  if not math.isclose(L,float(r.plan.L),rel_tol=1e-9,abs_tol=1e-6): raise ValueError('length calculation mismatch')
  if L>1.10*L0+1e-6: raise ValueError('length budget exceeded')
  if not (math.isfinite(float(r.plan.costHead)) and float(r.plan.costHead)>=0 and math.isclose(float(r.savingVsDeposit),1-float(r.plan.costHead)/float(r.deposited.costHead),rel_tol=1e-9,abs_tol=1e-9)): raise ValueError('saving mismatch')
  case=key[0]
  if case not in cache:
   cf=os.path.join(w,'deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases',case+'.mat')
   with h5py.File(cf,'r') as h: cache[case]=(np.array(h['caseData']['sinrField']),np.array(h['caseData']['obstacleMask'],dtype=bool))
  sf,ob=cache[case]; idx=path-1
  if np.any(idx<0) or np.any(idx[:,2]>=sf.shape[0]) or np.any(idx[:,0]>=sf.shape[1]) or np.any(idx[:,1]>=sf.shape[2]): raise ValueError('out of bounds')
  def free(q):
   x,y,z=q; return (not ob[z,x,y]) and np.isfinite(sf[z,x,y]) and sf[z,x,y]>=5
  if not all(free(q) for q in idx): raise ValueError('blocked/subthreshold node')
  for q,d in zip(idx[:-1],delta):
   if np.count_nonzero(d)>1:
    for a in range(3):
     if d[a]:
      v=q.copy(); v[a]+=d[a]
      if not free(v): raise ValueError('corner rule violation')
  counts[case]+=1
 except Exception as e: errors.append((os.path.basename(f),str(e)))
missing=set(expected)-set(observed); extra=set(observed)-set(expected)
print('expected',len(expected),'observed',len(observed),'missing',len(missing),'extra',len(extra),'verification errors',len(errors))
print('verified by case:',dict(sorted(counts.items())))
for x in errors[:20]: print('ERROR',*x)
for x in sorted(missing)[:10]: print('MISSING',x)
for x in sorted(extra)[:10]: print('EXTRA',x)
job='29f3d6db750e822697d701fdf9700e6f'
for base in (os.path.join(w,'out',job),os.path.join(w,'logs')):
 for p in glob.glob(os.path.join(base,'**','*'),recursive=True):
  if os.path.isfile(p) and os.path.getsize(p)<5000000 and p.lower().endswith(('.log','.txt')):
   try:
    lines=open(p,encoding='utf-8',errors='replace').read().splitlines()
    matched=[x.strip()[:400] for x in lines if 'Run complete' in x or '132/132' in x or 'MATLAB is exiting because' in x]
    if matched: print('LOG',os.path.basename(p),' | '.join(matched[-5:]))
   except OSError: pass
if errors or missing or extra: raise SystemExit(1)
