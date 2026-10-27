close all; clear; clc;

% DynaSlicer-Power publication figure runner.
% Run from the MATLAB project root.

cfg = struct();
cfg.projectRoot = sixgRepositoryPath('root');
cfg.outputRoot = fullfile(cfg.projectRoot,"Dataset","6G","Results","PaperFigures_B0_B1_B2");
cfg.ueCount = 4000;          % densest scenario for volume-field figures
cfg.sinrTarget_dB = 5;       % primary paper target
cfg.gridSizeXY = [72 72];    % interpolation grid [Nx Ny]
cfg.alpha = 0.30;
cfg.showGainedPanel = true;
cfg.exportDPI = 600;

summary = generateDynaSlicerPaperFigures(cfg);
disp(summary);
