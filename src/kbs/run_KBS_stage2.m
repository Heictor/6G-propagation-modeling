function report = run_KBS_stage2(mode)
%RUN_KBS_STAGE2 v10.1.2 resumable runner with runtime telemetry and pool reuse.
if nargin<1, mode="preflight"; end
root=fileparts(mfilename('fullpath')); addpath(root); cfg=kbsStage2Config(mode);
if ~isfolder(cfg.caseRoot), error('kbs:stage2:CaseRoot','Case folder not found: %s',cfg.caseRoot); end
if ~isfolder(cfg.outputRoot), mkdir(cfg.outputRoot); end
files=discoverCases(cfg.caseRoot,cfg.thresholds_dB);
if strcmpi(mode,"preflight"), files=files(1:min(numel(files),cfg.preflight.maxCases)); end
jobs=struct('file',{},'threshold',{},'pairRow',{},'caseName',{});
for f=1:numel(files)
    fprintf('[case] Loading %s\n',files(f).file); C=kbsStage2LoadCase(files(f).file,files(f).threshold);
    np=height(C.pairs);
    if strcmpi(mode,"preflight")
        pairRows=1:min(np,cfg.preflight.pairsPerCase);
    elseif strcmpi(mode,"confirmation")
        pairRows=cfg.confirmation.pairRows(cfg.confirmation.pairRows<=np);
        if numel(pairRows)~=numel(cfg.confirmation.pairRows)
            error('kbs:stage2:ConfirmationPairs','Case %s has %d pairs; required rows are %s.',C.caseName,np,mat2str(cfg.confirmation.pairRows));
        end
    else
        pairRows=1:np;
    end
    for p=pairRows, jobs(end+1)=struct('file',files(f).file,'threshold',files(f).threshold,'pairRow',p,'caseName',C.caseName); end %#ok<AGROW>
end
fprintf('KBS Stage 2 %s: %d valid cases, %d pair jobs, thresholds=%s dB\n',mode,numel(files),numel(jobs),mat2str(cfg.thresholds_dB));
pool=gcp('nocreate');
if string(cfg.numWorkers)=="auto" && ~isempty(pool)
    workers=pool.NumWorkers; fprintf('[parallel] Reusing existing pool with %d workers.\n',workers);
else
    workers=resolveWorkers(cfg.numWorkers);
end
usePar=workers>1 && license('test','Distrib_Computing_Toolbox');
if usePar
    pool=gcp('nocreate');
    if isempty(pool)
        fprintf('[parallel] Creating pool with %d workers.\n',workers); parpool('local',workers);
    elseif pool.NumWorkers~=workers
        fprintf('[parallel] Replacing %d-worker pool with %d workers.\n',pool.NumWorkers,workers); delete(pool); parpool('local',workers);
    end
else
    workers=1; fprintf('[parallel] Running sequentially.\n');
end
cfg.effectiveWorkers=workers;
[rows,failures]=executeJobs(jobs,cfg,mode,workers,usePar);
T=vertcat(rows{:}); writetable(T,fullfile(cfg.outputRoot,"KBS_Stage2_All_Runs.csv"));
F=string(failures); F=F(strlength(F)>0); if ~isempty(F), writelines(F,fullfile(cfg.outputRoot,"KBS_Stage2_Failures.log")); end
summary=makeSummary(T); writetable(summary,fullfile(cfg.outputRoot,"KBS_Stage2_Summary.csv"));
save(fullfile(cfg.outputRoot,"KBS_Stage2_Report.mat"),'cfg','T','summary','files','jobs','-v7.3');
report=struct('config',cfg,'results',T,'summary',summary,'failureCount',numel(F),'outputRoot',cfg.outputRoot);
fprintf('PASS: wrote %d rows to %s (%d failures).\n',height(T),cfg.outputRoot,numel(F));
end


function [rows,failures]=executeJobs(jobs,cfg,mode,workers,usePar)
n=numel(jobs);rows=cell(n,1);failures=cell(n,1);done=false(n,1);
cp=fullfile(cfg.outputRoot,"KBS_Stage2_Checkpoint.mat");studyVersion=cfg.studyVersion;jobCount=n;
if cfg.resume&&isfile(cp)
    X=load(cp,'rows','failures','done','studyVersion','jobCount');
    if isfield(X,'studyVersion')&&string(X.studyVersion)==string(studyVersion)&&X.jobCount==n
        rows=X.rows;failures=X.failures;done=X.done;fprintf('[resume] Loaded %d/%d completed jobs.\n',nnz(done),n);
    else
        error('kbs:stage2:CheckpointMismatch','Checkpoint does not match this study. Move or delete %s.',cp);
    end
