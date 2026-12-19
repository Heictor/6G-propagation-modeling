%% njr_uavcost_axes.m
% Which axis is which in the deposited SINR volume.
%
% Section 3.2 of the manuscript says the routing case stores the field
% indexed (z, x, y) while the radio record stores it (y, x, z). The first
% run of this job printed the radio volume: volField is [Ny Nx Nz] with
% xVec [1 Nx], yVec [1 Ny] and zRefined [1 Nz], so the radio record is
% (y, x, z) as the text says, and the case volume has the same shape.
%
% This run settles the routing side from the deposit's own numbers: the
% Fig. 6 route CSVs carry ix, iy, iz, x_m, y_m, z_m and the field value
% SINR_dB at each waypoint. Whichever index order reproduces that column is
% the order the case field is stored in.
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
nrm3 = @(s) nrm(regexprep(char(string(s)), '\d+dB', ''));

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

fprintf('=== njr_uavcost_axes (v3) ===\n');

%% 1. the case volumes that exist
cf = dir(fullfile(dataRoot, 'Dataset', 'KBS', 'Cases', '*.mat'));
fprintf('\n--- case files: %d ---\n', numel(cf));
C = struct();
cname = {};
for i = 1:numel(cf)
    [~, base] = fileparts(cf(i).name);
    S = load(fullfile(cf(i).folder, cf(i).name));
    if ~isfield(S, 'caseData')
        fprintf('  %-36s no caseData (%s)\n', base, strjoin(fieldnames(S).', ', '));
        continue
    end
    cd_ = S.caseData;
    fnl = fieldnames(cd_);
    % the volume field: sinrField where it exists, else the first 3-D numeric field
    vf = '';
    cand = {};
    for k = 1:numel(fnl)
        w = cd_.(fnl{k});
        if isnumeric(w) && ndims(w) == 3
            cand{end+1} = fnl{k}; %#ok<SAGROW>
        end
    end
    if isfield(cd_, 'sinrField')
        vf = 'sinrField';
    elseif ~isempty(cand)
        vf = cand{1};
    end
    if isempty(vf)
        fprintf('  %-36s no 3-D field (%s)\n', base, strjoin(fnl.', ', '));
        continue
    end
    vol = double(cd_.(vf));
    sp = double(cd_.spacing_m(:).');
    fprintf('  %-36s %-14s spacing %-12s field %s\n', base, mat2str(size(vol)), ...
            mat2str(sp), vf);
    C.(base) = struct('vol', vol, 'sp', sp);
    cname{end+1} = base; %#ok<SAGROW>
end
fprintf('case volumes with a 3-D field: %d of %d\n', numel(cname), numel(cf));

% does the case volume carry its own axis vectors?
S0 = load(fullfile(cf(1).folder, cf(1).name));
cd0 = S0.caseData;
fn = fieldnames(cd0);
fprintf('\nfields of %s\n', cf(1).name);
for i = 1:numel(fn)
    v = cd0.(fn{i});
    if isnumeric(v) || islogical(v)
        fprintf('  %-22s %-7s %s\n', fn{i}, class(v), mat2str(size(v)));
    elseif ischar(v) || isstring(v)
        fprintf('  %-22s char    %s\n', fn{i}, char(string(v)));
    else
        fprintf('  %-22s %-7s\n', fn{i}, class(v));
    end
end

%% 2. the Fig. 6 route CSVs: field value per waypoint
q = dir(fullfile(dataRoot, '**', '*__Pair__*.csv'));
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
    k3 = nrm3(caseStr);
    hit = '';
    for i = 1:numel(cname)
        if strcmp(nrm(cname{i}), nrm(caseStr))
            hit = cname{i};
            break
        end
    end
    if isempty(hit)
        for i = 1:numel(cname)
            if strcmp(nrm3(cname{i}), k3)
                hit = cname{i};
                break
            end
        end
    end
    if isempty(hit)
        fprintf('  %s: no case field for %s\n', q(fi).name, caseStr);
        continue
    end
    cd_ = C.(hit);
    vol = cd_.vol;
    sz = size(vol);
    sp = cd_.sp;

    ix = double(T.ix); iy = double(T.iy); iz = double(T.iz);
    ref = double(T.SINR_dB);
    xm = double(T.x_m); ym = double(T.y_m); zm = double(T.z_m);
    % the coordinate columns against the index columns
    ex = max(abs(xm - (ix - 1) * sp(1)));
    ey = max(abs(ym - (iy - 1) * sp(2)));
    ez = max(abs(zm - (iz - 1) * sp(3)));

    fprintf('\n%s  (case field %s, n %d)\n', q(fi).name, hit, numel(ix));
    fprintf('  coordinate columns vs index columns: max |x-(ix-1)*%.0f| %.2g, |y-(iy-1)*%.0f| %.2g, |z-(iz-1)*%.0f| %.2g\n', ...
            sp(1), ex, sp(2), ey, sp(3), ez);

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
            vA = vol(iy(r0), ix(r0), iz(r0));
            vB = vol(ix(r0), iy(r0), iz(r0));
            fprintf('    ix %d iy %d iz %d  x %g y %g z %g  SINR_dB %.4f  field(y,x,z) %.4f  field(x,y,z) %.4f\n', ...
                    ix(r0), iy(r0), iz(r0), xm(r0), ym(r0), zm(r0), ref(r0), vA, vB);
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
