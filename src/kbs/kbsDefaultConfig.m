function cfg = kbsDefaultConfig()
%KBSDEFAULTCONFIG Common configuration with Stage 1 safety controls.
cfg.studyVersion="KBS_nominal_05dB_v7_20260924";
cfg.caseRoot=kbsRepositoryPath('cases');
cfg.outputRoot=kbsRepositoryPath('results',"KBS_Benchmark_05dB_v7");
cfg.thresholds_dB=5;
cfg.methods=["GeometricAStar","HardSINRAStar","SWASTAR","WeightedSWASTAR","Dijkstra","PSOWaypoint"];
cfg.radioFields=["B0","B2Hybrid"];
cfg.wLen=1; cfg.wObstacle=10; cfg.wSINR=2; cfg.sinrComfort_dB=15;
cfg.signalPenaltyMode="linear"; cfg.signalPenaltyBeta=3;
cfg.weightedHeuristicWeight=1.5; cfg.maxExpanded=2e6; cfg.maxRuntime_s=900;
cfg.timeoutCheckEvery=2048; cfg.preventCornerCutting=true;
cfg.diversityModes=["PrimaryOnly","UnconstrainedSecond","SoftOverlap","HardDiversity","KAlternatives"];
cfg.diversityRadius_vox=2; cfg.endpointReleaseRadius_vox=3; cfg.softOverlapWeight=8;
cfg.numAlternatives=5; cfg.highOverlapThreshold=0.90; cfg.diversityMaxRuntime_s=1800;
cfg.randomSeed=20260917; cfg.runPSO=true; cfg.savePaths=true;
cfg.pso=struct('numParticles',48,'maxIterations',150,'numWaypoints',8,'inertia',0.72, ...
    'cognitive',1.49,'social',1.49,'segmentSamples',12,'infeasiblePenalty',1e6,'numReplicates',1);
cfg.parallel=struct('enabled',true,'numWorkers',"auto",'allowedWorkers',[4 8 12 24], ...
    'progressEvery',5,'restartPoolIfSizeDiffers',true);
cfg.checkpoint=struct('enabled',true,'resume',true,'keepIndividualFiles',true);
cfg.sswo=struct('enabled',false,'sourceConfirmed',false,'coreFunction',"sswoCoreTemplate", ...
    'numAgents',40,'maxIterations',250,'numReplicates',30,'maxObjectiveEvaluations',10000);
end
