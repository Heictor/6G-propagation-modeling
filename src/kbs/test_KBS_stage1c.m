function test_KBS_stage1c()
%TEST_KBS_STAGE1C Validate frozen config and a synthetic bottleneck case.
cfg=kbsStage1cConfig();
assert(cfg.thresholds_dB==5 && cfg.validationPairsPerCity==30);
assert(height(cfg.stage1cConfigs)==2);
assert(cfg.stage1c.lengthBudgetRatio==1.10);
assert(cfg.stage1c.floorTolerance_dB==0.10);
assert(isequal(string(cfg.stage1cConfigs.ConfigID),["HardSINR";"LCB_AStar_10pct"]));

% Direct path: 22 m at 5.5 dB. High-SINR detour: 24 m at 12 dB (9.09% longer).
obs=false(5,25,1); sinr=5.5*ones(size(obs)); sinr(2,:,:)=12;
sinr(3,2,1)=12; sinr(3,24,1)=12;
C=struct('obstacleMask',obs,'sinrField',sinr,'obstaclePenalty',zeros(size(obs)), ...
    'spacing_m',[1 1 1]);
C=kbsPrepareCaseCache(C); start=[2 3 1]; goal=[24 3 1];
local=cfg; local.currentThreshold_dB=5; local.maxExpanded=1e6;
r=kbsLengthConstrainedBottleneck3D(C,start,goal,local);
m=kbsRouteMetrics(C,r.pathXYZ,5,15);
assert(r.success,'Synthetic bottleneck planner failed.');
assert(r.floorSearchComplete,'Synthetic floor search did not converge.');
assert(m.Length_m<=1.10*r.baselineLength_m+1e-6,'Length budget violated.');
assert(r.floorGain_dB>6.8,'Expected high-SINR detour was not selected.');
assert(m.MinSINR_dB>=11.9,'Selected path does not satisfy the enforced floor.');
fprintf('PASS: Stage 1c config and synthetic bottleneck search. Floor gain %.2f dB; length ratio %.4f.\n', ...
    r.floorGain_dB,r.lengthRatioToBaseline);
end
