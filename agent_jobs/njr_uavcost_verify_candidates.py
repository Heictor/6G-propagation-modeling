import os, glob, math, json, hashlib
import numpy as np, pandas as pd
from scipy.io import loadmat
from scipy.spatial import cKDTree
W=r'C:\Users\Heictor\.notion-job-runner\work'
D=os.path.join(W,'deposits'); AX=os.path.join(W,'out','_axes'); ROOT=os.path.join(W,'uavcost','matlab_head_v1')
LIM={'Chicago':((41.8781,41.8845),(-87.6354,-87.6279)), 'SaoPaulo':((-23.569061,-23.560555),(-46.657155,-46.647595)), 'Tokyo':((35.68280,35.69460),(139.72856,139.75384))}
source=[]; maps={}; ties=[]
for city,(lat,lon) in LIM.items():
 b1=os.path.join(D,'FR3_B1_PowerControl_v1.0.0','Dataset','6G','Results','B1_PowerOnly',city,'2000',f'B1_MinimumPower_{city}_2000.csv')
 b2=os.path.join(D,'FR3_B2_BeamControl_v1.0.0','Dataset','6G','Results','B2_Hybrid_SVD_DFT',city,'2000',f'B2_Hybrid_SelectedMode_{city}_2000.csv')
 a=os.path.join(AX,f'SINR_3D_{city}_2000_volumeField.mat'); source.extend([b1,b2,a])
 B=pd.read_csv(b1); B=B[B.SINR_target_dB==5].copy(); U=pd.read_csv(b2,usecols=['ue_id','height_m','SelectedMode','tx_beam_id','rx_beam_id'])
 assert not B.duplicated(['ue_id','height_m']).any() and not U.duplicated(['ue_id','height_m']).any(),f'duplicate user keys {city}'
 T=B.merge(U,on=['ue_id','height_m'],how='inner',validate='one_to_one'); assert len(T)==len(B),f'unmatched power users {city}'
 A=loadmat(a,squeeze_me=True); axes=tuple(np.asarray(A[k],float).ravel() for k in ('xVec','yVec','zRefined'))
 latc=sum(lat)/2; lonc=sum(lon)/2
 T['xx']=(T.lon-lonc)*111320*math.cos(math.radians(latc)); T['yy']=(T.lat-latc)*111320
 heights=np.sort(T.height_m.unique()); tree={}
 for h,g in T.groupby('height_m',sort=True):
  g=g.reset_index(drop=True); infeas=g.FeasibleWithinActionSet.eq(0).to_numpy(); db=g.SelectedDiscretePower_dBm.to_numpy(float,copy=True); db[infeas]=40
  assert np.all(np.isfinite(db)); tree[float(h)]=(cKDTree(g[['xx','yy']].to_numpy()),g,np.float32(10**(db/10)))
 maps[city]=(axes,heights,tree)

def evalpath(city,path):
 (x,y,z),heights,trees=maps[city]; q=np.atleast_2d(path).astype(int)-1; assert q.shape[1]==3 and np.all(q>=0)
 assert np.all(q[:,0]<len(x)) and np.all(q[:,1]<len(y)) and np.all(q[:,2]<len(z))
 p=np.zeros(len(q)); bad=np.zeros(len(q),bool); cb=np.zeros(len(q),bool); tx=np.zeros(len(q)); rx=np.zeros(len(q)); dist=np.zeros(len(q))
 h=heights[np.argmin(abs(heights[:,None]-z[q[:,2]][None,:]),axis=0)]
 for hi in np.unique(h):
  loc=np.flatnonzero(h==hi); tr,g,power=trees[float(hi)]; xy=np.column_stack((x[q[loc,0]],y[q[loc,1]])); distances,ii=tr.query(xy,k=2)
  dist[loc]=distances[:,0]; ties.extend([(city,float(hi),int(q[j,0]+1),int(q[j,1]+1),int(q[j,2]+1)) for j,t in zip(loc,abs(distances[:,0]-distances[:,1])<1e-8) if t]); i=ii[:,0]
  p[loc]=power[i].astype(float); bad[loc]=g.FeasibleWithinActionSet.to_numpy()[i]==0; cb[loc]=(g.SelectedMode.to_numpy()[i]=='DFT_Codebook'); tx[loc]=g.tx_beam_id.to_numpy()[i]; rx[loc]=g.rx_beam_id.to_numpy()[i]
 diff=np.diff(q,axis=0)*np.array([10.,10.,2.]); seg=np.linalg.norm(diff,axis=1); L=seg.sum()
 return {'L':L,'costHead':np.dot(p[1:],seg),'costTrap':np.dot((p[:-1]+p[1:])/2,seg),'infeasible':bad.mean(),'codebook':cb.mean(),'switchKm':(np.count_nonzero((tx[1:]!=tx[:-1]) | (rx[1:]!=rx[:-1]))*1000/L),'mapMean_m':dist.mean()}

