function outputs = run_KBS_stage2_next_steps(overwriteCases)
%RUN_KBS_STAGE2_NEXT_STEPS Prepare, validate, and smoke-test 8/10 dB cases.
% This function intentionally does NOT launch the multi-day full campaign.
if nargin<1,overwriteCases=false;end
outputs=struct;
outputs.caseManifest=run_prepare_KBS_stage2_threshold_cases(overwriteCases);
outputs.validationManifest=validate_KBS_stage2_cases;
outputs.smokeResults=run_KBS_stage2_threshold_smoke;
fprintf('\nNEXT: review the manifests and smoke CSV. If accepted, run:\n  report = run_KBS_stage2_full;\n');
end
