% Two Chicago P0026 sensitivity cases: Hard-SINR length 99.754 m.
% These are outside the manuscript's L0 >= 100 m population; store separately.
% Pair checkpoints are separate, atomic, and tagged by run mode and code version.
tStart=tic; jobdir=fileparts(mfilename('fullpath')); repo=fileparts(jobdir);
addpath(jobdir,fullfile(repo,'src','kbs'));
work=fileparts(fileparts(getenv('NJR_OUT_DIR'))); mode="extra_P26";
root=fullfile(work,'uavcost','matlab_head_v1',char(mode)); if ~isfolder(root), mkdir(root); end
fprintf('MODE %s; output %s\n',mode,root);
caseDir=fullfile(work,'deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases');
benchDir=dir(fullfile(work,'njrb','**','KBS_Route_Benchmark.csv')); assert(numel(benchDir)==1,'Expected one benchmark');
B=readtable(fullfile(benchDir(1).folder,benchDir(1).name),'VariableNamingRule','preserve');
B=B(B.Threshold_dB==5 & string(B.Method)=="HardSINRAStar" & B.PairID==26 & startsWith(string(B.CaseID),"Chicago_") & B.Success~=0,:);
assert(height(B)==2,'Expected exactly two Chicago P0026 sensitivity cases');
fprintf('Eligible deposited Hard-SINR paths: %d\n',height(B));
cks=dir(fullfile(work,'njrb','**','Primary','*__T5__*__HardSINRAStar__*.mat'));
J=struct('caseid',{},'city',{},'pair',{},'L0',{},'checkpoint',{});
for i=1:height(B)
 c=char(string(B.CaseID(i))); id=double(B.PairID(i)); name=sprintf('%s__T5__P%04d__HardSINRAStar__R001.mat',c,id);
 k=find(strcmp({cks.name},name)); assert(numel(k)==1,'Missing/duplicate checkpoint %s',name);
 J(end+1)=struct('caseid',c,'city',char(string(B.City(i))),'pair',id,'L0',double(B.Length_m(i)), ...
     'checkpoint',fullfile(cks(k).folder,cks(k).name)); %#ok<SAGROW>
end
if mode=="pilot"
 keep=[]; for city={'Chicago','SaoPaulo','Tokyo'}, z=find(startsWith(string({J.caseid}),city{1}),1); assert(~isempty(z)); keep(end+1)=z; end %#ok<SAGROW>
 J=J(keep); nstep=3; maxSec=180;
else
 nstep=14; maxSec=600;
end
fprintf('Pairs scheduled: %d; bisection iterations: %d\n',numel(J),nstep);
% Precompute each city's mapping once for all cases and workers, using the
% original axes and nearest user at the nearest control-table height.
cities={'Chicago','SaoPaulo','Tokyo'}; grids=struct();
for ci=1:numel(cities)
 city=cities{ci}; f=fullfile(root,['grid_' city '.mat']);
 if isfile(f)
  G=load(f,'grid'); grids.(city)=G.grid;
 else
  grids.(city)=makeGrid(work,city); grid=grids.(city); save(f,'grid','-v7.3');
 end
 fprintf('Grid %s %s mapped\n',city,mat2str(size(grids.(city).P)));
end
nWorkers=2; pool=gcp('nocreate'); if isempty(pool), pool=parpool('local',nWorkers,'IdleTimeout',30); end
fprintf('Parallel workers %d\n',pool.NumWorkers);
const=parallel.pool.Constant(grids); clear grids;

