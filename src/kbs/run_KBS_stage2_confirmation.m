function report = run_KBS_stage2_confirmation
%RUN_KBS_STAGE2_CONFIRMATION All-case 5 dB confirmation before full campaign.
report = run_KBS_stage2("confirmation");
validate_KBS_stage2(report.outputRoot);
T = report.results;
caseCount = numel(unique(T.Case));
assert(caseCount==6,'Expected 6 cases, found %d.',caseCount);
H = T(T.Method=="Hard-SINR A*",:);
L = T(T.Method=="LCB-A*",:);
S = T(ismember(T.Method,["SSWO","SSWO-FR"]),:);
assert(height(H)==30,'Expected 30 Hard-SINR rows, found %d.',height(H));
assert(height(L)==30,'Expected 30 LCB-A* rows, found %d.',height(L));
assert(height(S)==150,'Expected 150 SSWO-FR rows, found %d.',height(S));
fprintf('PASS: all-case 5 dB confirmation completed with %d total rows.\n',height(T));
fprintf('Cases: %d | missions: %d | SSWO-FR runs: %d.\n',caseCount,height(H),height(S));
fprintf('SSWO-FR modified-feasible rate: %.1f%%.\n',100*mean(double(S.SSWOFoundFeasible)));
fprintf('SSWO-FR warm-start-only rate: %.1f%%.\n',100*mean(double(S.WarmStartOnly)));
fprintf('Output: %s\n',report.outputRoot);
end
