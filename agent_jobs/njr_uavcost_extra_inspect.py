import os,glob,json,math
import numpy as np,h5py
from scipy.io import loadmat
w=r'C:\Users\Heictor\.notion-job-runner\work'
root=os.path.join(w,'uavcost','matlab_head_v1','extra_P26')
files=glob.glob(os.path.join(root,'*__P0026.mat'))
assert len(files)==2, ('Expected two checkpoints',files)
seen=set()
for f in sorted(files):
 r=loadmat(f,squeeze_me=True,struct_as_record=False)['rec']
 case=str(r.caseid); seen.add(case)
 assert str(r.status)=='ok',str(getattr(r,'error','Failed record'))
 assert str(r.mode)=='extra_P26' and int(r.pair)==26 and int(r.iterations)==14
 L0=float(r.L0); assert L0<100 and math.isclose(L0,99.754459,abs_tol=0.001)
 assert math.isclose(float(r.baselineLengthRatio),1,abs_tol=1e-6)
 path=np.atleast_2d(r.path).astype(int); base=np.atleast_2d(r.baselinePath).astype(int); dep=np.atleast_2d(r.depositedPath).astype(int)
 assert path.shape[1]==3 and np.array_equal(path[[0,-1]],dep[[0,-1]]) and np.array_equal(base[[0,-1]],dep[[0,-1]])
 d=np.diff(path,axis=0); assert np.all(np.max(abs(d),axis=1)==1)
 L=float(np.sqrt(np.sum((d*np.array([10.,10.,2.]))**2,axis=1)).sum())
 assert math.isclose(L,float(r.plan.L),abs_tol=1e-6) and L<=1.1*L0+1e-6
 assert math.isclose(float(r.savingVsDeposit),1-float(r.plan.costHead)/float(r.deposited.costHead),abs_tol=1e-9)
 cf=os.path.join(w,'deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases',case+'.mat')
 with h5py.File(cf,'r') as h: sf=np.array(h['caseData']['sinrField']); ob=np.array(h['caseData']['obstacleMask'],dtype=bool)
 ix=path-1
 assert np.all(ix>=0) and np.all(ix[:,2]<sf.shape[0]) and np.all(ix[:,0]<sf.shape[1]) and np.all(ix[:,1]<sf.shape[2])
 def free(q):
  x,y,z=q; return not ob[z,x,y] and np.isfinite(sf[z,x,y]) and sf[z,x,y]>=5
 assert all(free(q) for q in ix)
 for q,delta in zip(ix[:-1],d):
  if np.count_nonzero(delta)>1:
   for a in range(3):
    if delta[a]:
     v=q.copy(); v[a]+=delta[a]; assert free(v),'corner rule'
 def met(m):
  return {k:float(getattr(m,k)) for k in ('L','costHead','costTrap','switchKm','infeasible','codebook','minSINR','meanSINR')}
 out={'case':case,'pair':26,'mode':str(r.mode),'L0':L0,'baselineLengthRatio':float(r.baselineLengthRatio),'deposited':met(r.deposited),'shortest':met(r.shortest),'plan':met(r.plan),'savingVsDeposit':float(r.savingVsDeposit),'savingVsShortest':float(r.savingVsShortest),'lengthIncreasePct':float(r.lengthIncreasePct),'lambda':float(r.lambda_) if hasattr(r,'lambda_') else float(getattr(r,'lambda')),'searchCalls':int(r.searchCalls),'iterations':int(r.iterations),'path':path.tolist(),'baselinePath':base.tolist(),'depositedPath':dep.tolist()}
 print('VERIFIED_JSON '+json.dumps(out,separators=(',',':'),allow_nan=False))
assert seen=={'Chicago_B0_Rooftop_05dB','Chicago_B2Hybrid_Rooftop_05dB'},seen
print('Verified two cases: endpoint, move, field, corner, budget, length and saving arithmetic. Power field attribution not independently recalculated.')