parfor i=1:numel(J)
 item=J(i); fname=fullfile(root,sprintf('%s__P%04d.mat',item.caseid,item.pair));
 if isfile(fname)
  oldRec=load(fname,'rec');
  if isfield(oldRec,'rec') && isfield(oldRec.rec,'status') && strcmp(oldRec.rec.status,'ok')
   fprintf('RESUME %d/%d %s P%04d\n',i,numel(J),item.caseid,item.pair); continue
  end
 end
 try
  city=extractBefore(string(item.caseid),'_'); G=const.Value.(char(city));
  S=load(fullfile(caseDir,[item.caseid '.mat']),'caseData'); cd=S.caseData; cd=kbsPrepareCaseCache(cd);
  Q=load(item.checkpoint,'payload'); deposited=double(Q.payload.result.pathXYZ);
  if size(deposited,2)~=3 && size(deposited,1)==3, deposited=deposited'; end
  assert(size(deposited,2)==3 && size(deposited,1)>1,'Invalid route coordinates');
  start=deposited(1,:); goal=deposited(end,:);
  cfg=kbsDefaultConfig(); cfg.currentThreshold_dB=5; cfg.preventCornerCutting=true;
  cfg.maxRuntime_s=maxSec; cfg.maxExpanded=2e6; cfg.wLen=1;
  baseline=kbsPlanGrid3D(cd,start,goal,cfg,'HardSINRAStar');
  assert(baseline.success,'Baseline failed: %s',baseline.terminationReason);
  md=metrics(deposited,G,cd); mb=metrics(baseline.pathXYZ,G,cd);
  ratio=mb.L/item.L0; exact=abs(ratio-1)<1e-6;
  assert(abs(md.L-item.L0)<max(0.01,1e-6*item.L0),'Deposited path length does not match benchmark');
  if ~exact, error('Pure-length baseline mismatch %.9f',ratio); end
  free=~logical(cd.obstacleMask) & isfinite(cd.sinrField) & cd.sinrField>=5;
  assert(isequal(size(G.P),size(free)),'Power/field grid shape mismatch');
  pmin=double(min(G.P(free))); assert(isfinite(pmin) && pmin>=0,'Invalid power grid');
  penalty=double(G.P)-pmin; assert(all(isfinite(penalty(free))),'Missing power at free voxel');
  best=baseline.pathXYZ; met=mb; selectedLambda=Inf; calls=0;
  [candidate,mm]=searchAt(0,cd,start,goal,cfg,penalty,pmin,G); calls=calls+1;
  if mm.L<=1.1*item.L0+1e-7
   best=candidate; met=mm; selectedLambda=0;
  else
   lo=0; hi=10000; found=false;
   for br=1:12
    [candidate,mm]=searchAt(hi,cd,start,goal,cfg,penalty,pmin,G); calls=calls+1;
    if mm.L<=1.1*item.L0+1e-7, found=true; best=candidate; met=mm; selectedLambda=hi; break; end
    lo=hi; hi=hi*2;
   end
   assert(found,'Could not bracket feasible lambda');
   for step=1:nstep
    mid=(lo+hi)/2; [candidate,mm]=searchAt(mid,cd,start,goal,cfg,penalty,pmin,G); calls=calls+1;
    if mm.L<=1.1*item.L0+1e-7, hi=mid; best=candidate; met=mm; selectedLambda=mid; else, lo=mid; end
   end
  end
  % Baseline feasibility is checked directly against the original graph.
  assert(all(free(sub2ind(size(free),best(:,2),best(:,1),best(:,3)))),'Plan has blocked voxels');
  assert(met.L<=1.1*item.L0+1e-6,'Length budget exceeded');
  assert(met.costHead<=mb.costHead+max(1e-5,1e-8*mb.costHead),'Plan is dearer than own shortest baseline');
  rec=struct('status','ok','caseid',item.caseid,'pair',item.pair,'L0',item.L0, ...
   'baselineLengthRatio',ratio,'baselineExact',exact,'deposited',md,'shortest',mb,'plan',met, ...
   'savingVsDeposit',1-met.costHead/md.costHead,'savingVsShortest',1-met.costHead/mb.costHead, ...
   'lengthIncreasePct',100*(met.L/item.L0-1),'lambda',selectedLambda,'searchCalls',calls, ...
   'path',best,'baselinePath',baseline.pathXYZ,'depositedPath',deposited,'mode',char(mode),'iterations',nstep);
 catch ME
  rec=struct('status','failed','caseid',item.caseid,'pair',item.pair,'error',getReport(ME,'extended','hyperlinks','off'),'mode',char(mode));
 end
 saveRecord(fname,rec);
 fprintf('%d/%d %s P%04d %s\n',i,numel(J),item.caseid,item.pair,rec.status);
end
fprintf('Computations complete in %.1f s; result directory %s\n',toc(tStart),root);
delete(const); delete(pool);
fprintf('Parallel pool closed cleanly.\n');

function [path,m]=searchAt(lambda,cd,start,goal,cfg,penalty,pmin,G)
 cfg.wLen=lambda+pmin;
 r=uavCostPlanGrid3D(cd,start,goal,cfg,'CostAware',penalty);
 assert(r.success,'Cost-aware search failed (%s) at lambda %.4g',r.terminationReason,lambda);
 path=r.pathXYZ; m=metrics(path,G,cd);
