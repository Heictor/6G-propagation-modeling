close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
cfg=kbsStage1cConfig();
fprintf('\nKBS Stage 1c length-constrained bottleneck validation\n');
fprintf('Study: %s\nOutput: %s\n',cfg.studyVersion,cfg.outputRoot);
fprintf('Expected jobs: 6 cases x 30 pairs x 2 methods = 360\n');
report=runKBSStage1c(cfg);
disp(report.summary);
fprintf('\nPASS: Stage 1c validation completed.\n');
