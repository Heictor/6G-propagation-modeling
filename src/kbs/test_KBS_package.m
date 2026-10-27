close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
cfg=kbsDefaultConfig();
cfg.caseRoot=fullfile(tempdir,"KBS_Cases");
cfg.outputRoot=fullfile(tempdir,"KBS_Test_Output");
cfg.thresholds_dB=5;
cfg.methods=["GeometricAStar","HardSINRAStar","SWASTAR","WeightedSWASTAR","Dijkstra"];
cfg.diversityModes=["PrimaryOnly","SoftOverlap","HardDiversity"];
if ~isfolder(cfg.caseRoot), mkdir(cfg.caseRoot); end
caseData=makeSyntheticKBSCase(); %#ok<NASGU>
save(fullfile(cfg.caseRoot,"Synthetic_demo.mat"),"caseData");
report=runKBSBenchmark(cfg);
assert(~isempty(report.routes),"No route rows generated.");
assert(any(report.routes.Success),"All planners failed the smoke test.");
assert(all(report.routes.BelowTargetFraction(report.routes.Success & report.routes.HardSINR)==0), ...
    "A hard-SINR route violated the threshold.");
fprintf("PASS: %d route rows, %d diversity rows.\n",height(report.routes),height(report.diversity));