end
function m=metrics(path,G,cd)
 d=diff(double(path),1,1).*double(cd.spacing_m(:)'); seg=sqrt(sum(d.^2,2));
 idx=sub2ind(size(G.P),path(:,2),path(:,1),path(:,3)); p=double(G.P(idx));
 tx=G.tx(idx); rx=G.rx(idx); sinr=double(cd.sinrField(idx)); L=sum(seg);
 m=struct('L',L,'costHead',sum(p(2:end).*seg),'costTrap',sum((p(1:end-1)+p(2:end)).*0.5.*seg), ...
  'switchKm',sum(tx(1:end-1)~=tx(2:end) | rx(1:end-1)~=rx(2:end))*1000/L, ...
  'infeasible',mean(G.inf(idx)),'codebook',mean(G.cb(idx)), ...
  'minSINR',min(sinr),'meanSINR',mean(sinr));
end
function saveRecord(fname,rec)
 tmp=[fname '.tmp']; save(tmp,'rec','-v7'); movefile(tmp,fname,'f');
end
function grid=makeGrid(work,city)
 b1=fullfile(work,'deposits','FR3_B1_PowerControl_v1.0.0','Dataset','6G','Results','B1_PowerOnly',city,'2000',sprintf('B1_MinimumPower_%s_2000.csv',city));
 b2=fullfile(work,'deposits','FR3_B2_BeamControl_v1.0.0','Dataset','6G','Results','B2_Hybrid_SVD_DFT',city,'2000',sprintf('B2_Hybrid_SelectedMode_%s_2000.csv',city));
 T=readtable(b1,'VariableNamingRule','preserve'); T=T(T.SINR_target_dB==5,:);
 U=readtable(b2,'VariableNamingRule','preserve'); U=U(:,{'ue_id','height_m','SelectedMode','tx_beam_id','rx_beam_id'});
 T=innerjoin(T,U,'Keys',{'ue_id','height_m'}); assert(height(T)>0,'Empty control join');
 switch city
  case 'Chicago', lim=[41.8781 41.8845 -87.6354 -87.6279];
  case 'SaoPaulo',lim=[-23.569061 -23.560555 -46.657155 -46.647595];
  case 'Tokyo',lim=[35.68280 35.69460 139.72856 139.75384];
 end
 latc=mean(lim(1:2)); lonc=mean(lim(3:4));
 af=fullfile(work,'out','_axes',sprintf('SINR_3D_%s_2000_volumeField.mat',city));
 A=load(af,'xVec','yVec','zRefined'); [X,Y]=meshgrid(double(A.xVec(:)),double(A.yVec(:)));
 h=unique(double(T.height_m)); nl=numel(h); ny=size(X,1); nx=size(X,2); nz=numel(A.zRefined);
 P2=zeros(ny,nx,nl,'single'); I2=false(ny,nx,nl); C2=I2; Tx2=zeros(ny,nx,nl,'single'); Rx2=Tx2;
 for j=1:nl
  R=T(T.height_m==h(j),:); ux=(double(R.lon)-lonc)*111320*cosd(latc); uy=(double(R.lat)-latc)*111320;
  ii=knnsearch([ux uy],[X(:) Y(:)]); pp=double(R.SelectedDiscretePower_dBm); infeas=R.FeasibleWithinActionSet==0; pp(infeas)=40;
  assert(all(isfinite(pp)),'Missing feasible power values'); p=10.^(pp/10);
  P2(:,:,j)=reshape(single(p(ii)),ny,nx); I2(:,:,j)=reshape(infeas(ii),ny,nx);
  C2(:,:,j)=reshape(string(R.SelectedMode(ii))=="DFT_Codebook",ny,nx);
  Tx2(:,:,j)=reshape(single(R.tx_beam_id(ii)),ny,nx); Rx2(:,:,j)=reshape(single(R.rx_beam_id(ii)),ny,nx);
 end
 [~,li]=min(abs(h(:)-double(A.zRefined(:))'),[],1);
 grid=struct('P',P2(:,:,li),'inf',I2(:,:,li),'cb',C2(:,:,li),'tx',Tx2(:,:,li),'rx',Rx2(:,:,li));
end
