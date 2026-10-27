function report = run_KBS_stage2_preflight
%RUN_KBS_STAGE2_PREFLIGHT Run and verify the Stage-2 preflight.
% Hotfix 4.2 accepts the adapted comparator label SSWO-FR while retaining
% compatibility with legacy Stage-2 files labelled SSWO.
report = run_KBS_stage2("preflight");
T = report.results;
isSSWO = ismember(string(T.Method),["SSWO","SSWO-FR"]);
assert(any(isSSWO),'No SSWO/SSWO-FR rows produced.');
S = T(isSSWO,:);

if ismember('SSWOFoundFeasible',S.Properties.VariableNames)
    genuine = nnz(S.SSWOFoundFeasible);
else
    genuine = nnz(S.Success);
    warning('kbs:stage2:LegacyFeasibility','Legacy output has no SSWOFoundFeasible column; general Success was used.');
end
if ismember('WarmStartOnly',S.Properties.VariableNames)
    warmOnly = nnz(S.WarmStartOnly);
else
    warmOnly = 0;
end

fprintf('PASS: Stage-2 preflight completed with %d rows.\n',height(T));
fprintf('SSWO-FR modified feasible candidates: %d/%d (%.1f%%).\n',genuine,height(S),100*genuine/height(S));
fprintf('SSWO-FR warm-start-only outputs: %d/%d (%.1f%%).\n',warmOnly,height(S),100*warmOnly/height(S));
fprintf('Validate with: validate_KBS_stage2(report.outputRoot)\n');
end
