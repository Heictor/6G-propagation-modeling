close all; 
clear all; 
clc

%% 1. GPU & Parallel Computing Setup
fprintf('\n========================================\n');
fprintf('INITIALIZING PARALLEL & GPU RESOURCES\n');
fprintf('========================================\n');

% GPU Detection and Initialization
useGPU = false;
if gpuDeviceCount > 0
    try
        gpu = gpuDevice(1); % Select RTX 3060 Ti
        reset(gpu); % Clear previous GPU memory
        useGPU = true;
        fprintf('✓ GPU Detected: %s\n', gpu.Name);
        fprintf('  - Compute Capability: %.1f\n', gpu.ComputeCapability);
        fprintf('  - Total Memory: %.2f GB\n', gpu.TotalMemory/1e9);
        fprintf('  - Available Memory: %.2f GB\n', gpu.AvailableMemory/1e9);
    catch ME
        warning('GPU initialization failed: %s. Using CPU only.');%, ME.message);
        useGPU = false;
    end
else
    fprintf('⚠ No GPU detected. Using CPU only.\n');
end

% Parallel Pool Initialization
poolobj = gcp('nocreate');
if isempty(poolobj)
    numCores = feature('numcores');
    fprintf('Starting parallel pool with %d workers...\n', numCores);
    parpool('local', numCores);
    fprintf('✓ Parallel pool started\n');
else
    fprintf('✓ Parallel pool already active (%d workers)\n', poolobj.NumWorkers);
end

% Performance Monitoring Structure
perfStats = struct();
perfStats.useGPU = useGPU;
perfStats.numWorkers = gcp().NumWorkers;
tic; % Start total timer

%% 2. General Configuration & Paths
% Add path to your helper files/resources
addpath(sixgRepositoryPath('maps')) 

% --- Create Result Directories ---
resultsDir = sixgRepositoryPath('results');
figsDir = fullfile(resultsDir, "Figures");
dataDir = fullfile(resultsDir, "Data");

if ~exist(figsDir, 'dir'), mkdir(figsDir); end
if ~exist(dataDir, 'dir'), mkdir(dataDir); end
% --------------------------------------

%% 2. Specify System Parameters
numberUEs = 4000;        
fc = 14e9;              % 14 GHz
PtxdBm = 40;            
PtxInterfdBm = 43;      
Noc = -145;             
NRB = 52;               
maxNumReflections = 3;  
maxNumDiffractions = 1; 
txArraySize = [4 4];    
rxArraySize = [2 2];    
rng("default");         

place = "Tokyo";

% --- NEW: Define Base Filename Here ---
baseFilename = place + "_" + numberUEs + "UEs";

%% 3. Load ROI and Data
if place == "Tokyo"
    filename = "Tokyo.osm";
    latROILim = [35.68280 35.69460]; % CORRECT: Ascending (Min to Max)
    lonROILim = [139.72856 139.75384];  
elseif place == "Chicago" 
    filename = "chicago.osm";
    latROILim = [41.8781 41.8845 ];
    lonROILim = [-87.6354 -87.6279];
elseif place == "Taquaral" 
    filename = "Taquaral.osm";
    latROILim = [-22.8889100 -22.8621400 ];
    lonROILim = [-47.0768900 -47.0263300];
elseif place == "Unicamp"
    filename = "Unicamp.osm";
    latROILim = [ -22.8441400 -22.7905800];  
    lonROILim = [-47.1114300 -47.0103300];
elseif place == "Shinjuku"
    filename = "Shinjuku.osm";
    latROILim = [35.701246 35.707144 ];  
    lonROILim = [139.694778 139.707416]; 
elseif place == "SaoPaulo"
    filename = "SaoPaulo.osm";
    latROILim = [-23.569061 -23.560555 ];  
    lonROILim = [-46.657155 -46.647595];     
else
    error("Place not recognized");
end

% Create RegionOfInterest instance
filename = fullfile(sixgRepositoryPath('maps'),filename);
ROI = RegionOfInterest(filename,latROILim,lonROILim);

%% 4. Process Building Data (The Modular Fix)
% We call the external function we created in Step 1. 
% This handles dictionary parsing, material guessing, and height calculation.
ROI.buildings = process_osm_buildings(ROI.buildings);

% Save to Data Subfolder
save(fullfile(dataDir, 'OSM_Debug_Data.mat'), 'ROI');
fprintf("Building data processed and saved.\n");
%% 5. Visualization: Material Map
FigMat = figure("Name", "Building Materials Map"); % Capture Figure Handle

