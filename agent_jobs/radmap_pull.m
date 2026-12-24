%% radmap_pull.m
% Pull the latest repo commit on the workstation (fast-forward only) and report HEAD.
thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
[st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
[st2, log] = system(sprintf('git -C "%s" log -1 --oneline', repoRoot));
fprintf('HEAD (exit %d): %s\n', st2, strtrim(log));
