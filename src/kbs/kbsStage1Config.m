function cfg = kbsStage1Config()
%KBSSTAGE1CONFIG Screening configuration; not the frozen final campaign.
cfg=kbsDefaultConfig();
cfg.studyVersion="KBS_stage1_signal_screen_v7_20260924";
cfg.outputRoot=kbsRepositoryPath('results',"KBS_Stage1_v7");
cfg.thresholds_dB=5;
cfg.validationPairsPerCity=4;
cfg.maxRuntime_s=900;
cfg.timeoutCheckEvery=2048;
cfg.maxExpanded=2e6;
cfg.signalPenaltyMode="linear";
cfg.signalPenaltyBeta=3;
cfg.highOverlapThreshold=0.90;
cfg.diversityMaxRuntime_s=1800;
cfg.checkpoint.resume=true;
cfg.parallel.numWorkers="auto";

% One hard-threshold baseline plus nine signal-cost configurations.
cfg.signalConfigs=table( ...
 ["HardSINR";"Linear_w1";"Linear_w2_current";"Linear_w4"; ...
  "Quadratic_w1";"Quadratic_w2";"Quadratic_w4"; ...
  "Exponential_w2";"Reciprocal_w2";"Reciprocal_w4"], ...
 ["HardSINRAStar";repmat("SWASTAR",9,1)], ...
 ["none";"linear";"linear";"linear";"quadratic";"quadratic";"quadratic";"exponential";"reciprocalMargin";"reciprocalMargin"], ...
 [0;1;2;4;1;2;4;2;2;4], ...
 [15;15;15;15;15;15;15;15;15;15], ...
 'VariableNames',{'ConfigID','Method','SignalPenaltyMode','wSINR','Comfort_dB'});

% SSWO remains disabled until the exact source/equations are supplied.
cfg.sswo.enabled=false;
cfg.sswo.sourceConfirmed=false;
cfg.sswo.coreFunction="sswoCoreTemplate";
cfg.sswo.numAgents=40;
cfg.sswo.maxIterations=250;
cfg.sswo.numReplicates=30;
cfg.sswo.maxObjectiveEvaluations=10000;
end
