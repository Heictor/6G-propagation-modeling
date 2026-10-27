function report = run_KBS_stage2_full
%RUN_KBS_STAGE2_FULL Validate all threshold cases and run frozen campaign.
validate_KBS_stage2_cases;
confirmRoot=kbsRepositoryPath('results',"KBS_Stage2_5dB_Confirmation_v10_1_1");
if ~isfile(fullfile(confirmRoot,"KBS_Stage2_All_Runs.csv"))
    error('kbs:stage2:MissingConfirmation','Run and review run_KBS_stage2_confirmation under v10.1.1 before the full campaign.');
end
validate_KBS_stage2(confirmRoot);
report=run_KBS_stage2("full");
validate_KBS_stage2(report.outputRoot);
fprintf('PASS: full 5/8/10 dB Stage-2 campaign completed.\nOutput: %s\n',report.outputRoot);
end