# Check every summary-eligible deposited candidate, not only the provisional winner.
import h5py
O=os.path.join(ROOT,'verification'); a=pd.read_csv(os.path.join(O,'planner_132_independent.csv')); b=pd.read_csv(os.path.join(W,'uavcost','uavcost_per_route_bench.csv'))
assert len(a)==132 and len(b)==1080
c=b.merge(a[['case','pair','L0_m','deposit_costHead','plan_costHead']],on=['case','pair'],validate='many_to_one')
c=c[(c.Length_m<=1.1*c.L0_m+1e-6)&(c.MinSINR_dB>=5-1e-8)].copy()
ckdir=os.path.join(W,'njrb'); cks=glob.glob(os.path.join(ckdir,'**','Primary','*__T5__P*__R001.mat'),recursive=True)
index={os.path.basename(f):f for f in cks}; assert len(index)==len(cks),'duplicate benchmark checkpoint names'
case_dir=os.path.join(D,'KBS_Cases_v1.0.0','Dataset','KBS','Cases'); fields={}
for case in c.case.unique():
 with h5py.File(os.path.join(case_dir,case+'.mat'),'r') as f:
  s=np.array(f['caseData']['sinrField'],np.float32); o=np.array(f['caseData']['obstacleMask'],bool)
  fields[case]=(s,np.isfinite(s)&(s>=5)&~o)
records=[]; all_errors=[]
for r in c.itertuples(index=False):
 case=str(r.case); city=case.split('_')[0]; pair=int(r.pair); method=str(r.method)
 name=f'{case}__T5__P{pair:04d}__{method}__R001.mat'; hard=f'{case}__P{pair:04d}.mat'
 base=loadmat(os.path.join(ROOT,'full',hard),squeeze_me=True,struct_as_record=False)['rec']; dep=np.atleast_2d(base.depositedPath).astype(int)
 flags=[]
 try:
  with h5py.File(index[name],'r') as f: raw=np.array(f['payload']['result']['pathXYZ'],float)
  if raw.shape[0]!=3: raw=raw.T
  assert raw.shape[0]==3
  p=raw.T; nearest=np.rint(p)
  if not np.allclose(p,nearest,rtol=0,atol=1e-6): flags.append('noninteger')
  p=nearest.astype(int); q=p-1; sinr,free=fields[case]
  if not (np.array_equal(p[0],dep[0]) and np.array_equal(p[-1],dep[-1])): flags.append('endpoints')
  if np.any(q<0) or np.any(q[:,0]>=free.shape[1]) or np.any(q[:,1]>=free.shape[2]) or np.any(q[:,2]>=free.shape[0]): flags.append('bounds'); raise ValueError('out of bounds')
  if not free[q[:,2],q[:,0],q[:,1]].all(): flags.append('blocked')
  d=np.diff(q,axis=0)
  if not ((np.max(abs(d),axis=1)==1)&(np.sum(abs(d),axis=1)>=1)).all(): flags.append('nonunit')
  else:
   for v,step in zip(q[:-1],d):
    for k in range(3):
     if step[k] and np.count_nonzero(step)>1:
      w=v.copy(); w[k]+=step[k]
      if not free[w[2],w[0],w[1]]: flags.append('corner'); break
    if 'corner' in flags: break
  met=evalpath(city,p); sl=sinr[q[:,2],q[:,0],q[:,1]]; ms=float(np.min(sl))
  if not math.isclose(met['L'],float(r.Length_m),rel_tol=1e-6,abs_tol=.01): flags.append('length_mismatch')
  if met['L']>1.1*float(r.L0_m)+1e-6: flags.append('budget')
  if not math.isclose(ms,float(r.MinSINR_dB),rel_tol=1e-6,abs_tol=1e-4): flags.append('sinr_mismatch')
  if not math.isclose(met['costHead'],float(r.cp_right),rel_tol=1e-6,abs_tol=.1): flags.append('cost_mismatch')
  records.append({'case':case,'pair':pair,'method':method,'valid':not flags,'flags':';'.join(flags),'length_m':met['L'],'minimum_sinr':ms,'cost_head':met['costHead'],'baseline_cost_head':float(r.deposit_costHead),'plan_cost_head':float(r.plan_costHead)})
 except Exception as e:
  all_errors.append((case,pair,method,str(e))); records.append({'case':case,'pair':pair,'method':method,'valid':False,'flags':';'.join(flags)+str(e)})
R=pd.DataFrame(records); R.to_csv(os.path.join(O,'candidate_route_validation.csv'),index=False)
V=R[R.valid].sort_values(['case','pair','cost_head','method']).groupby(['case','pair'],sort=True,as_index=False).first()
print('CANDIDATES',len(R),'VALID',len(R[R.valid]),'PAIRS',len(V),'ERRORS',json.dumps(all_errors[:10])); print('FLAG_COUNTS',R['flags'].value_counts().to_json()); print('INVALID',R[~R.valid][['case','pair','method','flags']].head(20).to_json(orient='records'))
if len(V)==132:
 V['selected_saving']=100*(1-V.cost_head/V.baseline_cost_head); V['planner_vs_selected']=100*(1-V.plan_cost_head/V.cost_head)
 V.to_csv(os.path.join(O,'verified_candidate_selection.csv'),index=False,float_format='%.12g')
 print('SELECTION',json.dumps({'n':len(V),'methods':V.method.value_counts().to_dict(),'saving_median':float(V.selected_saving.median()),'saving_IQR':[float(V.selected_saving.quantile(.25)),float(V.selected_saving.quantile(.75))],'plan_vs_selected_median':float(V.planner_vs_selected.median()),'plan_vs_selected_IQR':[float(V.planner_vs_selected.quantile(.25)),float(V.planner_vs_selected.quantile(.75))],'planner_cheaper':int((V.planner_vs_selected>0).sum())}))
else: print('INCOMPLETE: at least one pair lacks an independently valid candidate')
print('OUTPUT',O)
