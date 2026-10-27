%% SINR6G_Volumetric3D_driver.m
% Thin driver for the volumetric SINR dataset generator.
% Engine: runSINR3D.m (function). All physics/params live in the engine;
% this script only defines the sweep configuration and loops over cities.
close all; clear; clc

%% Sweep configuration (task spec)
cities    = ["Tokyo","SaoPaulo","Chicago"];
numberUEs = 1000;                            % N
heights_m = [1.5 5 10 15 20 25 30 35 40 45 50 55 60 65 70 75 80 85 90 95 100];  % K = 14 (denser grid for realistic volumetric interpolation)

%% Engine options
params = struct();
params.seed             = 'default'; % reproducible UE drops per city
params.useGPU           = [];        % [] = auto-detect GPU
params.rayBatchSize     = [];        % [] = auto-size to poolobj.NumWorkers * batchesPerWorker
params.chanBatchSize    = [];        % [] = auto-size to poolobj.NumWorkers * batchesPerWorker
params.batchesPerWorker = 4;         % raise for finer CPU load-balancing granularity
params.exportCSV        = true;      % flattened CSV for Python/ML
params.makePlots        = true;      % sanity plots per city
params.resultsDir       = sixgRepositoryPath('results');

%% DEBUG MODE — uncomment for a fast smoke test before the full run
% numberUEs = 20;
% heights_m = [1.5 100];

%% Run all cities
allResults = struct();
for c = 1:numel(cities)
    city = cities(c);
    fprintf('\n############ CITY %d/%d: %s ############\n', c, numel(cities), city);
    allResults.(matlab.lang.makeValidName(city)) = ...
        runSINR3D(city, numberUEs, heights_m, params);
end

%% Verification against acceptance criteria
for c = 1:numel(cities)
    R = allResults.(matlab.lang.makeValidName(cities(c)));
    assert(isequal(size(R.SINR_dB), [numberUEs, numel(heights_m)]), ...
        '%s: SINR_dB has wrong dimensions', cities(c));
    fprintf('%s: SINR_dB is %dx%d ✓ | NaN rate: %.1f%% | saved: %s\n', ...
        cities(c), size(R.SINR_dB,1), size(R.SINR_dB,2), ...
        100*mean(isnan(R.SINR_dB(:))), R.matFile);
end
fprintf('\nAll cities complete.\n');
