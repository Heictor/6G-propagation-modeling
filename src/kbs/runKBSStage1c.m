function report = runKBSStage1c(cfg)
%RUNKBSSTAGE1C Parallel, resumable all-pair bottleneck-search validation.
if ~isfolder(cfg.caseRoot), error('KBS:Cases','Missing case folder: %s',cfg.caseRoot); end
caseFiles=dir(fullfile(cfg.caseRoot,'*.mat')); if isempty(caseFiles), error('KBS:Cases','No case MAT files found.'); end
if ~isfolder(cfg.outputRoot), mkdir(cfg.outputRoot); end
checkpointRoot=fullfile(cfg.outputRoot,'Checkpoints',char(cfg.studyVersion));
if ~isfolder(checkpointRoot), mkdir(checkpointRoot); end
logFile=fullfile(cfg.outputRoot,'KBS_Stage1c_Progress.log');
logFID=fopen(logFile,'a'); if logFID<0, error('KBS:Log','Cannot open %s',logFile); end
cleanup=onCleanup(@()fclose(logFID));

cityPairs=containers.Map('KeyType','char','ValueType','any'); manifest=table();
for i=1:numel(caseFiles)
    S=load(fullfile(caseFiles(i).folder,caseFiles(i).name),'caseData'); C=S.caseData;
    key=char(string(C.city));
    if ~isKey(cityPairs,key)
        ids=selectKBSValidationPairs(C.odPairs,cfg.validationPairsPerCity); cityPairs(key)=ids;
        for p=ids
            manifest=[manifest;table(string(C.city),double(p),'VariableNames',{'City','PairID'})]; %#ok<AGROW>
        end
    end
end
writetable(manifest,fullfile(cfg.outputRoot,'KBS_Stage1c_All_Pairs.csv'));

[nWorkers,pool]=configurePool(cfg); %#ok<ASGLU>
q=parallel.pool.DataQueue;
state=struct('done',0,'total',0,'failed',0,'t0',tic,'caseId',"");
afterEach(q,@progressMessage);
fprintf('Cases=%d | workers=%d | methods=%d | length budget=%.1f%% | floor tolerance=%.2f dB\n', ...
    numel(caseFiles),nWorkers,height(cfg.stage1cConfigs),100*(cfg.stage1c.lengthBudgetRatio-1),cfg.stage1c.floorTolerance_dB);
for i=1:numel(caseFiles)
    S=load(fullfile(caseFiles(i).folder,caseFiles(i).name),'caseData'); C=kbsPrepareCaseCache(S.caseData);
    ids=cityPairs(char(string(C.city))); jobs=buildJobs(C,ids,cfg,checkpointRoot,i);
    pending=jobs(~[jobs.Complete]);
    state=struct('done',0,'total',numel(pending),'failed',0,'t0',tic,'caseId',string(C.caseId));
    fprintf('\nCASE %d/%d %s: total=%d resumed=%d pending=%d\n', ...
        i,numel(caseFiles),string(C.caseId),numel(jobs),numel(jobs)-numel(pending),numel(pending));
    if nWorkers>1
        parfor j=1:numel(pending), executeJob(C,cfg,pending(j),q); end
    else
        for j=1:numel(pending), executeJob(C,cfg,pending(j),q); end
    end
end

D=dir(fullfile(checkpointRoot,'*.mat')); rows=table(); diagnostics=table(); paths=struct([]); pathN=0;
for i=1:numel(D)
    S=load(fullfile(D(i).folder,D(i).name),'payload'); P=S.payload;
    rows=[rows;P.row]; %#ok<AGROW>
    pathN=pathN+1; paths(pathN).job=P.job; paths(pathN).pathXYZ=P.pathXYZ; %#ok<AGROW>
    if isfield(P.result,'floorSearchHistory') && ~isempty(P.result.floorSearchHistory)
        H=struct2table(P.result.floorSearchHistory(:)); n=height(H);
        meta=table(repmat(string(P.row.City),n,1),repmat(string(P.row.CaseID),n,1), ...
            repmat(string(P.row.RadioField),n,1),repmat(double(P.row.PairID),n,1), ...
            repmat(string(P.row.ConfigID),n,1),(1:n)', ...
            'VariableNames',{'City','CaseID','RadioField','PairID','ConfigID','EvaluationIndex'});
        diagnostics=[diagnostics;[meta H]]; %#ok<AGROW>
    end
end
rows=sortrows(rows,{'City','CaseID','PairID','ConfigID'});
if ~isempty(diagnostics), diagnostics=sortrows(diagnostics,{'City','CaseID','PairID','EvaluationIndex'}); end
writetable(rows,fullfile(cfg.outputRoot,'KBS_Stage1c_Confirmation.csv'));
writetable(diagnostics,fullfile(cfg.outputRoot,'KBS_Stage1c_FloorSearch_Diagnostics.csv'));
summary=groupsummary(rows,{'ConfigID','Method'},{'mean','median'}, ...
    {'Success','FloorSearchComplete','Length_m','MinSINR_dB','P05SINR_dB','P10SINR_dB', ...
     'MeanSINR_dB','BottleneckMargin_dB','FloorGain_dB','LengthRatioToBaseline', ...
     'Runtime_s','ExpandedNodes','SubsearchCount'});