% 1. Convert Material to Categorical to get unique groups
matCats = categorical(ROI.buildings.Material);
categoriesList = categories(matCats);

% 2. Create a NUMERIC column (1, 2, 3...) which geoplot accepts
ROI.buildings.MaterialID = double(matCats);

% 3. Plot using the Numeric ID
geoplot(ROI.buildings, "ColorVariable", "MaterialID");
title("Building Materials (Inferred from OSM Tags)");
geolimits(latROILim, lonROILim);

% 4. Fix the Colorbar to show Text instead of Numbers
colormap(nebula(length(categoriesList))); % Use distinct colors
c = colorbar;
c.Ticks = 1:length(categoriesList);      % Set ticks at integers 1, 2, 3...
c.TickLabels = categoriesList;           % Replace numbers with "Concrete", "Wood"...

% --- NEW: Add 10% Safety Margin to Camera View ---
latH = diff(latROILim); % Height of area
lonW = diff(lonROILim); % Width of area
margin = 0.10;          % 10% buffer
paddedLat = [latROILim(1) - latH*margin, latROILim(2) + latH*margin];
paddedLon = [lonROILim(1) - lonW*margin, lonROILim(2) + lonW*margin];

geolimits(paddedLat, paddedLon);
% -------------------------------------------------

% 5. Save Material Map ---
outFile = fullfile(figsDir, baseFilename + "_MaterialMap.png");
exportgraphics(FigMat, outFile, 'Resolution', 600);
fprintf("Saved Material Map to: %s\n", outFile);

%% 6. Visualization: Height Map
FigH = figure("Name", "Building Height Map"); % Capture Figure Handle
geoplot(ROI.buildings, "ColorVariable", "Height");
title("Building Heights");
colormap turbo;
c = colorbar;
c.Label.String = "Height (m)";
geolimits(latROILim, lonROILim);
% --- NEW: Use Padded Limits ---
geolimits(paddedLat, paddedLon);
% ------------------------------
outFile = fullfile(figsDir, baseFilename + "_HeightMap.png");
exportgraphics(FigH, outFile, 'Resolution', 600);
fprintf("Saved Height Map to: %s\n", outFile);
%% 7. Open Site Viewer
if exist("viewer","var") && isvalid(viewer)
    clearMap(viewer);
else
    % Note: Site Viewer loads the raw file for geometry, but our logic
    % above handles the calculations for Ray Tracing.
    viewer = siteviewer(Basemap="openstreetmap", Buildings=filename);
end

%% 8. Create gNB
gNBLatLon = [mean(latROILim) mean(lonROILim)];
lambda = physconst("LightSpeed")/fc;
txArray = phased.URA(Size=txArraySize,ElementSpacing=0.5*lambda);
PtxW = db2pow(PtxdBm-30);

txHeight = 30; % meters (example macro/pole height)

tx = txsite(Latitude=gNBLatLon(1),Longitude=gNBLatLon(2), ...
    TransmitterPower=PtxW, ...
    TransmitterFrequency=fc, ...
    Antenna=txArray, ...
    AntennaAngle=[90; 0], ...
    AntennaHeight=txHeight);
show(tx)

%% 9. Generate UE Locations & Coverage
ueLocations = ROI.GenerateRandomDrops(numberUEs);

% Check internet for terrain data
try
    java.net.InetAddress.getByName('www.google.com');
    pmCoverage = propagationModel("longley-rice");
    cov = coverage(tx, pmCoverage, SignalStrengths=-110:-70, MaxRange=2000);
catch
    warning("No internet. Skipping coverage plot.");
end

%% 10. Create UEs & Ray Tracing
ueHeights = 30 * ones(1,numberUEs); % or random drone heights
rx = rxsite(Latitude=ueLocations(:,1),  ...
            Longitude=ueLocations(:,2), ...
            AntennaAngle=[0; 0], ...
            AntennaHeight=ueHeights);
nUEs = length(rx);
for n = 1:nUEs
    rx(n).Antenna = phased.URA(Size=rxArraySize,ElementSpacing=0.5*lambda);
end

% Ray Tracing
pm = propagationModel("raytracing", ...
    MaxNumReflections=maxNumReflections, ...
    MaxNumDiffractions=maxNumDiffractions);

fprintf('\n========================================\n');
fprintf('PHASE 1: RAY TRACING\n');
fprintf('========================================\n');
% --- Performance improvement: batched parallel ray tracing (keeps realism) ---
% Motivation:
% - A single raytrace(tx, rx, pm) call may not saturate all CPU cores.
% - Splitting receivers into batches and tracing them in parfor introduces
%   task-level parallelism and typically reduces wall-clock time.
%
% Tuning:
% - batchSize: try 50/100/200/500 depending on RAM and overhead.
% - NumWorkers: use as many as practical for your CPU/license.
%
% NOTE: This preserves MaxNumReflections/MaxNumDiffractions and geometry.

