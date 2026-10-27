function report = runKBSBenchmarkParallel(cfg)
%RUNKBSBENCHMARKPARALLEL Parallel, resumable two-phase KBS benchmark.
% Phase 1 runs all primary planners. Phase 2 runs diversity policies for
% successful SW-A* primaries. Every job writes an atomic MAT checkpoint.

validateConfig(cfg);
if ~isfolder(cfg.caseRoot), error('KBS:Cases','Case folder not found: %s',cfg.caseRoot); end
caseFiles=dir(fullfile(cfg.caseRoot,'*.mat'));
if isempty(caseFiles), error('KBS:Cases','No case MAT files found in %s.',cfg.caseRoot); end
if ~isfolder(cfg.outputRoot), mkdir(cfg.outputRoot); end

checkpointRoot=fullfile(cfg.outputRoot,'Checkpoints',char(cfg.studyVersion));
primaryRoot=fullfile(checkpointRoot,'Primary');
diversityRoot=fullfile(checkpointRoot,'Diversity');
if ~cfg.checkpoint.resume && isfolder(checkpointRoot), rmdir(checkpointRoot,'s'); end
if ~isfolder(primaryRoot), mkdir(primaryRoot); end
if ~isfolder(diversityRoot), mkdir(diversityRoot); end

logFile=fullfile(cfg.outputRoot,'KBS_Parallel_Progress.log');
logFID=fopen(logFile,'a');
if logFID<0, error('KBS:Log','Cannot open progress log: %s',logFile); end
logCleanup=onCleanup(@() fclose(logFID));

[numWorkers,poolObj]=configurePool(cfg); %#ok<ASGLU>
fprintf('\nCases discovered: %d\nWorkers active: %d\nCheckpoint root: %s\nProgress log: %s\n', ...
    numel(caseFiles),numWorkers,checkpointRoot,logFile);
writeLog('SESSION','Benchmark session started.');

progress=struct('phase',"idle",'caseId',"",'total',0,'done',0,'failed',0, ...
    'started',0,'startTic',tic,'lastCheckpointDone',0);
queue=parallel.pool.DataQueue;
afterEach(queue,@progressMessage);

for fileIndex=1:numel(caseFiles)
    caseFile=fullfile(caseFiles(fileIndex).folder,caseFiles(fileIndex).name);
    loaded=load(caseFile,'caseData');
    if ~isfield(loaded,'caseData'), error('KBS:Case','%s lacks caseData.',caseFile); end
    C=loaded.caseData; validateCase(C);
    if ~any(string(C.radioField)==string(cfg.radioFields))
        fprintf('SKIP case %s: radio field %s is not enabled.\n',string(C.caseId),string(C.radioField));
        continue;
    end

    fprintf('\n============================================================\n');
    fprintf('CASE %d/%d: %s | city=%s | field=%s | pairs=%d\n', ...
        fileIndex,numel(caseFiles),string(C.caseId),string(C.city),string(C.radioField),height(C.odPairs));
    fprintf('Grid: %d x %d x %d | spacing=[%.4g %.4g %.4g] m\n', ...
        size(C.sinrField,1),size(C.sinrField,2),size(C.sinrField,3),C.spacing_m(1),C.spacing_m(2),C.spacing_m(3));
    fprintf('============================================================\n');

    primaryJobs=buildPrimaryJobs(C,cfg,fileIndex,primaryRoot);
    pending=primaryJobs(~[primaryJobs.Complete]);
    fprintf('PRIMARY: total=%d | resumed=%d | pending=%d\n', ...
        numel(primaryJobs),numel(primaryJobs)-numel(pending),numel(pending));
    resetProgress("PRIMARY",string(C.caseId),numel(pending));
    runPrimaryBatch(C,cfg,pending,queue,numWorkers);
    saveProgressStatus(true);

    diversityJobs=buildDiversityJobs(C,cfg,primaryJobs,diversityRoot);
    if isempty(diversityJobs)
        pendingD=diversityJobs;
    else
        pendingD=diversityJobs(~[diversityJobs.Complete]);
    end
    fprintf('DIVERSITY: eligible=%d | resumed=%d | pending=%d\n', ...
        numel(diversityJobs),numel(diversityJobs)-numel(pendingD),numel(pendingD));
    resetProgress("DIVERSITY",string(C.caseId),numel(pendingD));
    runDiversityBatch(C,cfg,pendingD,queue,numWorkers);
    saveProgressStatus(true);