writetable(summary,fullfile(cfg.outputRoot,'KBS_Stage1c_Confirmation_Summary.csv'));
save(fullfile(cfg.outputRoot,'KBS_Stage1c_Report.mat'), ...
    'rows','summary','manifest','diagnostics','paths','cfg','-v7.3');
report=struct('rows',rows,'summary',summary,'allPairs',manifest, ...
    'diagnostics',diagnostics,'checkpointRoot',checkpointRoot);
fprintf('\nPASS: %d Stage 1c rows exported. Diagnostics=%d evaluations.\n',height(rows),height(diagnostics));
clear cleanup;

    function progressMessage(msg)
        if msg.Kind=="START"
            line=sprintf('[%s][W%02d][START] %s',stamp(),msg.Worker,msg.Label);
            fprintf('%s\n',line); fprintf(logFID,'%s\n',line); return;
        end
        state.done=state.done+1; if ~msg.Success, state.failed=state.failed+1; end
        elapsed=toc(state.t0); eta=(state.total-state.done)*elapsed/max(1,state.done);
        line=sprintf('[%s][W%02d][DONE %d/%d] %s | ok=%d | %.1fs | %s | ETA %.1fh', ...
            stamp(),msg.Worker,state.done,state.total,msg.Label,msg.Success,msg.Duration_s,msg.Detail,eta/3600);
        fprintf('%s\n',line); fprintf(logFID,'%s\n',line); drawnow limitrate;
    end
end

function jobs=buildJobs(C,pairIds,cfg,root,caseOrdinal)
jobs=struct([]);
for p=pairIds
    pairRow=find(double(C.odPairs.PairID)==double(p),1); if isempty(pairRow), continue; end
    for c=1:height(cfg.stage1cConfigs)
        S=cfg.stage1cConfigs(c,:);
        file=fullfile(root,safe(sprintf('%s__P%04d__%s.mat',char(C.caseId),p,char(S.ConfigID))));
        job=struct('PairRow',pairRow,'PairID',double(p),'ConfigRow',c, ...
            'Seed',cfg.randomSeed+caseOrdinal*100000+p*100+c, ...
            'CheckpointFile',string(file),'Complete',cfg.checkpoint.resume&&isfile(file), ...
            'Label',sprintf('%s | %s | pair=%d | %s',char(C.city),char(C.radioField),p,char(S.ConfigID)));
        if isempty(jobs), jobs=job; else, jobs(end+1)=job; end %#ok<AGROW>
    end
end
end

function executeJob(C,cfg,job,q)
worker=workerId(); send(q,event("START",worker,job.Label,true,0,"")); t=tic;
S=cfg.stage1cConfigs(job.ConfigRow,:); method=string(S.Method);
local=cfg; local.currentThreshold_dB=cfg.thresholds_dB(1); local.randomSeed=job.Seed;
P=C.odPairs(job.PairRow,:); start=[P.StartX P.StartY P.StartZ]; goal=[P.GoalX P.GoalY P.GoalZ];
try
    if method=="LengthConstrainedBottleneckAStar"
        r=kbsLengthConstrainedBottleneck3D(C,start,goal,local);
    else
        r=kbsPlanGrid3D(C,start,goal,local,"HardSINRAStar",[]);
        m0=kbsRouteMetrics(C,r.pathXYZ,local.currentThreshold_dB,local.sinrComfort_dB);
        r=decorateReference(r,m0,local);
    end
    m=kbsRouteMetrics(C,r.pathXYZ,local.currentThreshold_dB,local.sinrComfort_dB);
    row=makeRow(C,job,S,r,m); payload=struct('row',row,'pathXYZ',r.pathXYZ,'result',r,'job',job);
    saveAtomic(job.CheckpointFile,payload);
    ok=r.success && r.floorSearchComplete;
    detail=sprintf('%s floor=%.2f gain=%.2f ratio=%.4f searches=%d complete=%d expanded=%g', ...
        char(r.terminationReason),r.bottleneckFloor_dB,r.floorGain_dB,r.lengthRatioToBaseline, ...
        r.subsearchCount,r.floorSearchComplete,r.expandedNodes);
    send(q,event("DONE",worker,job.Label,ok,toc(t),detail));
catch ME
    r=errorResult(toc(t),local.currentThreshold_dB);
    m=kbsRouteMetrics(C,zeros(0,3),local.currentThreshold_dB,local.sinrComfort_dB);
    row=makeRow(C,job,S,r,m);
    payload=struct('row',row,'pathXYZ',zeros(0,3),'result',r,'job',job, ...
        'errorReport',getReport(ME,'extended','hyperlinks','off'));
    saveAtomic(job.CheckpointFile,payload);
    send(q,event("DONE",worker,job.Label,false,toc(t),char(ME.identifier)));
end
end

