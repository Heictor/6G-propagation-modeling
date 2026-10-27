close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
cfg=kbsStage1bConfig();
fprintf('\nKBS Stage 1b all-pair confirmation\nStudy: %s\nOutput: %s\n',cfg.studyVersion,cfg.outputRoot);
fprintf('Expected jobs: 6 cases x 30 pairs x 3 methods = 540\n');
report=runKBSStage1b(cfg);
disp(report.summary);
fprintf('\nPASS: Stage 1b confirmation completed.\n');
