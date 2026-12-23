%% njr_uavcost_figprobe3.m
% Probe caseData georeferencing fields and the B0 volume-field contents.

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

fprintf('=== figprobe3 ===\n');
work = 'C:\Users\Heictor\.notion-job-runner\work';
casesDir = fullfile(work, 'deposits', 'KBS_Cases_v1.0.0', 'Dataset', 'KBS', 'Cases');
cities = {'Chicago', 'SaoPaulo', 'Tokyo'};

for ci = 1:numel(cities)
    city = cities{ci};
    f = fullfile(casesDir, sprintf('%s_B0_Rooftop_05dB.mat', city));
    try
        S = load(f);
        cd0 = S.caseData;
        fprintf('\n== case %s ==\n', city);
        fn = fieldnames(cd0);
        for q = 1:numel(fn)
            v = cd0.(fn{q});
            if ischar(v) || isstring(v)
                fprintf('  %s = %s\n', fn{q}, char(v));
            elseif islogical(v) || isnumeric(v)
                if numel(v) <= 20
                    fprintf('  %s = %s\n', fn{q}, mat2str(double(v), 6));
                else
                    fprintf('  %s size %s class %s min %.4g max %.4g\n', fn{q}, mat2str(size(v)), class(v), double(min(v(:))), double(max(v(:))));
                end
            elseif isstruct(v)
                fprintf('  %s struct fields: %s\n', fn{q}, strjoin(fieldnames(v).', ', '));
            elseif iscell(v)
                fprintf('  %s cell %s\n', fn{q}, mat2str(size(v)));
            end
        end
        if isfield(cd0, 'obstacleMask')
            ob = logical(cd0.obstacleMask);
            fprintf('  obstacleMask size %s nnz %d footprint %d\n', mat2str(size(ob)), nnz(ob), nnz(any(ob, 3)));
            perz = squeeze(sum(sum(ob, 1), 2));
            fprintf('  per-z counts: %s\n', mat2str(perz(:).', 5));
            fp = any(ob, 3);
            ii = find(any(fp, 2)); jj = find(any(fp, 1));
            fprintf('  footprint rows %d..%d cols %d..%d\n', min(ii), max(ii), min(jj), max(jj));
        end
    catch ME
        fprintf('case %s failed: %s\n', city, ME.message);
    end
end

z = fullfile(work, 'downloads', 'FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip');
outRoot = fullfile(work, 'uavcost', 'fig_inputs');
if ~isfolder(outRoot), mkdir(outRoot); end
t0 = tic;
try
    fl = unzip(z, outRoot);
    fprintf('\nunzip %d files in %.1f s\n', numel(fl), toc(t0));
catch ME
    fprintf('\nunzip failed: %s\n', ME.message);
end

for ci = 1:numel(cities)
    city = cities{ci};
    try
        f1 = fullfile(outRoot, 'Dataset', '6G', 'Results', 'Data', city, '2000', sprintf('SINR_3D_%s_2000.mat', city));
        S = load(f1);
        fprintf('\nSINR_3D %s fields: %s\n', city, strjoin(fieldnames(S).', ', '));
        fn = fieldnames(S);
        for q = 1:numel(fn)
            v = S.(fn{q});
            if isnumeric(v)
                fprintf('  %s %s min %.3f max %.3f\n', fn{q}, mat2str(size(v)), double(min(v(:))), double(max(v(:))));
            elseif iscell(v)
                fprintf('  %s cell %s\n', fn{q}, mat2str(size(v)));
            elseif isstruct(v)
                fprintf('  %s struct fields %s\n', fn{q}, strjoin(fieldnames(v).', ', '));
            end
        end
        if isfield(S, 'heights_m'), fprintf('  heights_m %s\n', mat2str(double(S.heights_m(:).'), 5)); end
        if isfield(S, 'ueLocations') && isnumeric(S.ueLocations)
            u = S.ueLocations;
            fprintf('  ueLocations first %s last %s\n', mat2str(u(1, :), 6), mat2str(u(end, :), 6));
        end
    catch ME
        fprintf('SINR_3D %s failed: %s\n', city, ME.message);
    end
    try
        f2 = fullfile(outRoot, 'Dataset', '6G', 'Results', 'Data', city, '2000', sprintf('SINR_3D_%s_2000_volumeField.mat', city));
        V = load(f2);
        fprintf('volumeField %s fields: %s\n', city, strjoin(fieldnames(V).', ', '));
        fn = fieldnames(V);
        for q = 1:numel(fn)
            v = V.(fn{q});
            if isnumeric(v)
                fprintf('  %s %s min %.3f max %.3f nan %d\n', fn{q}, mat2str(size(v)), double(min(v(:))), double(max(v(:))), nnz(isnan(double(v(:)))));
                if numel(v) <= 100
                    fprintf('     vals %s\n', mat2str(double(v(:).'), 5));
                end
            end
        end
    catch ME
        fprintf('volumeField %s failed: %s\n', city, ME.message);
    end
end
fprintf('=== done ===\n');
