function kbs_v22_full()
%KBS_V22_FULL Full corrected node-objective LCB-A* campaign with checkpoints.
thisFile=[mfilename('fullpath') '.m']; jobDir=fileparts(thisFile); repoRoot=fileparts(jobDir);
addpath(jobDir,fullfile(repoRoot,'src','kbs'));
outDir=getenv('NJR_OUT_DIR'); if isempty(outDir), outDir=fullfile(pwd,'kbs_v22_full'); end
ckDir=fullfile(outDir,'checkpoints'); if ~isfolder(ckDir), mkdir(ckDir); end
caseDir=fullfile(getenv('USERPROFILE'),'.notion-job-runner','work','deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases');
assert(isfolder(caseDir),'Case directory not found: %s',caseDir);
files=dir(fullfile(caseDir,'*_Rooftop_*dB.mat')); assert(numel(files)==18,'Expected 18 case files, found %d',numel(files));
missions=struct('file',{},'threshold',{},'pairRow',{},'pairID',{},'caseName',{},'key',{});
for i=1:numel(files)
    fn=fullfile(files(i).folder,files(i).name); tok=regexp(files(i).name,'_(\d+)dB\.mat$','tokens','once');
    assert(~isempty(tok),'Cannot parse threshold from %s',files(i).name); th=str2double(tok{1});
    C=kbsStage2LoadCase(fn,th);
    for r=1:height(C.pairs)
        [id,~,~]=kbsStage2GetPair(C.pairs,r);
        key=sprintf('%s__P%04d',erase(files(i).name,'.mat'),r);
        missions(end+1)=struct('file',fn,'threshold',th,'pairRow',r,'pairID',string(id),'caseName',C.caseName,'key',key); %#ok<AGROW>
    end
end
assert(numel(missions)==540,'Expected 540 missions, found %d',numel(missions));
fprintf('Corrected node-objective LCB-A* campaign: %d missions; output %s\n',numel(missions),outDir);
gitInfo=''; try [st,out]=system(sprintf('git -C "%s" rev-parse HEAD',repoRoot)); if st==0, gitInfo=strtrim(out); end, catch, end
fid=fopen(fullfile(outDir,'run_manifest.txt'),'w');
fprintf(fid,'campaign=kbs_v22_node_floor\nmissions=%d\ngit_head=%s\nstarted=%s\n',numel(missions),gitInfo,char(datetime('now','TimeZone','UTC')));
fclose(fid);
% Parallel workers: CPU graph search; GPU is not used by this algorithm.
nWorkers=min(8,max(1,feature('numcores')));
pool=gcp('nocreate'); if isempty(pool), pool=parpool('local',nWorkers,'IdleTimeout',60); end
fprintf('Parallel workers: %d\n',pool.NumWorkers);
q=parallel.pool.DataQueue; afterEach(q,@(s)fprintf('%s\n',s));
parfor i=1:numel(missions)
    M=missions(i); ck=fullfile(ckDir,[M.key '.mat']);
    if isfile(ck)
        try, S=load(ck,'rec'); if isfield(S,'rec'), send(q,sprintf('RESUME %d/%d %s',i,numel(missions),M.key)); continue; end, catch, end
    end
    try
        rec=kbs_v22_run_mission(M.file,M.threshold,M.pairRow);
        rec.Key=string(M.key); rec.CompletedAt=string(datetime('now','TimeZone','UTC'));
        kbs_v22_parsave(ck,rec);
        send(q,sprintf('%d/%d %s %s gain=%.3f ratio=%.4f',i,numel(missions),M.key,char(rec.StopReason),rec.Gain_dB,rec.LengthRatio));
    catch ME
        rec=struct('Key',string(M.key),'Case',string(M.caseName),'PairID',string(M.pairID), ...
            'Threshold_dB',double(M.threshold),'Success',false,'Complete',false, ...
            'StopReason',"exception",'Error',string(getReport(ME,'extended','hyperlinks','off')));
        kbs_v22_parsave(ck,rec);
        send(q,sprintf('ERROR %d/%d %s: %s',i,numel(missions),M.key,ME.message));
    end
