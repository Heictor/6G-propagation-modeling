function P = start_kbs()
%START_KBS Set explicit source path only. Never launches a simulation.
repoRoot=fileparts(mfilename('fullpath'));
if isfile(fullfile(repoRoot,'STAGING_INCOMPLETE.txt'))
    error('kbs:layout:Incomplete','Staging is incomplete; inspect the Python journal.');
end
cd(repoRoot);
codeRoot=fullfile(repoRoot,'src','kbs');
addpath(codeRoot,'-begin'); rehash;
P=struct('root',repoRoot,'codeRoot',codeRoot,'caseRoot',kbsRepositoryPath('cases'), ...
    'resultsRoot',kbsRepositoryPath('results'),'figuresRoot',kbsRepositoryPath('figures'));
names={'kbsRepositoryPath','kbsStage2Config','kbsStage2AStar','kbsStage2LCBPlan', ...
    'kbsSSWOPlan3D','run_KBS_stage2','validate_KBS_stage2'};
for i=1:numel(names)
    expected=fullfile(codeRoot,[names{i} '.m']); actual=which(names{i});
    if ~strcmpi(actual,expected)
        error('kbs:layout:Shadowing','%s resolves to %s, not %s. Use a fresh MATLAB session.',names{i},actual,expected);
    end
end
fprintf('KBS source selected: %s\nCases: %s\nResults: %s\n',codeRoot,P.caseRoot,P.resultsRoot);
fprintf('No planner or simulation was started. Run check_kbs_layout for metadata-only checks.\n');
end