function r=decorateReference(r,m,cfg)
r.baselineLength_m=m.Length_m; r.lengthBudget_m=cfg.stage1c.lengthBudgetRatio*m.Length_m;
if r.success, r.lengthRatioToBaseline=1; else, r.lengthRatioToBaseline=NaN; end
r.bottleneckFloor_dB=cfg.currentThreshold_dB; r.floorGain_dB=0;
r.floorBracketUpper_dB=cfg.currentThreshold_dB; r.floorBracketWidth_dB=0;
r.subsearchCount=1; r.floorSearchComplete=logical(r.success);
r.floorSearchStopReason="reference"; r.floorSearchHistory=struct([]);
end

function row=makeRow(C,job,S,r,m)
row=table(string(C.city),string(C.caseId),string(C.radioField),job.PairID, ...
    string(S.ConfigID),string(S.Method),logical(r.success), ...
    m.Length_m,m.NodeCount,m.MinSINR_dB,m.P05SINR_dB,m.P10SINR_dB,m.P25SINR_dB,m.MeanSINR_dB, ...
    m.BelowTargetFraction,m.BelowComfortFraction,m.BottleneckMargin_dB,m.MeanComfortDeficit_dB,m.CumulativeComfortDeficit_dB, ...
    r.baselineLength_m,r.lengthBudget_m,r.lengthRatioToBaseline,r.bottleneckFloor_dB,r.floorGain_dB, ...
    r.floorBracketWidth_dB,r.subsearchCount,logical(r.floorSearchComplete),string(r.floorSearchStopReason), ...
    r.cost,r.expandedNodes,r.generatedNodes,r.peakOpenSet,r.precompute_s,r.search_s,r.runtime_s,string(r.terminationReason), ...
    'VariableNames',{'City','CaseID','RadioField','PairID','ConfigID','Method','Success', ...
    'Length_m','NodeCount','MinSINR_dB','P05SINR_dB','P10SINR_dB','P25SINR_dB','MeanSINR_dB', ...
    'BelowTargetFraction','BelowComfortFraction','BottleneckMargin_dB','MeanComfortDeficit_dB','CumulativeComfortDeficit_dB', ...
    'BaselineLength_m','LengthBudget_m','LengthRatioToBaseline','BottleneckFloor_dB','FloorGain_dB', ...
    'FloorBracketWidth_dB','SubsearchCount','FloorSearchComplete','FloorSearchStopReason', ...
    'PlannerCost','ExpandedNodes','GeneratedNodes','PeakOpenSet','Precompute_s','Search_s','Runtime_s','TerminationReason'});
end

function r=errorResult(runtime,threshold)
r=struct('success',false,'pathXYZ',zeros(0,3),'cost',Inf,'expandedNodes',NaN, ...
    'generatedNodes',NaN,'peakOpenSet',NaN,'precompute_s',NaN,'search_s',NaN, ...
    'runtime_s',runtime,'terminationReason',"workerError",'hardSINR',true, ...
    'baselineLength_m',NaN,'lengthBudget_m',NaN,'lengthRatioToBaseline',NaN, ...
    'bottleneckFloor_dB',threshold,'floorGain_dB',NaN,'floorBracketUpper_dB',NaN, ...
    'floorBracketWidth_dB',NaN,'subsearchCount',0,'floorSearchComplete',false, ...
    'floorSearchStopReason',"workerError",'floorSearchHistory',struct([]));
end

function saveAtomic(file,payload)
folder=fileparts(file); if ~isfolder(folder), mkdir(folder); end
tmp=string(tempname(folder))+".mat"; save(tmp,'payload','-v7.3');
[ok,msg]=movefile(tmp,file,'f'); if ~ok, error('KBS:Checkpoint','%s',msg); end
end

function [n,pool]=configurePool(cfg)
if ~cfg.parallel.enabled, n=1; pool=[]; return; end
cl=parcluster('local'); allowed=cfg.parallel.allowedWorkers; req=cfg.parallel.numWorkers;
if isstring(req)&&req=="auto"
    cand=allowed(allowed<=cl.NumWorkers); if isempty(cand), n=1; else, n=max(cand); end
else
    n=double(req); if ~ismember(n,allowed), error('KBS:Workers','Workers must be one of 4/8/12/24.'); end
end
pool=gcp('nocreate'); if ~isempty(pool)&&pool.NumWorkers~=n, delete(pool); pool=[]; end
if isempty(pool)&&n>1
    try, pool=parpool('Processes',n); catch, pool=parpool('local',n); end
end
end

function msg=event(kind,worker,label,success,duration,detail)
msg=struct('Kind',string(kind),'Worker',worker,'Label',string(label), ...
    'Success',logical(success),'Duration_s',double(duration),'Detail',string(detail));
end
function id=workerId(), t=getCurrentTask(); if isempty(t), id=0; else, id=t.ID; end; end
function s=safe(s), s=regexprep(s,'[^A-Za-z0-9_.-]','_'); end
function s=stamp(), s=char(datetime('now','Format','yyyy-MM-dd HH:mm:ss')); end
