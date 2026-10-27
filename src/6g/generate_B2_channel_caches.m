%% generate_B2_channel_caches.m
% Generate the nine channel caches required by buildB2BeamOnlyDataset.m.
% Run from the project root containing runSINR3D.m and Results/.
close all; clear; clc;

cities = ["SaoPaulo"];
ueCounts = [1000 2000 4000];
heights_m = [1.5 5:5:100];  % canonical B0/B2 grid: 21 layers

params = struct();
params.seed = 'default';
% CPU/RAM-only execution. GPU transfers are intentionally disabled because
% the dominant ray-tracing/channel APIs are CPU-bound and the 4x16 SVDs are small.
params.useGPU = false;
params.rayBatchSize = [];
params.batchesPerWorker = 4;
params.exportCSV = true;
params.makePlots = false;
params.resultsDir = sixgRepositoryPath('results');
params.saveB2Cache = true;

% true: scientifically complete B2 input with spatial interference covariance.
% This reruns ray tracing/channel construction for all four interferers and is
% substantially slower. Set false only for a preliminary codebook smoke test.
params.buildInterferenceCovariance = true;

% Resume safely after interruption. Existing cache files are not overwritten.
params.skipExistingB2Cache = true;

fprintf('B2 cache campaign: %d cities x %d UE counts = %d scenarios\n', ...
    numel(cities),numel(ueCounts),numel(cities)*numel(ueCounts));
fprintf('Interference covariance: %s\n',string(params.buildInterferenceCovariance));

completed = strings(0,1);
failed = strings(0,1);
for c=1:numel(cities)
    for q=1:numel(ueCounts)
        city=cities(c); N=ueCounts(q);
        label=sprintf('%s/%d',city,N);
        fprintf('\n============================================================\n');
        fprintf('B2 CACHE %s\n',label);
        fprintf('============================================================\n');
        try
            R=runSINR3D(city,N,heights_m,params);
            assert(isfile(R.b2CacheFile),'Cache was not created: %s',R.b2CacheFile);
            completed(end+1,1)=label; %#ok<SAGROW>
        catch ME
            failed(end+1,1)=label+": "+string(ME.message); %#ok<SAGROW>
            warning('Scenario failed: %s\n%s',label,getReport(ME,'extended','hyperlinks','off'));
        end
    end
end

fprintf('\n====================== CAMPAIGN SUMMARY ======================\n');
fprintf('Completed/existing: %d\n',numel(completed));
fprintf('Failed: %d\n',numel(failed));
if ~isempty(failed), disp(failed); end

cacheFiles=dir(fullfile(params.resultsDir,'B2_ChannelCache','B2_ChannelCache_*.mat'));
fprintf('Cache files currently present: %d/9\n',numel(cacheFiles));
if isempty(failed) && numel(cacheFiles)==9
    fprintf('All B2 inputs are ready. Run run_build_B2.m next.\n');
else
    error('B2 cache campaign incomplete. Review failed scenarios and rerun; completed caches will be skipped.');
end