end

fprintf('\nAggregating checkpoint files...\n');
[routeRows,pathStore]=collectPrimary(primaryRoot);
[divRows,divPathStore]=collectDiversity(diversityRoot);
if isempty(routeRows), error('KBS:Results','No primary checkpoint rows were found.'); end

routeRows=sortrows(routeRows,{'City','CaseID','Threshold_dB','PairID','Method','Replicate'});
if ~isempty(divRows), divRows=sortrows(divRows,{'City','CaseID','Threshold_dB','PairID','DiversityMode'}); end
writetable(routeRows,fullfile(cfg.outputRoot,'KBS_Route_Benchmark.csv'));
if ~isempty(divRows), writetable(divRows,fullfile(cfg.outputRoot,'KBS_Diversity_Benchmark.csv')); end

methodSummary=groupsummary(routeRows,{'Method','Threshold_dB'}, {'mean','median'}, ...
    {'Success','Length_m','P05SINR_dB','Runtime_s','ExpandedNodes'});
if isempty(divRows)
    diversitySummary=table();
else
    diversitySummary=groupsummary(divRows,{'DiversityMode','Threshold_dB'}, {'mean','median'}, ...
        {'Success','Length_m','NodeOverlap','MeanSeparation_m','Runtime_s'});
end
writetable(methodSummary,fullfile(cfg.outputRoot,'KBS_Method_Summary.csv'));
if ~isempty(diversitySummary), writetable(diversitySummary,fullfile(cfg.outputRoot,'KBS_Diversity_Summary.csv')); end

manifest=buildManifest(cfg.outputRoot);
writetable(manifest,fullfile(cfg.outputRoot,'KBS_Upload_Manifest.csv'));
save(fullfile(cfg.outputRoot,'KBS_Path_Store.mat'),'pathStore','divPathStore','-v7.3');
save(fullfile(cfg.outputRoot,'KBS_Benchmark_Report.mat'), ...
    'routeRows','divRows','methodSummary','diversitySummary','cfg','manifest','-v7.3');
writeRunMetadata(cfg,numWorkers,caseFiles,routeRows,divRows);
writeLog('SESSION','Benchmark aggregation and export completed.');

report=struct('routes',routeRows,'diversity',divRows, ...
    'methodSummary',methodSummary,'diversitySummary',diversitySummary, ...
    'manifest',manifest,'numWorkers',numWorkers,'checkpointRoot',checkpointRoot);
