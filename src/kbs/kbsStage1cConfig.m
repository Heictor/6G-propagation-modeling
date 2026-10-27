function cfg = kbsStage1cConfig()
%KBSSTAGE1CCONFIG All-pair validation of length-constrained bottleneck A*.
cfg=kbsDefaultConfig();
cfg.studyVersion="KBS_stage1c_bottleneck_v9_2_20260930";
cfg.outputRoot=kbsRepositoryPath('results',"KBS_Stage1c_v9_2");
cfg.thresholds_dB=5;
cfg.validationPairsPerCity=30;
cfg.maxRuntime_s=900;
cfg.timeoutCheckEvery=2048;
cfg.maxExpanded=2e6;
cfg.checkpoint.resume=true;
cfg.parallel.numWorkers="auto";

% Hard-SINR reference plus the redesigned signal-aware graph search.
cfg.stage1cConfigs=table( ...
    ["HardSINR";"LCB_AStar_10pct"], ...
    ["HardSINRAStar";"LengthConstrainedBottleneckAStar"], ...
    'VariableNames',{'ConfigID','Method'});

% Prespecified epsilon-constraint design.
cfg.stage1c.lengthBudgetRatio=1.10;
cfg.stage1c.floorTolerance_dB=0.10;
cfg.stage1c.maxFloor_dB=30;
cfg.stage1c.maxEvaluations=12;
cfg.stage1c.perSearchMaxRuntime_s=300;
cfg.stage1c.maxRuntime_s=1800;
cfg.stage1c.lengthTolerance_m=1e-6;
end
