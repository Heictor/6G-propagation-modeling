%% kbs_v22_full_resume_run.m
% Pull the repository, carry over checkpoints from the interrupted run
% (job 8053d6db, left Running when the workstation was switched off), then
% run the full corrected node-floor LCB-A* campaign. Missions whose checkpoint
% is present are skipped by kbs_v22_full (RESUME), so only missing missions run.
thisFile=[mfilename('fullpath') '.m']; repoRoot=fileparts(fileparts(thisFile));
try
    [st,msg]=system(sprintf('git -C "%s" pull --ff-only',repoRoot));
    fprintf('--- git pull (exit %d) ---\n%s\n',st,msg);
catch ME
    fprintf('pull skipped: %s\n',ME.message);
end
addpath(fullfile(repoRoot,'agent_jobs'),fullfile(repoRoot,'src','kbs'));
oldCk=fullfile(getenv('USERPROFILE'),'.notion-job-runner','work','out','8053d6db750e8283ab7b8135e4f950dd','checkpoints');
outDir=getenv('NJR_OUT_DIR'); if isempty(outDir), outDir=fullfile(pwd,'kbs_v22_full'); end
newCk=fullfile(outDir,'checkpoints');
if ~isfolder(newCk), mkdir(newCk); end
if isfolder(oldCk) && ~strcmpi(oldCk,newCk)
    d=dir(fullfile(oldCk,'*.mat'));
    n=0;
    for i=1:numel(d)
        dst=fullfile(newCk,d(i).name);
        if ~isfile(dst)
            [ok,msg]=copyfile(fullfile(oldCk,d(i).name),dst);
            if ok, n=n+1; else, fprintf('copy failed %s: %s\n',d(i).name,msg); end
        end
    end
    fprintf('Resume: copied %d checkpoint files from %s to %s\n',n,oldCk,newCk);
else
    fprintf('Resume: no old checkpoints at %s\n',oldCk);
end
kbs_v22_full();
