function manifests=exportSWASTARMediaFromSavedRun(outputDir,overrides)
%EXPORTSWASTARMEDIAFROMSAVEDRUN Rebuild figures without rerunning SW-A*.
if nargin<2,overrides=struct;end
R=load(fullfile(outputDir,'SWASTAR_Experiment_Report.mat'), ...
    'allSummary','pairedComparison','fleetSummary','cfg');
P=load(fullfile(outputDir,'SWASTAR_All_Paths.mat'),'allPaths');
cfg=R.cfg;cfg.outputDir=string(outputDir);
names=fieldnames(overrides);for k=1:numel(names),cfg.(names{k})=overrides.(names{k});end
paper=exportSWASTARPaperFigures(R.allSummary,R.pairedComparison,R.fleetSummary,cfg);
media=exportSWASTARSimulationMedia(P.allPaths,cfg);
manifests=struct('paperFigures',paper,'simulationMedia',media);
end
