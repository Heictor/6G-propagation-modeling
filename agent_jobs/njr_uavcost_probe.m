%% njr_uavcost_probe.m
% Focused second pass for the mapping-sensitivity experiment.
%
% The first inventory answered the B1 column names but its output was
% clipped. This prints only what is still missing, small enough to read in
% one job row:
%   0. repo top level, to see where the CN analysis lives
%   1. the fields inside caseData and their sizes
%   2. the route CSV inventory and one sample header
%   3. B1 lat/lon extent, heights, targets and feasibility share
%
% Read-only. Writes nothing outside NJR_OUT_DIR.

clc;
t0 = tic;

outDir = getenv('NJR_OUT_DIR');
codeRoot = getenv('NJR_REPO_ROOT');
if isempty(codeRoot)
    codeRoot = 'D:\Documets\GitHub\6G-propagation-modeling';
end
if exist(codeRoot, 'dir') ~= 7
    codeRoot = '';
end

workRoot = '';
if ~isempty(outDir)
    workRoot = fileparts(fileparts(outDir));
    if exist(workRoot, 'dir') ~= 7
        workRoot = '';
    end
end

% locate an extracted deposits directory that actually holds the cases
dataRoot = '';
if ~isempty(workRoot)
    d = dir(fullfile(workRoot, 'out', '**', 'deposits'));
    for i = 1:numel(d)
        cand = fullfile(d(i).folder, d(i).name);
        if exist(fullfile(cand, 'Dataset', 'KBS', 'Cases'), 'dir') == 7
            dataRoot = cand;
            break
        end
    end
end

clipf = @(s, n) s(1:min(numel(s), n));

fprintf('=== njr_uavcost_probe ===\n');
fprintf('code root  %s\n', codeRoot);
fprintf('data root  %s\n', dataRoot);

%% 0. repo top level
fprintf('\n--- 0. repo top level ---\n');
if isempty(codeRoot)
    fprintf('  no code root\n');
else
    d0 = dir(codeRoot);
    isdir = [d0.isdir];
    nm = {d0(isdir).name};
    nm = setdiff(nm, {'.', '..'});
    fprintf('  %s\n', strjoin(nm, ', '));
end

%% 1. caseData fields
fprintf('\n--- 1. caseData fields ---\n');
if isempty(dataRoot)
    fprintf('  no deposits root found\n');
else
    cf = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', 'Chicago_B0_Rooftop_05dB.mat'));
    if isempty(cf)
        cf = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', '*.mat'));
    end
    if isempty(cf)
        fprintf('  no case file found\n');
    else
        f1 = fullfile(cf(1).folder, cf(1).name);
        fprintf('  file %s\n', cf(1).name);
        try
            S = load(f1);
            cd_ = S.caseData;
            fn = fieldnames(cd_);
            for i = 1:numel(fn)
                v = cd_.(fn{i});
                fprintf('    %-22s %-10s %s\n', fn{i}, class(v), mat2str(size(v)));
            end
        catch ME
            fprintf('    load failed: %s\n', ME.message);
        end
    end
end

%% 2. route csv inventory
fprintf('\n--- 2. route csv inventory ---\n');
if isempty(dataRoot)
    fprintf('  no deposits root\n');
else
    rf = dir(fullfile(dataRoot, '**', '*__Pair__*.csv'));
    if isempty(rf)
        rf = dir(fullfile(dataRoot, '**', '*Pair*.csv'));
    end
    fprintf('  %d route csv file(s)\n', numel(rf));
    if ~isempty(rf)
        fold = unique({rf.folder});
        for i = 1:numel(fold)
            fprintf('    dir %s (%d)\n', fold{i}, sum(strcmp({rf.folder}, fold{i})));
        end
        suf = cell(1, numel(rf));
        pre = cell(1, numel(rf));
        for i = 1:numel(rf)
            [~, nm] = fileparts(rf(i).name);
            parts = strsplit(nm, '__');
            if numel(parts) >= 2
                suf{i} = parts{end};
                pre{i} = parts{1};
            else
                suf{i} = nm;
                pre{i} = nm;
            end
        end
        u = unique(suf);
        fprintf('  planners:\n');
        for i = 1:numel(u)
            fprintf('    %-24s %d\n', u{i}, sum(strcmp(suf, u{i})));
        end
        u = unique(pre);
        fprintf('  cases: %d distinct, first 8:\n', numel(u));
        for i = 1:min(8, numel(u))
            fprintf('    %s\n', u{i});
        end
        f1 = fullfile(rf(1).folder, rf(1).name);
        fprintf('  sample %s\n', rf(1).name);
        try
            fid = fopen(f1, 'r');
            hdr = fgetl(fid);
            r1 = fgetl(fid);
            r2 = fgetl(fid);
            fclose(fid);
            fprintf('    header %s\n', clipf(hdr, 220));
            fprintf('    row1   %s\n', clipf(r1, 220));
            fprintf('    row2   %s\n', clipf(r2, 220));
        catch ME
            fprintf('    read failed: %s\n', ME.message);
        end
    end
end

%% 3. B1 geography
fprintf('\n--- 3. B1 lat/lon extent and feasibility ---\n');
if isempty(dataRoot)
    fprintf('  no deposits root\n');
else
    p = fullfile(dataRoot, 'Dataset', '6G', 'Results', 'B1_PowerOnly', ...
                 'Chicago', '2000', 'B1_MinimumPower_Chicago_2000.csv');
    if exist(p, 'file') ~= 2
        q = dir(fullfile(dataRoot, '**', 'B1_MinimumPower_Chicago_2000.csv'));
        if ~isempty(q)
            p = fullfile(q(1).folder, q(1).name);
        end
    end
    if exist(p, 'file') ~= 2
        fprintf('  Chicago/2000 table not found\n');
    else
        try
            T = readtable(p, 'Delimiter', ',', 'VariableNamingRule', 'preserve');
            fprintf('  rows %d, vars %d\n', height(T), width(T));
            fprintf('  lat %.6f .. %.6f\n', min(T.lat), max(T.lat));
            fprintf('  lon %.6f .. %.6f\n', min(T.lon), max(T.lon));
            h = unique(T.height_m);
            fprintf('  heights %d: %s\n', numel(h), mat2str(h(:)', 4));
            fprintf('  targets %s\n', mat2str(unique(T.SINR_target_dB)'));
            fprintf('  feasible share %.4f\n', mean(T.FeasibleWithinActionSet));
        catch ME
            fprintf('  read failed: %s\n', ME.message);
        end
    end
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));

try
    diary off;
catch
end
