import os,sys,hashlib,gzip,base64,json
W=r'C:\Users\Heictor\.notion-job-runner\work'; P=os.path.join(W,'uavcost','matlab_head_v1','verification','verified_candidate_selection.csv')
raw=open(P,'rb').read(); z=gzip.compress(raw,mtime=0); s=base64.b64encode(z).decode(); n=2600
if len(sys.argv)<2 or sys.argv[1]=='meta':print('MANIFEST',json.dumps({'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest(),'compressed_sha256':hashlib.sha256(z).hexdigest(),'chunks':(len(s)+n-1)//n}))
else:
 i=int(sys.argv[1]); print('CHUNK',i,'BEGIN');print(s[i*n:(i+1)*n]);print('CHUNK',i,'END')
