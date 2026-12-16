%% njr_uavcost_mapping.m
% Charging-rule experiment on the 1,080 deposited routes.
%
% The paper prices a waypoint whose attributed user is infeasible inside the
% discrete power set at the 40 dBm ceiling (Section 4.1). The cap sensitivity
% showed that this charge is what carries the power-reliability correlation,
% so the question is whether it is physics or an artefact of discretisation.
%
% The B1 table answers it without the channel cache: every row carries
% ContinuousRequiredPower_dBm, the exact power needed to reach the target,
% next to the discrete decision and its feasibility flag. This job prices the
% same routes under three rules and correlates each with route minimum SINR:
%
%   discrete    selected discrete power, infeasible charged 40 dBm (the paper)
%   continuous  continuous required power, clipped at 40 dBm
%   unclipped   continuous required power as stored, no ceiling
%
% Population and length are the deposit's own: routeRows, Length_m > 100.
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
            fprintf('--- REPO UPDATED BY THIS JOB --- re-queue the job ---\n');
            return
        end
    catch ME
        fprintf('--- self-update skipped: %s ---\n', ME.message);
    end
end

TARGET = 5;
CEILING_dBm = 40;
NUE = 2000;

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
fprintf('=== njr_uavcost_mapping (charging rules) ===\n');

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

%% 3. per-route metrics
RP = struct('have', false);
rp = dir(fullfile(ext, '**', 'KBS_Benchmark_Report.mat'));
if ~isempty(rp)
    R = load(fullfile(rp(1).folder, rp(1).name));
    if isfield(R, 'routeRows') && istable(R.routeRows)
        T = R.routeRows;
        T = T(T.Threshold_dB == TARGET, :);
        keys = strings(height(T), 1);
        for i = 1:height(T)
            keys(i) = sprintf('%s|%d|%s|%d', string(T.CaseID(i)), ...
                              T.PairID(i), string(T.Method(i)), T.Replicate(i));
        end
        RP.have = true;
        RP.map = containers.Map(cellstr(keys), num2cell(1:height(T)));
        RP.L = double(T.Length_m);
        RP.minS = double(T.MinSINR_dB);
        fprintf('report rows %d, Length_m > 100: %d\n', height(T), sum(T.Length_m > 100));
    end
end

%% 4. route files
rf = dir(fullfile(ext, '**', '*.mat'));
sel = false(1, numel(rf));
for i = 1:numel(rf)
    if ~isempty(strfind(rf(i).name, '__'))
        sel(i) = true;
    end
end
rf = rf(sel);
nR = numel(rf);
caseOf = cell(1, nR);
methOf = cell(1, nR);
pairOf = nan(1, nR);
repOf = nan(1, nR);
for i = 1:nR
    [~, base0] = fileparts(rf(i).name);
    tp = regexp(base0, '__P(\d+)', 'tokens', 'once');
    tr = regexp(base0, '__R(\d+)', 'tokens', 'once');
    if ~isempty(tp)
        pairOf(i) = str2double(tp{1});
    end
    if ~isempty(tr)
        repOf(i) = str2double(tr{1});
    end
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
fprintf('routes %d, methods %d\n', nR, numel(methods));

%% 5. case fields
caseFiles = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', '*05dB.mat'));
C = struct();
GRID = struct();
for i = 1:numel(caseFiles)
    [~, base] = fileparts(caseFiles(i).name);
    T2 = load(fullfile(caseFiles(i).folder, caseFiles(i).name));
    cd_ = T2.caseData;
    sp = cd_.spacing_m(:).';
    sz = size(cd_.sinrField);
    C.(base) = struct('sinr', cd_.sinrField, 'spacing', sp, 'city', char(cd_.city));
    city = char(cd_.city);
    if ~isfield(GRID, city)
        GRID.(city) = struct('Ny', sz(1), 'Nx', sz(2), 'Nz', sz(3), ...
                             'dx', sp(1), 'dy', sp(2), 'dz', sp(3));
    end
end

