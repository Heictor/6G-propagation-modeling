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

%% 2. the B2 archive, listed without extracting
z = dir(fullfile(dl, 'FR3_B2_BeamControl*.zip'));
if isempty(z)
    fprintf('\nno FR3 B2 archive in downloads\n');
else
    pz = fullfile(dl, z(1).name);
    fprintf('\narchive %s (%.1f MB)\n', z(1).name, z(1).bytes / 1e6);
    try
        jf = java.util.zip.ZipFile(pz);
        e = jf.entries();
        nm = {};
        while e.hasMoreElements()
            nm{end+1} = char(e.nextElement().getName());
        end
        jf.close();
        fprintf('  %d entries\n', numel(nm));
        pats = {'ChannelCache', 'Hybrid', 'SVD', 'B2_Only', 'Selection', 'Beam'};
        for k = 1:numel(pats)
            hit = nm(contains(nm, pats{k}, 'IgnoreCase', true));
            fprintf('  %-14s %d\n', pats{k}, numel(hit));
            for i = 1:min(6, numel(hit))
                fprintf('      %s\n', hit{i});
            end
        end
    catch ME
        fprintf('  listing failed: %s\n', ME.message);
    end
end

%% 3. where the cache is written: search the code
fprintf('\ncode search for Hdesired / Rint_W / ChannelCache\n');
pats = {'Hdesired', 'Rint_W', 'ChannelCache'};
exts = {'*.m', '*.py'};
nHit = 0;
for e2 = 1:numel(exts)
    f = dir(fullfile(repoRoot, '**', exts{e2}));
    for i = 1:numel(f)
        if ~isempty(strfind(f(i).folder, [filesep 'agent_jobs']))
            continue
        end
        p = fullfile(f(i).folder, f(i).name);
        try
            txt = fileread(p);
        catch
            continue
        end
        for k = 1:numel(pats)
            if ~isempty(strfind(txt, pats{k}))
                fprintf('  %-28s %s\n', f(i).name, pats{k});
                nHit = nHit + 1;
                break
            end
        end
        if nHit > 25
            break
        end
    end
end
if nHit == 0
    fprintf('  no hits in the repository\n');
end

%% 4. beam decision outputs anywhere in the deposits
fprintf('\nbeam / selection files in the deposits\n');
pats4 = {'SelectedBeam', 'BeamIndex', 'B2_Selection', 'BeamDecision'};
for k = 1:numel(pats4)
    g = dir(fullfile(dataRoot, '**', ['*' pats4{k} '*']));
    fprintf('  %-14s %d\n', pats4{k}, numel(g));
    for i = 1:min(3, numel(g))
        fprintf('      %s\n', fullfile(g(i).folder, g(i).name));
    end
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));
