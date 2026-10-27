close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
cfg=kbsStage1Config(); cfg.parallel.enabled=false; cfg.validationPairsPerCity=2;
cfg.signalConfigs=cfg.signalConfigs(1:3,:); cfg.maxRuntime_s=60;
cfg.caseRoot=fullfile(tempdir,'KBS_Stage1_Test_Cases'); cfg.outputRoot=fullfile(tempdir,'KBS_Stage1_Test_Output');
if isfolder(cfg.caseRoot), rmdir(cfg.caseRoot,'s'); end; if isfolder(cfg.outputRoot), rmdir(cfg.outputRoot,'s'); end
mkdir(cfg.caseRoot); caseData=makeSyntheticKBSCase(); save(fullfile(cfg.caseRoot,'Synthetic_demo.mat'),'caseData');
report=runKBSStage1(cfg);
assert(height(report.rows)==6,'Unexpected Stage 1 row count.');
assert(any(report.rows.Success),'All Stage 1 searches failed.');
A=[1 1 1;2 1 1;3 1 1;4 1 1;5 1 1]; B=[1 1 1;2 2 1;3 2 1;4 2 1;5 1 1];
D=kbsDiversityMetrics(A,B,[10 10 2],1,0.9);
assert(D.Valid && D.MinSeparation_m>0,'Endpoint-excluded separation test failed.');
fprintf('PASS: Stage 1 smoke test (%d rows).\n',height(report.rows));
