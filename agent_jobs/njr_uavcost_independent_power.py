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
files=sorted(glob.glob(os.path.join(ROOT,'full','*__P*.mat'))); assert len(files)==132,len(files)
rows=[]; errors=[]; maxabs={}; maxrel={}
for f in files:
 r=loadmat(f,squeeze_me=True,struct_as_record=False)['rec']; assert str(r.status)=='ok' and str(r.mode)=='full'
 case=str(r.caseid); city=case.split('_')[0]; row={'case':case,'city':city,'pair':int(r.pair),'L0_m':float(r.L0),'baselineLengthRatio':float(r.baselineLengthRatio),'lengthIncreasePct':float(r.lengthIncreasePct),'savingVsDeposit':float(r.savingVsDeposit),'savingVsShortest':float(r.savingVsShortest),'searchCalls':int(r.searchCalls)}
 for label,field in (('deposit','depositedPath'),('shortest','baselinePath'),('plan','path')):
  actual=evalpath(city,getattr(r,field)); saved=getattr(r,'deposited' if label=='deposit' else label)
  for k,v in actual.items():
   row[label+'_'+k]=float(v)
   if k=='mapMean_m': continue
   s=float(getattr(saved,k)); err=abs(v-s); rel=err/max(1,abs(s)); maxabs[k]=max(maxabs.get(k,0),err); maxrel[k]=max(maxrel.get(k,0),rel)
   if not math.isclose(v,s,rel_tol=1e-7,abs_tol=1e-7): errors.append((case,int(r.pair),label,k,v,s))
  row[label+'_minSINR']=float(saved.minSINR); row[label+'_meanSINR']=float(saved.meanSINR)
 rows.append(row)
assert len({(r['case'],r['pair']) for r in rows})==132
out=os.path.join(W,'uavcost','matlab_head_v1','verification'); os.makedirs(out,exist_ok=True)
pd.DataFrame(rows).to_csv(os.path.join(out,'planner_132_independent.csv'),index=False,float_format='%.12g')
routes=glob.glob(os.path.join(W,'**','uavcost_routes_final.csv'),recursive=True)
print('SOURCE_INPUTS',json.dumps(source)); print('EXISTING_ROUTE_TABLES',json.dumps(routes))
for f in routes[:3]:
 try:
  x=pd.read_csv(f,nrows=2); print('ROUTE_TABLE_COLUMNS',f,json.dumps(list(x.columns)))
 except Exception as ex: print('ROUTE_TABLE_READ_ERROR',str(ex))
print('CHECKED routes',len(rows),'path evaluations',len(rows)*3,'mismatches',len(errors),'near_ties',len(ties))
print('MAX_ABS',json.dumps(maxabs)); print('MAX_REL',json.dumps(maxrel)); print('ERRORS',json.dumps(errors[:15])); print('TIES',json.dumps(ties[:5]))
a=pd.DataFrame(rows); print('SAVE_DEPOSIT_MEDIAN',float(a.savingVsDeposit.median()),'SAVE_DEPOSIT_MEAN',float(a.savingVsDeposit.mean()),'LENGTH_MEDIAN',float(a.lengthIncreasePct.median()))
print('PER_CITY',a.groupby('city').agg(n=('pair','size'),saving=('savingVsDeposit','median'),length=('lengthIncreasePct','median')).to_json())
print('OUTPUT',os.path.join(out,'planner_132_independent.csv'))
if errors: raise SystemExit('VERIFICATION MISMATCH: do not use results until investigated')
