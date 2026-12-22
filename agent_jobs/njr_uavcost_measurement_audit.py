import os,json
import pandas as pd,numpy as np
W=r'C:\Users\Heictor\.notion-job-runner\work'; P=os.path.join(W,'uavcost','uavcost_routes_final.csv'); a=pd.read_csv(P)
assert len(a)==1080 and not a.duplicated(['case','pair','method']).any()
b=a[a.Length_m>=100].copy(); assert len(b)==846
print('METHOD',b.groupby('method').agg(n=('pair','size'),switch_km=('sw_per_km','mean'),switch_route=('switches','mean'),codebook=('codebook','mean'),infeas=('infeas','mean')).round(5).to_json(orient='index'))
print('CASE',b.groupby('case').agg(n=('pair','size'),power_km=('per_km','mean'),switch_km=('sw_per_km','mean'),codebook=('codebook','mean'),infeas=('infeas','mean'),sinr=('MinSINR_dB','mean'),length=('Length_m','mean')).round(5).to_json(orient='index'))
print('CORRELATIONS',b[['per_km','MinSINR_dB','Length_m','sw_per_km','codebook','alt']].corr().round(6).to_json())
print('ALL',a.groupby('method').agg(infeas=('infeas','mean'),power_km=('per_km','mean'),cost=('cost','mean')).round(5).to_json(orient='index'))
