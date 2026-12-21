% Run production only after the three independent pilot records validate.
w=fileparts(fileparts(getenv('NJR_OUT_DIR')));
p=fullfile(w,'uavcost','matlab_head_v1','pilot'); f=dir(fullfile(p,'*__P*.mat'));
fprintf('Pilot checkpoints found: %d\n',numel(f));
assert(numel(f)==3,'Pilot incomplete: production not started');
cities=strings(0,1);
for i=1:numel(f)
 S=load(fullfile(f(i).folder,f(i).name),'rec'); r=S.rec;
 if ~strcmp(r.status,'ok'), error('Pilot failure: %s',r.error); end
 assert(r.baselineExact && abs(r.baselineLengthRatio-1)<1e-6,'Pilot baseline mismatch');
 assert(r.plan.L<=1.1*r.L0+1e-6,'Pilot exceeded length budget');
 assert(isfinite(r.savingVsDeposit) && isfinite(r.savingVsShortest),'Pilot invalid costs');
 cities(end+1)=extractBefore(string(r.caseid),'_'); %#ok<SAGROW>
 fprintf('PASS %s P%04d baseline %.8f detour %.3f%% savings shortest %.3f%%\n',r.caseid,r.pair,r.baselineLengthRatio,r.lengthIncreasePct,100*r.savingVsShortest);
end
assert(numel(unique(cities))==3,'Pilot does not cover three cities');
fprintf('Pilot checks passed; starting full MATLAB run.\n');
setenv('UAVCOST_MODE','full'); run(fullfile(fileparts(mfilename('fullpath')),'njr_uavcost_matlab_run.m'));