end
pending=find(~done);batchSize=max(1,workers);
for a=1:batchSize:numel(pending)
    idx=pending(a:min(a+batchSize-1,numel(pending)));br=cell(numel(idx),1);bf=cell(numel(idx),1);
    if usePar
        parfor k=1:numel(idx),[br{k},bf{k}]=runOne(jobs(idx(k)),cfg,mode,idx(k));end
    else
        for k=1:numel(idx),[br{k},bf{k}]=runOne(jobs(idx(k)),cfg,mode,idx(k));end
    end
    for k=1:numel(idx),rows{idx(k)}=br{k};failures{idx(k)}=bf{k};done(idx(k))=true;end
    tmp=cp+".tmp";save(tmp,'rows','failures','done','studyVersion','jobCount','-v7.3');movefile(tmp,cp,'f');
    P=vertcat(rows{done});writetable(P,fullfile(cfg.outputRoot,"KBS_Stage2_Partial.csv"));
    fprintf('[checkpoint] %d/%d pair jobs complete (%.1f%%).\n',nnz(done),n,100*nnz(done)/n);
end
end

function [T,failmsg]=runOne(job,cfg,mode,jobIndex)
failmsg=""; C=kbsStage2LoadCase(job.file,job.threshold); [pairID,s,g]=kbsStage2GetPair(C.pairs,job.pairRow);
fprintf('[job %d] %s pair %s threshold %.1f dB\n',jobIndex,C.caseName,pairID,job.threshold);
base=kbsStage2AStar(C.obs,C.sinr_dB,s,g,C.spacing,job.threshold,cfg.astarMaxExpanded);
T=rowFor(C,pairID,job.threshold,"Hard-SINR A*",0,base,NaN,NaN);
if ~base.success, failmsg=sprintf('%s pair %s: Hard-SINR failed: %s',C.caseName,pairID,base.terminationReason); return; end
base.metrics=kbsStage2PathMetrics(base.pathXYZ,C.sinr_dB,C.spacing,job.threshold); T=rowFor(C,pairID,job.threshold,"Hard-SINR A*",0,base,base.expanded,NaN);
lcb=kbsStage2LCBPlan(C.obs,C.sinr_dB,s,g,C.spacing,job.threshold,cfg,base); T=[T;rowFor(C,pairID,job.threshold,"LCB-A*",0,lcb,lcb.expanded,lcb.floorFound_dB)];
ss=cfg.sswo; ss.lengthBudgetRatio=cfg.lengthBudgetRatio; reps=ss.replicates;
if strcmpi(mode,"preflight")
    reps=cfg.preflight.replicates; ss.populationSize=cfg.preflight.populationSize; ss.minPopulation=min(ss.minPopulation,ss.populationSize); ss.maxIterations=cfg.preflight.maxIterations;
elseif strcmpi(mode,"confirmation")
    reps=cfg.confirmation.replicates; ss.populationSize=cfg.confirmation.populationSize; ss.minPopulation=min(ss.minPopulation,ss.populationSize); ss.maxIterations=cfg.confirmation.maxIterations;
end
for r=1:reps
    seed=cfg.randomSeed+100000*round(job.threshold)+1000*jobIndex+r;
    try
        q=kbsSSWOPlan3D(C.obs,C.sinr_dB,s,g,C.spacing,job.threshold,base.length_m,base.pathXYZ,ss,seed);
        T=[T;rowFor(C,pairID,job.threshold,"SSWO-FR",r,q,q.objectiveEvaluations,NaN)]; %#ok<AGROW>
    catch ME
        failmsg=failmsg+newline+sprintf('%s pair %s rep %d: %s',C.caseName,pairID,r,ME.message);
        q=struct('feasible',false,'terminationReason',"error",'runtime_s',NaN,'length_m',inf,'minSINR_dB',-inf,'p05SINR_dB',-inf,'meanSINR_dB',-inf,'nodeCount',0,'warmStartOnly',false,'sswoFoundFeasible',false);
        T=[T;rowFor(C,pairID,job.threshold,"SSWO-FR",r,q,0,NaN)]; %#ok<AGROW>
    end
end
end

function T=rowFor(C,pairID,thr,method,rep,q,work,floorFound)
if isfield(q,'metrics'), m=q.metrics; else, m=q; end
success=(isfield(q,'success')&&q.success)||(isfield(q,'feasible')&&q.feasible); reason=""; if isfield(q,'terminationReason'),reason=string(q.terminationReason);end
L=getv(m,'length_m',inf); mn=getv(m,'minSINR_dB',-inf); p05=getv(m,'p05SINR_dB',-inf); av=getv(m,'meanSINR_dB',-inf); nn=getv(m,'nodeCount',0); rt=getv(q,'runtime_s',NaN);
warm=logical(getv(q,'warmStartOnly',false)); found=logical(getv(q,'sswoFoundFeasible',false)); seed=getv(q,'seed',NaN);
T=table(string(C.caseName),string(pairID),thr,string(method),rep,success,reason,L,mn,p05,av,nn,rt,work,floorFound,warm,found,seed, ...
 'VariableNames',{'Case','PairID','Threshold_dB','Method','Replicate','Success','TerminationReason','Length_m','MinSINR_dB','P05SINR_dB','MeanSINR_dB','NodeCount','Runtime_s','WorkUnits','FloorFound_dB','WarmStartOnly','SSWOFoundFeasible','Seed'});