% Ensure parallel pool is running
poolobj = gcp('nocreate');
if isempty(poolobj)
    numCores = feature('numcores');
    parpool('local', numCores);
end

batchSize = 200; % <-- TUNE THIS
numBatches = ceil(nUEs / batchSize);
rays = cell(nUEs, 1);

% Avoid repeatedly broadcasting heavy objects into workers
txConst = parallel.pool.Constant(tx);
pmConst = parallel.pool.Constant(pm);

tic;
% NOTE (parfor variable classification):
% Assigning a variable-length slice like rays(i1:i2) inside parfor can cause
% "Unable to classify variable" errors. Instead, each worker writes its
% output to a fixed-index cell, then we stitch results afterwards.
raysBatches = cell(numBatches, 1);
parfor b = 1:numBatches
    i1 = (b - 1) * batchSize + 1;
    i2 = min(b * batchSize, nUEs);
    rxBatch = rx(i1:i2);

    raysBatch = raytrace(txConst.Value, rxBatch, pmConst.Value);
    raysBatches{b} = raysBatch(:);
end

% Stitch batches back into the full rays cell array (serial, fast)
for b = 1:numBatches
    i1 = (b - 1) * batchSize + 1;
    i2 = min(b * batchSize, nUEs);
    rays(i1:i2) = raysBatches{b};
end
perfStats.rayTracingTime = toc;
fprintf('✓ Ray Tracing (batched parfor): %.2f seconds\n', perfStats.rayTracingTime);

%% ---- Ray plots ----

% 1) Minimal plot for a single UE's rays
% ueToPlot = 1;  % pick any UE index you want (1..nUEs)
% 
% if ueToPlot <= numel(rays) && ~isempty(rays{ueToPlot})
%     %figure("Name","Ray Tracing Paths (Single UE)");
%     plot(rays{ueToPlot});
%     title(sprintf("Rays: tx -> UE #%d", ueToPlot));
% else
%     warning("No rays found for UE #%d (empty rays cell).", ueToPlot);
% end

% 2) Multiple UEs subset plot (balanced by path loss)
% Instead of a purely random subset, sample UEs from three bins:
%   - Best:  PathLoss < 85 dB
%   - Mid:   85 <= PathLoss <= 105 dB
%   - Worst: PathLoss > 105 dB (including Inf)
%
% Each UE is binned by its best available path loss:
%   lossMetric(k) = min([rays{k}.PathLoss])
% (Swap min -> median/mean if you want "typical" behavior.)

lossBestMax = 85;
lossMidMax  = 105;

totalToPlot = 21;                 % total UEs to plot (target)
perBin = ceil(totalToPlot/3);     % target per bin

lossMetric = inf(numel(rays),1);
for k = 1:numel(rays)
    if ~isempty(rays{k})
        pl = [rays{k}.PathLoss];
        lossMetric(k) = min(pl);
    end
end

idxBest  = find(lossMetric < lossBestMax);
idxMid   = find(lossMetric >= lossBestMax & lossMetric <= lossMidMax);
idxWorst = find(lossMetric > lossMidMax); % includes Inf

sampleN = @(idx, N) idx(randperm(numel(idx), min(N, numel(idx))));

selBest  = sampleN(idxBest,  perBin);
selMid   = sampleN(idxMid,   perBin);
selWorst = sampleN(idxWorst, perBin);

idxToPlot = unique([selBest; selMid; selWorst], "stable");

fprintf("Balanced sample: best=%d, mid=%d, worst=%d (total=%d)\n", ...
    numel(selBest), numel(selMid), numel(selWorst), numel(idxToPlot));

hold on;
plottedCount = 0;
for ii = 1:numel(idxToPlot)
    k = idxToPlot(ii);
    if ~isempty(rays{k})
        plot(rays{k}, "Map", viewer);
        plottedCount = plottedCount + 1;
    end
end

title(sprintf("Rays plotted for %d/%d selected UEs", plottedCount, numel(idxToPlot)));
hold off;
%% ------------------------

