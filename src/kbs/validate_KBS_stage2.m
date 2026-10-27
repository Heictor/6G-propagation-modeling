function validate_KBS_stage2(resultRoot)
%VALIDATE_KBS_STAGE2 Validate Stage-2 outputs and SSWO status.

if nargin < 1
    resultRoot = kbsRepositoryPath('results', "KBS_Stage2_Full_v10_1_2");
end

p = fullfile(resultRoot, "KBS_Stage2_All_Runs.csv");
assert(isfile(p), 'Missing %s', p);

T = readtable(p, 'TextType', 'string');

req = [
    "Case"
    "PairID"
    "Threshold_dB"
    "Method"
    "Replicate"
    "Success"
    "Length_m"
    "MinSINR_dB"
    "Runtime_s"
    "WarmStartOnly"
    "SSWOFoundFeasible"
];

assert( ...
    all(ismember(req, T.Properties.VariableNames)), ...
    'Missing required columns.');

keys = T(:, [
    "Case"
    "PairID"
    "Threshold_dB"
    "Method"
    "Replicate"
]);

assert( ...
    height(unique(keys)) == height(keys), ...
    'Duplicate result keys.');

% Validate every successful method output.
allOK = logical(T.Success);

if any(allOK)
    assert( ...
        all(T.MinSINR_dB(allOK) >= ...
            T.Threshold_dB(allOK) - 1e-9), ...
        'Successful output violates threshold.');

    assert( ...
        all(isfinite(T.Length_m(allOK))), ...
        'Successful output has nonfinite length.');

    assert( ...
        all(isfinite(T.Runtime_s(allOK))), ...
        'Successful output has nonfinite runtime.');
end

% SSWO-specific reporting.
S = T(ismember(T.Method, ["SSWO", "SSWO-FR"]), :);

ok = logical(S.Success);
found = logical(S.SSWOFoundFeasible);
warm = logical(S.WarmStartOnly);

fprintf( ...
    'SSWO output success: %d/%d (includes audited fallback).\n', ...
    nnz(ok), height(S));

fprintf( ...
    ['SSWO optimizer found modified feasible candidate: ' ...
     '%d/%d (%.1f%%).\n'], ...
    nnz(found), height(S), ...
    100 * mean(double(found)));

fprintf( ...
    'SSWO warm-start-only outputs: %d/%d (%.1f%%).\n', ...
    nnz(warm), height(S), ...
    100 * mean(double(warm)));

if any(ok)
    assert( ...
        all(S.MinSINR_dB(ok) >= ...
            S.Threshold_dB(ok) - 1e-9), ...
        'Successful SSWO output violates threshold.');
end

if any(warm & found)
    fprintf([ ...
        'NOTE: feasible modified candidates existed but the ' ...
        'baseline remained better in some runs.\n']);
end

if ~any(found)
    warning( ...
        'kbs:stage2:NoSSWOFeasible', ...
        ['No genuine modified feasible SSWO candidate was found. ' ...
         'Do not run the full campaign.']);
end

fprintf( ...
    ['PASS: %d unique Stage-2 rows validated; ' ...
     'comparator gate is reported separately above.\n'], ...
    height(T));

end