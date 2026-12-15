%% njr_uavcost_locate.m
% Third pass: find the CN network-cost outputs inside the repo, because the
% deposited route archive on disk holds only the KBS Figure 6 campaign
% (Hard_SINR_A_, LCB_A_, SSWO_FR) and not the six planners the manuscript
% analyses.
%
% Prints the Results tree two levels deep and any file whose name suggests
% cost, pair, plan, saving or route, with sizes. Read-only.

clc;
t0 = tic;

codeRoot = getenv('NJR_REPO_ROOT');
if isempty(codeRoot)
    codeRoot = 'D:\Documets\GitHub\6G-propagation-modeling';
end
fprintf('=== njr_uavcost_locate ===\n');
fprintf('code root %s\n', codeRoot);

MAXD = 40;
MAXF = 24;

%% Results, depth 1
res = fullfile(codeRoot, 'Results');
fprintf('\n--- Results depth 1 ---\n');
if exist(res, 'dir') ~= 7
    fprintf('  no Results directory\n');
else
    d1 = dir(res);
    n = 0;
    for i = 1:numel(d1)
        if d1(i).isdir && ~strncmp(d1(i).name, '.', 1) && n < MAXD
            fprintf('  %s\n', d1(i).name);
            n = n + 1;
        end
    end
    fprintf('  (%d subdirectories)\n', n);
end

%% Results, depth 2
fprintf('\n--- Results depth 2 ---\n');
if exist(res, 'dir') == 7
    d2 = dir(fullfile(res, '*', '*'));
    n = 0;
    for i = 1:numel(d2)
        if d2(i).isdir && n < MAXD
            fprintf('  %s\n', fullfile(d2(i).folder, d2(i).name));
            n = n + 1;
        end
    end
    if n == 0
        fprintf('  none\n');
    end
end

%% keyword files under Results and Dataset
fprintf('\n--- files matching cost / pair / plan / saving / route ---\n');
kw = {'cost', 'pair', 'plan', 'saving', 'route', 'supp'};
ext = {'.csv', '.mat'};
hits = {};
sizes = [];
for r = 1:2
    if r == 1
        root = res;
    else
        root = fullfile(codeRoot, 'Dataset');
    end
    if exist(root, 'dir') ~= 7
        continue
    end
    for e = 1:numel(ext)
        f = dir(fullfile(root, '**', ['*' ext{e}]));
        for i = 1:numel(f)
            low = lower(f(i).name);
            for k = 1:numel(kw)
                if contains(low, kw{k})
                    hits{end+1} = fullfile(f(i).folder, f(i).name); %#ok<SAGROW>
                    sizes(end+1) = f(i).bytes; %#ok<SAGROW>
                    break
                end
            end
        end
    end
end
fprintf('  %d matched\n', numel(hits));
for i = 1:min(numel(hits), MAXF)
    fprintf('  %8.1f KB  %s\n', sizes(i) / 1024, hits{i});
end
if numel(hits) > MAXF
    fprintf('  ... %d more\n', numel(hits) - MAXF);
end

%% header of the most pair-like csv
fprintf('\n--- header of a pair-level csv, if any ---\n');
shown = false;
for i = 1:numel(hits)
    [~, nm, ex] = fileparts(hits(i));
    low = lower(nm);
    if strcmpi(ex, '.csv') && (contains(low, 'pair') || contains(low, 'cost'))
        try
            fid = fopen(hits{i}, 'r');
            hdr = fgetl(fid);
            fclose(fid);
            fprintf('  %s\n', hits{i});
            fprintf('  %s\n', hdr(1:min(numel(hdr), 400)));
            shown = true;
        catch ME
            fprintf('  read failed: %s\n', ME.message);
        end
        break
    end
end
if ~shown
    fprintf('  none found\n');
end

fprintf('\n--- elapsed %.1f s ---\n', toc(t0));
