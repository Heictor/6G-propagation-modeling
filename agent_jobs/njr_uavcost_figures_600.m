%% Dispatcher: pull repo and run duplicate-route check.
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
py = fullfile(repoRoot, 'agent_jobs', 'njr_uavcost_dup_check.py');
[st, out] = system(sprintf('python "%s"', py));
fprintf('%s\n', out);
if st ~= 0, error('python failed with exit %d', st); end
