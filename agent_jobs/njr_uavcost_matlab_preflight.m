% MATLAB planner preflight: inspect hardware, toolbox, input conventions.
t0=tic; repo=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(repo,'src','kbs'));
w=fileparts(fileparts(getenv('NJR_OUT_DIR')));
fprintf('MATLAB %s\nwork %s\n',version,w);
fprintf('logical cores %d\n',feature('numcores'));
try, [u,s]=memory; fprintf('RAM available physical %.2f GiB; total physical %.2f GiB\n',s.PhysicalMemory.Available/2^30,s.PhysicalMemory.Total/2^30); catch ME, fprintf('RAM unknown: %s\n',ME.message); end
fprintf('PCT license %d, stats license %d\n',license('test','Distrib_Computing_Toolbox'),license('test','Statistics_Toolbox'));
try, c=parcluster('local'); fprintf('local cluster configured workers %d\n',c.NumWorkers); catch ME, fprintf('cluster unavailable: %s\n',ME.message); end
caseDir=fullfile(w,'deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases');
ck=dir(fullfile(w,'njrb','**','Primary','*__T5__*__HardSINRAStar__*.mat'));
bb=dir(fullfile(w,'njrb','**','KBS_Route_Benchmark.csv'));
fprintf('hard route checkpoints %d, benchmark tables %d\n',numel(ck),numel(bb));
assert(~isempty(ck)&&~isempty(bb),'Inputs not found');
B=readtable(fullfile(bb(1).folder,bb(1).name),'VariableNamingRule','preserve');
sel=strcmp(string(B.Method),'HardSINRAStar') & B.Threshold_dB==5 & B.Length_m>=100;
fprintf('eligible benchmark rows %d\n',sum(sel));
fprintf('benchmark columns %s\n',strjoin(B.Properties.VariableNames,','));
C=load(fullfile(caseDir,'Chicago_B0_Rooftop_05dB.mat'),'caseData');
fprintf('case fields %s\n',strjoin(fieldnames(C.caseData)',','));
fprintf('case array size %s spacing %s\n',mat2str(size(C.caseData.sinrField)),mat2str(C.caseData.spacing_m));
Q=load(fullfile(ck(1).folder,ck(1).name));
fprintf('checkpoint %s fields %s\n',ck(1).name,strjoin(fieldnames(Q)',','));
P=Q.payload.result.pathXYZ; fprintf('path size %s start %s goal %s\n',mat2str(size(P)),mat2str(P(1,:)),mat2str(P(end,:)));
axesDir=fullfile(w,'out','_axes'); af=dir(fullfile(axesDir,'*volumeField.mat')); fprintf('extracted axes files %d\n',numel(af));
for i=1:min(3,numel(af)), fprintf('axis file %s\n',af(i).name); end
if license('test','Distrib_Computing_Toolbox')
 try
  pool=gcp('nocreate'); if isempty(pool), pool=parpool('local',min(4,c.NumWorkers),'IdleTimeout',20); end
  t=tic; n=pool.NumWorkers; A=zeros(1,n); parfor i=1:n, A(i)=sum(sqrt(1:1000000)); end
  fprintf('parallel smoke test passed, workers %d, seconds %.2f, value %.3f\n',n,toc(t),A(1));
 catch ME, fprintf('parallel smoke test FAILED %s\n',getReport(ME,'basic')); end
end
fprintf('preflight elapsed %.1fs\n',toc(t0));
