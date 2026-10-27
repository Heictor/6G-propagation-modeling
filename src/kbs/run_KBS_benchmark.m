close all; clear; clc;
addpath(fileparts(mfilename('fullpath')),'-begin');
cfg = kbsDefaultConfig();

fprintf('\n============================================================\n');
fprintf(' KBS PARALLEL BENCHMARK\n');
fprintf(' Study: %s\n', cfg.studyVersion);
fprintf(' Cases: %s\n', cfg.caseRoot);
fprintf(' Output: %s\n', cfg.outputRoot);
fprintf(' Requested workers: %s\n', string(cfg.parallel.numWorkers));
fprintf(' Resume checkpoints: %d\n', cfg.checkpoint.resume);
fprintf('============================================================\n\n');

report = runKBSBenchmarkParallel(cfg);

disp(report.methodSummary);
fprintf('\nPASS: benchmark complete.\nOutputs: %s\n', cfg.outputRoot);
