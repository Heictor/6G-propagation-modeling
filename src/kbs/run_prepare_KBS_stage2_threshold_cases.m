function manifest = run_prepare_KBS_stage2_threshold_cases(overwrite)
%RUN_PREPARE_KBS_STAGE2_THRESHOLD_CASES Create matched 8 and 10 dB cases.
if nargin<1,overwrite=false;end
manifest=prepare_KBS_stage2_threshold_cases(kbsRepositoryPath('cases'),[8 10],30,overwrite);
validate_KBS_stage2_cases;
end