%% 11. GPU-Accelerated Signal Processing & Precoding
fprintf('\n========================================\n');
fprintf('PHASE 2: CHANNEL MATRIX & SVD PRECODING\n');
fprintf('========================================\n');
carrier = pre6GCarrierConfig(NSizeGrid=NRB);
% Channel Matrix Calculation
tic;
H = calculateChannelMatrix_optimized(carrier, tx, rx, rays, useGPU);
perfStats.channelMatrixTime = toc;
fprintf('✓ Channel Matrix: %.2f seconds\n', perfStats.channelMatrixTime);
% GPU-Accelerated SVD Precoding
tic;
if useGPU
    fprintf('Computing SVD on GPU...\n');
    H_gpu = gpuArray(H);
    [Wrx_gpu, S_gpu, Wtx_gpu] = pagesvd(H_gpu);
    % Gather only what we need
    Wrx = gather(Wrx_gpu);
    Wtx = gather(Wtx_gpu);
    S = gather(S_gpu);
    % Clear GPU arrays
    clear H_gpu Wrx_gpu S_gpu Wtx_gpu;
else
    [Wrx, S, Wtx] = pagesvd(H);
end
perfStats.svdTime = toc;
fprintf('✓ SVD Precoding: %.2f seconds\n', perfStats.svdTime);

% Signal Power Calculation (Parallelized)
tic;
ueSignalPowerdBm = calculateSignalPower_optimized(tx, rx, rays, Wtx, Wrx, useGPU);
ueSignalPowerW = dBm2W(ueSignalPowerdBm);
perfStats.signalPowerTime = toc;
fprintf('✓ Signal Power Calculation: %.2f seconds\n', perfStats.signalPowerTime);

% Interfering gNBs (Scaled to ROI)
interfBSTemplate = [41.884085,-87.637310; 41.885208,-87.625557; 41.877766,-87.635363; 41.877684,-87.625858];
origCenter = mean(interfBSTemplate);
origHeight = max(interfBSTemplate(:,1)) - min(interfBSTemplate(:,1));
origWidth = max(interfBSTemplate(:,2)) - min(interfBSTemplate(:,2));
roiCenterLat = mean(latROILim);
roiCenterLon = mean(lonROILim);
roiHeight = abs(diff(latROILim));
roiWidth = abs(diff(lonROILim));
scaleFactor = min(roiHeight/origHeight, roiWidth/origWidth);
buffer = 0.9;
finalScale = scaleFactor * buffer;
interfBS = (interfBSTemplate - origCenter) * finalScale + [roiCenterLat, roiCenterLon];

%interfBSTemplate = [41.884085,-87.637310; 41.885208,-87.625557; 41.877766,-87.635363; 41.877684,-87.625858];
%origCenter = mean(interfBSTemplate);
%scaleFactor = min(abs(diff(latROILim))/0.006, abs(diff(lonROILim))/0.009) * 0.9;
%interfBS = (interfBSTemplate - origCenter) * scaleFactor + [gNBLatLon(1), gNBLatLon(2)];

txInterf = txsite(Latitude=interfBS(:,1),Longitude=interfBS(:,2), ...
    TransmitterFrequency=fc, ...
    TransmitterPower=dBm2W(PtxInterfdBm));
show(txInterf)

% Calculate Interference (Parallelized)
fprintf('\n========================================\n');
fprintf('PHASE 3: INTERFERENCE CALCULATION\n');
fprintf('========================================\n');
tic;
numInterf = length(txInterf);
interfPowerdBm = zeros(nUEs, numInterf);
% Parallel interference calculation
parfor n = 1:numInterf
    interfPowerdBm(:, n) = sigstrength(rx, txInterf(n), pm);
end
ueInterfPowerW = sum(dBm2W(interfPowerdBm), 2);
perfStats.interferenceTime = toc;
fprintf('✓ Interference Calculation: %.2f seconds\n', perfStats.interferenceTime);

%% 12. SINR Calculation & Results
fprintf('\n========================================\n');
fprintf('PHASE 4: SINR & VISUALIZATION\n');
fprintf('========================================\n');
tic;
noisePowerW = dBm2W(Noc+10*log10(carrier.NSizeGrid*12*carrier.SubcarrierSpacing*1e3));
SINR = 10*log10(ueSignalPowerW./(ueInterfPowerW+noisePowerW));

