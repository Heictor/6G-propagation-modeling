%% freeze_B2_hybrid_results.m
close all;
clear;
clc;

sourceRoot = fullfile( ...
    sixgRepositoryPath('results'), ...
    "B2_Hybrid_SVD_DFT");

frozenRoot = fullfile( ...
    sixgRepositoryPath('results'), ...
    "B2_Hybrid_SVD_DFT_Frozen");

%% Safety checks
assert(isfolder(sourceRoot), ...
    "Active B2 hybrid folder not found: %s",sourceRoot);

if isfolder(frozenRoot)
    error([ ...
        "Frozen destination already exists:\n%s\n\n" ...
        "It was not overwritten. Rename or remove it manually only " ...
        "if you intentionally want to recreate the checkpoint."], ...
        frozenRoot);
end

%% Copy the complete result directory
fprintf("Copying:\n  %s\ninto:\n  %s\n\n", ...
    sourceRoot,frozenRoot);

[copyOK,copyMessage] = copyfile(sourceRoot,frozenRoot);

assert(copyOK, ...
    "Could not create the frozen copy: %s",copyMessage);

%% Verify relative filenames and file sizes
sourceAbsolute = string(sourceRoot);
frozenAbsolute = string(frozenRoot);

sourceListing = dir(fullfile(sourceAbsolute,"**","*"));
frozenListing = dir(fullfile(frozenAbsolute,"**","*"));

sourceListing = sourceListing(~[sourceListing.isdir]);
frozenListing = frozenListing(~[frozenListing.isdir]);

sourcePaths = string(fullfile( ...
    {sourceListing.folder}, ...
    {sourceListing.name}))';

frozenPaths = string(fullfile( ...
    {frozenListing.folder}, ...
    {frozenListing.name}))';

sourceRelative = erase( ...
    sourcePaths,sourceAbsolute + filesep);

frozenRelative = erase( ...
    frozenPaths,frozenAbsolute + filesep);

sourceTable = table( ...
    sourceRelative, ...
    [sourceListing.bytes]', ...
    'VariableNames',{'RelativePath','Bytes'});

frozenTable = table( ...
    frozenRelative, ...
    [frozenListing.bytes]', ...
    'VariableNames',{'RelativePath','Bytes'});

sourceTable = sortrows(sourceTable,"RelativePath");
frozenTable = sortrows(frozenTable,"RelativePath");

assert(height(sourceTable)==height(frozenTable), ...
    "Verification failed: source has %d files and frozen copy has %d.", ...
    height(sourceTable),height(frozenTable));

assert(isequal(sourceTable.RelativePath,frozenTable.RelativePath), ...
    "Verification failed: filenames do not match.");

assert(isequal(sourceTable.Bytes,frozenTable.Bytes), ...
    "Verification failed: one or more file sizes do not match.");

%% Write checkpoint record
recordFile = fullfile( ...
    frozenRoot, ...
    "B2_Hybrid_Freeze_Record.txt");

fid = fopen(recordFile,"w");

assert(fid>=0, ...
    "Could not create the checkpoint record.");

cleanup = onCleanup(@() fclose(fid));

fprintf(fid,"DynaSlicer-Power B2 hybrid frozen checkpoint\n");
fprintf(fid,"Created: %s\n", ...
    string(datetime("now",Format="yyyy-MM-dd HH:mm:ss Z")));
fprintf(fid,"Source: %s\n",sourceRoot);
fprintf(fid,"Frozen destination: %s\n",frozenRoot);
fprintf(fid,"Verified copied files: %d\n",height(sourceTable));
fprintf(fid,"Verification: relative paths and file sizes matched\n");
fprintf(fid,"Scenarios: 9\n");
fprintf(fid,"Records: 441000\n");
fprintf(fid,"Policy: safe hybrid SVD/DFT64 fallback\n");
fprintf(fid,"Serving power: 40 dBm fixed\n");
fprintf(fid,"Primary target: 5 dB\n");
fprintf(fid,"B0 feasibility: 60.753%%\n");
fprintf(fid,"DFT64-only feasibility: 49.740%%\n");
fprintf(fid,"Hybrid feasibility: 63.731%%\n");
fprintf(fid,"Hybrid gain over B0: 2.978 percentage points\n");
fprintf(fid,"Hybrid lost fraction: 0.000%%\n");
fprintf(fid,"DFT-selected fraction: 27.172%%\n");

clear cleanup; % closes the checkpoint file

%% Completion message
fprintf("\nB2 hybrid checkpoint successfully frozen.\n");
fprintf("Verified copied files: %d\n",height(sourceTable));
fprintf("Frozen directory:\n  %s\n",frozenRoot);
fprintf("Checkpoint record:\n  %s\n",recordFile);