clear logCleanup;

    function resetProgress(phaseName,caseId,totalJobs)
        progress.phase=phaseName; progress.caseId=caseId; progress.total=totalJobs;
        progress.done=0; progress.failed=0; progress.started=0;
        progress.startTic=tic; progress.lastCheckpointDone=0;
        if totalJobs==0
            fprintf('[%s] %s %s: nothing pending; all eligible jobs resumed.\n', ...
                timestamp(),phaseName,caseId);
        end
    end

    function progressMessage(msg)
        if msg.Kind=="START"
            progress.started=progress.started+1;
            line=sprintf('[%s][W%02d][%s START] %s',timestamp(),msg.Worker,progress.phase,msg.Label);
            fprintf('%s\n',line); fprintf(logFID,'%s\n',line);
            return;
        end
        progress.done=progress.done+1;
        if ~msg.Success, progress.failed=progress.failed+1; end
        line=sprintf('[%s][W%02d][%s DONE %d/%d] %s | ok=%d | %.2fs | %s', ...
            timestamp(),msg.Worker,progress.phase,progress.done,progress.total, ...
            msg.Label,msg.Success,msg.Duration_s,msg.Detail);
        fprintf('%s\n',line); fprintf(logFID,'%s\n',line);
        if mod(progress.done,cfg.parallel.progressEvery)==0 || progress.done==progress.total
            elapsed=toc(progress.startTic);
            rate=progress.done/max(elapsed,eps);
            remaining=max(0,progress.total-progress.done);
            eta=remaining/max(rate,eps);
            summary=sprintf('[%s][%s SUMMARY] case=%s | %d/%d done | failed=%d | elapsed=%s | ETA=%s', ...
                timestamp(),progress.phase,progress.caseId,progress.done,progress.total, ...
                progress.failed,formatDuration(elapsed),formatDuration(eta));
            fprintf('%s\n',summary); fprintf(logFID,'%s\n',summary);
            saveProgressStatus(false);
        end
    end

    function saveProgressStatus(forceSave)
        if ~forceSave && progress.done==progress.lastCheckpointDone, return; end
        status=progress; status.savedAt=string(datetime('now'));
        status.elapsed_s=toc(progress.startTic);
        status.numWorkers=numWorkers;
        save(fullfile(checkpointRoot,'KBS_Progress_Status.mat'),'status');
        progress.lastCheckpointDone=progress.done;
        drawnow limitrate;
    end

    function writeLog(category,message)
        fprintf(logFID,'[%s][%s] %s\n',timestamp(),category,message); drawnow limitrate;
    end

    function writeRunMetadata(localCfg,workers,files,routes,diversity)
        fid=fopen(fullfile(localCfg.outputRoot,'KBS_Run_Metadata.txt'),'w');
        if fid<0, return; end
        c=onCleanup(@() fclose(fid)); %#ok<NASGU>
        fprintf(fid,'Study: %s\n',localCfg.studyVersion);
        fprintf(fid,'Completed: %s\n',string(datetime('now')));
        fprintf(fid,'MATLAB: %s\n',version);
        fprintf(fid,'Workers: %d\n',workers);
        fprintf(fid,'Case files: %d\n',numel(files));
        fprintf(fid,'Route rows: %d\n',height(routes));
        fprintf(fid,'Diversity rows: %d\n',height(diversity));
        fprintf(fid,'Thresholds: %s\n',mat2str(localCfg.thresholds_dB));
        fprintf(fid,'Methods: %s\n',strjoin(localCfg.methods,', '));
    end
end

function runPrimaryBatch(C,cfg,jobs,queue,numWorkers)
if isempty(jobs), return; end
if numWorkers>1
    parfor j=1:numel(jobs)
        executePrimaryJob(C,cfg,jobs(j),queue);
    end
else
    for j=1:numel(jobs), executePrimaryJob(C,cfg,jobs(j),queue); end
end
end

function executePrimaryJob(C,cfg,job,queue)
worker=workerId(); send(queue,eventMessage("START",worker,job.Label,true,0,""));
t=tic; localCfg=cfg; localCfg.currentThreshold_dB=job.Threshold_dB; localCfg.randomSeed=job.Seed;
try
    P=C.odPairs(job.PairRow,:); start=[P.StartX P.StartY P.StartZ]; goal=[P.GoalX P.GoalY P.GoalZ];
    if job.Method=="PSOWaypoint"
        r=kbsPSOWaypointPlanner3D(C,start,goal,localCfg);
    else
        r=kbsPlanGrid3D(C,start,goal,localCfg,job.Method,[]);
    end
    m=kbsRouteMetrics(C,r.pathXYZ,job.Threshold_dB);
    row=table(string(C.city),string(C.caseId),string(C.radioField),string(C.endpointClass), ...
        double(P.PairID),job.Threshold_dB,job.Method,job.Replicate,job.Seed,r.success,r.hardSINR, ...
        m.Length_m,m.NodeCount,m.MinSINR_dB,m.P05SINR_dB,m.MeanSINR_dB,m.BelowTargetFraction, ...
        r.cost,r.expandedNodes,r.runtime_s,string(r.terminationReason), ...
        'VariableNames',{'City','CaseID','RadioField','EndpointClass','PairID','Threshold_dB', ...
        'Method','Replicate','RandomSeed','Success','HardSINR','Length_m','NodeCount', ...
        'MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction','PlannerCost', ...
        'ExpandedNodes','Runtime_s','TerminationReason'});
    payload=struct('row',row,'result',r,'pathXYZ',r.pathXYZ,'job',job);
    saveAtomic(job.CheckpointFile,payload);
    detail=sprintf('%s expanded=%g',char(r.terminationReason),r.expandedNodes);
    send(queue,eventMessage("DONE",worker,job.Label,r.success,toc(t),detail));
