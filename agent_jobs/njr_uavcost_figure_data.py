"""Prepare audited, chart-ready Figure 4/5 data; does not render figures."""
import os, json, hashlib
from pathlib import Path
import numpy as np
import pandas as pd
W=Path(r'C:\Users\Heictor\.notion-job-runner\work')
V=W/'uavcost'/'matlab_head_v1'/'verification'
a=pd.read_csv(V/'planner_132_independent.csv')
b=pd.read_csv(V/'verified_candidate_selection.csv')
assert len(a)==len(b)==132 and not a.duplicated(['case','pair']).any() and not b.duplicated(['case','pair']).any()
j=a.merge(b,on=['case','pair'],validate='one_to_one',suffixes=('','_candidate')); assert len(j)==132
assert (j.L0_m>=100).all() and (j.plan_L<=1.1*j.L0_m+1e-5).all() and j['valid'].all()
assert np.allclose(j.deposit_costHead,j.baseline_cost_head,rtol=1e-7,atol=.1)
assert np.allclose(j.plan_costHead,j.plan_cost_head,rtol=1e-7,atol=.1)
fig4=pd.DataFrame({'case':j['case'],'pair':j['pair'],'city':j['city'],'length_increase_pct':100*(j.plan_L/j.L0_m-1),'saving_pct':100*(1-j.plan_costHead/j.deposit_costHead),'baseline_mapped_infeasible_share':j.deposit_infeasible,'plan_mapped_infeasible_share':j.plan_infeasible})
fig5=pd.DataFrame({'case':j['case'],'pair':j['pair'],'city':j['city'],'selected_method':j['method'],'length_increase_pct':100*(j.length_m/j.L0_m-1),'saving_pct':100*(1-j.cost_head/j.baseline_cost_head)})
assert np.allclose(fig4.saving_pct,100*j.savingVsDeposit,rtol=0,atol=1e-5)
assert np.allclose(fig5.saving_pct,j.selected_saving,rtol=0,atol=1e-5)
assert (fig4.saving_pct>0).all() and (fig5.length_increase_pct<=10.0001).all()
O=W/'uavcost'/'figure_inputs';O.mkdir(parents=True,exist_ok=True)
for name,df in [('figure4_input.csv',fig4),('figure5_input.csv',fig5)]:
 p=O/name;df.to_csv(p,index=False,float_format='%.12g');print(name,'rows',len(df),'sha256',hashlib.sha256(p.read_bytes()).hexdigest())
print('SUMMARY',json.dumps({'figure4_median_saving_pct':float(fig4.saving_pct.median()),'figure4_median_length_increase_pct':float(fig4.length_increase_pct.median()),'figure5_median_saving_pct':float(fig5.saving_pct.median()),'cities':fig4.city.value_counts().to_dict(),'output':str(O)}))
print('Prepared figure inputs only; no static figure files were generated.')
