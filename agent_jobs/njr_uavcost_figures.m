thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
if isempty(getenv('NJR_SELF_UPDATED')) && exist(fullfile(repoRoot, '.git'), 'dir') == 7
    before = fileread(thisFile);
    [st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
    fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
    after = fileread(thisFile);
    if ~strcmp(before, after)
        fprintf('--- script changed on disk; re-running ---\n');
        setenv('NJR_SELF_UPDATED', '1');
        run(thisFile);
        return
    end
end
py = fullfile(fileparts(mfilename('fullpath')), 'njr_uavcost_sendfigs2.py');
fprintf('running %s\n', py);
[st, out] = system(sprintf('python "%s"', py));
fprintf('%s\n', out);
fprintf('python exit %d\n', st);
