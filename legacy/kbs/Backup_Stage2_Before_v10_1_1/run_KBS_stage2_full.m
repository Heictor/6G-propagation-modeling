function report = run_KBS_stage2_full
%RUN_KBS_STAGE2_FULL Validate all threshold cases and run frozen campaign.
validate_KBS_stage2_cases;
report=run_KBS_stage2("full");
validate_KBS_stage2(report.outputRoot);
fprintf('PASS: full 5/8/10 dB Stage-2 campaign completed.\nOutput: %s\n',report.outputRoot);
end