catch ME
    row=errorPrimaryRow(C,job,ME,toc(t));
    payload=struct('row',row,'result',struct('success',false,'pathXYZ',zeros(0,3)), ...
        'pathXYZ',zeros(0,3),'job',job,'errorReport',getReport(ME,'extended','hyperlinks','off'));
    saveAtomic(job.CheckpointFile,payload);
    send(queue,eventMessage("DONE",worker,job.Label,false,toc(t),char(ME.identifier)));
end
end

function runDiversityBatch(C,cfg,jobs,queue,numWorkers)
if isempty(jobs), return; end
if numWorkers>1
    parfor j=1:numel(jobs)
        executeDiversityJob(C,cfg,jobs(j),queue);
    end
else
    for j=1:numel(jobs), executeDiversityJob(C,cfg,jobs(j),queue); end
end
end

function executeDiversityJob(C,cfg,job,queue)
worker=workerId(); send(queue,eventMessage("START",worker,job.Label,true,0,""));
t=tic; localCfg=cfg; localCfg.currentThreshold_dB=job.Threshold_dB;
try
    saved=load(job.PrimaryCheckpoint,'payload'); primary=saved.payload.result;
    P=C.odPairs(job.PairRow,:); start=[P.StartX P.StartY P.StartZ]; goal=[P.GoalX P.GoalY P.GoalZ];
    dr=kbsDiverseCorridors(C,start,goal,localCfg,primary);
    rows=table(); paths=cell(numel(dr),1);
    for k=1:numel(dr)
        mm=kbsRouteMetrics(C,dr(k).PathXYZ,job.Threshold_dB); paths{k}=dr(k).PathXYZ;
        one=table(string(C.city),string(C.caseId),string(C.radioField),double(P.PairID), ...
            job.Threshold_dB,string(dr(k).Mode),dr(k).Success,mm.Length_m,mm.MinSINR_dB, ...
            mm.P05SINR_dB,mm.MeanSINR_dB,mm.BelowTargetFraction,dr(k).NodeOverlap, ...
            dr(k).MeanSeparation_m,dr(k).MinSeparation_m,dr(k).Runtime_s,string(dr(k).TerminationReason), ...
            'VariableNames',{'City','CaseID','RadioField','PairID','Threshold_dB','DiversityMode', ...
            'Success','Length_m','MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction', ...
            'NodeOverlap','MeanSeparation_m','MinSeparation_m','Runtime_s','TerminationReason'});
        rows=[rows;one]; %#ok<AGROW>
    end
    payload=struct('rows',rows,'paths',{paths},'job',job);
    saveAtomic(job.CheckpointFile,payload);
    send(queue,eventMessage("DONE",worker,job.Label,any(rows.Success),toc(t),sprintf('%d policies',height(rows))));
catch ME
    rows=errorDiversityRows(C,job,cfg,ME,toc(t));
    payload=struct('rows',rows,'paths',{{}},'job',job,'errorReport',getReport(ME,'extended','hyperlinks','off'));
    saveAtomic(job.CheckpointFile,payload);
    send(queue,eventMessage("DONE",worker,job.Label,false,toc(t),char(ME.identifier)));
end
end

