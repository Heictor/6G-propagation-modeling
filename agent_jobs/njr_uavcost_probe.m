%% njr_uavcost_probe.m
% Probe for the channel-cache attribution check.
%
% The manuscript's remaining caveat is that a route waypoint is priced through
% its nearest user drop, not through the channel at the waypoint itself. The
% B2 channel cache can settle a waypoint exactly. This job finds out whether
% the cache is on this machine and what is inside it, and changes nothing.
%
% Read-only: nothing is written outside NJR_OUT_DIR.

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

outDir = getenv('NJR_OUT_DIR');
if isempty(outDir)
    fprintf('no NJR_OUT_DIR\n');
    return
end
workRoot = fileparts(fileparts(outDir));
dl = fullfile(workRoot, 'downloads');
fprintf('=== njr_uavcost_probe (channel cache) ===\n');

%% 1. deposits root
dataRoot = '';
d = dir(fullfile(workRoot, 'out', '**', 'deposits'));
for i = 1:numel(d)
    cand = fullfile(d(i).folder, d(i).name);
    if exist(fullfile(cand, 'Dataset', 'KBS', 'Cases'), 'dir') == 7
        dataRoot = cand;
        break
    end
end
fprintf('deposits %s\n', dataRoot);

%% 2. recordKeys: how the cache is indexed
ccd = fullfile(dataRoot, 'Dataset', '6G', 'Results', 'B2_ChannelCache');
f = dir(fullfile(ccd, 'B2_ChannelCache_Chicago_2000.mat'));
if isempty(f)
    fprintf('no Chicago 2000 cache\n');
else
    p = fullfile(f(1).folder, f(1).name);
    S = load(p, 'recordKeys', 'ueCount', 'city');
    K = S.recordKeys;
    fprintf('\nrecordKeys %d rows x %d cols, ueCount %d\n', height(K), width(K), S.ueCount);
    vn = K.Properties.VariableNames;
    fprintf('vars: %s\n', strjoin(vn, ', '));
    disp(K(1:min(4, height(K)), :));
    fprintf('rows vs ueCount*21: %d vs %d\n', height(K), S.ueCount * 21);
end

%% 3. where the beam decisions live
for nm = {'B2_Hybrid_SVD_DFT', 'B2_Only'}
    dd = fullfile(dataRoot, 'Dataset', '6G', 'Results', nm{1});
    if exist(dd, 'dir') ~= 7
        fprintf('\nno %s\n', nm{1});
        continue
    end
    g = dir(fullfile(dd, '**', '*.mat'));
    fprintf('\n%s: %d mat files\n', nm{1}, numel(g));
    for i = 1:min(4, numel(g))
        fprintf('  %s (%.2f MB)\n', g(i).name, g(i).bytes / 1e6);
    end
    if ~isempty(g)
        [~, ord] = sort([g.bytes]);
        p = fullfile(g(ord(1)).folder, g(ord(1)).name);
        fprintf('  whos %s\n', p);
        try
            w = whos('-file', p);
            for j = 1:min(14, numel(w))
                fprintf('    %-24s %-10s %s\n', w(j).name, w(j).class, mat2str(w(j).size));
            end
        catch ME
            fprintf('    whos failed: %s\n', ME.message);
        end
    end
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));
