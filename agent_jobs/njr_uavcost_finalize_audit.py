import os,sys,math,json,hashlib,zipfile,shutil,io,gzip,base64
import numpy as np
from scipy.io import loadmat
W=r'C:\Users\Heictor\.notion-job-runner\work'; V=os.path.join(W,'uavcost','matlab_head_v1','verification'); D=os.path.join(W,'out','_axes')
LIM={'Chicago':((41.8781,41.8845),(-87.6354,-87.6279)),'SaoPaulo':((-23.569061,-23.560555),(-46.657155,-46.647595)),'Tokyo':((35.68280,35.69460),(139.72856,139.75384))}
for city,(lat,lon) in LIM.items():
 a=loadmat(os.path.join(D,f'SINR_3D_{city}_2000_volumeField.mat'),squeeze_me=True); x=np.ravel(a['xVec']); y=np.ravel(a['yVec']); z=np.ravel(a['zRefined']); halfx=(lon[1]-lon[0])*111320*math.cos(math.radians(sum(lat)/2))/2; halfy=(lat[1]-lat[0])*111320/2
 errx=np.max(abs(x-(-halfx+10*np.arange(len(x))))); erry=np.max(abs(y-(-halfy+10*np.arange(len(y))))); errz=np.max(abs(z-(1.5+2*np.arange(len(z))))); print('AXIS',city,'maxerr_m',errx,erry,errz,'lengths',len(x),len(y),len(z)); assert max(errx,erry,errz)<1e-5
print('BUILD_TOOLS',json.dumps({x:shutil.which(x) for x in ['pdflatex','xelatex','lualatex','latexmk','tectonic','pandoc']}))
inputs={'previous_checkpoint_archive.zip':os.path.join(V,'uavcost_verified_raw_package.zip'),'measurement_1080_independent.csv':os.path.join(V,'measurement_1080_independent.csv'),'candidate_route_validation.csv':os.path.join(V,'candidate_route_validation.csv'),'verified_candidate_selection.csv':os.path.join(V,'verified_candidate_selection.csv'),'audit_all_routes.py':r'D:\Documets\GitHub\6G-propagation-modeling\agent_jobs\njr_uavcost_check_all_routes.py','candidate_audit.py':r'D:\Documets\GitHub\6G-propagation-modeling\agent_jobs\njr_uavcost_check_candidates.py'}
# Search candidate source by known suffix when an earlier commit used a different name.
if not os.path.isfile(inputs['candidate_audit.py']):
 import glob
 xs=glob.glob(r'D:\Documets\GitHub\6G-propagation-modeling\agent_jobs\*candidate*.py'); print('CANDIDATE_SOURCE_OPTIONS',json.dumps(xs)); inputs.pop('candidate_audit.py')
for k,v in inputs.items():
 if not os.path.isfile(v): raise FileNotFoundError(f'{k}: {v}')
out=os.path.join(V,'uavcost_supplement_verification_v2.zip'); manifest={}
with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
 for name,path in inputs.items():
  data=open(path,'rb').read(); manifest[name]={'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}; z.writestr(name,data)
 readme=('Verification bundle; not a complete standalone reproduction. Source radio and routing deposits remain required. The inner prior archive contains MATLAB checkpoints and scripts. measurement_1080_independent.csv was rebuilt under the same nearest-user mapping assumptions. Candidate output records the checks of 434 screened routes. The separate benchmark candidate audit source is saved on the Notion manuscript page and in the repository.\n').encode(); z.writestr('README.txt',readme); z.writestr('manifest.json',json.dumps(manifest,indent=2).encode())
b=open(out,'rb').read(); data=open(inputs['measurement_1080_independent.csv'],'rb').read(); print('PACKAGE',out,'bytes',len(b),'sha256',hashlib.sha256(b).hexdigest()); print('AUDIT_COMPRESSED_BASE64_SIZE',len(base64.b64encode(gzip.compress(data,mtime=0)))); print('FILES',json.dumps(manifest))
