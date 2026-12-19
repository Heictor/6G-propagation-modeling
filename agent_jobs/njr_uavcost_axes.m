%% njr_uavcost_axes.m
% Which axis is which in the deposited SINR volume.
%
% Section 3.2 of the manuscript says the routing case stores the field
% indexed (z, x, y) while the radio record stores it (y, x, z). The radio
% volume carries its own axis vectors, so the order can be read off the
% deposit: volField is [Ny Nx Nz] with xVec [1 Nx], yVec [1 Ny] and
% zRefined [1 Nz].
%
% This run tests the routing side against the same evidence: the Fig. 6
% route CSVs carry ix, iy, iz, x_m, y_m, z_m and the field value SINR_dB at
% each waypoint. Each waypoint is checked against the volume's own axis
% vectors, then the field value is recomputed under all six index orders.
% The order that reproduces SINR_dB is the order the volume is stored in.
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

nrm = @(s) lower(regexprep(char(string(s)), '[^a-zA-Z0-9]', ''));

outDir = getenv('NJR_OUT_DIR');
if isempty(outDir)
    fprintf('no NJR_OUT_DIR\n');
    return
end
workRoot = fileparts(fileparts(outDir));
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

fprintf('=== njr_uavcost_axes (v5) ===\n');

%% 1. what each case file carries
cf = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', '*.mat'));
fprintf('\n--- case files: %d ---\n', numel(cf));
for i = 1:numel(cf)
    try
        S = load(fullfile(cf(i).folder, cf(i).name));
        if isfield(S, 'caseData')
            f2 = fieldnames(S.caseData);
            fprintf('  %-36s %s\n', cf(i).name, strjoin(f2.', ', '));
        else
            fprintf('  %-36s (no caseData) %s\n', cf(i).name, strjoin(fieldnames(S).', ', '));
        end
    catch ME
        fprintf('  %-36s load failed: %s\n', cf(i).name, ME.message);
    end
end

%% 2. the radio volumes, with their axis vectors
vf = dir(fullfile(dataRoot, 'Dataset', '6G', 'Results', '**', '*volumeField.mat'));
fprintf('\n--- radio volumes: %d ---\n', numel(vf));
VOL = struct();
vkey = {};
for i = 1:numel(vf)
    try
        S = load(fullfile(vf(i).folder, vf(i).name));
        if ~isfield(S, 'volField')
            fprintf('  %s has no volField (%s)\n', vf(i).name, strjoin(fieldnames(S).', ', '));
            continue
        end
        % city is the folder two levels up, radio is in the file name
        p2 = fileparts(vf(i).folder);
        [~, n3] = fileparts(p2);
        radio = '';
        if ~isempty(strfind(lower(vf(i).name), 'b2hybrid')) %#ok<STREMP>
            radio = 'B2Hybrid';
        elseif ~isempty(regexpi(vf(i).name, 'b0'))
            radio = 'B0';
        end
        key = [nrm(n3) '|' nrm(radio)];
        xV = double(S.xVec(:)); yV = double(S.yVec(:)); zV = double(S.zRefined(:));
        sz = size(S.volField);
        fprintf('  %-30s volField %-14s xVec %d [%g..%g]  yVec %d [%g..%g]  zRefined %d [%g..%g]\n', ...
                vf(i).name, mat2str(sz), numel(xV), xV(1), xV(end), ...
                numel(yV), yV(1), yV(end), numel(zV), zV(1), zV(end));
        VOL.(strrep(key, '|', '_')) = struct('vol', double(S.volField), ...
            'xV', xV, 'yV', yV, 'zV', zV, 'sz', sz, 'key', key);
        vkey{end+1} = strrep(key, '|', '_'); %#ok<SAGROW>
    catch ME
        fprintf('  %s load failed: %s\n', vf(i).name, ME.message);
    end
end

%% 3. the Fig. 6 route CSVs against the volume's own axis vectors
q = dir(fullfile(dataRoot, '**', '*Pair*.csv'));
if isempty(q)
    q = dir(fullfile(dataRoot, '**', '*Pair*.CSV'));
end
fprintf('\n--- route csv files: %d ---\n', numel(q));

ORD = [2 1 3; 1 2 3; 3 1 2; 3 2 1; 2 3 1; 1 3 2];
LBL = {'(y,x,z)', '(x,y,z)', '(z,x,y)', '(z,y,x)', '(y,z,x)', '(x,z,y)'};
nO = size(ORD, 1);
bestCount = zeros(1, nO);
nFiles = 0;

for fi = 1:numel(q)
    f1 = fullfile(q(fi).folder, q(fi).name);
    try
        T = readtable(f1, 'Delimiter', ',', 'VariableNamingRule', 'preserve');
    catch ME
        fprintf('  read failed %s: %s\n', q(fi).name, ME.message);
        continue
    end
    need = {'ix', 'iy', 'iz', 'x_m', 'y_m', 'z_m', 'SINR_dB', 'Case'};
    if ~all(ismember(need, T.Properties.VariableNames))
        fprintf('  %s lacks one of the expected columns\n', q(fi).name);
        continue
    end
    caseStr = char(string(T.Case(1)));
    tok = strsplit(caseStr, '_');
    key = '';
    if numel(tok) >= 2
        key = [nrm(tok{1}) '|' nrm(tok{2})];
    end
    kk = strrep(key, '|', '_');
    if ~isfield(VOL, kk)
        fprintf('  %s: no radio volume for %s\n', q(fi).name, caseStr);
        continue
    end
    V = VOL.(kk);
    vol = V.vol; sz = V.sz;

    ix = double(T.ix); iy = double(T.iy); iz = double(T.iz);
    ref = double(T.SINR_dB);
    xm = double(T.x_m); ym = double(T.y_m); zm = double(T.z_m);
    okr = ix >= 1 & ix <= numel(V.xV) & iy >= 1 & iy <= numel(V.yV) & ...
          iz >= 1 & iz <= numel(V.zV);

    ex = max(abs(V.xV(ix(okr)) - xm(okr)));
    ey = max(abs(V.yV(iy(okr)) - ym(okr)));
    ez = max(abs(V.zV(iz(okr)) - zm(okr)));

    fprintf('\n%s  (volume %s, n %d)\n', q(fi).name, kk, numel(ix));
    fprintf('  axis vectors vs csv coordinates: max |xVec(ix)-x_m| %.3g, |yVec(iy)-y_m| %.3g, |zRefined(iz)-z_m| %.3g\n', ...
            ex, ey, ez);

    coord = {ix, iy, iz};
    bestLbl = ''; bestD = Inf;
    for o = 1:nO
        p = ORD(o, :);
        a = coord{p(1)}; b = coord{p(2)}; c = coord{p(3)};
        inb = a >= 1 & a <= sz(1) & b >= 1 & b <= sz(2) & c >= 1 & c <= sz(3);
        if ~all(inb)
            fprintf('  %-9s %d of %d waypoints out of bounds\n', LBL{o}, sum(~inb), numel(inb));
            continue
        end
        val = vol(sub2ind(sz, a, b, c));
        dmax = max(abs(val - ref));
        r = corr(val(:), ref(:));
        if dmax < bestD
            bestD = dmax; bestLbl = LBL{o};
        end
        fprintf('  %-9s max|diff| %9.4f  r %+0.5f\n', LBL{o}, dmax, r);
        if dmax < 0.01
            bestCount(o) = bestCount(o) + 1;
        end
    end
    nFiles = nFiles + 1;
    fprintf('  best %s (max|diff| %.4f)\n', bestLbl, bestD);
    if fi == 1
        fprintf('  first 3 waypoints:\n');
        for r0 = 1:min(3, numel(ix))
            fprintf('    ix %d iy %d iz %d  x %g y %g z %g  SINR_dB %.4f  vol(iy,ix,iz) %.4f  vol(ix,iy,iz) %.4f\n', ...
                    ix(r0), iy(r0), iz(r0), xm(r0), ym(r0), zm(r0), ref(r0), ...
                    vol(iy(r0), ix(r0), iz(r0)), vol(ix(r0), iy(r0), iz(r0)));
        end
    end
end

fprintf('\n--- tally over %d csv routes: order reproducing SINR_dB ---\n', nFiles);
for o = 1:nO
    fprintf('  %-9s %d of %d\n', LBL{o}, bestCount(o), nFiles);
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));

try
    diary off;
catch
end
