%% njr_uavcost_figprobe2.m
% Probe KBS case geometry and the B0 volume-field archive for figure rendering.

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

fprintf('=== figprobe2 ===\n');
work = 'C:\Users\Heictor\.notion-job-runner\work';
casesDir = fullfile(work, 'deposits', 'KBS_Cases_v1.0.0', 'Dataset', 'KBS', 'Cases');
fprintf('casesDir exists %d\n', isfolder(casesDir));
cities = {'Chicago', 'SaoPaulo', 'Tokyo'};
for ci = 1:numel(cities)
    d = dir(fullfile(casesDir, [cities{ci} '_B0*05dB*.mat']));
    fprintf('%s B0 5dB matches: %d\n', cities{ci}, numel(d));
    for i = 1:numel(d), fprintf('   %s %d\n', d(i).name, d(i).bytes); end
    if isempty(d)
        d2 = dir(fullfile(casesDir, [cities{ci} '_*.mat']));
        for i = 1:min(numel(d2), 12), fprintf('   any %s\n', d2(i).name); end
    end
end

for ci = 1:numel(cities)
    d = dir(fullfile(casesDir, [cities{ci} '_B0*05dB*.mat']));
    if isempty(d), continue; end
    S = load(fullfile(casesDir, d(1).name));
    fprintf('\ncase %s fields %s\n', d(1).name, strjoin(fieldnames(S).', ', '));
    if isfield(S, 'caseData')
        cd = S.caseData;
        fprintf('  caseData fields: %s\n', strjoin(fieldnames(cd).', ', '));
        if isfield(cd, 'obstacleMask')
            ob = cd.obstacleMask;
            fprintf('  obstacleMask %s class %s nnz %d\n', mat2str(size(ob)), class(ob), nnz(ob));
            if ndims(ob) == 3
                heights = squeeze(sum(any(ob, 1) | any(ob, 2), 1));
                fprintf('  obstacle voxel-count per z: min %d max %d\n', min(heights), max(heights));
                anyxy = any(ob, 3);
                fprintf('  footprint cells %d\n', nnz(anyxy));
                zocc = find(any(any(ob, 1), 2));
                fprintf('  z slices with obstacles: %d of %d (first %d last %d)\n', numel(zocc), size(ob,3), min(zocc), max(zocc));
            end
        end
        if isfield(cd, 'sinrField')
            sf = cd.sinrField;
            fprintf('  sinrField %s class %s min %.2f max %.2f\n', mat2str(size(sf)), class(sf), min(sf(:)), max(sf(:)));
        end
        if isfield(cd, 'spacing'), fprintf('  spacing %s\n', mat2str(cd.spacing)); end
        if isfield(cd, 'spacing_m'), fprintf('  spacing_m %s\n', mat2str(cd.spacing_m)); end
        fn = fieldnames(cd);
        for q = 1:numel(fn)
            v = cd.(fn{q});
            if isnumeric(v) && numel(v) <= 12
                fprintf('  %s = %s\n', fn{q}, mat2str(v, 5));
            end
        end
    end
end

% B0 zip: inspect member names and extract the 3 cities' 2000 files once
z = fullfile(work, 'downloads', 'FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip');
fprintf('\nB0 zip exists %d size %d\n', isfile(z), dir(z).bytes);
outRoot = fullfile(work, 'uavcost', 'fig_inputs');
if ~isfolder(outRoot), mkdir(outRoot); end
names = {};
try
    jz = java.util.zip.ZipFile(z);
    e = jz.entries();
    while e.hasMoreElements()
        names{end+1} = char(e.nextElement().getName()); %#ok<SAGROW>
    end
    jz.close();
catch ME
    fprintf('zip listing failed: %s\n', ME.message);
end
fprintf('zip members %d\n', numel(names));
for i = 1:numel(names)
    if contains(names{i}, '/2000/') && (endsWith(names{i}, '.mat') || endsWith(names{i}, '.csv'))
        fprintf('  %s\n', names{i});
    end
end
% extract the six needed mats
need = {};
for ci = 1:numel(cities)
    need{end+1} = sprintf('Dataset/6G/Results/Data/%s/2000/SINR_3D_%s_2000.mat', cities{ci}, cities{ci}); %#ok<SAGROW>
    need{end+1} = sprintf('Dataset/6G/Results/Data/%s/2000/SINR_3D_%s_2000_volumeField.mat', cities{ci}, cities{ci}); %#ok<SAGROW>
end
try
    jz = java.util.zip.ZipFile(z);
    for i = 1:numel(need)
        ent = jz.getEntry(need{i});
        if isempty(ent)
            fprintf('MISSING ENTRY %s\n', need{i});
            continue
        end
        dst = fullfile(outRoot, need{i});
        if ~isfolder(fileparts(dst)), mkdir(fileparts(dst)); end
        if isfile(dst) && dir(dst).bytes == ent.getSize()
            fprintf('cached %s\n', need{i});
        else
            in = jz.getInputStream(ent);
            out = java.io.FileOutputStream(dst);
            buf = zeros(1, 65536, 'int8');
            while true
                n = in.read(buf);
                if n < 0, break; end
                out.write(buf, 0, n);
            end
            out.close(); in.close();
            fprintf('extracted %s %d\n', need{i}, dir(dst).bytes);
        end
    end
    jz.close();
catch ME
    fprintf('extract failed: %s\n', ME.message);
end

for ci = 1:numel(cities)
    f = fullfile(outRoot, 'Dataset', '6G', 'Results', 'Data', cities{ci}, '2000', sprintf('SINR_3D_%s_2000.mat', cities{ci}));
    if isfile(f)
        S = load(f);
        fprintf('\nSINR_3D %s fields: %s\n', cities{ci}, strjoin(fieldnames(S).', ', '));
        if isfield(S, 'heights_m'), fprintf('  heights_m %s\n', mat2str(S.heights_m(:).', 5)); end
        if isfield(S, 'ueLocations'), fprintf('  ueLocations %s\n', mat2str(size(S.ueLocations))); end
        if isfield(S, 'SINR_dB')
            fprintf('  SINR_dB %s min %.2f max %.2f\n', mat2str(size(S.SINR_dB)), min(S.SINR_dB(:)), max(S.SINR_dB(:)));
        end
    end
    f2 = fullfile(outRoot, 'Dataset', '6G', 'Results', 'Data', cities{ci}, '2000', sprintf('SINR_3D_%s_2000_volumeField.mat', cities{ci}));
    if isfile(f2)
        V = load(f2);
        fprintf('volumeField %s fields: %s\n', cities{ci}, strjoin(fieldnames(V).', ', '));
        if isfield(V, 'volField')
            fprintf('  volField %s min %.2f max %.2f nan %d\n', mat2str(size(V.volField)), min(V.volField(:)), max(V.volField(:)), nnz(isnan(V.volField)));
        end
        if isfield(V, 'xVec'), fprintf('  xVec %d [%.1f %.1f]\n', numel(V.xVec), min(V.xVec), max(V.xVec)); end
        if isfield(V, 'yVec'), fprintf('  yVec %d [%.1f %.1f]\n', numel(V.yVec), min(V.yVec), max(V.yVec)); end
        if isfield(V, 'zRefined'), fprintf('  zRefined %d [%.1f %.1f]\n', numel(V.zRefined), min(V.zRefined), max(V.zRefined)); end
        if isfield(V, 'isoLevels'), fprintf('  isoLevels %s\n', mat2str(V.isoLevels(:).', 4)); end
    end
end
fprintf('=== done ===\n');
