function cfg = kbsStage1bConfig()
%KBSSTAGE1BCONFIG All-pair confirmation before freezing the final campaign.
cfg=kbsDefaultConfig();
cfg.studyVersion="KBS_stage1b_allpairs_v8_20260925";
cfg.outputRoot=kbsRepositoryPath('results',"KBS_Stage1b_v8");
cfg.thresholds_dB=5;
cfg.validationPairsPerCity=30; % all prepared OD pairs in each city
cfg.maxRuntime_s=900;
cfg.timeoutCheckEvery=2048;
cfg.maxExpanded=2e6;
cfg.signalPenaltyBeta=3;
cfg.checkpoint.resume=true;
cfg.parallel.numWorkers="auto";

% Prespecified comparison: feasibility baseline, current formulation, candidate.
cfg.signalConfigs=table( ...
 ["HardSINR";"Linear_w2_current";"Quadratic_w4"], ...
 ["HardSINRAStar";"SWASTAR";"SWASTAR"], ...
 ["none";"linear";"quadratic"], ...
 [0;2;4], ...
 [15;15;15], ...
 'VariableNames',{'ConfigID','Method','SignalPenaltyMode','wSINR','Comfort_dB'});

% SSWO is intentionally outside Stage 1b until its exact source is verified.
cfg.sswo.enabled=false;
cfg.sswo.sourceConfirmed=false;
cfg.sswo.coreFunction="sswoCoreTemplate";
cfg.sswo.numAgents=40;
cfg.sswo.maxIterations=250;
cfg.sswo.numReplicates=30;
cfg.sswo.maxObjectiveEvaluations=10000;
end
