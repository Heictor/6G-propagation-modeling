%% njr_kbs_benchmark.m
% Inspect the six-algorithm benchmark archive.
%
% The routing deposit holds a KBS_MultiAlgorithm_Benchmark archive that was
% never downloaded. It is the likely home of the 1,080 per-pair route
% checkpoints, each carrying the route as a 3 x N voxel array. This job
% extracts it into the job output folder and reports the structure and one
% sample file's exact format, so the analysis can be written against facts.
%
% Read-only with respect to the deposits: nothing is written outside
% NJR_OUT_DIR.

clc;
t0 = tic;

outDir = getenv('NJR_OUT_DIR');
if isempty(outDir)
    fprintf('no NJR_OUT_DIR; nothing to do\n');
    return
end
workRoot = fileparts(fileparts(outDir));
dl = fullfile(workRoot, 'downloads');

fprintf('=== njr_kbs_benchmark ===\n');
fprintf('downloads %s\n', dl);

%% the data dictionary, which names every variable in the deposit
fprintf('\n--- DATA_DICTIONARY.csv ---\n');
dd = fullfile(dl, 'DATA_DICTIONARY.csv');
if exist(dd, 'file') == 2
    try
        txt = fileread(dd);
        lines = regexp(txt, '\r\n|\n|\r', 'split');
        nshow = min(numel(lines), 55);
        for i = 1:nshow
            fprintf('  %s\n', lines{i});
        end
        if numel(lines) > nshow
            fprintf('  ... %d more lines\n', numel(lines) - nshow);
        end
    catch ME
        fprintf('  read failed: %s\n', ME.message);
    end
else
    fprintf('  not present in downloads\n');
end

%% locate the archive
z = dir(fullfile(dl, 'KBS_MultiAlgorithm_Benchmark*.zip'));
if isempty(z)
    fprintf('ARCHIVE NOT FOUND in downloads\n');
    fprintf('  present: ');
    all = dir(fullfile(dl, '*.zip'));
    for i = 1:numel(all)
        fprintf('%s ', all(i).name);
    end
    fprintf('\n');
    return
end
zp = fullfile(dl, z(1).name);
fprintf('archive   %s (%.1f MB)\n', z(1).name, z(1).bytes / 1e6);

%% extract
ext = fullfile(outDir, 'bench');
if exist(ext, 'dir') ~= 7
    mkdir(ext);
end
try
    unzip(zp, ext);
catch ME
    fprintf('unzip failed: %s\n', ME.message);
    return
end

%% structure
fprintf('\n--- structure ---\n');
top = dir(ext);
n = 0;
for i = 1:numel(top)
    if top(i).isdir && ~strncmp(top(i).name, '.', 1)
        sub = dir(fullfile(ext, top(i).name));
        nsub = sum(~[sub.isdir]);
        fprintf('  %s/  (%d files)\n', top(i).name, nsub);
        n = n + 1;
        if n >= 12
            break
        end
    end
end
if n == 0
    fprintf('  no subdirectories\n');
end

%% file census
fprintf('\n--- file census ---\n');
all = dir(fullfile(ext, '**', '*.*'));
exts = {};
for i = 1:numel(all)
    [~, ~, e] = fileparts(all(i).name);
    exts{end+1} = lower(e); %#ok<SAGROW>
end
u = unique(exts);
for i = 1:numel(u)
    fprintf('  %-8s %d\n', u{i}, sum(strcmp(exts, u{i})));
end

%% method names present
fprintf('\n--- method tokens in filenames ---\n');
toks = {'Dijkstra', 'Geometric', 'Hard_SINR', 'Hard-SINR', 'Weighted', 'PSO', 'SWA', 'SW_A', 'SW-A'};
for i = 1:numel(toks)
    c = 0;
    for j = 1:numel(all)
        if contains(all(j).name, toks{i}, 'IgnoreCase', true)
            c = c + 1;
        end
    end
    if c > 0
        fprintf('  %-12s %d\n', toks{i}, c);
    end
end

%% one sample per extension
fprintf('\n--- sample files ---\n');
for i = 1:numel(u)
    idx = find(strcmp(exts, u{i}), 1);
    if isempty(idx)
        continue
    end
    f = fullfile(all(idx).folder, all(idx).name);
    fprintf('  %s\n', all(idx).name);
    if strcmp(u{i}, '.mat')
        try
            s = whos('-file', f);
            for j = 1:min(numel(s), 8)
                fprintf('     %-18s %-9s %s\n', s(j).name, s(j).class, mat2str(s(j).size));
            end
        catch ME
            fprintf('     whos failed: %s\n', ME.message);
        end
    elseif strcmp(u{i}, '.csv')
        try
            fid = fopen(f, 'r');
            hdr = fgetl(fid);
            r1 = fgetl(fid);
            fclose(fid);
            fprintf('     hdr %s\n', hdr(1:min(numel(hdr), 200)));
            fprintf('     r1  %s\n', r1(1:min(numel(r1), 200)));
        catch ME
            fprintf('     read failed: %s\n', ME.message);
        end
    end
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));
