function check_kbs_layout()
%CHECK_KBS_LAYOUT Metadata/config only; no simulation, case load or dataset writes.
P=start_kbs(); cfg=kbsStage2Config("full");
assert(strcmp(cfg.caseRoot,P.caseRoot),'Case root mismatch.');
assert(strcmp(cfg.outputRoot,fullfile(P.resultsRoot,'KBS_Stage2_Full_v10_1_2')),'Full-output path mismatch.');
assert(isequal(cfg.thresholds_dB,[5 8 10]),'Threshold contract changed.');
assert(cfg.lengthBudgetRatio==1.10 && cfg.floorTolerance_dB==0.10,'LCB contract changed.');
assert(cfg.lcbMaxSearches==12 && cfg.astarMaxExpanded==2e6,'Search limits changed.');
assert(cfg.sswo.totalWaypoints==22 && cfg.sswo.replicates==25,'SSWO representation/replicate contract changed.');
assert(cfg.sswo.populationSize==50 && cfg.sswo.maxIterations==500,'SSWO budget changed.');
assert(cfg.randomSeed==20260930,'Seed changed.');
if isfolder(P.caseRoot)
    for t=[5 8 10]
        D=dir(fullfile(P.caseRoot,sprintf('*_%02ddB.mat',t)));
        assert(numel(D)==6,'Expected six case files at %d dB; found %d.',t,numel(D));
    end
else
    warning('kbs:layout:NoCases','No case files were staged. This is a code-only preview.');
end
names={'KBS_Stage2_All_Runs.csv','KBS_Stage2_Checkpoint.mat','KBS_Stage2_Report.mat','KBS_Stage2_Summary.csv'};
for i=1:numel(names)
    f=fullfile(cfg.outputRoot,names{i});
    if ~isfile(f), warning('kbs:layout:MissingArtifact','Not staged: %s',f); end
end
fprintf('PASS: layout/config metadata checks only. Numerical correctness and frozen results were NOT revalidated.\n');
fprintf('Do not launch the full campaign merely to test this organization change.\n');
end