%% 6. attribution and the two power arrays per city
cities = fieldnames(GRID);
ATT = struct();
for ci = 1:numel(cities)
    city = cities{ci};
    g = GRID.(city);
    q = dir(fullfile(dataRoot, '**', sprintf('B1_MinimumPower_%s_%d.csv', city, NUE)));
    if isempty(q)
        fprintf('  MISSING power table %s N=%d\n', city, NUE);
        continue
    end
    T3 = readtable(fullfile(q(1).folder, q(1).name), 'Delimiter', ',', ...
                   'VariableNamingRule', 'preserve');
    T3 = T3(T3.SINR_target_dB == TARGET, :);
    layers = unique(T3.height_m);
    ue = unique(T3.ue_id);
    nU = numel(ue);
    nL = numel(layers);
    Pd = nan(nU, nL);
    Pc = nan(nU, nL);
    for li = 1:nL
        rows = T3(T3.height_m == layers(li), :);
        [~, ord] = ismember(rows.ue_id, ue);
        pw = rows.SelectedDiscretePower_dBm;
        pw(rows.FeasibleWithinActionSet == 0) = CEILING_dBm;
        Pd(ord, li) = pw;
        Pc(ord, li) = rows.ContinuousRequiredPower_dBm;
    end
    first = T3(T3.height_m == layers(1), :);
    [~, ord] = ismember(first.ue_id, ue);
    lat = nan(nU, 1); lon = nan(nU, 1);
    lat(ord) = first.lat;
    lon(ord) = first.lon;
    lat0 = min(lat); lat1 = max(lat);
    lon0 = min(lon); lon1 = max(lon);
    ux = (lon - lon0) / max(lon1 - lon0, eps) * (g.Nx - 1) * g.dx;
    uy = (lat - lat0) / max(lat1 - lat0, eps) * (g.Ny - 1) * g.dy;
    px = (0:(g.Nx - 1)) * g.dx;
    NNu = zeros(g.Ny, g.Nx);
    for gy = 1:g.Ny
        yy = (gy - 1) * g.dy;
        D = (px.' - ux.').^2 + (yy - uy.').^2;
        [~, imin] = min(D, [], 2);
        NNu(gy, :) = imin.';
    end
    ATT.(city) = struct('Pd', Pd, 'Pc', Pc, 'layers', layers, 'NNu', NNu);
    fin = Pc(isfinite(Pc));
    fprintf('  %-10s continuous finite %.3f, above 40 dBm %.3f, discrete infeasible %.3f\n', ...
            city, numel(fin) / numel(Pc), mean(fin > CEILING_dBm), ...
            mean(Pd(:) == CEILING_dBm));
end

%% 7. walk the routes
nRule = 3;
cost = nan(nR, nRule);
lenT = nan(nR, 1);
minST = nan(nR, 1);
used = false(nR, 1);
nCapWay = 0;
nWay = 0;
nInfWay = 0;

for ri = 1:nR
    caseId = caseOf{ri};
    if ~isfield(C, caseId) || ~any(strcmp(methods, methOf{ri}))
        continue
    end
    cd_ = C.(caseId);
    g = GRID.(cd_.city);
    A = ATT.(cd_.city);
    if RP.have
        kk = sprintf('%s|%d|%s|%d', caseId, pairOf(ri), methOf{ri}, repOf(ri));
        if isKey(RP.map, kk)
            loc = RP.map(kk);
            lenT(ri) = RP.L(loc);
            minST(ri) = RP.minS(loc);
        end
    end
    try
        S2 = load(fullfile(rf(ri).folder, rf(ri).name));
    catch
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
    if sum(ds) <= 0
        continue
    end
    lin = sub2ind([g.Ny g.Nx], iy, ix);
    u = A.NNu(lin);
    [~, lay] = min(abs(A.layers(:) - zm.'), [], 1);
    li = sub2ind(size(A.Pd), u, lay(:));
    pd = A.Pd(li);
    pc = A.Pc(li);
    pd(isnan(pd)) = CEILING_dBm;

    nWay = nWay + numel(ds);
    nCapWay = nCapWay + sum(pc(1:end-1) > CEILING_dBm | ~isfinite(pc(1:end-1)));
    nInfWay = nInfWay + sum(pd(1:end-1) == CEILING_dBm);

    pcu = min(pc, CEILING_dBm);
    pcu(~isfinite(pcu)) = CEILING_dBm;
    pcr = pc;
    pcr(~isfinite(pcr)) = CEILING_dBm;
    pcr = min(pcr, 120);

    cost(ri, 1) = sum(pd(1:end-1) .* ds);
    cost(ri, 2) = sum(pcu(1:end-1) .* ds);
    cost(ri, 3) = sum(pcr(1:end-1) .* ds);
    used(ri) = true;
end

ok = used & ~isnan(lenT) & lenT > 100 & ~isnan(minST);
fprintf('\nwaypoints %d, discrete charged at the ceiling %.3f, continuous above 40 dBm %.3f\n', ...
        nWay, nInfWay / max(nWay, 1), nCapWay / max(nWay, 1));
fprintf('routes used %d, population %d\n', sum(used), sum(ok));

%% 8. the three rules
labs = {'discrete + 40 dBm ceiling', 'continuous, clipped at 40', 'continuous, unclipped'};
fprintf('\n=== cost per metre and correlation with MinSINR_dB, n = %d ===\n', sum(ok));
fprintf('  %-30s %10s %10s %9s\n', 'rule', 'median', 'r', 'mean');
for r = 1:nRule
    perM = cost(ok, r) ./ lenT(ok);
    fprintf('  %-30s %10.1f %+10.3f %9.1f\n', labs{r}, median(perM), ...
            pearson_(perM, minST(ok)), mean(perM));
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));

%% helpers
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
