%% njr_uavcost_axes.m
% Which axis is which in the deposited SINR volume.
%
% Section 3.2 of the manuscript says the routing case stores the field
% indexed (z, x, y) while the radio record stores it (y, x, z). This job
% tests that against the deposits rather than against the code:
%
%   1. the shape, spacing and fields of the case volume;
%   2. the voxel columns of the route files and the geometry they imply,
%      checked against the deposited Length_m;
%   3. the deposited MinSINR_dB, a scalar the benchmark computed itself,
%      recomputed under all six index orders. The order that reproduces it
%      is the order the field is stored in.
%
% Read-only with respect to the deposits.

t0 = tic;

%% 0. self-update
thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
if isempty(getenv('NJR_SELF_UPDATED')) && exist(fullfile(repoRoot, '.git'), 'dir') == 7
    try
        before = fileread(thisFile);
        [st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
        fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
        after = fileread(thisFile);
        if ~strcmp(before, after)
            fprintf('--- script changed on disk, re-running the new copy ---\n');
            setenv('NJR_SELF_UPDATED', '1');
            run(thisFile);
            return
        end
    catch ME
        fprintf('--- self-update skipped: %s ---\n', ME.message);
    end
end

TARGET = 5;
nrm = @(s) lower(regexprep(char(string(s)), '[^a-zA-Z0-9]', ''));

outDir = getenv('NJR_OUT_DIR');
if isempty(outDir)
    fprintf('no NJR_OUT_DIR\n');
    return
end
workRoot = fileparts(fileparts(outDir));
dl = fullfile(workRoot, 'downloads');
ext = fullfile(workRoot, 'njrb');
if exist(ext, 'dir') ~= 7
    mkdir(ext);
end

fprintf('=== njr_uavcost_axes ===\n');

%% 1. benchmark archive
z = dir(fullfile(dl, 'KBS_MultiAlgorithm_Benchmark*.zip'));
if isempty(z)
    fprintf('FAIL: benchmark archive not in downloads\n');
    return
end
marker = fullfile(ext, '.extracted');
if exist(marker, 'file') ~= 2
    fprintf('extracting %s\n', z(1).name);
    unzip(fullfile(dl, z(1).name), ext);
    fid = fopen(marker, 'w'); fclose(fid);
end

%% 2. deposits
dataRoot = '';
d = dir(fullfile(workRoot, 'out', '**', 'deposits'));
for i = 1:numel(d)
    cand = fullfile(d(i).folder, d(i).name);
    if exist(fullfile(cand, 'Dataset', 'KBS', 'Cases'), 'dir') == 7
        dataRoot = cand;
        break
    end
end
if isempty(dataRoot)
    fprintf('FAIL: no deposits root\n');
    return
end

%% 3. the case volumes: shape, spacing, extent
caseFiles = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', '*05dB.mat'));
if isempty(caseFiles)
    fprintf('FAIL: no 5 dB case files\n');
    return
end
fprintf('\n--- case volumes ---\n');
C = struct();
for i = 1:numel(caseFiles)
    [~, base] = fileparts(caseFiles(i).name);
    S = load(fullfile(caseFiles(i).folder, caseFiles(i).name));
    cd_ = S.caseData;
    sp = double(cd_.spacing_m(:).');
    sz = size(cd_.sinrField);
    fprintf('%-34s size %-16s spacing %-14s extent %s  %s/%s\n', base, ...
            mat2str(sz), mat2str(sp), mat2str(round((sz - 1) .* sp)), ...
            char(string(cd_.city)), char(string(cd_.radioField)));
    C.(base) = cd_;
end

[~, base0] = fileparts(caseFiles(1).name);
cd0 = C.(base0);
fn = fieldnames(cd0);
fprintf('\nfields of %s\n', base0);
for i = 1:numel(fn)
    v = cd0.(fn{i});
    if ischar(v) || isstring(v)
        fprintf('  %-22s char    %s\n', fn{i}, char(string(v)));
    elseif isnumeric(v) || islogical(v)
        fprintf('  %-22s %-7s %s\n', fn{i}, class(v), mat2str(size(v)));
    else
        fprintf('  %-22s %-7s\n', fn{i}, class(v));
    end
end

%% 4. the deposited per-route metrics
rp = dir(fullfile(ext, '**', 'KBS_Benchmark_Report.mat'));
if isempty(rp)
    fprintf('\nFAIL: no KBS_Benchmark_Report.mat\n');
    return
end
R = load(fullfile(rp(1).folder, rp(1).name));
if ~isfield(R, 'routeRows')
    fprintf('\nFAIL: report has no routeRows\n');
    return
end
T = R.routeRows;
T = T(T.Threshold_dB == TARGET, :);
fprintf('\n--- report rows at %d dB: %d ---\n', TARGET, height(T));
mapMin = containers.Map('KeyType', 'char', 'ValueType', 'double');
mapLen = containers.Map('KeyType', 'char', 'ValueType', 'double');
for i = 1:height(T)
    k = sprintf('%s|%d|%d|%s', nrm(T.CaseID(i)), T.PairID(i), T.Replicate(i), nrm(T.Method(i)));
    mapMin(k) = double(T.MinSINR_dB(i));
    mapLen(k) = double(T.Length_m(i));
end
ks = keys(mapMin);
fprintf('report key examples:\n');
for i = 1:min(3, numel(ks))
    fprintf('  %s\n', ks{i});
end

%% 5. route files
rf = dir(fullfile(ext, '**', '*.mat'));
sel = false(1, numel(rf));
for i = 1:numel(rf)
    if ~isempty(strfind(rf(i).name, '__'))
        sel(i) = true;
    end
end
rf = rf(sel);
nR = numel(rf);
fprintf('route files: %d\n', nR);
if nR == 0
    fprintf('FAIL: no route files\n');
    return
end

caseOf = cell(1, nR); methOf = cell(1, nR); pairOf = nan(1, nR); repOf = nan(1, nR);
for i = 1:nR
    [~, b0] = fileparts(rf(i).name);
    parts = strsplit(b0, '__');
    tok = regexp(parts{end}, '^R(\d+)$', 'tokens', 'once');
    if ~isempty(tok)
        repOf(i) = str2double(tok{1});
        parts = parts(1:end-1);
    end
    for j = 1:numel(parts)
        t2 = regexp(parts{j}, '^[Pp]air[_-]?(\d+)$', 'tokens', 'once');
        if ~isempty(t2)
            pairOf(i) = str2double(t2{1});
        end
    end
    caseOf{i} = parts{1};
    methOf{i} = parts{end};
end

% one route per case family, and one per method inside the first family
picked = [];
seenCase = {};
for i = 1:nR
    c = nrm(caseOf{i});
    if ~any(strcmp(seenCase, c))
        seenCase{end+1} = c; %#ok<SAGROW>
        picked(end+1) = i; %#ok<SAGROW>
    end
end
firstCase = nrm(caseOf{picked(1)});
seenMeth = {};
for i = 1:nR
    if ~strcmp(nrm(caseOf{i}), firstCase)
        continue
    end
    m = nrm(methOf{i});
    if ~any(strcmp(seenMeth, m))
        seenMeth{end+1} = m; %#ok<SAGROW>
        picked(end+1) = i; %#ok<SAGROW>
    end
end
picked = unique(picked, 'stable');
picked = picked(1:min(numel(picked), 14));
fprintf('sampled routes: %d\n', numel(picked));

%% 6. index orders
% Each row is a permutation p meaning: subscript{d} = coordinate{p(d)},
% with coordinate = {ix, iy, iz}. Label names the storage order.
ORD = [2 1 3; 1 2 3; 3 1 2; 3 2 1; 2 3 1; 1 3 2];
LBL = {'(y,x,z)', '(x,y,z)', '(z,x,y)', '(z,y,x)', '(y,z,x)', '(x,z,y)'};
nO = size(ORD, 1);

fprintf('\n--- index orders: %s ---\n', strjoin(LBL, ' '));
tally = zeros(1, nO);
nTested = 0;

for pi = 1:numel(picked)
    ri = picked(pi);
    caseId = caseOf{ri};
    if ~isfield(C, caseId)
        fprintf('skip %s: no case field %s\n', rf(ri).name, caseId);
        continue
    end
    cd_ = C.(caseId);
    sz = size(cd_.sinrField);
    sp = double(cd_.spacing_m(:).');
    S2 = load(fullfile(rf(ri).folder, rf(ri).name));
    v = [];
    fn2 = fieldnames(S2);
    for i = 1:numel(fn2)
        w = S2.(fn2{i});
        if isnumeric(w) && ndims(w) == 2 && min(size(w)) == 3 && max(size(w)) > 3
            v = w;
            break
        end
        if isstruct(w)
            sub = fieldnames(w);
            for j = 1:numel(sub)
                x = w.(sub{j});
                if isnumeric(x) && ndims(x) == 2 && min(size(x)) == 3 && max(size(x)) > 3
                    v = x;
                    break
                end
            end
        end
        if ~isempty(v)
            break
        end
    end
    if isempty(v)
        fprintf('skip %s: no voxel array\n', rf(ri).name);
        continue
    end
    if size(v, 1) == 3
        v = v.';
    end
    ix = v(:, 1); iy = v(:, 2); iz = v(:, 3);
    ok = ix >= 1 & ix <= sz(2) & iy >= 1 & iy <= sz(1) & iz >= 1 & iz <= sz(3);
    ix = ix(ok); iy = iy(ok); iz = iz(ok);
    if numel(ix) < 2
        fprintf('skip %s: fewer than 2 in-bounds waypoints\n', rf(ri).name);
        continue
    end

    % geometry the voxel columns imply, against the deposited length
    xm = (ix - 1) * sp(1);
    ym = (iy - 1) * sp(2);
    zm = (iz - 1) * sp(3);
    L = sum(sqrt(diff(xm).^2 + diff(ym).^2 + diff(zm).^2));

    k = sprintf('%s|%d|%d|%s', nrm(caseId), pairOf(ri), repOf(ri), nrm(methOf{ri}));
    depS = NaN; depL = NaN;
    if isKey(mapMin, k)
        depS = mapMin(k);
        depL = mapLen(k);
    end

    fprintf('\n%s\n', rf(ri).name);
    fprintf('  n %d  L %.2f  Length_m %.2f  MinSINR_dB %.3f  %s\n', ...
            numel(ix), L, depL, depS, k);

    coord = {ix, iy, iz};
    best = '';
    for o = 1:nO
        p = ORD(o, :);
        a = coord{p(1)}; b = coord{p(2)}; c = coord{p(3)};
        inb = a >= 1 & a <= sz(1) & b >= 1 & b <= sz(2) & c >= 1 & c <= sz(3);
        if ~all(inb)
            fprintf('  %-9s out of bounds\n', LBL{o});
            continue
        end
        idx = sub2ind(sz, a, b, c);
        val = min(cd_.sinrField(idx));
        d0 = abs(val - depS);
        if ~isnan(depS) && d0 < 0.01
            best = LBL{o};
            tally(o) = tally(o) + 1;
        end
        fprintf('  %-9s min SINR %8.3f  |diff| %8.3f%s\n', LBL{o}, val, d0, ...
                repmat('  <-- reproduces MinSINR_dB', 1, double(d0 < 0.01)));
    end
    if isempty(best)
        fprintf('  no order reproduces MinSINR_dB for this route\n');
    else
        nTested = nTested + 1;
    end
end

fprintf('\n--- tally: routes whose deposited MinSINR_dB is reproduced ---\n');
for o = 1:nO
    fprintf('  %-9s %d of %d\n', LBL{o}, tally(o), nTested);
end

%% 7. the route csv coordinates, from the deposit itself
fprintf('\n--- route csv coordinates ---\n');
q = dir(fullfile(dataRoot, '**', '*__Pair__*.csv'));
if isempty(q)
    q = dir(fullfile(dataRoot, '**', '*Pair*.csv'));
end
fprintf('%d route csv file(s)\n', numel(q));
if ~isempty(q)
    f1 = fullfile(q(1).folder, q(1).name);
    fprintf('  %s\n', strrep(f1, dataRoot, '.'));
    try
        fid = fopen(f1, 'r');
        hdr = fgetl(fid);
        r1 = fgetl(fid);
        r2 = fgetl(fid);
        fclose(fid);
        fprintf('  header %s\n', hdr(1:min(numel(hdr), 200)));
        fprintf('  row1   %s\n', r1(1:min(numel(r1), 200)));
        fprintf('  row2   %s\n', r2(1:min(numel(r2), 200)));
    catch ME
        fprintf('  read failed: %s\n', ME.message);
    end
end

%% 8. the radio-side volume field, if a file can be found
fprintf('\n--- radio-side volume probe ---\n');
pats = {'*olume*.mat', '*nterp*.mat', '*SinrField*.mat', '*SINRField*.mat'};
hits = {};
for i = 1:numel(pats)
    q2 = dir(fullfile(dataRoot, 'Dataset', '6G', '**', pats{i}));
    for j = 1:min(numel(q2), 5)
        hits{end+1} = fullfile(q2(j).folder, q2(j).name); %#ok<SAGROW>
    end
end
hits = unique(hits);
fprintf('%d candidate file(s)\n', numel(hits));
for i = 1:min(numel(hits), 3)
    fprintf('  %s\n', strrep(hits{i}, dataRoot, '.'));
    try
        S1 = load(hits{i});
        f1 = fieldnames(S1);
        for j = 1:min(numel(f1), 14)
            w = S1.(f1{j});
            if isnumeric(w) || islogical(w)
                fprintf('      %-26s %-8s %s\n', f1{j}, class(w), mat2str(size(w)));
            elseif isstruct(w)
                s2 = fieldnames(w);
                fprintf('      %-26s struct: %s\n', f1{j}, strjoin(s2.', ', '));
                for k2 = 1:min(numel(s2), 14)
                    w2 = w.(s2{k2});
                    if isnumeric(w2) || islogical(w2)
                        fprintf('        %-24s %-8s %s\n', s2{k2}, class(w2), mat2str(size(w2)));
                    end
                end
            end
        end
    catch ME
        fprintf('      load failed: %s\n', ME.message);
    end
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));

try
    diary off;
catch
end
