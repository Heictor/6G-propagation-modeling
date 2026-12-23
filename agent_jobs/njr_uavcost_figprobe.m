%% njr_uavcost_figprobe.m
% Probe workstation assets for the network-side-cost paper figure set.
% Read-only. Prints paths, data dimensions and OSM tile access.

thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
if isempty(getenv('NJR_SELF_UPDATED')) && exist(fullfile(repoRoot, '.git'), 'dir') == 7
    try
        before = fileread(thisFile);
        [st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
        fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
        after = fileread(thisFile);
        if ~strcmp(before, after)
            fprintf('--- script changed on disk, re-running ---\n');
            setenv('NJR_SELF_UPDATED', '1');
            run(thisFile);
            return
        end
    catch ME
        fprintf('--- self-update skipped: %s ---\n', ME.message);
    end
end

fprintf('=== figprobe ===\n');
fprintf('repoRoot: %s\n', repoRoot);
v = ver('MATLAB'); fprintf('MATLAB %s\n', v.Version);
for t = ver.'
    fprintf('TB %s %s\n', t.Name, t.Version);
end

mapsDir = fullfile(repoRoot, 'Dataset', '6G', 'OpenStreetMaps');
fprintf('mapsDir exists %d: %s\n', isfolder(mapsDir), mapsDir);
if isfolder(mapsDir)
    d = dir(fullfile(mapsDir, '*'));
    for i = 1:numel(d)
        fprintf('  map %-24s %d\n', d(i).name, d(i).bytes);
    end
end

resDir = fullfile(repoRoot, 'Dataset', '6G', 'Results');
cities = {'Chicago', 'SaoPaulo', 'Tokyo'};
for ci = 1:numel(cities)
    for kind = {'Data', 'Figures'}
        p = fullfile(resDir, kind{1}, cities{ci}, '2000');
        if isfolder(p)
            d = dir(fullfile(p, '*'));
            fprintf('%s: %d entries\n', p, numel(d));
            for i = 1:min(numel(d), 40)
                fprintf('    %-52s %d\n', d(i).name, d(i).bytes);
            end
        else
            fprintf('MISSING %s\n', p);
        end
    end
end

% inspect the SINR_3D mat for Tokyo if present
f = fullfile(resDir, 'Data', 'Tokyo', '2000', 'SINR_3D_Tokyo_2000.mat');
if isfile(f)
    S = load(f);
    fprintf('Tokyo SINR mat fields: %s\n', strjoin(fieldnames(S).', ', '));
    if isfield(S, 'heights_m'), fprintf('heights_m: %s\n', mat2str(S.heights_m(:).', 5)); end
    if isfield(S, 'ueLocations'), fprintf('ueLocations %s\n', mat2str(size(S.ueLocations))); end
    if isfield(S, 'SINR_dB'), fprintf('SINR_dB %s\n', mat2str(size(S.SINR_dB))); end
end

% volumeField mat check
for ci = 1:numel(cities)
    f = fullfile(resDir, 'Data', cities{ci}, '2000', sprintf('SINR_3D_%s_2000_volumeField.mat', cities{ci}));
    if isfile(f)
        V = load(f);
        fprintf('volume %s fields %s size vol %s x %d y %d z %d iso %s\n', cities{ci}, ...
            strjoin(fieldnames(V).', ','), mat2str(size(V.volField)), numel(V.xVec), numel(V.yVec), numel(V.zRefined), mat2str(V.isoLevels(:).', 4));
    else
        fprintf('MISSING volume %s\n', f);
    end
end

% work downloads / deposits
work = 'C:\Users\Heictor\.notion-job-runner\work';
dl = dir(fullfile(work, 'downloads', '*.zip'));
fprintf('downloads: %d zips\n', numel(dl));
for i = 1:numel(dl)
    fprintf('  %-60s %d\n', dl(i).name, dl(i).bytes);
end
d = dir(fullfile(work, 'out', '**', 'deposits'));
for i = 1:min(numel(d), 10)
    fprintf('  deposits cand %s\n', fullfile(d(i).folder, d(i).name));
end
dep = dir(fullfile(work, 'deposits', '*'));
for i = 1:numel(dep)
    fprintf('  work/deposits %s\n', dep(i).name);
end

% OSM tile test
try
    tmp = fullfile(tempdir, 'osm_probe_0_0_0.png');
    opts = weboptions('Timeout', 25, 'UserAgent', 'Mozilla/5.0 (compatible; UNICAMP-research-figures/1.0)');
    websave(tmp, 'https://a.tile.openstreetmap.org/0/0/0.png', opts);
    I = imread(tmp);
    fprintf('tile read ok %s class %s\n', mat2str(size(I)), class(I));
catch ME
    fprintf('tile read FAILED: %s\n', ME.message);
end
fprintf('=== done ===\n');
