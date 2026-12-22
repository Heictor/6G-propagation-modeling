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
 return {'L':L,'costHead':np.dot(p[1:],seg),'costTrap':np.dot((p[:-1]+p[1:])/2,seg),'costZero':np.dot((np.where(bad[:-1],0,p[:-1])+np.where(bad[1:],0,p[1:]))/2,seg),'infeasible':bad.mean(),'codebook':cb.mean(),'switchKm':(np.count_nonzero((tx[1:]!=tx[:-1]) | (rx[1:]!=rx[:-1]))*1000/L),'mapMean_m':dist.mean()}

# All 1,080 deposited checkpoint paths: independent re-extraction and attribution.
import h5py
A=pd.read_csv(os.path.join(W,'uavcost','uavcost_routes_final.csv'))
assert len(A)==1080 and not A.duplicated(['case','pair','method']).any()
ck=glob.glob(os.path.join(W,'njrb','**','Primary','*__T5__P*__R001.mat'),recursive=True)
idx={os.path.basename(f):f for f in ck}; assert len(idx)==len(ck)
rows=[]; problems=[]
for r in A.itertuples(index=False):
 name=f'{r.case}__T5__P{int(r.pair):04d}__{r.method}__R001.mat'
 with h5py.File(idx[name],'r') as f: raw=np.asarray(f['payload']['result']['pathXYZ'],float)
 if raw.shape[0]!=3: raw=raw.T
 assert raw.shape[0]==3
 path=raw.T; rounded=np.rint(path); assert np.allclose(path,rounded,rtol=0,atol=1e-6)
 m=evalpath(str(r.city),rounded); m.update(case=r.case,pair=int(r.pair),method=r.method,city=r.city,n_wp=len(path),alt=float(maps[r.city][0][2][rounded[:,2].astype(int)-1].mean()))
 m['switches']=int(round(m['switchKm']*m['L']/1000)); m['powerKm']=m['costTrap']*1000/round(m['L'],3); m['zeroKm']=m['costZero']*1000/round(m['L'],3)
 for label,v,w,atol,rtol in [('n_wp',m['n_wp'],r.n_wp,0,0),('length',m['L'],r.length,.000501,0),('cost',m['costTrap'],r.cost,.02,1e-7),('switches',m['switches'],r.switches,0,0),('codebook',m['codebook'],r.codebook,1e-9,0),('infeas',m['infeasible'],r.infeas,1e-9,0),('alt',m['alt'],r.alt,1e-9,0),('per_km',m['powerKm'],r.per_km,.02,1e-7)]:
  if not math.isclose(float(v),float(w),abs_tol=atol,rel_tol=rtol): problems.append((r.case,int(r.pair),r.method,label,float(v),float(w)))
 rows.append(m)
R=pd.DataFrame(rows); assert len(R)==1080 and not R.duplicated(['case','pair','method']).any()
out=os.path.join(ROOT,'verification'); os.makedirs(out,exist_ok=True); path=os.path.join(out,'measurement_1080_independent.csv'); R.to_csv(path,index=False,float_format='%.12g')
print('CHECKED',len(R),'mismatches',len(problems),'near_ties',len(ties)); print('MISMATCH_SAMPLES',json.dumps(problems[:15])); print('TIES',json.dumps(ties[:5])); print('OUTPUT',path)
print('METHOD_ZERO_AND_CEILING',R.groupby('method').agg(n=('pair','size'),ceiling=('powerKm','mean'),zero=('zeroKm','mean'),zero_cost=('costZero','mean')).round(4).to_json(orient='index'))
print('FILE_SHA256',hashlib.sha256(open(path,'rb').read()).hexdigest())
if problems: raise SystemExit('INDEPENDENT REBUILD FOUND MISMATCHES')
