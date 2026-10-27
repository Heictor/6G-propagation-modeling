function test_KBS_stage2_v10_1
%TEST_KBS_STAGE2_V10_1 Synthetic regression for optimized A* and LCB bounds.
obs=false(24,30,3);sinr=12*ones(size(obs));sinr(:,14:16,:)=7;sinr(10:14,14:16,:)=12;
spacing=[10 10 2];s=[2 12 2];g=[29 12 2];cfg=kbsStage2Config("preflight");cfg.astarMaxExpanded=2e5;
base=kbsStage2AStar(obs,sinr,s,g,spacing,5,cfg.astarMaxExpanded);assert(base.success);
lcb=kbsStage2LCBPlan(obs,sinr,s,g,spacing,5,cfg,base);assert(lcb.success);assert(lcb.length_m<=1.10*base.length_m+1e-9);
m=kbsStage2PathMetrics(lcb.pathXYZ,sinr,spacing,5);assert(m.minSINR_dB>=5);
fprintf('PASS: optimized A*, bounded LCB-A*, and reused baseline regression. Searches=%d.\n',lcb.searches);
end
