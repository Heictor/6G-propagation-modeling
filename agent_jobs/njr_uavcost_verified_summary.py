import os,glob,json,zipfile,hashlib
import pandas as pd,numpy as np
from scipy import stats
W=r'C:\Users\Heictor\.notion-job-runner\work'; ROOT=os.path.join(W,'uavcost','matlab_head_v1'); O=os.path.join(ROOT,'verification')
a=pd.read_csv(os.path.join(O,'planner_132_independent.csv')); assert len(a)==132
b=pd.read_csv(os.path.join(W,'uavcost','uavcost_per_route_bench.csv')); c=pd.read_csv(os.path.join(W,'uavcost','uavcost_routes_final.csv'))
print('B_COLUMNS',list(b.columns)); print('B_TYPES',b[['case','pair','method']].head(2).to_json()); print('C_ROWS',len(c),'B_ROWS',len(b))
print('B_EXAMPLE',b.iloc[0].to_json()); print('C_EXAMPLE',c.iloc[0].to_json())
print('DEPOSIT_STATS',a[['savingVsDeposit','savingVsShortest','lengthIncreasePct','deposit_L','plan_L','deposit_costHead','plan_costHead','deposit_switchKm','plan_switchKm','deposit_infeasible','plan_infeasible','deposit_minSINR','plan_minSINR','deposit_meanSINR','plan_meanSINR','deposit_mapMean_m']].agg(['median','mean',lambda s:s.quantile(.25),lambda s:s.quantile(.75)]).to_json())
print('PAIRED',json.dumps({'plan_less_cost':int((a.plan_costHead < a.deposit_costHead-1e-6).sum()),'plan_equal_cost':int(np.isclose(a.plan_costHead,a.deposit_costHead,rtol=1e-10,atol=1e-6).sum()),'switch_lower':int((a.plan_switchKm<a.deposit_switchKm-1e-10).sum()),'minsinr_no_worse':int((a.plan_minSINR>=a.deposit_minSINR-1e-10).sum()),'budget_cap':int((a.lengthIncreasePct>=9.99).sum()),'wilcoxon_p':float(stats.wilcoxon(a.deposit_costHead,a.plan_costHead).pvalue)}))
print('TABLE1',b.groupby('method').agg(n=('pair','size'),mean_trap=('cp_trap','mean'),mean_right=('cp_right','mean'),mean_perkm=('per_km','mean')).to_json())
b['pair']=b.pair.astype(int); hard=b[b.method=='HardSINRAStar']; j=a.merge(hard,on=['case','pair'],validate='one_to_one'); print('HARD_MATCH_COUNT',len(j))
for k in ('cp_right','cp_left','cp_trap'):
 v=np.abs(j[k]-j.deposit_costHead); print('HARD_COST_CHECK',k,'max',v.max(),'median',v.median(),'relative_max',(v/np.maximum(j.deposit_costHead,1)).max())
# Archive original checkpoint files, complete derived route tables, verified per-pair table and source scripts.
paths=[(os.path.join(O,'planner_132_independent.csv'),'planner_132_independent.csv'),(os.path.join(W,'uavcost','uavcost_per_route_bench.csv'),'uavcost_per_route_bench.csv'),(os.path.join(W,'uavcost','uavcost_routes_final.csv'),'uavcost_routes_final.csv')]
for mode in ('full','extra_P26'):
 for f in glob.glob(os.path.join(ROOT,mode,'*__P*.mat')): paths.append((f,'checkpoints/'+mode+'/'+os.path.basename(f)))
repo=r'D:\Documets\GitHub\6G-propagation-modeling'
for name in ('njr_uavcost_matlab_run.m','njr_uavcost_matlab_guarded.m','uavCostPlanGrid3D.m','njr_uavcost_independent_power.py','njr_uavcost_matlab_extra_p26.m'):
 f=os.path.join(repo,'agent_jobs',name)
 if os.path.exists(f): paths.append((f,'code/'+name))
zpath=os.path.join(O,'uavcost_verified_raw_package.zip')
with zipfile.ZipFile(zpath,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
 for src,name in paths:z.write(src,name)
h=hashlib.sha256(open(zpath,'rb').read()).hexdigest(); print('ARCHIVE',zpath,'bytes',os.path.getsize(zpath),'sha256',h,'entries',len(paths))
