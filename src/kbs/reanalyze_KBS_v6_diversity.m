function report = reanalyze_KBS_v6_diversity(resultRoot,caseRoot,outputRoot)
%REANALYZE_KBS_V6_DIVERSITY Recompute endpoint-excluded metrics without rerouting.
if nargin<1||isempty(resultRoot), resultRoot=kbsRepositoryPath('results','KBS_Benchmark_05dB_Parallel_v6'); end
if nargin<2||isempty(caseRoot), caseRoot=kbsRepositoryPath('cases'); end
if nargin<3||isempty(outputRoot), outputRoot=kbsRepositoryPath('results','KBS_Stage1_v7','Diversity_Reanalysis'); end
if ~isfolder(outputRoot), mkdir(outputRoot); end
P=load(fullfile(resultRoot,'KBS_Path_Store.mat'),'divPathStore');
R=load(fullfile(resultRoot,'KBS_Benchmark_Report.mat'),'cfg'); oldCfg=R.cfg;
modes=string(oldCfg.diversityModes); rows=table();
for i=1:numel(P.divPathStore)
    entry=P.divPathStore(i); job=entry.job; [~,name]=fileparts(char(job.CheckpointFile));
    token=regexp(name,'^(.*?)__T','tokens','once'); if isempty(token), error('Cannot parse case ID from %s',name); end
    caseId=string(token{1}); S=load(fullfile(caseRoot,caseId+'.mat'),'caseData'); C=S.caseData;
    paths=entry.paths; if isempty(paths), continue; end
    primary=paths{1};
    for k=1:min(numel(paths),numel(modes))
        secondary=paths{k}; D=kbsDiversityMetrics(primary,secondary,C.spacing_m,oldCfg.endpointReleaseRadius_vox,0.90);
        success=~isempty(secondary);
        one=table(string(C.city),caseId,string(C.radioField),double(job.PairID),double(job.Threshold_dB),modes(k),success, ...
            D.RawNodeOverlap,D.NodeOverlap,D.EdgeOverlap,D.MeanSeparation_m,D.P05Separation_m,D.MinSeparation_m, ...
            D.InteriorNodesPrimary,D.InteriorNodesSecondary,D.HighOverlap, ...
            'VariableNames',{'City','CaseID','RadioField','PairID','Threshold_dB','DiversityMode','Success', ...
            'RawNodeOverlap','EndpointExcludedNodeOverlap','EndpointExcludedEdgeOverlap','MeanSeparation_m', ...
            'P05Separation_m','MinSeparation_m','InteriorNodesPrimary','InteriorNodesSecondary','HighOverlap'});
        rows=[rows;one]; %#ok<AGROW>
    end
end
rows=sortrows(rows,{'City','CaseID','PairID','DiversityMode'});
writetable(rows,fullfile(outputRoot,'KBS_Diversity_Corrected_Metrics.csv'));
high=rows(rows.Success & rows.HighOverlap,:);
writetable(high,fullfile(outputRoot,'KBS_Diversity_HighOverlap_Diagnostics.csv'));
summary=groupsummary(rows,{'DiversityMode'},{'mean','median'}, ...
    {'Success','EndpointExcludedNodeOverlap','EndpointExcludedEdgeOverlap','MeanSeparation_m','P05Separation_m','MinSeparation_m','HighOverlap'});
writetable(summary,fullfile(outputRoot,'KBS_Diversity_Corrected_Summary.csv'));
save(fullfile(outputRoot,'KBS_Diversity_Reanalysis.mat'),'rows','high','summary','oldCfg','-v7.3');
report=struct('rows',rows,'highOverlap',high,'summary',summary);
fprintf('PASS: %d rows recomputed; %d high-overlap rows flagged.\n',height(rows),height(high));
end
