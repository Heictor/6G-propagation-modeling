import os,glob,pandas as pd
w=r'C:\Users\Heictor\.notion-job-runner\work'
f=glob.glob(os.path.join(w,'njrb','**','KBS_Route_Benchmark.csv'),recursive=True)
assert len(f)==1
b=pd.read_csv(f[0]); b=b[b.Threshold_dB==5].copy()
a=b[b.Method=='HardSINRAStar'][['CaseID','PairID','Length_m','Success']].rename(columns={'Length_m':'hard','Success':'hard_success'})
d=b[b.Method=='Dijkstra'][['CaseID','PairID','Length_m','Success']].rename(columns={'Length_m':'dijkstra','Success':'dij_success'})
j=a.merge(d,on=['CaseID','PairID'],validate='one_to_one')
h=j[(j.hard>=100)&(j.hard_success==1)]; di=j[(j.dijkstra>=100)&(j.dij_success==1)]
print('total pairs',len(j),'hard eligible',len(h),'dijkstra eligible',len(di))
print('Dijkstra eligible but Hard ineligible:')
for r in j[(j.dijkstra>=100)&(j.hard<100)].itertuples(): print(r.CaseID,'P%04d'%r.PairID,'Hard',round(r.hard,6),'Dijkstra',round(r.dijkstra,6),'success',r.hard_success,r.dij_success)
print('Hard eligible but Dijkstra ineligible:')
for r in j[(j.hard>=100)&(j.dijkstra<100)].itertuples(): print(r.CaseID,'P%04d'%r.PairID,'Hard',round(r.hard,6),'Dijkstra',round(r.dijkstra,6),'success',r.hard_success,r.dij_success)
print('Hard excluded pairs by length:')
for r in j[(j.hard<100)].itertuples(): print(r.CaseID,'P%04d'%r.PairID,'Hard',round(r.hard,3),'Dijkstra',round(r.dijkstra,3))
