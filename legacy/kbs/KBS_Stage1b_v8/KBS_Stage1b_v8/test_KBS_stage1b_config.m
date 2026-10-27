function test_KBS_stage1b_config()
%TEST_KBS_STAGE1B_CONFIG Fail-fast validation without running route searches.
cfg=kbsStage1bConfig();
assert(cfg.thresholds_dB==5,'Stage 1b must use the prepared 5 dB cases.');
assert(cfg.validationPairsPerCity==30,'Stage 1b must use all 30 pairs per city.');
assert(height(cfg.signalConfigs)==3,'Stage 1b must contain exactly three prespecified methods.');
assert(isequal(string(cfg.signalConfigs.ConfigID),["HardSINR";"Linear_w2_current";"Quadratic_w4"]));
q=cfg.signalConfigs(cfg.signalConfigs.ConfigID=="Quadratic_w4",:);
assert(q.SignalPenaltyMode=="quadratic" && q.wSINR==4 && q.Comfort_dB==15);
assert(contains(cfg.outputRoot,"KBS_Stage1b_v8"));
fprintf('PASS: Stage 1b configuration is frozen for 540 jobs.\n');
end
