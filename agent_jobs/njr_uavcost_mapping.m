%% njr_uavcost_mapping_csv.m
% Variant of njr_uavcost_mapping: take route length and minimum SINR from the
% deposited per-route metrics (KBS_Benchmark_Report.mat, routeRows) instead of
% recomputing them from voxel spacing and the case field.
%
% The point is to isolate one difference at a time. The first run reproduced
% the paper's mapping distance but gave r = -0.465 against its -0.63, on 880
% routes of at least 100 m against its 846. Either the route length or the
% minimum-SINR definition differs. This job reports the 2 x 2 of the two
% definitions so the gap can be attributed rather than guessed.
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
            fprintf('--- REPO UPDATED BY THIS JOB --- this process is on the previous copy; re-queue the job ---\n');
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
fprintf('=== njr_uavcost_mapping_csv ===\n');

%% 1. extract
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

%% 3. the deposited per-route metrics
RP = struct('have', false);
rp = dir(fullfile(ext, '**', 'KBS_Benchmark_Report.mat'));
if isempty(rp)
    fprintf('no KBS_Benchmark_Report.mat found\n');
else
    R = load(fullfile(rp(1).folder, rp(1).name));
    fn = fieldnames(R);
    fprintf('report fields: %s\n', strjoin(fn.', ', '));
    if isfield(R, 'routeRows') && istable(R.routeRows)
        T = R.routeRows;
        vn = T.Properties.VariableNames;
        fprintf('routeRows %d rows x %d cols\n', height(T), width(T));
        fprintf('routeRows vars: %s\n', strjoin(vn, ', '));
        k = min(3, height(T));
        disp(T(1:k, 1:min(10, width(T))));
        need = {'CaseID', 'PairID', 'Method', 'Replicate', 'Length_m', 'MinSINR_dB'};
        if all(ismember(need, vn))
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
            RP.p05 = double(T.P05SINR_dB);
            RP.meanS = double(T.MeanSINR_dB);
            fprintf('report rows at %d dB: %d, of which Length_m > 100: %d\n', ...
                    TARGET, height(T), sum(T.Length_m > 100));
        else
            fprintf('report lacks one of the expected columns\n');
        end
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
fprintf('route files: %d\n', nR);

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
nM = numel(methods);
fprintf('cases %d, methods %d: %s\n', numel(unique(caseOf)), nM, strjoin(methods.', ', '));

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

%% 6. attribution tables
cities = fieldnames(GRID);
ATT = struct();
for ci = 1:numel(cities)
    city = cities{ci};
    g = GRID.(city);
    for ni = 1:numel(NS)
        nUE = NS(ni);
        q = dir(fullfile(dataRoot, '**', sprintf('B1_MinimumPower_%s_%d.csv', city, nUE)));
        if isempty(q)
            fprintf('  MISSING power table %s N=%d\n', city, nUE);
            continue
        end
        T3 = readtable(fullfile(q(1).folder, q(1).name), 'Delimiter', ',', ...
                       'VariableNamingRule', 'preserve');
        T3 = T3(T3.SINR_target_dB == TARGET, :);
        layers = unique(T3.height_m);
        ue = unique(T3.ue_id);
        nU = numel(ue);
        nL = numel(layers);
        P = nan(nU, nL);
        for li = 1:nL
            rows = T3(T3.height_m == layers(li), :);
            [~, ord] = ismember(rows.ue_id, ue);
            pw = rows.SelectedDiscretePower_dBm;
            pw(rows.FeasibleWithinActionSet == 0) = CEILING_dBm;
            P(ord, li) = pw;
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
    end
end

%% 7. walk the routes
costRaw = nan(nR, numel(CAPS), numel(NS));
lenVox = nan(nR, 1);
lenT = nan(nR, 1);
minSField = nan(nR, 1);
minST = nan(nR, 1);
p05T = nan(nR, 1);
meanST = nan(nR, 1);
used = false(nR, 1);
matched = false(nR, 1);

for ri = 1:nR
    caseId = caseOf{ri};
    if ~isfield(C, caseId)
        continue
    end
    if ~any(strcmp(methods, methOf{ri}))
        continue
    end
    if RP.have
        kk = sprintf('%s|%d|%s|%d', caseId, pairOf(ri), methOf{ri}, repOf(ri));
        if isKey(RP.map, kk)
            loc = RP.map(kk);
            lenT(ri) = RP.L(loc);
            minST(ri) = RP.minS(loc);
            p05T(ri) = RP.p05(loc);
            meanST(ri) = RP.meanS(loc);
            matched(ri) = true;
        end
    end
    cd_ = C.(caseId);
    g = GRID.(cd_.city);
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
    L = sum(ds);
    if L <= 0
        continue
    end
    lenVox(ri) = L;
    idx = sub2ind(size(cd_.sinr), iy, ix, iz);
    minSField(ri) = min(cd_.sinr(idx));

    for ni = 1:numel(NS)
        key = sprintf('n%d', NS(ni));
        if ~isfield(ATT.(cd_.city), key)
            continue
        end
        A = ATT.(cd_.city).(key);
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
        end
    end
    used(ri) = true;
end

fprintf('\nused %d routes, matched to the report %d\n', sum(used), sum(matched & used));
fprintf('length >= 100 m: voxel %d, report %d\n', ...
        sum(used & lenVox > 100), sum(used & lenT > 100));

%% 8. the 2 x 2 of definitions
lens = {lenVox, lenT};
labs = {'voxel length', 'report length'};
sins = {minSField, minST};
slabs = {'field min SINR', 'report min SINR'};
fprintf('\n=== correlation of cost per metre with minimum SINR ===\n');
fprintf('  (paper: -0.63 on 846 routes of at least 100 m, N=2000, no cap)\n');
for a = 1:2
    for b = 1:2
        Lv = lens{a};
        Sv = sins{b};
        ok = used & ~isnan(Lv) & Lv > 100 & ~isnan(Sv);
        if sum(ok) < 10
            fprintf('  %s + %s: only %d routes\n', labs{a}, slabs{b}, sum(ok));
            continue
        end
        fprintf('  %-14s + %-15s n = %4d\n', labs{a}, slabs{b}, sum(ok));
        for ni = 1:numel(NS)
            for ci2 = [1 4]
                perM = costRaw(ok, ci2, ni) ./ Lv(ok);
                fprintf('      N=%-5d cap=%-5s r = %+.3f\n', NS(ni), ...
                        num2str(CAPS(ci2)), pearson_(perM, Sv(ok)));
            end
        end
    end
end

fprintf('\n=== cost per metre against the report SINR columns, report length ===\n');
ok = used & ~isnan(lenT) & lenT > 100;
if sum(ok) > 10
    perM = costRaw(ok, 1, 1) ./ lenT(ok);
    fprintf('  n = %d\n', sum(ok));
    fprintf('    MinSINR_dB   r = %+.3f\n', pearson_(perM, minST(ok)));
    fprintf('    P05SINR_dB   r = %+.3f\n', pearson_(perM, p05T(ok)));
    fprintf('    MeanSINR_dB  r = %+.3f\n', pearson_(perM, meanST(ok)));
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
