% Convenience launcher for a 12-worker machine.
cfgFile=fullfile(fileparts(mfilename('fullpath')),'kbsStage2Config.m');
fprintf('Edit cfg.numWorkers=12 in %s if auto does not select 12.\n',cfgFile);
report=run_KBS_stage2_preflight;
validate_KBS_stage2(report.outputRoot);
