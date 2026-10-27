close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
cfg=kbsStage1Config();
fprintf('\nKBS Stage 1 signal-cost screening\nStudy: %s\nOutput: %s\n',cfg.studyVersion,cfg.outputRoot);
report=runKBSStage1(cfg);
disp(report.summary);
fprintf('\nPASS: Stage 1 screening completed.\n');
