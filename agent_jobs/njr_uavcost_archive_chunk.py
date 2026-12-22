import os,sys,base64,hashlib
W=r"C:\Users\Heictor\.notion-job-runner\work"
f=os.path.join(W,"uavcost","matlab_head_v1","verification","uavcost_verified_raw_package.zip")
b=open(f,"rb").read(); s=base64.b64encode(b).decode(); n=int(sys.argv[1]); size=40000
print("META",len(b),len(s),hashlib.sha256(b).hexdigest(),"CHUNKS",(len(s)+size-1)//size)
print("CHUNK_BEGIN",n)
for i in range(n*size,min((n+1)*size,len(s)),200): print(s[i:i+200])
print("CHUNK_END",n)