function jobs=buildPrimaryJobs(C,cfg,caseOrdinal,root)
jobs=struct([]); n=0;
for th=cfg.thresholds_dB
    for p=1:height(C.odPairs)
        pairId=double(C.odPairs.PairID(p));
        for m=1:numel(cfg.methods)
            method=cfg.methods(m); reps=1;
            if method=="PSOWaypoint", reps=cfg.pso.numReplicates; end
            if method=="PSOWaypoint" && ~cfg.runPSO, continue; end
            for r=1:reps
                n=n+1; seed=cfg.randomSeed+caseOrdinal*1000000+pairId*1000+m*100+r;
                file=fullfile(root,safeName(sprintf('%s__T%g__P%04d__%s__R%03d.mat', ...
                    char(C.caseId),th,pairId,char(method),r)));
                newJob=struct('PairRow',p,'PairID',pairId,'Threshold_dB',th,'Method',method, ...
                    'Replicate',r,'Seed',seed,'CheckpointFile',string(file), ...
                    'Complete',cfg.checkpoint.resume&&isfile(file), ...
                    'Label',sprintf('%s | %s | pair=%d | %s | r=%d',char(C.city),char(C.radioField),pairId,char(method),r));
                if isempty(jobs)
                    jobs=newJob;
                else
                    jobs(end+1)=newJob; %#ok<AGROW>
                end
            end
        end
    end
end
end

function jobs=buildDiversityJobs(C,cfg,primaryJobs,root)
jobs=struct([]); n=0;
for j=1:numel(primaryJobs)
    pj=primaryJobs(j);
    if pj.Method~="SWASTAR" || pj.Replicate~=1 || ~isfile(pj.CheckpointFile), continue; end
    saved=load(pj.CheckpointFile,'payload');
    if ~saved.payload.row.Success, continue; end
    n=n+1; file=fullfile(root,safeName(sprintf('%s__T%g__P%04d__DIVERSITY.mat', ...
        char(C.caseId),pj.Threshold_dB,pj.PairID)));
    newJob=struct('PairRow',pj.PairRow,'PairID',pj.PairID,'Threshold_dB',pj.Threshold_dB, ...
        'PrimaryCheckpoint',pj.CheckpointFile,'CheckpointFile',string(file), ...
        'Complete',cfg.checkpoint.resume&&isfile(file), ...
        'Label',sprintf('%s | %s | pair=%d | all diversity policies',char(C.city),char(C.radioField),pj.PairID));
    if isempty(jobs)
        jobs=newJob;
    else
        jobs(end+1)=newJob; %#ok<AGROW>
    end
end
end

function [rows,paths]=collectPrimary(root)
D=dir(fullfile(root,'*.mat')); rows=table(); paths=struct([]);
for i=1:numel(D)
    S=load(fullfile(D(i).folder,D(i).name),'payload'); rows=[rows;S.payload.row]; %#ok<AGROW>
    paths(i).key=table2struct(S.payload.row(:,1:min(9,width(S.payload.row)))); %#ok<AGROW>
    paths(i).pathXYZ=S.payload.pathXYZ;
end
end

function [rows,paths]=collectDiversity(root)
D=dir(fullfile(root,'*.mat')); rows=table(); paths=struct([]);
for i=1:numel(D)
    S=load(fullfile(D(i).folder,D(i).name),'payload'); rows=[rows;S.payload.rows]; %#ok<AGROW>
    paths(i).job=S.payload.job; paths(i).paths=S.payload.paths; %#ok<AGROW>
end
end

function row=errorPrimaryRow(C,job,ME,runtime)
row=table(string(C.city),string(C.caseId),string(C.radioField),string(C.endpointClass), ...
    job.PairID,job.Threshold_dB,job.Method,job.Replicate,job.Seed,false,job.Method~="GeometricAStar", ...
    NaN,0,NaN,NaN,NaN,NaN,Inf,NaN,runtime,"workerError:"+string(ME.identifier), ...
    'VariableNames',{'City','CaseID','RadioField','EndpointClass','PairID','Threshold_dB', ...
    'Method','Replicate','RandomSeed','Success','HardSINR','Length_m','NodeCount', ...
    'MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction','PlannerCost', ...
    'ExpandedNodes','Runtime_s','TerminationReason'});
end

