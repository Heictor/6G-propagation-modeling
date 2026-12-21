import os, glob, collections, re
from scipy.io import loadmat
w=r'C:\Users\Heictor\.notion-job-runner\work'
for mode in ('pilot','full'):
 p=os.path.join(w,'uavcost','matlab_head_v1',mode)
 files=glob.glob(os.path.join(p,'*__P*.mat'))
 counts=collections.Counter(); fails=[]; ratios=[]; savings=[]
 for f in files:
  try:
   r=loadmat(f,squeeze_me=True,struct_as_record=False)['rec']; status=str(r.status); counts[status]+=1
   if status=='ok':
    ratios.append(float(r.baselineLengthRatio)); savings.append(float(r.savingVsDeposit))
   else: fails.append((os.path.basename(f),str(getattr(r,'error',''))[:700]))
  except Exception as e:
   counts['unreadable']+=1; fails.append((os.path.basename(f),repr(e)))
 print('\nMODE',mode,'files',len(files),'status',dict(counts))
 if ratios: print('baseline ratio min/max',min(ratios),max(ratios),'saving min/max',min(savings),max(savings))
 for name,err in fails[:8]: print('FAIL',name,err.replace('\n',' | '))
 if len(fails)>8: print('additional failures',len(fails)-8)
for n in ('matlab_crash_dump.14404-1','matlab_crash_dump.5392-1'):
 f=os.path.join(os.environ.get('LOCALAPPDATA',''), 'Temp',n)
 print('\nCRASH',n,'exists',os.path.isfile(f))
 if os.path.isfile(f):
  txt=open(f,encoding='utf-8',errors='replace').read().splitlines()
  for i,line in enumerate(txt):
   if re.search(r'assert|terminate|exception|out.of.memory|bad.alloc|failure|fatal|abort|memory|reason|crash detected|segmentation|std::',line,re.I):
    print('line',i+1,line[:350])
    if sum(bool(re.search(r'assert|terminate|exception|out.of.memory|bad.alloc|failure|fatal|abort|memory|reason|crash detected|segmentation|std::',x,re.I)) for x in txt[:i+1])>=12: break
