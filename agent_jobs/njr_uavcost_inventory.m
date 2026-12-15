%% njr_uavcost_inventory.m
% Read-only inventory for the UAV-corridor network-cost study.
%
% Why this exists
%   The mapping-sensitivity experiment needs the case SINR field, the user
%   drop coordinates, the B1 minimum-power table and the per-pair route
%   geometry. Their variable and column names must come from the files, not
%   from a proposal document. This job reports them and changes nothing.
%
% How to run
%   Save this file into  C:\Users\Heictor\.notion-job-runner\work\
%   then queue a matlab_batch job with script = njr_uavcost_inventory.m,
%   no args, timeout 900 s.
%
% Optional overrides
%   NJR_REPO_ROOT   repo to scan (default D:\Documets\GitHub\6G-propagation-modeling)
%   NJR_OUT_DIR     set by the runner; the report is written there
%
% Read-only: nothing is created outside NJR_OUT_DIR.

clc;
t0 = tic;

MAXPRINT = 25;

outDir   = getenv('NJR_OUT_DIR');
codeRoot = getenv('NJR_REPO_ROOT');
if isempty(codeRoot)
    codeRoot = 'D:\Documets\GitHub\6G-propagation-modeling';
end
if exist(codeRoot, 'dir') ~= 7
    codeRoot = '';
end

workRoot = '';
if ~isempty(outDir)
    workRoot = fileparts(fileparts(outDir));
    if exist(workRoot, 'dir') ~= 7
        workRoot = '';
    end
end

if ~isempty(outDir)
    try
        diary(fullfile(outDir, 'njr_uavcost_inventory.txt'));
        diary on;
    catch
    end
end

fprintf('=== njr_uavcost_inventory ===\n');
fprintf('code root   %s\n', codeRoot);
fprintf('work root   %s\n', workRoot);

if isempty(codeRoot) && isempty(workRoot)
    fprintf('FAIL: neither root exists, nothing to scan.\n');
    return
end

foundCases  = false;
foundPower  = false;
foundRoutes = false;

%% A. analysis scripts in the repo
fprintf('\n--- A. .m files matching the cost study ---\n');
kwA = {'cost','planner','price','corridor','uav','pair','saving','supp'};
if ~isempty(codeRoot)
    fA = dir(fullfile(codeRoot, '**', '*.m'));
    keep = false(1, numel(fA));
    for i = 1:numel(fA)
        low = lower(fA(i).name);
        for k = 1:numel(kwA)
            if contains(low, kwA{k})
                keep(i) = true;
                break
            end
        end
    end
    fA = fA(keep);
    fprintf('  %d matched\n', numel(fA));
    for i = 1:min(numel(fA), MAXPRINT)
        fprintf('  %s\n', fullfile(fA(i).folder, fA(i).name));
    end
    if numel(fA) > MAXPRINT
        fprintf('  ... %d more\n', numel(fA) - MAXPRINT);
    end
else
    fprintf('  skipped, no code root\n');
end

%% B. per-pair route outputs
fprintf('\n--- B. route / pair outputs ---\n');
kwB = {'route','pair','plan','saving','supp'};
extB = {'.csv', '.mat'};
listB = {};
for r = 1:2
    if r == 1
        root = codeRoot;
    else
        root = workRoot;
    end
    if isempty(root)
        continue
    end
    for e = 1:numel(extB)
        f = dir(fullfile(root, '**', ['*' extB{e}]));
        for i = 1:numel(f)
            low = lower(f(i).name);
            for k = 1:numel(kwB)
                if contains(low, kwB{k})
                    listB{end+1} = fullfile(f(i).folder, f(i).name); %#ok<SAGROW>
                    break
                end
            end
        end
    end
end
listB = unique(listB);
fprintf('  %d matched\n', numel(listB));
for i = 1:min(numel(listB), MAXPRINT)
    fprintf('  %s\n', listB{i});
end
if numel(listB) > MAXPRINT
    fprintf('  ... %d more\n', numel(listB) - MAXPRINT);
end
if ~isempty(listB)
    foundRoutes = true;
end

%% C. D2 case .mat variable names
fprintf('\n--- C. D2 case .mat contents ---\n');
caseList = {};
for r = 1:2
    if r == 1
        root = workRoot;
    else
        root = codeRoot;
    end
    if isempty(root)
        continue
    end
    f = dir(fullfile(root, '**', '*.mat'));
    for i = 1:numel(f)
        p = fullfile(f(i).folder, f(i).name);
        if contains(lower(p), 'case')
            caseList{end+1} = p; %#ok<SAGROW>
        end
    end
end
caseList = unique(caseList);
if isempty(caseList)
    fprintf('  no case .mat found\n');
else
    fprintf('  %d candidate case files\n', numel(caseList));
    for i = 1:min(numel(caseList), 3)
        fprintf('  file %s\n', caseList{i});
        try
            s = whos('-file', caseList{i});
            for j = 1:numel(s)
                fprintf('    %-22s %-10s %s\n', s(j).name, s(j).class, mat2str(s(j).size));
            end
            foundCases = true;
        catch ME
            fprintf('    whos failed: %s\n', ME.message);
        end
    end
end

%% D. B1 power table columns
fprintf('\n--- D. B1 power table header ---\n');
pList = {};
for r = 1:2
    if r == 1
        root = workRoot;
    else
        root = codeRoot;
    end
    if isempty(root)
        continue
    end
    f = dir(fullfile(root, '**', 'B1_MinimumPower_*.csv'));
    for i = 1:numel(f)
        pList{end+1} = fullfile(f(i).folder, f(i).name); %#ok<SAGROW>
    end
end
pList = unique(pList);
if isempty(pList)
    fprintf('  no B1_MinimumPower_*.csv found\n');
else
    fprintf('  %d files, showing %d\n', numel(pList), min(3, numel(pList)));
    for i = 1:min(3, numel(pList))
        fprintf('  file %s\n', pList{i});
        try
            fid = fopen(pList{i}, 'r');
            hdr = fgetl(fid);
            fclose(fid);
            fprintf('    header %s\n', hdr);
            foundPower = true;
        catch ME
            fprintf('    header read failed: %s\n', ME.message);
        end
    end
end

%% E. archives on disk
fprintf('\n--- E. archives in work\downloads ---\n');
if isempty(workRoot)
    fprintf('  skipped, no work root\n');
else
    z = dir(fullfile(workRoot, 'downloads', '*.zip'));
    fprintf('  %d zip(s)\n', numel(z));
    for i = 1:min(numel(z), MAXPRINT)
        fprintf('  %-52s %8.1f MB\n', z(i).name, z(i).bytes / 1e6);
    end
end

%% F. verdict
fprintf('\n--- F. what the sensitivity experiment needs ---\n');
if foundCases
    sCases = 'found';
else
    sCases = 'MISSING';
end
if foundPower
    sPower = 'found';
else
    sPower = 'MISSING';
end
if foundRoutes
    sRoutes = 'found';
else
    sRoutes = 'MISSING';
end
fprintf('  case field variables   %s\n', sCases);
fprintf('  B1 power table         %s\n', sPower);
fprintf('  per-pair route data    %s\n', sRoutes);
fprintf('  elapsed %.1f s\n', toc(t0));

try
    diary off;
catch
end
