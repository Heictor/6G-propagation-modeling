% Read-only verification of KBS saved case endpoints; does not change cases.
% Run with MATLAB after placing this file in the runner's approved work folder.
caseDir = fullfile(getenv('USERPROFILE'), '.notion-job-runner', 'work', ...
    'deposits', 'KBS_Cases_v1.0.0', 'Dataset', 'KBS', 'Cases');
files = dir(fullfile(caseDir, '*_Rooftop_*dB.mat'));
assert(numel(files) == 18, 'Expected 18 case files in %s; found %d.', caseDir, numel(files));
R = table();
for i = 1:numel(files)
    F = load(fullfile(files(i).folder, files(i).name), 'caseData');
    C = F.caseData;
    if isfield(C, 'odPairs'), P = C.odPairs; spacing = C.spacing_m;
    else, P = C.pairs; spacing = C.spacing; end
    assert(istable(P) && height(P) == 30, 'Unexpected OD table in %s', files(i).name);
    start = [P.start_ix P.start_iy P.start_iz];
    goal = [P.goal_ix P.goal_iy P.goal_iz];
    grid_m = sqrt(sum(((double(goal)-double(start)).*reshape(double(spacing),1,3)).^2,2));
    if ismember('pair_id', P.Properties.VariableNames), id = string(P.pair_id);
    else, id = string(P.PairID); end
    assert(numel(unique(id)) == 30, 'Nonunique pair IDs in %s', files(i).name);
    world_m = nan(height(P),1);
    needed = {'start_x_m','start_y_m','start_z_m','goal_x_m','goal_y_m','goal_z_m'};
    if all(ismember(needed,P.Properties.VariableNames))
        a = [P.start_x_m P.start_y_m P.start_z_m];
        b = [P.goal_x_m P.goal_y_m P.goal_z_m];
        world_m = sqrt(sum((double(b)-double(a)).^2,2));
    end
    saved_m = double(P.direct_distance_m);
    name = repmat(string(erase(files(i).name,'.mat')), height(P),1);
    T = table(name,id,saved_m,grid_m,world_m,'VariableNames', ...
        {'Case','PairID','SavedDirect_m','GridDirect_m','WorldDirect_m'});
    R = [R; T]; %#ok<AGROW>
end
assert(height(R)==540, 'Expected 540 case-field records.');
short = R.SavedDirect_m < 300;
fprintf('KBS endpoint audit: %d records, %d saved direct distances <300 m; %d grid distances <300 m.\n', ...
    height(R), nnz(short), nnz(R.GridDirect_m<300));
for threshold = [5 8 10]
    flag = contains(R.Case, sprintf('_%02ddB', threshold));
    fprintf('%d dB: %d records, %d saved direct distances <300 m, %d grid distances <300 m.\n', ...
        threshold, nnz(flag), nnz(flag & short), nnz(flag & R.GridDirect_m<300));
end
world = isfinite(R.WorldDirect_m);
if any(world), fprintf('Maximum saved-versus-world discrepancy: %.12g m.\n', max(abs(R.SavedDirect_m(world)-R.WorldDirect_m(world)))); end
fprintf('Rows below 300 m, by case:\n');
D = R(short,:);
for name = unique(D.Case)'
    q = D(D.Case==name,:);
    fprintf('%s: %d pairs: %s\n', name, height(q), strjoin(q.PairID', ','));
end
outDir = getenv('NJR_OUT_DIR');
if isempty(outDir), outDir = fullfile(getenv('USERPROFILE'), '.notion-job-runner', 'work'); end
if ~isfolder(outDir), mkdir(outDir); end
outPath = fullfile(outDir, 'kbs_endpoint_audit_matlab.csv');
writetable(R,outPath);
fprintf('Full endpoint table saved: %s\n', outPath);
