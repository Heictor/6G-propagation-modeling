import os,sys,json,gzip,base64,hashlib
import pandas as pd,numpy as np
W=r'C:\Users\Heictor\.notion-job-runner\work'; O=os.path.join(W,'uavcost','matlab_head_v1','verification')
a=pd.read_csv(os.path.join(O,'planner_132_independent.csv')); b=pd.read_csv(os.path.join(W,'uavcost','uavcost_per_route_bench.csv'))
assert len(a)==132 and len(b)==1080 and not a.duplicated(['case','pair']).any() and not b.duplicated(['case','pair','method']).any()
hard=b[b.method=='HardSINRAStar']; match=a.merge(hard,on=['case','pair'],validate='one_to_one'); assert len(match)==132 and np.max(abs(match.cp_right-match.deposit_costHead)/np.maximum(1,match.deposit_costHead))<1e-6
cand=b.merge(a[['case','pair','L0_m','deposit_costHead','plan_costHead']],on=['case','pair'],validate='many_to_one')
cand=cand[(cand.Length_m<=1.1*cand.L0_m+1e-6)&(cand.MinSINR_dB>=5-1e-8)].copy(); chosen=cand.sort_values(['case','pair','cp_right','method']).groupby(['case','pair'],as_index=False,sort=True).first(); assert len(chosen)==132
chosen=chosen[['case','pair','method','Length_m','MinSINR_dB','cp_right']].rename(columns={'method':'selected_method','Length_m':'selected_L','MinSINR_dB':'selected_minSINR','cp_right':'selected_costHead'})
a=a.merge(chosen,on=['case','pair'],validate='one_to_one'); a['selected_saving']=1-a.selected_costHead/a.deposit_costHead; a['selected_length_pct']=100*(a.selected_L/a.L0_m-1); a['plan_saving_vs_selected']=1-a.plan_costHead/a.selected_costHead
assert (a.selected_costHead<=a.deposit_costHead+np.maximum(1e-3,1e-6*a.deposit_costHead)).all()
a.to_csv(os.path.join(O,'planner_132_and_selection.csv'),index=False,float_format='%.12g')
raw=a.to_csv(index=False,float_format='%.10g').encode(); payload=gzip.compress(raw,mtime=0); enc=base64.b64encode(payload).decode(); size=2600
s=lambda x: [float(x.median()),float(x.quantile(.25)),float(x.quantile(.75))]
if len(sys.argv)==1 or sys.argv[1]=='meta':
 metrics={'saving_pct':s(100*a.savingVsDeposit),'shortest_saving_pct':s(100*a.savingVsShortest),'inc_pct':s(a.lengthIncreasePct),'deposit_cost_mwm':s(a.deposit_costHead),'plan_cost_mwm':s(a.plan_costHead),'deposit_cost_perkm':s(1000*a.deposit_costHead/a.deposit_L),'plan_cost_perkm':s(1000*a.plan_costHead/a.plan_L),'deposit_switch':s(a.deposit_switchKm),'plan_switch':s(a.plan_switchKm),'deposit_infeas':s(a.deposit_infeasible),'plan_infeas':s(a.plan_infeasible),'deposit_minsinr':s(a.deposit_minSINR),'plan_minsinr':s(a.plan_minSINR),'mean_sinr_baseline':float(a.deposit_meanSINR.mean()),'mean_sinr_plan':float(a.plan_meanSINR.mean()),'switch_lower':int((a.plan_switchKm<a.deposit_switchKm-1e-10).sum()),'minsinr_no_worse':int((a.plan_minSINR>=a.deposit_minSINR-1e-10).sum()),'all_improve':int((a.plan_costHead<a.deposit_costHead-1e-6).sum()),'selection_saving_pct':s(100*a.selected_saving),'plan_vs_selection_pct':s(100*a.plan_saving_vs_selected),'plan_cheaper_selected':int((a.plan_costHead<a.selected_costHead-1e-5).sum()),'selected_methods':a.selected_method.value_counts().to_dict(),'city_savings_pct':(a.groupby('city').savingVsDeposit.median()*100).to_dict()}
 print('METRICS',json.dumps(metrics,separators=(',',':')))
 print('MANIFEST',json.dumps({'raw_bytes':len(raw),'gz_bytes':len(payload),'sha256_raw':hashlib.sha256(raw).hexdigest(),'sha256_gz':hashlib.sha256(payload).hexdigest(),'chunks':(len(enc)+size-1)//size,'chunk_size':size,'out':os.path.join(O,'planner_132_and_selection.csv')}))
else:
 n=int(sys.argv[1]); print('CHUNK',n,'BEGIN'); print(enc[n*size:(n+1)*size]); print('CHUNK',n,'END')
