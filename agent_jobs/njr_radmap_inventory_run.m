%% njr_radmap_inventory_run.m
% MATLAB wrapper: pull the repo, then run the Python inventory script.
thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
try
    [st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
    fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
catch ME
    fprintf('pull skipped: %s\n', ME.message);
end
py = fullfile(repoRoot, 'agent_jobs', 'njr_radmap_inventory.py');
fprintf('--- running %s ---\n', py);
[st, out] = system(sprintf('python "%s"', py));
fprintf('%s\n', out);
fprintf('python exit %d\n', st);