end
function v=getv(s,n,d), if isstruct(s)&&isfield(s,n),v=s.(n);else,v=d;end, end
function w=resolveWorkers(x), if isnumeric(x),w=round(x);else,w=max(1,feature('numcores'));end; w=min(w,24); if w>1,w=max(4,4*floor(w/4));end, end

function S=makeSummary(T)
% Avoid groupsummary syntax/version differences and mean(...,'omitnan').
methods=unique(T.Method,'stable'); thrs=unique(T.Threshold_dB,'stable'); rows=cell(0,12);
for i=1:numel(methods), for j=1:numel(thrs)
    Q=T(T.Method==methods(i)&T.Threshold_dB==thrs(j),:); if isempty(Q),continue;end
    rows(end+1,:)={methods(i),thrs(j),height(Q),safeMean(double(Q.Success)),safeMean(Q.Length_m),safeMedian(Q.Length_m), ...
        safeMean(Q.MinSINR_dB),safeMedian(Q.MinSINR_dB),safeMean(Q.P05SINR_dB),safeMean(Q.Runtime_s),safeMean(double(Q.WarmStartOnly)),safeMean(double(Q.SSWOFoundFeasible))}; %#ok<AGROW>
end,end
S=cell2table(rows,'VariableNames',{'Method','Threshold_dB','RunCount','SuccessRate','MeanLength_m','MedianLength_m','MeanMinSINR_dB','MedianMinSINR_dB','MeanP05SINR_dB','MeanRuntime_s','WarmStartOnlyRate','SSWOFeasibleRate'});
end
function y=safeMean(x), x=x(isfinite(x)); if isempty(x),y=NaN;else,y=sum(x)/numel(x);end, end
function y=safeMedian(x), x=sort(x(isfinite(x))); n=numel(x); if n==0,y=NaN;elseif mod(n,2),y=x((n+1)/2);else,y=(x(n/2)+x(n/2+1))/2;end, end

function files=discoverCases(root,thresholds)
D=dir(fullfile(root,'**','*.mat')); files=struct('file',{},'threshold',{}); skipped=0;
for t=thresholds
    tok1=lower(sprintf('%ddB',round(t))); tok2=lower(sprintf('%02ddB',round(t))); candidates={};
    for i=1:numel(D)
        p=fullfile(D(i).folder,D(i).name); lp=lower(p); ln=lower(D(i).name);
        if contains(ln,'manifest')||contains(ln,'report')||contains(ln,'checkpoint')||contains(ln,'summary')||contains(ln,'result'),skipped=skipped+1;continue;end
        if contains(lp,tok1)||contains(lp,tok2),candidates{end+1}=p;end %#ok<AGROW>
    end
    if isempty(candidates)&&numel(thresholds)==1
        for i=1:numel(D), p=fullfile(D(i).folder,D(i).name); ln=lower(D(i).name); if contains(ln,'manifest')||contains(ln,'report')||contains(ln,'checkpoint')||contains(ln,'summary')||contains(ln,'result'),continue;end; candidates{end+1}=p; end %#ok<AGROW>
    end
    added=0; for i=1:numel(candidates), if isLikelyCase(candidates{i}),files(end+1)=struct('file',candidates{i},'threshold',t);added=added+1;else,fprintf('[case-scan] Skipping non-case MAT: %s\n',candidates{i});skipped=skipped+1;end,end %#ok<AGROW>
    if added==0,error('kbs:stage2:MissingThresholdCases','No valid case MAT files found for %.1f dB under %s.',t,root);end
end
fprintf('[case-scan] Selected %d case files; skipped %d non-case MAT files.\n',numel(files),skipped);
end
function tf=isLikelyCase(file)
tf=false; try, W=whos('-file',file); n=string({W.name}); ln=lower(n); if any(ismember(n,["caseData","CaseData","case","kbsCase"])),tf=true;return;end; tf=any(contains(ln,"obs")|contains(ln,"occup"))&&any(contains(ln,"pair")|contains(ln,"odtable"))&&any(contains(ln,"sinr")|contains(ln,"b0field")|contains(ln,"b2field")|contains(ln,"signalfield")); catch,tf=false;end
end
