%% kbs_v22_full_run.m
% Pull the repository, then run the full corrected node-floor LCB-A* campaign.
thisFile=[mfilename('fullpath') '.m']; repoRoot=fileparts(fileparts(thisFile));
try
    [st,msg]=system(sprintf('git -C "%s" pull --ff-only',repoRoot));
    fprintf('--- git pull (exit %d) ---\n%s\n',st,msg);
catch ME
    fprintf('pull skipped: %s\n',ME.message);
end
addpath(fullfile(repoRoot,'agent_jobs'),fullfile(repoRoot,'src','kbs'));
kbs_v22_full();
