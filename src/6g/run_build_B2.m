%% run_build_B2.m
close all; clear; clc;

% Prefer the immutable B0 checkpoint. Fall back to the active enriched copy
% only when the frozen directory is unavailable.
b0Root = fullfile(sixgRepositoryPath('results'),"DataEnriched_B0_Frozen");
if ~isfolder(b0Root)
    b0Root = fullfile(sixgRepositoryPath('results'),"DataEnriched");
end

cacheRoot = fullfile(sixgRepositoryPath('results'),"B2_ChannelCache");
outputRoot = fullfile(sixgRepositoryPath('results'),"B2_Only");

assert(isfolder(b0Root), ...
    "B0 enriched directory not found: %s",b0Root);
assert(isfolder(cacheRoot), ...
    "B2 channel-cache directory not found: %s",cacheRoot);
assert(exist("buildB2BeamOnlyDataset","file")==2, ...
    ["buildB2BeamOnlyDataset.m is not on the MATLAB path. " ...
     "Place it in the project root beside run_build_B2.m."]);

cacheFiles = dir(fullfile(cacheRoot,"B2_ChannelCache_*.mat"));
assert(numel(cacheFiles)==9, ...
    "Expected 9 B2 channel caches, but found %d.",numel(cacheFiles));

if ~isfolder(outputRoot), mkdir(outputRoot); end

fprintf("B0 input: %s\n",b0Root);
fprintf("Cache input: %s (%d files)\n",cacheRoot,numel(cacheFiles));
fprintf("B2 output: %s\n",outputRoot);

report = buildB2BeamOnlyDataset( ...
    b0Root,cacheRoot,outputRoot, ...
    BaselinePower_dBm=40, ...
    Noise_dBm=-75.287242, ...
    SinrTargets_dB=[0 5 10], ...
    PrimaryTarget_dB=5, ...
    ChunkSize=2000, ...
    WriteAllBeamActions=false);

disp(report.scenarioSummary);