function rows=errorDiversityRows(C,job,cfg,ME,runtime)
rows=table();
for mode=cfg.diversityModes
    one=table(string(C.city),string(C.caseId),string(C.radioField),job.PairID,job.Threshold_dB,mode,false, ...
        NaN,NaN,NaN,NaN,NaN,NaN,NaN,NaN,runtime,"workerError:"+string(ME.identifier), ...
        'VariableNames',{'City','CaseID','RadioField','PairID','Threshold_dB','DiversityMode', ...
        'Success','Length_m','MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction', ...
        'NodeOverlap','MeanSeparation_m','MinSeparation_m','Runtime_s','TerminationReason'});
    rows=[rows;one]; %#ok<AGROW>
end
end

function saveAtomic(finalFile,payload)
folder=fileparts(finalFile); if ~isfolder(folder), mkdir(folder); end
tmp=string(tempname(folder))+".mat";
save(tmp,'payload','-v7.3');
[ok,msg]=movefile(tmp,finalFile,'f');
if ~ok, if isfile(tmp), delete(tmp); end; error('KBS:Checkpoint','Checkpoint move failed: %s',msg); end
end

function [n,pool]=configurePool(cfg)
if ~cfg.parallel.enabled, n=1; pool=[]; return; end
cluster=parcluster('local'); capacity=cluster.NumWorkers; allowed=cfg.parallel.allowedWorkers;
request=cfg.parallel.numWorkers;
if isstring(request)&&request=="auto"
    candidates=allowed(allowed<=capacity);
    if isempty(candidates), error('KBS:Workers','Local profile supports %d workers; at least 4 are required.',capacity); end
    n=max(candidates);
else
    n=double(request);
    if ~isscalar(n)||~ismember(n,allowed), error('KBS:Workers','numWorkers must be auto, 4, 8, 12, or 24.'); end
    if n>capacity, error('KBS:Workers','Requested %d workers, but local profile supports %d.',n,capacity); end
end
pool=gcp('nocreate');
if ~isempty(pool)&&pool.NumWorkers~=n
    if cfg.parallel.restartPoolIfSizeDiffers, delete(pool); pool=[];
    else, error('KBS:Workers','Existing pool has %d workers; requested %d.',pool.NumWorkers,n); end
end
if isempty(pool)
    fprintf('Starting process pool with %d workers...\n',n);
    try, pool=parpool('Processes',n); catch, pool=parpool('local',n); end
end
end

function validateConfig(cfg)
allowed=[4 8 12 24];
assert(all(ismember(cfg.parallel.allowedWorkers,allowed)),'KBS:Config','Allowed worker values must be selected from 4/8/12/24.');
assert(cfg.parallel.progressEvery>=1,'KBS:Config','progressEvery must be positive.');
assert(cfg.pso.numReplicates>=1,'KBS:Config','PSO replicates must be positive.');
end

function validateCase(C)
required={'city','caseId','radioField','endpointClass','sinrField','obstacleMask','spacing_m','odPairs'};
for i=1:numel(required), assert(isfield(C,required{i}),'KBS:Case','Missing caseData.%s',required{i}); end
assert(isequal(size(C.sinrField),size(C.obstacleMask)),'KBS:Case','Field/mask size mismatch.');
assert(numel(C.spacing_m)==3,'KBS:Case','spacing_m must contain [dx dy dz].');
end

function msg=eventMessage(kind,worker,label,success,duration,detail)
msg=struct('Kind',string(kind),'Worker',worker,'Label',string(label), ...
    'Success',logical(success),'Duration_s',double(duration),'Detail',string(detail));
end

function id=workerId()
t=getCurrentTask(); if isempty(t), id=0; else, id=t.ID; end
end

function name=safeName(name)
name=regexprep(name,'[^A-Za-z0-9_.-]','_');
end

function text=timestamp()
text=char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));
end

function text=formatDuration(seconds)
if ~isfinite(seconds), text='unknown'; return; end
seconds=max(0,round(seconds)); h=floor(seconds/3600); m=floor(mod(seconds,3600)/60); s=mod(seconds,60);
text=sprintf('%02dh:%02dm:%02ds',h,m,s);
end

function T=buildManifest(root)
D=dir(fullfile(root,'*')); D=D(~[D.isdir]);
T=table(string({D.name})',double([D.bytes])','VariableNames',{'File','Bytes'});
end