% Display Table
isLoS = zeros(nUEs,1);
for k=1:nUEs, if ~isempty(rays{k}), isLoS(k)=any([rays{k}.LineOfSight]); end, end
varNames = ["UE" "Signal(dBm)" "LOS" "Interf(dBm)" "SINR"];
SINRTable = table((1:nUEs).', ueSignalPowerdBm, isLoS, W2dBm(ueInterfPowerW), SINR, VariableNames=varNames);
disp(SINRTable);

% Plot SINR Map
ROI.plotMap(true,ueLocations,SINR,[tx.Latitude tx.Longitude],interfBS);
FigSINR = gcf; 

% Save Results to Subfolders
% 1. Save SINR Map Figure
try
    exportgraphics(FigSINR, fullfile(figsDir, baseFilename + "_SINRMap.png"), 'Resolution', 300);
catch
    saveas(FigSINR, fullfile(figsDir, baseFilename + "_SINRMap.fig"));
end

% 2. Save a REOPENABLE VIEWER RECIPE (supported for your siteviewer class)
% Your siteviewer object does not support save(viewer, ...). Instead we store:
% - OSM file used to build the scene
% - camera parameters (so the view reopens identical)
% - indices of the ray-tracing subset (so we can rerun only that subset later)
% - UE locations (so we rebuild rx sites for the exact same points)
viewerDir = fullfile(resultsDir, 'ViewerSessions', char(place), num2str(numberUEs));
if ~exist(viewerDir, 'dir'), mkdir(viewerDir); end

viewerRecipeFile = fullfile(viewerDir, 'siteviewer_recipe.mat');

viewerRecipe = struct();
viewerRecipe.place = place;
viewerRecipe.numberUEs = numberUEs;
viewerRecipe.fc = fc;
viewerRecipe.latROILim = latROILim;
viewerRecipe.lonROILim = lonROILim;
% Store OSM path as project-relative (folder is stable inside the repo)
viewerRecipe.osmFile = char(filename);
viewerRecipe.basemap = "openstreetmap";
viewerRecipe.savedAt = datetime;

% Save the subset indices we plotted (defined above in the balanced-sample plotting section)
viewerRecipe.raySubsetIdx = idxToPlot;

% Save UE locations so the subset receivers can be rebuilt exactly
viewerRecipe.ueLocations = ueLocations;

% Camera (functions exist for your class: campos/camheight/camheading/campitch/camroll)
viewerRecipe.campos    = campos(viewer);
viewerRecipe.camheight = camheight(viewer);
viewerRecipe.heading   = camheading(viewer);
viewerRecipe.pitch     = campitch(viewer);
viewerRecipe.roll      = camroll(viewer);

try
    save(viewerRecipeFile, 'viewerRecipe');
    fprintf('✓ Site Viewer recipe saved: %s\n', viewerRecipeFile);
catch ME
    warning('Could not save Site Viewer recipe (%s): %s', class(ME), char(ME.message));
end

% To reopen later, rerun rays only for the subset, and export a dynamic ray video:
%   Use a STANDALONE script file (no function call needed).
%   Create a new file in your project root named:
%       open_saved_siteviewer_with_rays.m
%   and paste the script template below.
%   Then you can run it directly (F5 / Run).
%
% -------------------- Replay script (standalone) --------------------
% %%%% FILE: open_saved_siteviewer_with_rays.m %%%%
% close all; clear; clc
%
% % (1) Locate the saved recipe (stable path)
% viewerRecipeFile = fullfile(sixgRepositoryPath('results'),'ViewerSessions','Tokyo','4000','siteviewer_recipe.mat');
%
% % (Optional) Video output
% outVideoFile = fullfile(sixgRepositoryPath('results'),'ViewerSessions','Tokyo','4000','raytrace_replay.mp4');
%
% S = load(viewerRecipeFile, "viewerRecipe");
% R = S.viewerRecipe;
%
% % (2) Recreate viewer from OSM (interactive)
% viewer = siteviewer(Basemap=R.basemap, Buildings=R.osmFile);
%
% % (3) Restore camera
% campos(viewer, R.campos);
% camheight(viewer, R.camheight);
% camheading(viewer, R.heading);
% campitch(viewer, R.pitch);
% camroll(viewer, R.roll);
% drawnow;
%
% % (4) Recreate tx/rx for subset and rerun raytrace only for subset
% fc = R.fc;
% lambda = physconst('LightSpeed')/fc;
%
% txArraySize = [4 4];
% rxArraySize = [2 2];
%
% gNBLatLon = [mean(R.latROILim) mean(R.lonROILim)];
% txHeight = 30;
%
% PtxdBm = 40;
% PtxW = db2pow(PtxdBm - 30);
%
% txArray = phased.URA(Size=txArraySize, ElementSpacing=0.5*lambda);
% tx = txsite(Latitude=gNBLatLon(1), Longitude=gNBLatLon(2), ...
%     TransmitterPower=PtxW, TransmitterFrequency=fc, ...
%     Antenna=txArray, AntennaAngle=[90; 0], AntennaHeight=txHeight);
%
% idx = R.raySubsetIdx(:);
% subsetLoc = R.ueLocations(idx, :);
% ueHeights = 30 * ones(size(subsetLoc,1), 1);
%
% rx = rxsite(Latitude=subsetLoc(:,1), Longitude=subsetLoc(:,2), ...
%     AntennaAngle=[0; 0], AntennaHeight=ueHeights);
% for k = 1:numel(rx)
%     rx(k).Antenna = phased.URA(Size=rxArraySize, ElementSpacing=0.5*lambda);
% end
%
% pm = propagationModel('raytracing', MaxNumReflections=3, MaxNumDiffractions=1);
% raysSubset = raytrace(tx, rx, pm);
%
% % (5) Dynamic drawing + video
% v = VideoWriter(outVideoFile, 'MPEG-4');
% v.FrameRate = 10;
% v.Quality = 95;
% open(v);
%
% fig = gcf; % best-effort capture
%
% clearMap(viewer);
% for i = 1:numel(raysSubset)
%     if ~isempty(raysSubset{i})
%         plot(raysSubset{i}, 'Map', viewer);
%         drawnow;
%         for f = 1:3
%             frame = getframe(fig);
%             writeVideo(v, frame);
%         end
%     end
% end
% for f = 1:v.FrameRate
%     frame = getframe(fig);
%     writeVideo(v, frame);
% end
% close(v);
% fprintf('✓ Replay saved: %s\n', outVideoFile);
% %%%% END FILE %%%%
% -------------------------------------------------------------------
perfStats.visualizationTime = toc;
fprintf('✓ Visualization: %.2f seconds\n', perfStats.visualizationTime);


%% Performance Summary & Report
perfStats.totalTime = toc; % Total time from start
fprintf('\n========================================\n');
fprintf('PERFORMANCE SUMMARY\n');
fprintf('========================================\n');
fprintf('Configuration:\n');
fprintf('  - UEs: %d\n', numberUEs);
fprintf('  - GPU Enabled: %s\n', string(useGPU));
fprintf('  - Parallel Workers: %d\n', perfStats.numWorkers);
fprintf('\n');
fprintf('Timing Breakdown:\n');
if isfield(perfStats, 'rayTracingTime')
    fprintf('  1. Ray Tracing:          %8.2f sec (%5.1f%%)\n', ...
        perfStats.rayTracingTime, 100*perfStats.rayTracingTime/perfStats.totalTime);
else
    fprintf('  1. Ray Tracing:          N/A\n');
end
fprintf('  2. Channel Matrix:       %8.2f sec (%5.1f%%)\n', ...
    perfStats.channelMatrixTime, 100*perfStats.channelMatrixTime/perfStats.totalTime);
fprintf('  3. SVD Precoding:        %8.2f sec (%5.1f%%)\n', ...
    perfStats.svdTime, 100*perfStats.svdTime/perfStats.totalTime);
fprintf('  4. Signal Power:         %8.2f sec (%5.1f%%)\n', ...
    perfStats.signalPowerTime, 100*perfStats.signalPowerTime/perfStats.totalTime);
fprintf('  5. Interference:         %8.2f sec (%5.1f%%)\n', ...
    perfStats.interferenceTime, 100*perfStats.interferenceTime/perfStats.totalTime);
fprintf('  6. Visualization:        %8.2f sec (%5.1f%%)\n', ...
    perfStats.visualizationTime, 100*perfStats.visualizationTime/perfStats.totalTime);
fprintf('  ----------------------------------------\n');
fprintf('  TOTAL:                   %8.2f sec\n', perfStats.totalTime);
fprintf('  Throughput:              %8.2f UEs/sec\n', nUEs/perfStats.totalTime);
fprintf('\n');
% Save performance statistics
save(fullfile(dataDir, baseFilename + "_PerfStats.mat"), 'perfStats');
% Display resource utilization
if useGPU
    fprintf('GPU Statistics:\n');
    fprintf('  - Peak Memory Used: %.2f GB\n', ...
        (gpu.TotalMemory - gpuDevice().AvailableMemory)/1e9);
    fprintf('  - Memory Remaining: %.2f GB\n', gpuDevice().AvailableMemory/1e9);
end
fprintf('\n========================================\n');
fprintf('Simulation Complete! Results saved in:\n');
fprintf('  %s\n', resultsDir);
fprintf('========================================\n');

%% --- LOCAL FUNCTIONS (Physics) ---
function yW = dBm2W(ydBm)
    yW = 10.^((ydBm-30)/10);
end
function ydBm = W2dBm(yW)
    ydBm = pow2db(yW)+30;
end

function H = calculateChannelMatrix_optimized(carrier, tx, rx, rays, useGPU)
% calculateChannelMatrix_optimized
% Fix: avoid GPU work inside PARFOR (prevents GPU contention across workers).
% Strategy:
%   - PARFOR does CPU-only channel estimation (produces hest).
%   - Large hest tensors are returned to client in a cell array.
%   - Client performs batched GPU mean-reduction (one/few big kernels).
%
% Notes:
%   - Preserves your original math: squeeze(mean(hest,[1 2])).
%   - If some UEs produce different-sized hest, the GPU batching block will
%     fail at cat(...). If that happens, tell me the sizes and I'll adapt it.

    ofdmInfo = nrOFDMInfo(carrier);
    fs = ofdmInfo.SampleRate;

    nTx = prod(tx.Antenna.Size);
    nRx = prod(rx(1).Antenna.Size);
    PtxPerAnt = tx.TransmitterPower / nTx;

    nUEs = length(rx);
    H = zeros(nRx, nTx, nUEs);

    % Batch processing to manage memory
    batchSize = 100; % Process 100 UEs at a time
    numBatches = ceil(nUEs / batchSize);

    fprintf('Processing %d UEs in %d batches...\n', nUEs, numBatches);

    % Threshold for deciding whether we defer reduction to GPU on client
    bigHestThresh = 1e5;

    % GPU reduction batch size (tune based on GPU RAM; RTX 3060 Ti: start 4~16)
    gpuBatchSize = 8;

    for batchIdx = 1:numBatches
        startIdx = (batchIdx - 1) * batchSize + 1;
        endIdx   = min(batchIdx * batchSize, nUEs);
        batchIndices = startIdx:endIdx;

        fprintf('  Batch %d/%d (UEs %d-%d)...\n', batchIdx, numBatches, startIdx, endIdx);

        % Parallel processing within batch
        nb = length(batchIndices);
        H_batch = zeros(nRx, nTx, nb);

        % Create local copies for parfor to avoid broadcast variable issues
        rays_local = rays(batchIndices);
        rx_local   = rx(batchIndices);

        % Store only the "large" hest tensors for client-side GPU reduction
        hestStore = cell(1, nb);

        parfor idx = 1:nb
            if ~isempty(rays_local{idx})
                try
                    % Create channel object
                    ch = comm.RayTracingChannel(rays_local{idx}, tx, rx_local(idx));
                    ch.SampleRate = fs;
                    ch.NormalizeImpulseResponses = false;
                    ch.NormalizeChannelOutputs = false;
                    ch.ChannelFiltering = false;
                    ch.NumSamples = sum(ofdmInfo.SymbolLengths(1:14));

                    cir = ch();
                    chInfo = ch.info();
                    pathFilters = chInfo.ChannelFilterCoefficients;
                    K = ofdmInfo.Nfft.^2 / (carrier.NSizeGrid * 12);

                    % Channel estimation
                    hest = sqrt(nTx) * sqrt(PtxPerAnt) * sqrt(K) * ...
                           nrPerfectChannelEstimate(carrier, cir, pathFilters.');

                    % --- KEY FIX: NO GPU WORK INSIDE PARFOR ---
                    if useGPU && numel(hest) > bigHestThresh
                        % Defer mean-reduction to client GPU in batches
                        hestStore{idx} = hest;
                    else
                        % Small tensors: reduce on CPU in worker (cheap)
                        H_batch(:, :, idx) = squeeze(mean(hest, [1 2]));
                    end

                catch ME
                    warning('Channel calculation failed for batch UE %d: %s', idx, ME.message);
                end
            end
        end

        % --- Client-side GPU mean-reduction (batched) ---
        if useGPU
            for b = 1:gpuBatchSize:nb
                j1 = b;
                j2 = min(b + gpuBatchSize - 1, nb);
                jdx = j1:j2;

                % Only process indices where hestStore is non-empty
                valid = ~cellfun(@isempty, hestStore(jdx));
                if ~any(valid)
                    continue;
                end
                jdx = jdx(valid);

                % Stack into one tensor so GPU does one/few large reductions
                % hest dims are expected consistent across UEs:
                %   hest: [Nsc x Nsym x nRx x nTx]
                Hb = cat(5, hestStore{jdx});      % [Nsc x Nsym x nRx x nTx x nUEbatch]
                Hb_gpu = gpuArray(Hb);

                % Mean over dimensions 1 and 2 (same as your original)
                Hm_gpu = mean(Hb_gpu, [1 2]);     % [1 x 1 x nRx x nTx x nUEbatch]

                % Convert to [nRx x nTx x nUEbatch]
                Hm = gather(squeeze(Hm_gpu));

                % Write back
                H_batch(:, :, jdx) = Hm;

                % Free GPU memory
                clear Hb Hb_gpu Hm_gpu Hm;
            end

            % Optional sync every few batches (avoid too-frequent waits)
            if mod(batchIdx, 5) == 0
                wait(gpuDevice);
            end
        end

        % Store batch results
        H(:, :, batchIndices) = H_batch;
    end
end

function ueSignalPowerdBm = calculateSignalPower_optimized(tx, rx, rays, Wtx, Wrx, useGPU)
    % Parallelized signal power calculation with optional GPU acceleration
    % Processes UEs in parallel for significant speedup
    
    nUEs = length(rx);
    fc = tx.TransmitterFrequency;
    PtxdBm = W2dBm(tx.TransmitterPower);
    ueSignalPowerdBm = zeros(nUEs, 1);
    
    % Pre-allocate and set antenna taper (avoid doing this in parfor)
    tx.Antenna.Taper = 1;
    
    % Parallel computation across all UEs
    parfor ueIdx = 1:nUEs
        if ~isempty(rays{ueIdx})
            try
                % Create local copy of rx to avoid parfor issues
                rxLocal = rx(ueIdx);
                rxLocal.Antenna.Taper = 1;
                
                % AoD and AoA angles
                AoD = rotateAngles(tx.AntennaAngle, [rays{ueIdx}.AngleOfDeparture]);
                AoA = rotateAngles(rxLocal.AntennaAngle, [rays{ueIdx}.AngleOfArrival]);
                
                % Weights
                wtx = Wtx(:, 1, ueIdx).';
                wrx = Wrx(:, 1, ueIdx).';
                
                % Directivity calculations
                txDirectivity = directivity(tx.Antenna, fc, AoD, "Weights", wtx.');
                rxDirectivity = directivity(rxLocal.Antenna, fc, AoA, "Weights", wrx.');
                
                % Power calculations (vectorized)
                pathLoss = [rays{ueIdx}.PathLoss];
                phaseShift = [rays{ueIdx}.PhaseShift];
                
                rxPowerdBW = PtxdBm - 30 + txDirectivity' + rxDirectivity' - pathLoss;
                rxSignalLevel = exp(1i * phaseShift) .* 10.^(rxPowerdBW / 20);
                
                ueSignalPowerdBm(ueIdx) = W2dBm(abs(sum(rxSignalLevel)).^2);
            catch ME
                warning('Signal power calculation failed for UE %d: %s', ueIdx, ME.message);
                ueSignalPowerdBm(ueIdx) = -Inf;
            end
        else
            ueSignalPowerdBm(ueIdx) = -Inf;
        end
    end
    
    % Optional: GPU acceleration for final statistics (if large dataset)
    if useGPU && nUEs > 1000
        % Already computed on CPU via parfor, which is typically faster
        % GPU would be beneficial if we had large matrix operations
    end
end

function azElAngle = rotateAngles(arrayAngle,rayAngles)
    % Rotates azimuth/elevation angles from RAYANGLES to local coordinate
    % system (LCS) angles specified by ARRAYANGLE
    
    % Antenna array angle
    alpha = arrayAngle(1); % Azimuth (bearing) angle in degrees
    beta = arrayAngle(2);  % Elevation (downtilt) angle in degrees
    
    % Ray angles from global coordinate system (GCS)
    az = rayAngles(1,:)';
    el = rayAngles(2,:)';
    
    % Azimuth rotation around a-axis: x --> y, y --> x, z stays
    % azRot = [cosd(alpha) sind(alpha) 0; -sind(alpha) cosd(alpha) 0; 0 0 1];
    azRot = rotz(-alpha);
    
    % Elevation rotation around y-axis: x --> z, z --> x, y stays
    % elRot = [cosd(beta) 0 sind(beta); 0 1 0; -sind(beta) 0 cosd(beta)];
    elRot = roty(beta);
    
    % Local axes from the two rotations
    R = (elRot * azRot)';
    
    % Convert spherical angles in degrees from GCS to LCS
    angLCS = global2localcoord( ...
        [az(:), el(:), ones(length(az), 1)]', 'ss', zeros(3,1), R);
    
    % Get azimuth and elevation angles in LCS
    azElAngle = angLCS(1:2,:);
end







