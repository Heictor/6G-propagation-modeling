function validate_KBS_stage2(resultRoot)
%VALIDATE_KBS_STAGE2 Correctly separates optimizer feasibility from fallback success.
if nargin<1,resultRoot=fullfile(pwd,"Results","KBS_Stage2_v10_0_hotfix4");end
p=fullfile(resultRoot,"KBS_Stage2_All_Runs.csv");assert(isfile(p),'Missing %s',p);T=readtable(p,'TextType','string');
req=["Case","PairID","Threshold_dB","Method","Success","Length_m","MinSINR_dB","Runtime_s","WarmStartOnly","SSWOFoundFeasible"];
assert(all(ismember(req,T.Properties.VariableNames)),'Missing required columns.');
keys=T(:,["Case","PairID","Threshold_dB","Method","Replicate"]);assert(height(unique(keys))==height(keys),'Duplicate result keys.');
S=T(ismember(T.Method,["SSWO","SSWO-FR"]),:);
fprintf('SSWO output success: %d/%d (includes audited fallback).\n',nnz(S.Success),height(S));
fprintf('SSWO optimizer found modified feasible candidate: %d/%d (%.1f%%).\n',nnz(S.SSWOFoundFeasible),height(S),100*mean(double(S.SSWOFoundFeasible)));
fprintf('SSWO warm-start-only outputs: %d/%d (%.1f%%).\n',nnz(S.WarmStartOnly),height(S),100*mean(double(S.WarmStartOnly)));
if any(S.Success),assert(all(S.MinSINR_dB(S.Success)>=S.Threshold_dB(S.Success)-1e-9),'Successful output violates threshold.');end
if any(S.WarmStartOnly&S.SSWOFoundFeasible),fprintf('NOTE: feasible modified candidates existed but the baseline remained better in some runs.\n');end
if ~any(S.SSWOFoundFeasible),warning('kbs:stage2:NoSSWOFeasible','No genuine modified feasible SSWO candidate was found. Do not run the full campaign.');end
fprintf('PASS: %d unique Stage-2 rows validated; comparator gate is reported separately above.\n',height(T));
end
