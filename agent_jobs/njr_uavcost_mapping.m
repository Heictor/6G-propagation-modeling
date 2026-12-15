%% njr_uavcost_mapping.m
% Mapping-sensitivity experiment on the 1,080 deposited routes.
%
% The paper attributes each route waypoint to the nearest user drop at the
% nearest altitude layer, with N = 2000 drops. This job varies that rule:
%
%   distance cap   Inf, 40, 25, 15 m. A waypoint whose nearest user is
%                  further than the cap is charged the 40 dBm ceiling, the
%                  charging rule of the paper's Section 4.1.
%   population     N = 2000 and N = 4000 drops.
%
% Reported: mean radiated power per kilometre by planner, the share of
% waypoints charged the ceiling, the correlation of per-route cost with the
% route minimum SINR (the paper reports -0.63), and the planner ranking.
%
% Read-only with respect to the deposits.

t0 = tic;

%% 0. self-update
% The runner pulls the repository when it starts, not before each job, so a
% script edited after that start would run from a stale copy. Pull here and
% re-run this file if the pull changed it. Skipped once already updated, and
% harmless if git is unavailable.
thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
if isempty(getenv('NJR_SELF_UPDATED')) && exist(fullfile(repoRoot, '.git'), 'dir') == 7
    try
        before = fileread(thisFile);
        [st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
        fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
        after = fileread(thisFile);
        if ~strcmp(before, after)
            % Re-running the file from inside itself still executes the copy
            % MATLAB has already parsed, so stop and let the caller queue
            % another job, which starts a fresh process on the new file.
            fprintf('--- REPO UPDATED BY THIS JOB ---\n');
            fprintf('--- this process is still on the previous copy; stopping. Re-queue the job. ---\n');
            return
        end
    catch ME
        fprintf('--- self-update skipped: %s ---\n', ME.message);
    end
end

TARGET = 5;
CAPS = [Inf 40 25 15];
NS = [2000 4000];
CEILING_dBm = 40;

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

fprintf('=== njr_uavcost_mapping ===\n');

%% 1. extract the benchmark archive
z = dir(fullfile(dl, 'KBS_MultiAlgorithm_Benchmark*.zip'));
if isempty(z)
    fprintf('FAIL: benchmark archive not in downloads\n');
    return
end
marker = fullfile(ext, '.extracted');
if exist(marker, 'file') ~= 2
    fprintf('extracting %s\n', z(1).name);
    unzip(fullfile(dl, z(1).name), ext);
    fid = fopen(marker, 'w');
    fclose(fid);
end

%% 2. locate the deposits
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
    fprintf('FAIL: no deposits root with KBS/Cases\n');
    return
end
fprintf('deposits %s\n', dataRoot);

%% 3. enumerate route files
rf = dir(fullfile(ext, '**', '*.mat'));
sel = false(1, numel(rf));
for i = 1:numel(rf)
    nm = rf(i).name;
    if ~isempty(strfind(nm, '__')) || ~isempty(strfind(nm, 'Pair')) %#ok<STREMP>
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
for i = 1:min(3, nR)
    fprintf('  sample %s\n', rf(i).name);
end

%% 4. parse names
caseOf = cell(1, nR);
methOf = cell(1, nR);
for i = 1:nR
    [~, base0] = fileparts(rf(i).name);   % strip .mat first: last token is R001.mat
    parts = strsplit(base0, '__');
    keep = true(1, numel(parts));
    for k = 1:numel(parts)
        if ~isempty(regexp(parts{k}, '^R\d+$', 'once'))
            keep(k) = false;
        end
    end
    parts = parts(keep);
    if numel(parts) >= 2
        caseOf{i} = parts{1};
        methOf{i} = parts{end};
    else
        caseOf{i} = base0;
        methOf{i} = base0;
    end
end
methods = unique(methOf);
methods = methods(~contains(methods, 'DIVERSITY', 'IgnoreCase', true));
nM = numel(methods);
fprintf('cases %d, methods %d\n', numel(unique(caseOf)), nM);
for i = 1:nM
    fprintf('  method %-22s %d\n', methods{i}, sum(strcmp(methOf, methods{i})));
end

%% 5. load the six 5 dB case fields
caseFiles = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', '*05dB.mat'));
if isempty(caseFiles)
    fprintf('FAIL: no 5 dB case files\n');
    return
end
C = struct();
cities = {};
for i = 1:numel(caseFiles)
    [~, base] = fileparts(caseFiles(i).name);
    T = load(fullfile(caseFiles(i).folder, caseFiles(i).name));
    cd_ = T.caseData;
    C.(base) = struct('sinr', cd_.sinrField, 'spacing', cd_.spacing_m(:).', ...
                      'city', char(cd_.city), 'radio', char(cd_.radioField));
    cities{end+1} = char(cd_.city); %#ok<SAGROW>
    fprintf('  %-34s sinr %s spacing %s\n', base, mat2str(size(cd_.sinrField)), ...
            mat2str(cd_.spacing_m(:).'));
end
cities = unique(cities);

%% 6. grid dimensions per city, taken from its case field
GRID = struct();
for i = 1:numel(caseFiles)
    [~, base] = fileparts(caseFiles(i).name);
    city = C.(base).city;
    if ~isfield(GRID, city)
        sz = size(C.(base).sinr);
        sp = C.(base).spacing;
        GRID.(city) = struct('Ny', sz(1), 'Nx', sz(2), 'Nz', sz(3), ...
                             'dx', sp(1), 'dy', sp(2), 'dz', sp(3));
    end
end

%% 7. attribution tables, built once per (city, N)
ATT = struct();
for ci = 1:numel(cities)
    city = cities{ci};
    g = GRID.(city);
    for ni = 1:numel(NS)
        nUE = NS(ni);
        p = fullfile(dataRoot, 'Dataset', '6G', 'Results', 'B1_PowerOnly', ...
                     city, num2str(nUE), sprintf('B1_MinimumPower_%s_%d.csv', city, nUE));
        if exist(p, 'file') ~= 2
            q = dir(fullfile(dataRoot, '**', sprintf('B1_MinimumPower_%s_%d.csv', city, nUE)));
            if isempty(q)
                fprintf('  MISSING power table %s N=%d\n', city, nUE);
                continue
            end
            p = fullfile(q(1).folder, q(1).name);
        end
        T = readtable(p, 'Delimiter', ',', 'VariableNamingRule', 'preserve');
        T = T(T.SINR_target_dB == TARGET, :);
        layers = unique(T.height_m);
        ue = unique(T.ue_id);
        nU = numel(ue);
        nL = numel(layers);
        P = nan(nU, nL);
        for li = 1:nL
            rows = T(T.height_m == layers(li), :);
            [~, ord] = ismember(rows.ue_id, ue);
            pw = rows.SelectedDiscretePower_dBm;
            pw(rows.FeasibleWithinActionSet == 0) = CEILING_dBm;
            P(ord, li) = pw;
        end
        first = T(T.height_m == layers(1), :);
        [~, ord] = ismember(first.ue_id, ue);
        lat = nan(nU, 1);
        lon = nan(nU, 1);
        lat(ord) = first.lat;
        lon(ord) = first.lon;

        % map users into the grid frame, then nearest user per grid position
        lat0 = min(lat); lat1 = max(lat);
        lon0 = min(lon); lon1 = max(lon);
        ux = (lon - lon0) / max(lon1 - lon0, eps) * (g.Nx - 1) * g.dx;
        uy = (lat - lat0) / max(lat1 - lat0, eps) * (g.Ny - 1) * g.dy;
        px = (0:(g.Nx - 1)) * g.dx;
        NNu = zeros(g.Ny, g.Nx);
        NNd = zeros(g.Ny, g.Nx);
        for gy = 1:g.Ny
            yy = (gy - 1) * g.dy;
            D = (px.' - ux.').^2 + (yy - uy.').^2;
            [dmin, imin] = min(D, [], 2);
            NNu(gy, :) = imin.';
            NNd(gy, :) = sqrt(dmin).';
        end
        ATT.(city).(sprintf('n%d', nUE)) = struct('P', P, 'layers', layers, ...
            'NNu', NNu, 'NNd', NNd);
        fprintf('  %-10s N=%-5d users %d layers %d  mapdist mean %.1f m p95 %.1f m\n', ...
            city, nUE, nU, nL, mean(NNd(:)), prctile_(NNd(:), 95));
    end
end

%% 8. walk the routes
fprintf('\n--- computing %d routes ---\n', nR);
costRaw = nan(nR, numel(CAPS), numel(NS));
ceilRaw = nan(nR, numel(CAPS), numel(NS));
lenVec = nan(nR, 1);
minSinr = nan(nR, 1);
used = false(nR, 1);
nSkip = 0;

for ri = 1:nR
    caseId = caseOf{ri};
    if ~isfield(C, caseId)
        continue
    end
    if ~any(strcmp(methods, methOf{ri}))
        continue
    end
    cd_ = C.(caseId);
    city = cd_.city;
    g = GRID.(city);

    try
        S2 = load(fullfile(rf(ri).folder, rf(ri).name));
    catch
        nSkip = nSkip + 1;
        continue
    end
    v = [];
    fn2 = fieldnames(S2);
    for i = 1:numel(fn2)
        w = S2.(fn2{i});
        if isnumeric(w) && ndims(w) == 2 && (size(w,1) == 3 || size(w,2) == 3)
            v = w;
            break
        end
        if isstruct(w)
            sub = fieldnames(w);
            for j = 1:numel(sub)
                x = w.(sub{j});
                if isnumeric(x) && ndims(x) == 2 && (size(x,1) == 3 || size(x,2) == 3)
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
        continue
    end
    if size(v, 1) == 3
        v = v.';
    end
    ix = v(:,1); iy = v(:,2); iz = v(:,3);
    ok = ix >= 1 & ix <= g.Nx & iy >= 1 & iy <= g.Ny & iz >= 1 & iz <= g.Nz;
    ix = ix(ok); iy = iy(ok); iz = iz(ok);
    if numel(ix) < 2
        continue
    end

    xm = (ix - 1) * g.dx;
    ym = (iy - 1) * g.dy;
    zm = (iz - 1) * g.dz;
    ds = sqrt(diff(xm).^2 + diff(ym).^2 + diff(zm).^2);
    L = sum(ds);
    if L <= 0
        continue
    end
    lenVec(ri) = L;
    idx = sub2ind(size(cd_.sinr), iy, ix, iz);
    minSinr(ri) = min(cd_.sinr(idx));

    for ni = 1:numel(NS)
        key = sprintf('n%d', NS(ni));
        if ~isfield(ATT.(city), key)
            continue
        end
        A = ATT.(city).(key);
        lin = sub2ind([g.Ny g.Nx], iy, ix);
        u = A.NNu(lin);
        dm = A.NNd(lin);
        [~, lay] = min(abs(A.layers(:) - zm.'), [], 1);
        pw = A.P(sub2ind(size(A.P), u, lay(:)));
        for ci2 = 1:numel(CAPS)
            p2 = pw;
            p2(dm > CAPS(ci2)) = CEILING_dBm;
            p2(isnan(p2)) = CEILING_dBm;
            costRaw(ri, ci2, ni) = sum(p2(1:end-1) .* ds);
            ceilRaw(ri, ci2, ni) = mean(p2 == CEILING_dBm);
        end
    end
    used(ri) = true;
end
fprintf('routes used: %d of %d, skipped on load: %d, length >= 100 m: %d\n', ...
        sum(used), nR, nSkip, sum(used & lenVec > 100));

%% 9. summarise
fprintf('\n=== mean radiated power, mW per metre of route ===\n');
for ni = 1:numel(NS)
    for ci2 = 1:numel(CAPS)
        fprintf('\nN=%d  cap=%s m\n', NS(ni), num2str(CAPS(ci2)));
        fprintf('  %-24s %10s %9s %9s\n', 'planner', 'mW/m', 'ceil', 'n');
        for mi = 1:nM
            m = strcmp(methOf, methods{mi}).' & used & lenVec > 100;
            if ~any(m)
                continue
            end
            perM = costRaw(m, ci2, ni) ./ lenVec(m);
            fprintf('  %-24s %10.1f %9.3f %9d\n', methods{mi}, mean(perM), ...
                    mean(ceilRaw(m, ci2, ni)), sum(m));
        end
    end
end

fprintf('\n=== correlation of per-route cost with route minimum SINR ===\n');
fprintf('  (paper reports -0.63 on 846 routes of at least 100 m)\n');
for ni = 1:numel(NS)
    for ci2 = 1:numel(CAPS)
        m = used & lenVec > 100;
        perM = costRaw(m, ci2, ni) ./ lenVec(m);
        r = pearson_(perM, minSinr(m));
        fprintf('  N=%-5d cap=%-5s r = %+.3f  (n = %d)\n', NS(ni), num2str(CAPS(ci2)), r, sum(m));
    end
end

fprintf('\n=== planner ranking by cost per metre, N=2000, no cap ===\n');
m = used & lenVec > 100;
for mi = 1:nM
    mm = strcmp(methOf, methods{mi}).' & m;
    if any(mm)
        fprintf('  %-24s %10.1f\n', methods{mi}, mean(costRaw(mm, 1, 1) ./ lenVec(mm)));
    end
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));

%% local helpers
function p = prctile_(x, q)
x = sort(x(~isnan(x)));
if isempty(x)
    p = NaN;
    return
end
k = max(1, min(numel(x), round(q / 100 * numel(x))));
p = x(k);
end

function r = pearson_(a, b)
ok = ~isnan(a) & ~isnan(b);
a = a(ok); b = b(ok);
if numel(a) < 3
    r = NaN;
    return
end
a = a - mean(a);
b = b - mean(b);
den = sqrt(sum(a.^2) * sum(b.^2));
if den == 0
    r = NaN;
else
    r = sum(a .* b) / den;
end
end
