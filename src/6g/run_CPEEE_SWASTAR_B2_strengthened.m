%% run_CPEEE_SWASTAR_B2_strengthened.m
% Strengthened B2 experiment: common physical SINR cost and threshold sweep.
% Existing nominal experiment outputs are preserved in their original folder.
close all;clear;clc;
scriptDir=fileparts(mfilename('fullpath'));addpath(scriptDir,'-begin');rehash;
fprintf('Using strengthened planner from: %s\n',which('runSWASTARDefensibleExperiment'));

cfgBase=struct;
cfgBase.projectRoot=string(sixgRepositoryPath('root'));
cfgBase.resultsDir=fullfile(cfgBase.projectRoot,'Dataset','6G','Results');
cfgBase.cities=["Tokyo","SaoPaulo","Chicago"];
cfgBase.numberUEs=2000;
cfgBase.numODPairs=30;
cfgBase.useParallel=true;
cfgBase.numWorkers=0;
cfgBase.rebuildCaches=false;
cfgBase.randomSeed=20260909;

% Common physical B0/B2 utility mapping. Both fields use the same 5-15 dB
% scale, so absolute B2 improvements remain visible to SW-A*.
cfgBase.sinrCostMode="physical";
cfgBase.sinrComfort_dB=15;
cfgBase.wLen=1.0;
cfgBase.wObstacle=10.0;
cfgBase.wSINR=2.0;
cfgBase.obstacleDecay_vox=3.0;
cfgBase.hardSINRConstraint=true;
cfgBase.heuristicWeight=1.0;
cfgBase.maxExpanded=2e6;
cfgBase.preventCornerCutting=true;
cfgBase.roofClearance_m=0;
cfgBase.obstacleMembershipChunk=4000;
cfgBase.nonDegradationTolerance_dB=1e-5;

cfgBase.diversityMode="hard";
cfgBase.diversityRadius_vox=2;
cfgBase.endpointReleaseRadius_vox=3;
cfgBase.wDiversity=20;

% The nominal experiment already establishes the fleet-diversification
% result. Disable repeated fleet/media generation in this B2 sensitivity run.
cfgBase.runFleet=false;
cfgBase.fleetSizes=[10 25 50];
cfgBase.fleetSeeds=1:5;
cfgBase.droneSpeed_mps=12;
cfgBase.departureWindow_s=30;
cfgBase.fleetDt_s=1;
cfgBase.safetyDistance_m=10;
cfgBase.occupancySegments=20;
cfgBase.exportPaperFigures=false;
cfgBase.exportPerSimulationMedia=false;
cfgBase.exportAnimations=false;
cfgBase.resumeMedia=false;
cfgBase.mediaVisible="off";
cfgBase.staticResolutionDPI=220;

thresholds=[5 8 10];
strengthenedRoot=fullfile(cfgBase.resultsDir,'CPEEE_SWASTAR_B2_Strengthened');
if ~isfolder(strengthenedRoot),mkdir(strengthenedRoot);end

% Confirm that all precomputed safe B2 hybrid volumes exist.
for city=cfgBase.cities
    b2File=fullfile(cfgBase.resultsDir,'B2_HybridVolume',city,string(cfgBase.numberUEs), ...
        sprintf('SINR_3D_%s_%d_B2Hybrid_volumeField.mat',city,cfgBase.numberUEs));
    assert(isfile(b2File),'Missing B2 hybrid volume: %s',b2File);
end

reports=cell(numel(thresholds),1);
for thresholdIndex=1:numel(thresholds)
    cfg=cfgBase;
    cfg.sinrThreshold_dB=thresholds(thresholdIndex);
    cfg.outputDir=fullfile(strengthenedRoot,sprintf('Threshold_%02ddB',thresholds(thresholdIndex)));
    fprintf('\n============================================================\n');
    fprintf('B2 strengthened experiment: threshold %.1f dB\n',cfg.sinrThreshold_dB);
    fprintf('Shared physical SINR cost: %.1f to %.1f dB\n', ...
        cfg.sinrThreshold_dB,cfg.sinrComfort_dB);
    fprintf('Output: %s\n',cfg.outputDir);
    fprintf('============================================================\n');
    reports{thresholdIndex}=runSWASTARDefensibleExperiment(cfg);
end

summary=summarizeB2StrengthenedExperiment(strengthenedRoot,thresholds,cfgBase);
save(fullfile(strengthenedRoot,'B2_Strengthened_Master_Report.mat'), ...
    'reports','summary','thresholds','cfgBase','-v7.3');
fprintf('\nStrengthened B2 experiment complete.\nOutputs: %s\n',strengthenedRoot);
