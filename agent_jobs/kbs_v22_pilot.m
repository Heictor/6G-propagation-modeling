function kbs_v22_pilot()
%KBS_V22_PILOT Run corrected node-objective LCB-A* on three representative missions.
thisFile=[mfilename('fullpath') '.m']; jobDir=fileparts(thisFile); repoRoot=fileparts(jobDir);
addpath(jobDir,fullfile(repoRoot,'src','kbs'));
outDir=getenv('NJR_OUT_DIR'); if isempty(outDir), outDir=fullfile(fileparts(fileparts(getenv('USERPROFILE'))),'work'); end
if ~isfolder(outDir), mkdir(outDir); end
caseDir=fullfile(getenv('USERPROFILE'),'.notion-job-runner','work','deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases');
assert(isfolder(caseDir),'Case directory not found: %s',caseDir);
items={ ...
 'Chicago_B2Hybrid_Rooftop_08dB.mat',8,'T08_015'; ...
 'SaoPaulo_B2Hybrid_Rooftop_10dB.mat',10,'T10_003'; ...
 'Tokyo_B2Hybrid_Rooftop_05dB.mat',5,'6'};
recs=cell(size(items,1),1);
for i=1:size(items,1)
    caseFile=fullfile(caseDir,items{i,1}); assert(isfile(caseFile),'Missing case %s',caseFile);
    th=items{i,2}; target=string(items{i,3});
    C=kbsStage2LoadCase(caseFile,th);
    row=findPairRow(C.pairs,target);
    assert(row>0,'Pair %s not found in %s',target,caseFile);
    fprintf('=== PILOT %d/%d %s pair %s threshold %d dB ===\n',i,size(items,1),items{i,1},target,th); drawnow;
    t=tic; rec=kbs_v22_run_mission(caseFile,th,row);
    fprintf('done in %.1f s: L0=%.3f L=%.3f ratio=%.6f floor=%.6f gain=%.6f searches=%d complete=%d validation=%s\n', ...
        toc(t),rec.L0_m,rec.Length_m,rec.LengthRatio,rec.Floor_dB,rec.Gain_dB,rec.Searches,rec.Complete,rec.RouteValidation);
    recs{i}=rec;
end
flat=table();
for i=1:numel(recs)
    r=recs{i}; T=table(string(r.Case),string(r.PairID),r.Threshold_dB,r.BaselineSuccess,r.BaselineLength_m, ...
        r.BaselineExpanded,r.BaselineRuntime_s,r.Success,r.Complete,r.L0_m,r.Lmax_m,r.Length_m,r.LengthRatio, ...
        r.Floor_dB,r.MinSINR_dB,r.P05SINR_dB,r.P10SINR_dB,r.MeanSINR_dB,r.Gain_dB,r.Searches, ...
        r.TotalExpanded,r.TotalRuntime_s,string(r.StopReason),string(r.RouteValidation), ...
        'VariableNames',{'Case','PairID','Threshold_dB','BaselineSuccess','BaselineLength_m', ...
        'BaselineExpanded','BaselineRuntime_s','Success','Complete','L0_m','Lmax_m','Length_m', ...
        'LengthRatio','Floor_dB','MinSINR_dB','P05SINR_dB','P10SINR_dB','MeanSINR_dB','Gain_dB', ...
        'Searches','TotalExpanded','TotalRuntime_s','StopReason','RouteValidation'});
    flat=[flat;T]; %#ok<AGROW>
end
writetable(flat,fullfile(outDir,'kbs_v22_pilot_summary.csv'));
save(fullfile(outDir,'kbs_v22_pilot_results.mat'),'recs','-v7.3');
fprintf('Saved pilot summary and results to %s\n',outDir);
end

function row=findPairRow(T,target)
row=0;
for i=1:height(T)
    [id,~,~]=kbsStage2GetPair(T,i);
    if string(id)==string(target), row=i; return; end
end
end