end
% Aggregate checkpoints.
flat=table(); allRecs={};
for i=1:numel(missions)
    ck=fullfile(ckDir,[missions(i).key '.mat']); if ~isfile(ck), continue; end
    S=load(ck,'rec'); rec=S.rec; allRecs{end+1}=rec; %#ok<AGROW>
    if isfield(rec,'Error'), err=rec.Error; else, err=""; end
    if isfield(rec,'BaselineSuccess'), bs=rec.BaselineSuccess; else, bs=false; end
    if isfield(rec,'BaselineLength_m'), bl=rec.BaselineLength_m; else, bl=NaN; end
    if isfield(rec,'BaselineExpanded'), be=rec.BaselineExpanded; else, be=NaN; end
    if isfield(rec,'BaselineRuntime_s'), bt=rec.BaselineRuntime_s; else, bt=NaN; end
    if isfield(rec,'L0_m'), l0=rec.L0_m; else, l0=NaN; end
    if isfield(rec,'Lmax_m'), lm=rec.Lmax_m; else, lm=NaN; end
    if isfield(rec,'Length_m'), L=rec.Length_m; else, L=NaN; end
    if isfield(rec,'LengthRatio'), lr=rec.LengthRatio; else, lr=NaN; end
    if isfield(rec,'Floor_dB'), fl=rec.Floor_dB; else, fl=NaN; end
    if isfield(rec,'MinSINR_dB'), mn=rec.MinSINR_dB; else, mn=NaN; end
    if isfield(rec,'P05SINR_dB'), p05=rec.P05SINR_dB; else, p05=NaN; end
    if isfield(rec,'P10SINR_dB'), p10=rec.P10SINR_dB; else, p10=NaN; end
    if isfield(rec,'MeanSINR_dB'), av=rec.MeanSINR_dB; else, av=NaN; end
    if isfield(rec,'Gain_dB'), g=rec.Gain_dB; else, g=NaN; end
    if isfield(rec,'Searches'), ns=rec.Searches; else, ns=NaN; end
    if isfield(rec,'TotalExpanded'), te=rec.TotalExpanded; else, te=NaN; end
    if isfield(rec,'TotalRuntime_s'), tr=rec.TotalRuntime_s; else, tr=NaN; end
    if isfield(rec,'RouteValidation'), rv=rec.RouteValidation; else, rv=""; end
    if isfield(rec,'StopReason'), sr=rec.StopReason; else, sr=""; end
    T=table(rec.Key,string(rec.Case),string(rec.PairID),rec.Threshold_dB,bs,bl,be,bt, ...
        rec.Success,rec.Complete,l0,lm,L,lr,fl,mn,p05,p10,av,g,ns,te,tr,string(sr),string(rv),string(err), ...
        'VariableNames',{'Key','Case','PairID','Threshold_dB','BaselineSuccess','BaselineLength_m', ...
        'BaselineExpanded','BaselineRuntime_s','Success','Complete','L0_m','Lmax_m','Length_m','LengthRatio', ...
        'Floor_dB','MinSINR_dB','P05SINR_dB','P10SINR_dB','MeanSINR_dB','Gain_dB','Searches', ...
        'TotalExpanded','TotalRuntime_s','StopReason','RouteValidation','Error'});
    flat=[flat;T]; %#ok<AGROW>
end
writetable(flat,fullfile(outDir,'kbs_v22_full_summary.csv'));
save(fullfile(outDir,'kbs_v22_full_results.mat'),'allRecs','missions','-v7.3');
fid=fopen(fullfile(outDir,'run_manifest.txt'),'a');
fprintf(fid,'finished=%s\nrows=%d\n',char(datetime('now','TimeZone','UTC')),height(flat));
fclose(fid);
fprintf('Saved %d mission results to %s\n',height(flat),outDir);
end
