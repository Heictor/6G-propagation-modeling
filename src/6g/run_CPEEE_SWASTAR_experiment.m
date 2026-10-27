%% run_CPEEE_SWASTAR_experiment.m
% CPU/RAM-only CPEEE experiment: B0 versus safe B2 hybrid, SW-A* only.
% Run from the MATLAB project root after reviewing the paths below.
close all; clear; clc;

% Force MATLAB to use the files beside this runner, not an older package
% elsewhere on the path.
scriptDir=fileparts(mfilename('fullpath'));
addpath(scriptDir,'-begin');rehash;
fprintf('Using prepareSWASTARCityCache from: %s\n',which('prepareSWASTARCityCache'));

cfg = struct;
cfg.projectRoot = string(sixgRepositoryPath('root'));
cfg.resultsDir = fullfile(cfg.projectRoot,'Dataset','6G','Results');
cfg.outputDir = fullfile(cfg.resultsDir,'CPEEE_SWASTAR_Experiment');
cfg.cities = ["Tokyo","SaoPaulo","Chicago"];
cfg.numberUEs = 2000;
cfg.numODPairs = 30;             % 90 OD missions; 360 primary/secondary route rows.
cfg.sinrThreshold_dB = 5;

% CPU/RAM execution.
cfg.useParallel = true;
cfg.numWorkers = 0;              % 0 = MATLAB default process pool.
cfg.rebuildCaches = false;       % Stale pair-count/threshold/seed caches auto-invalidate.
cfg.randomSeed = 20260909;

% Signal-weighted A* and obstacle settings.
cfg.wLen = 1.0;
cfg.wObstacle = 10.0;
cfg.wSINR = 2.0;
cfg.obstacleDecay_vox = 3.0;
cfg.hardSINRConstraint = true;
cfg.heuristicWeight = 1.0;       % Keep 1.0 for ordinary admissible A*.
cfg.maxExpanded = 2e6;
cfg.preventCornerCutting = true;
cfg.roofClearance_m = 0;
cfg.obstacleMembershipChunk = 4000;

% Secondary-corridor definition.
cfg.diversityMode = "hard";      % "hard" or "soft"
cfg.diversityRadius_vox = 2;
cfg.endpointReleaseRadius_vox = 3;
cfg.wDiversity = 20;             % Used only in soft mode.

% Lightweight fleet replay (conflict indicators, not collision avoidance).
cfg.fleetSizes = [10 25 50];
cfg.fleetSeeds = 1:5;
cfg.droneSpeed_mps = 12;
cfg.departureWindow_s = 30;
cfg.fleetDt_s = 1;
cfg.safetyDistance_m = 10;
cfg.occupancySegments = 20;

% Paper datasets and visual exports.
cfg.exportPaperFigures = true;
cfg.exportPerSimulationMedia = true; % PNG/FIG plus GIF/MP4 for every city/pair/field.
cfg.exportAnimations = true;
cfg.resumeMedia = false;              % Set true only when resuming the exact same run.
cfg.mediaVisible = "off";             % Change to "on" if getframe is blank on your system.
cfg.staticResolutionDPI = 220;
cfg.visualizationSliceAltitude_m = 75;
cfg.animationFleetSize = 10;
cfg.animationDepartureSpan_s = 24;
cfg.animationFrames = 72;
cfg.animationFPS = 12;

%% Build safe B2 hybrid volume fields if they do not already exist.
% Expected B0 volume:
% Results/Data/<City>/<N>/SINR_3D_<City>_<N>_volumeField.mat
%
% Expected enriched B0 CSV:
% Results/DataEnriched/<City>/<N>/SINR_3D_<City>_<N>_enriched.csv
%
% The script searches B2_DFT64_Frozen first, then B2_BeamOnly, for a
% per-record selected-beam CSV. The safe hybrid is max(B0,DFT64).
for city = cfg.cities
    outFile = fullfile(cfg.resultsDir,'B2_HybridVolume',city,string(cfg.numberUEs), ...
        sprintf('SINR_3D_%s_%d_B2Hybrid_volumeField.mat',city,cfg.numberUEs));
    if ~isfile(outFile)
        b0Volume = fullfile(cfg.resultsDir,'Data',city,string(cfg.numberUEs), ...
            sprintf('SINR_3D_%s_%d_volumeField.mat',city,cfg.numberUEs));
        enriched = fullfile(cfg.resultsDir,'DataEnriched',city,string(cfg.numberUEs), ...
            sprintf('SINR_3D_%s_%d_enriched.csv',city,cfg.numberUEs));
        searchRoots = [fullfile(cfg.resultsDir,'B2_DFT64_Frozen'), ...
                       fullfile(cfg.resultsDir,'B2_BeamOnly')];
        b2Csv = findB2PerRecordCsv(searchRoots,city,cfg.numberUEs);
        fprintf('Building hybrid volume for %s from %s\n',city,b2Csv);
        buildB2HybridVolumeFromResults(b0Volume,enriched,b2Csv,outFile);
    end
end

%% Prepare caches and run all route/fleet experiments.
report = runSWASTARDefensibleExperiment(cfg);
disp(report.aggregate.routes);
disp(report.aggregate.fleet);
fprintf('\nFinished. Outputs: %s\n',cfg.outputDir);

function file = findB2PerRecordCsv(roots,city,n)
file="";
requiredKeyAliases=["ueid","ue_id"];
for root=roots
    if ~isfolder(root),continue;end
    D=dir(fullfile(root,'**','*.csv'));
    for k=1:numel(D)
        name=string(D(k).name);
        token=lower(regexprep(name,'[^a-zA-Z0-9]',''));
        if ~contains(token,lower(city)) || ~contains(token,string(n)),continue;end
        candidate=string(fullfile(D(k).folder,D(k).name));
        try
            opts=detectImportOptions(candidate,'VariableNamingRule','preserve');
            vars=lower(regexprep(string(opts.VariableNames),'[^a-zA-Z0-9]',''));
            hasKey=any(ismember(vars,lower(regexprep(requiredKeyAliases,'[^a-zA-Z0-9]',''))));
            hasHeight=any(ismember(vars,["heightm","height"]));
            hasB2=any(contains(vars,"b2sinr") | contains(vars,"sinrb2") | ...
                contains(vars,"dftsinr") | contains(vars,"sinrdft") | ...
                contains(vars,"dft64sinr") | contains(vars,"hybridsinr") | ...
                contains(vars,"sinrhybrid") | contains(vars,"selectedsinr"));
            if hasKey&&hasHeight&&hasB2,file=candidate;return;end
        catch
        end
    end
end
error('No per-record B2 CSV found for %s/%d. Set the file explicitly or place it under Results/B2_DFT64_Frozen.',city,n);
end
