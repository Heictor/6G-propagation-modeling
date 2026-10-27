function cfg = kbsStage2Config(mode)
%KBSSTAGE2CONFIG Frozen Stage-2 configuration for LCB-A* vs SSWO-FR.
if nargin < 1, mode = "preflight"; end
cfg.studyVersion = "KBS_stage2_sswo_fr_v10_1_2_20260930";
cfg.caseRoot = kbsRepositoryPath('cases');
cfg.outputRoot = kbsRepositoryPath('results',"KBS_Stage2_v10_1_2_preflight");
cfg.thresholds_dB = 5;
cfg.lengthBudgetRatio = 1.10;
cfg.floorTolerance_dB = 0.10;
cfg.astarMaxExpanded = 2e6;
cfg.lcbMaxSearches = 12;
cfg.numWorkers = "auto";
cfg.resume = true;
cfg.randomSeed = 20260930;

% SWO controls from the KBS paper; 22 is the largest tested waypoint count.
cfg.sswo.populationSize = 50;
cfg.sswo.maxIterations = 500;
cfg.sswo.minPopulation = 50;
cfg.sswo.TR = 0.7;
cfg.sswo.Cr = 0.02;
cfg.sswo.totalWaypoints = 22;
cfg.sswo.replicates = 25;
cfg.sswo.sampleStepFraction = 0.5;
cfg.sswo.lengthBudgetRatio = cfg.lengthBudgetRatio;
cfg.sswo.allowWarmStartFallback = true;

% Feasibility-preserving urban adaptation (SSWO-FR).
cfg.sswo.representation = "baseline_anchor_spherical_offsets_v1";
cfg.sswo.maxOffset_m = 80;
cfg.sswo.projectionRadius_vox = 5;
cfg.sswo.localDetourRatio = 1.50;
cfg.sswo.noMovePenalty = 1000;

cfg.sswo.penaltyObstacle = 1e6;
cfg.sswo.penaltyBelowThreshold = 1e5;
cfg.sswo.penaltyLength = 1e4;
cfg.sswo.penaltyBoundary = 1e6;
cfg.sswo.tieLength = 1e-4;
cfg.sswo.tieSmooth = 1e-6;

cfg.preflight.maxCases = 1;
cfg.preflight.pairsPerCase = 3;
cfg.preflight.replicates = 2;
cfg.preflight.populationSize = 20;
cfg.preflight.maxIterations = 30;

% All-case 5 dB confirmation: six cases, five fixed OD rows per case,
% five SSWO-FR seeds, and the final 50 x 500 optimizer budget.
cfg.confirmation.pairRows = [1 8 15 22 30];
cfg.confirmation.replicates = 5;
cfg.confirmation.populationSize = 50;
cfg.confirmation.maxIterations = 500;

if strcmpi(mode,"confirmation")
    cfg.studyVersion = "KBS_stage2_sswo_fr_5dB_confirmation_v10_1_2_20260930";
    cfg.thresholds_dB = 5;
    cfg.outputRoot = kbsRepositoryPath('results',"KBS_Stage2_5dB_Confirmation_v10_1_2");
elseif strcmpi(mode,"full")
    cfg.studyVersion = "KBS_stage2_sswo_fr_full_v10_1_2_20260930";
    cfg.thresholds_dB = [5 8 10];
    cfg.outputRoot = kbsRepositoryPath('results',"KBS_Stage2_Full_v10_1_2");
elseif ~strcmpi(mode,"preflight")
    error('kbs:stage2:BadMode','Mode must be preflight, confirmation, or full.');
end
end
