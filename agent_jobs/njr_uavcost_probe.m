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

%% 2. what the 6G results tree holds
r6 = fullfile(dataRoot, 'Dataset', '6G', 'Results');
if exist(r6, 'dir') == 7
    e = dir(r6);
    e = e([e.isdir]);
    fprintf('6G/Results subdirs:\n');
    for i = 1:numel(e)
        if strcmp(e(i).name, '.') || strcmp(e(i).name, '..')
            continue
        end
        fprintf('  %s\n', e(i).name);
    end
else
    fprintf('no Dataset/6G/Results\n');
end

%% 3. the cache itself
cc = dir(fullfile(dataRoot, '**', '*ChannelCache*'));
fprintf('\nChannelCache hits: %d\n', numel(cc));
dirs = cc([cc.isdir]);
files = cc(~[cc.isdir]);
for i = 1:min(6, numel(dirs))
    fprintf('  dir  %s\n', fullfile(dirs(i).folder, dirs(i).name));
end
for i = 1:min(10, numel(files))
    fprintf('  file %-60s %8.2f MB\n', files(i).name, files(i).bytes / 1e6);
end
if numel(files) > 10
    fprintf('  ... %d more files\n', numel(files) - 10);
end

%% 4. inside one cache file
if ~isempty(files)
    [~, ord] = sort([files.bytes]);
    pick = files(ord(1));
    p = fullfile(pick.folder, pick.name);
    fprintf('\nsmallest cache file: %s (%.2f MB)\n', p, pick.bytes / 1e6);
    try
        w = whos('-file', p);
        fprintf('  %d variables\n', numel(w));
        for j = 1:min(20, numel(w))
            fprintf('    %-24s %-10s %s\n', w(j).name, w(j).class, mat2str(w(j).size));
        end
    catch ME
        fprintf('  whos failed: %s\n', ME.message);
    end
    if pick.bytes < 60e6
        try
            S = load(p);
            fn = fieldnames(S);
            fprintf('  loaded, top-level fields:\n');
            for j = 1:numel(fn)
                v = S.(fn{j});
                if isstruct(v)
                    fprintf('    %-20s struct %s, fields: %s\n', fn{j}, ...
                            mat2str(size(v)), strjoin(fieldnames(v).', ', '));
                elseif isnumeric(v)
                    fprintf('    %-20s %-10s %s\n', fn{j}, class(v), mat2str(size(v)));
                elseif iscell(v)
                    fprintf('    %-20s cell %s\n', fn{j}, mat2str(size(v)));
                elseif ischar(v)
                    fprintf('    %-20s char "%s"\n', fn{j}, v);
                elseif isstring(v)
                    fprintf('    %-20s string %s, first "%s"\n', fn{j}, ...
                            mat2str(size(v)), v(1));
                else
                    fprintf('    %-20s %s\n', fn{j}, class(v));
                end
            end
        catch ME
            fprintf('  load failed: %s\n', ME.message);
        end
    else
        fprintf('  too large to load here\n');
    end
end

%% 5. what is in downloads
fprintf('\ndownloads:\n');
z = dir(fullfile(dl, '*.zip'));
for i = 1:numel(z)
    fprintf('  %-58s %8.1f MB\n', z(i).name, z(i).bytes / 1e6);
end
if isempty(z)
    fprintf('  empty\n');
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));
