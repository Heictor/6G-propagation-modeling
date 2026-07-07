function results = runSINR3D(cityName, numberUEs, heights_m, params)
%RUNSINR3D Volumetric (3D) SINR dataset generator — Option A (recompute rays per height).
%
%   results = runSINR3D("Tokyo", 2000, [1.5 5 10 20 30 50 80 100], params)
%
%   Fixed parameters (task spec): 14 GHz FR3, ray tracing (3 refl / 1 diffr),
%   serving gNB at ROI center (30 m, 40 dBm, 4x4 URA), scaled-template
%   interferers (43 dBm), 2x2 URA receivers, 52 NRB, Noc = -145 dBm.
%
%   Output .mat: Results/Data/<City>/<N>/SINR_3D_<City>_<N>.mat
%   containing ueLocations (Nx2), heights_m (Kx1), SINR_dB (NxK)
%   + diagnostics: Signal_dBm, Interference_dBm, isLoS, minPathLoss_dB, perfStats.

%% 0. Parameters & defaults
if nargin < 4, params = struct(); end
params = setDefault(params, 'seed',         'default'); % rng seed -> reproducible UE drops
params = setDefault(params, 'useGPU',       []);        % [] = auto-detect
params = setDefault(params, 'rayBatchSize', 200);       % UEs per parallel ray-tracing batch
params = setDefault(params, 'exportCSV',    true);      % flattened CSV for Python/ML
params = setDefault(params, 'makePlots',    true);      % sanity plots
params = setDefault(params, 'resultsDir',   'Results');

% ---- Fixed system parameters (constant for the whole simulation) ----
fc                 = 14e9;    % 14 GHz (FR3)
PtxdBm             = 40;      % serving gNB
PtxInterfdBm       = 43;      % interfering gNBs
Noc                = -145;    % dBm
NRB                = 52;
maxNumReflections  = 3;
maxNumDiffractions = 1;
txArraySize        = [4 4];
rxArraySize        = [2 2];
txHeight           = 30;      % serving gNB height (FIXED across all runs)

cityName  = string(cityName);
heights_m = heights_m(:);     % force Kx1 column
K = numel(heights_m);
N = numberUEs;

%% 1. City -> OSM file + ROI limits
switch cityName
    case "Tokyo"
        filename  = "Tokyo.osm";
        latROILim = [35.68280 35.69460];
        lonROILim = [139.72856 139.75384];
    case "AvenidaPaulista"
        filename  = "AvenidaPaulista.osm";
        latROILim = [-23.569061 -23.560555];
        lonROILim = [-46.657155 -46.647595];
    case "Chicago"
        filename  = "chicago.osm";
        latROILim = [41.8781 41.8845];
        lonROILim = [-87.6354 -87.6279];
    otherwise
        error("City not recognized: %s", cityName);
end

%% 2. GPU & parallel setup
useGPU = params.useGPU;
if isempty(useGPU)
    useGPU = gpuDeviceCount > 0;
end
if useGPU
    try
        gpu = gpuDevice(1); reset(gpu);
        fprintf('✓ GPU: %s (%.2f GB free)\n', gpu.Name, gpu.AvailableMemory/1e9);
    catch
        warning('GPU init failed. Falling back to CPU.');
        useGPU = false;
    end
end
poolobj = gcp('nocreate');
if isempty(poolobj)
    parpool('local', feature('numcores'));
    poolobj = gcp();
end

perfStats = struct();
perfStats.useGPU     = useGPU;
perfStats.numWorkers = poolobj.NumWorkers;
perfStats.perHeight  = struct('height_m', {}, 'rayTracingTime', {}, ...
    'channelMatrixTime', {}, 'svdTime', {}, 'signalPowerTime', {}, ...
    'interferenceTime', {});
totalTimer = tic;

%% 3. Output folders
dataDir = fullfile(params.resultsDir, "Data", cityName, string(N));
figsDir = fullfile(params.resultsDir, "Figures", cityName, string(N));
if ~exist(dataDir, 'dir'), mkdir(dataDir); end
if ~exist(figsDir, 'dir'), mkdir(figsDir); end

%% 4. ROI + building processing (same pipeline as SINR6G_Optimized.m)
addpath('.\Resources\OpenStreetMaps\')
ROI = RegionOfInterest(filename, latROILim, lonROILim);
ROI.buildings = process_osm_buildings(ROI.buildings);

%% 5. Serving gNB (fixed hardware & position for all heights)
gNBLatLon = [mean(latROILim) mean(lonROILim)];
lambda  = physconst("LightSpeed")/fc;
txArray = phased.URA(Size=txArraySize, ElementSpacing=0.5*lambda);
tx = txsite(Latitude=gNBLatLon(1), Longitude=gNBLatLon(2), ...
    TransmitterPower=db2pow(PtxdBm-30), ...
    TransmitterFrequency=fc, ...
    Antenna=txArray, ...
    AntennaAngle=[90; 0], ...
    AntennaHeight=txHeight);

%% 6. Interfering gNBs (scaled-template method, fixed for all heights)
interfBSTemplate = [41.884085,-87.637310; 41.885208,-87.625557; ...
                    41.877766,-87.635363; 41.877684,-87.625858];
origCenter = mean(interfBSTemplate);
origHeight = max(interfBSTemplate(:,1)) - min(interfBSTemplate(:,1));
origWidth  = max(interfBSTemplate(:,2)) - min(interfBSTemplate(:,2));
roiHeight  = abs(diff(latROILim));
roiWidth   = abs(diff(lonROILim));
finalScale = min(roiHeight/origHeight, roiWidth/origWidth) * 0.9;
interfBS   = (interfBSTemplate - origCenter) * finalScale ...
             + [mean(latROILim), mean(lonROILim)];
txInterf = txsite(Latitude=interfBS(:,1), Longitude=interfBS(:,2), ...
    TransmitterFrequency=fc, ...
    TransmitterPower=dBm2W_local(PtxInterfdBm));
numInterf = length(txInterf);

%% 7. Propagation model + carrier (fixed)
pm = propagationModel("raytracing", ...
    MaxNumReflections=maxNumReflections, ...
    MaxNumDiffractions=maxNumDiffractions);
carrier = pre6GCarrierConfig(NSizeGrid=NRB);
noisePowerW = dBm2W_local(Noc + 10*log10(carrier.NSizeGrid*12*carrier.SubcarrierSpacing*1e3));

%% 8. Generate & FREEZE UE horizontal coordinates (once per city)
rng(params.seed);
ueLocations = ROI.GenerateRandomDrops(N);   % Nx2 [lat lon], reused for ALL heights

%% 9. Preallocate output dataset (NxK)
SINR_dB          = NaN(N, K);
Signal_dBm       = NaN(N, K);
Interference_dBm = NaN(N, K);
isLoS            = false(N, K);
minPathLoss_dB   = Inf(N, K);

%% 10. Height sweep — recompute ray tracing + SINR at every height
txConst = parallel.pool.Constant(tx);
pmConst = parallel.pool.Constant(pm);

for k = 1:K
    z = heights_m(k);
    fprintf('\n========================================\n');
    fprintf('%s | Height %d/%d: %.1f m\n', cityName, k, K, z);
    fprintf('========================================\n');

    % (1) Rebuild rx at SAME lat/lon, NEW height
    rx = rxsite(Latitude=ueLocations(:,1), ...
                Longitude=ueLocations(:,2), ...
                AntennaAngle=[0; 0], ...
                AntennaHeight=z*ones(1, N));
    for n = 1:N
        rx(n).Antenna = phased.URA(Size=rxArraySize, ElementSpacing=0.5*lambda);
    end

    % (2) Ray tracing (RECOMPUTED per height, batched parfor)
    tRay = tic;
    batchSize  = params.rayBatchSize;
    numBatches = ceil(N / batchSize);
    raysBatches = cell(numBatches, 1);
    parfor b = 1:numBatches
        i1 = (b-1)*batchSize + 1;
        i2 = min(b*batchSize, N);
        raysBatch = raytrace(txConst.Value, rx(i1:i2), pmConst.Value);
        raysBatches{b} = raysBatch(:);
    end
    rays = cell(N, 1);
    for b = 1:numBatches
        i1 = (b-1)*batchSize + 1;
        i2 = min(b*batchSize, N);
        rays(i1:i2) = raysBatches{b};
    end
    rayTime = toc(tRay);

    % (3) Channel matrix + SVD precoding weights (RECOMPUTED per height)
    tCh = tic;
    H = calculateChannelMatrix_optimized(carrier, tx, rx, rays, useGPU);
    chTime = toc(tCh);

    tSvd = tic;
    if useGPU
        H_gpu = gpuArray(H);
        [Wrx_g, ~, Wtx_g] = pagesvd(H_gpu);
        Wrx = gather(Wrx_g); Wtx = gather(Wtx_g);
        clear H_gpu Wrx_g Wtx_g;
    else
        [Wrx, ~, Wtx] = pagesvd(H);
    end
    svdTime = toc(tSvd);

    % (4) Signal power (RECOMPUTED per height)
    tSig = tic;
    sig_dBm = calculateSignalPower_optimized(tx, rx, rays, Wtx, Wrx, useGPU);
    sigTime = toc(tSig);

    % (5) Interference (RECOMPUTED per height)
    tInt = tic;
    interfPowerdBm = zeros(N, numInterf);
    parfor n = 1:numInterf
        interfPowerdBm(:, n) = sigstrength(rx, txInterf(n), pm);
    end
    ueInterfPowerW = sum(dBm2W_local(interfPowerdBm), 2);
    intTime = toc(tInt);

    % (6) Noise & SINR
    ueSignalPowerW = dBm2W_local(sig_dBm);
    SINR = 10*log10(ueSignalPowerW ./ (ueInterfPowerW + noisePowerW));

    % (7) Store column k
    SINR_dB(:, k)          = SINR;
    Signal_dBm(:, k)       = sig_dBm;
    Interference_dBm(:, k) = W2dBm_local(ueInterfPowerW);
    for u = 1:N
        if ~isempty(rays{u})
            isLoS(u, k)          = any([rays{u}.LineOfSight]);
            minPathLoss_dB(u, k) = min([rays{u}.PathLoss]);
        end
    end

    % Per-height performance log
    perfStats.perHeight(k) = struct('height_m', z, ...
        'rayTracingTime', rayTime, 'channelMatrixTime', chTime, ...
        'svdTime', svdTime, 'signalPowerTime', sigTime, ...
        'interferenceTime', intTime);
    fprintf('✓ h=%.1fm done | ray %.1fs, ch %.1fs, svd %.2fs, sig %.1fs, interf %.1fs\n', ...
        z, rayTime, chTime, svdTime, sigTime, intTime);
end

perfStats.totalTime = toc(totalTimer);

%% 11. Save dataset
matFile = fullfile(dataDir, sprintf('SINR_3D_%s_%d.mat', cityName, N));
save(matFile, 'ueLocations', 'heights_m', 'SINR_dB', ...
    'Signal_dBm', 'Interference_dBm', 'isLoS', 'minPathLoss_dB', 'perfStats');
fprintf('\n✓ Dataset saved: %s\n', matFile);

% Optional flattened CSV for Python/ML
if params.exportCSV
    ue_id = repmat((1:N).', K, 1);
    lat   = repmat(ueLocations(:,1), K, 1);
    lon   = repmat(ueLocations(:,2), K, 1);
    hCol  = repelem(heights_m, N);
    T = table(repmat(cityName, N*K, 1), ue_id, lat, lon, hCol, SINR_dB(:), ...
        'VariableNames', {'city','ue_id','lat','lon','height_m','sinr_dB'});
    csvFile = fullfile(dataDir, sprintf('SINR_3D_%s_%d.csv', cityName, N));
    writetable(T, csvFile);
    fprintf('✓ CSV exported: %s\n', csvFile);
end

%% 12. Sanity plots (quick validation)
if params.makePlots
    % (a) SINR vs height for a sample UE
    fig1 = figure('Color','w');
    ueSample = find(all(~isnan(SINR_dB), 2), 1);
    if isempty(ueSample), ueSample = 1; end
    plot(heights_m, SINR_dB(ueSample, :), '-o', 'LineWidth', 2);
    grid on;
    xlabel('UE height (m)'); ylabel('SINR (dB)');
    title(sprintf('%s — SINR vs height (UE #%d)', cityName, ueSample));
    exportgraphics(fig1, fullfile(figsDir, sprintf('SINR3D_%s_SINRvsHeight.png', cityName)), 'Resolution', 300);
    savefig(fig1, char(fullfile(figsDir, sprintf('SINR3D_%s_SINRvsHeight.fig', cityName))));
    close(fig1);

    % (b) Histograms: lowest vs highest height
    fig2 = figure('Color','w');
    hold on;
    histogram(SINR_dB(:,1),   'Normalization', 'pdf', 'FaceAlpha', 0.5);
    histogram(SINR_dB(:,end), 'Normalization', 'pdf', 'FaceAlpha', 0.5);
    grid on;
    legend(sprintf('h = %.1f m', heights_m(1)), sprintf('h = %.1f m', heights_m(end)));
    xlabel('SINR (dB)'); ylabel('PDF');
    title(sprintf('%s — SINR distribution: low vs high altitude', cityName));
    exportgraphics(fig2, fullfile(figsDir, sprintf('SINR3D_%s_Histograms.png', cityName)), 'Resolution', 300);
    savefig(fig2, char(fullfile(figsDir, sprintf('SINR3D_%s_Histograms.fig', cityName))));
    close(fig2);
end

%% 13. Return results struct
results = struct();
results.city             = cityName;
results.numberUEs        = N;
results.ueLocations      = ueLocations;
results.heights_m        = heights_m;
results.SINR_dB          = SINR_dB;
results.Signal_dBm       = Signal_dBm;
results.Interference_dBm = Interference_dBm;
results.isLoS            = isLoS;
results.minPathLoss_dB   = minPathLoss_dB;
results.perfStats        = perfStats;
results.matFile          = matFile;

fprintf('\n✓ %s complete in %.1f min (%d UEs x %d heights)\n', ...
    cityName, perfStats.totalTime/60, N, K);
end

%% ----- Local helpers -----
function params = setDefault(params, name, value)
    if ~isfield(params, name) || isempty(params.(name))
        params.(name) = value;
    end
end

function yW = dBm2W_local(ydBm)
    yW = 10.^((ydBm-30)/10);
end

function ydBm = W2dBm_local(yW)
    ydBm = pow2db(yW) + 30;
end

%% ----- Embedded compute helpers -----
% Copied from SINR6G_Optimized.m: these are script-local there and NOT
% visible to other files, so runSINR3D.m carries its own local copies.

function H = calculateChannelMatrix_optimized(carrier, tx, rx, rays, useGPU)
    % GPU-accelerated and parallelized channel matrix calculation
    % Uses batching and parallel processing for improved performance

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

    for batchIdx = 1:numBatches
        startIdx = (batchIdx - 1) * batchSize + 1;
        endIdx = min(batchIdx * batchSize, nUEs);
        batchIndices = startIdx:endIdx;

        % Parallel processing within batch
        H_batch = zeros(nRx, nTx, length(batchIndices));

        % Create local copies for parfor to avoid broadcast variable issues
        rays_local = rays(batchIndices);
        rx_local = rx(batchIndices);

        parfor idx = 1:length(batchIndices)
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

                    % GPU acceleration for averaging if enabled
                    if useGPU && numel(hest) > 1e5
                        hest_gpu = gpuArray(hest);
                        H_batch(:, :, idx) = gather(squeeze(mean(hest_gpu(:,:,:,:), [1 2])));
                    else
                        H_batch(:, :, idx) = squeeze(mean(hest(:,:,:,:), [1 2]));
                    end
                catch ME
                    warning('Channel calculation failed for batch UE %d: %s', idx, ME.message);
                end
            end
        end

        % Store batch results
        H(:, :, batchIndices) = H_batch;

        % Memory cleanup for GPU
        if useGPU && mod(batchIdx, 5) == 0
            wait(gpuDevice); % Ensure GPU operations complete
        end
    end
end

function ueSignalPowerdBm = calculateSignalPower_optimized(tx, rx, rays, Wtx, Wrx, useGPU)
    % Parallelized signal power calculation with optional GPU acceleration
    % Processes UEs in parallel for significant speedup

    nUEs = length(rx);
    fc = tx.TransmitterFrequency;
    PtxdBm = W2dBm_local(tx.TransmitterPower);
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

                ueSignalPowerdBm(ueIdx) = W2dBm_local(abs(sum(rxSignalLevel)).^2);
            catch ME
                warning('Signal power calculation failed for UE %d: %s', ueIdx, ME.message);
                ueSignalPowerdBm(ueIdx) = -Inf;
            end
        else
            ueSignalPowerdBm(ueIdx) = -Inf;
        end
    end
end

function azElAngle = rotateAngles(arrayAngle, rayAngles)
    % Rotates azimuth/elevation angles from RAYANGLES to local coordinate
    % system (LCS) angles specified by ARRAYANGLE

    % Antenna array angle
    alpha = arrayAngle(1); % Azimuth (bearing) angle in degrees
    beta = arrayAngle(2);  % Elevation (downtilt) angle in degrees

    % Ray angles from global coordinate system (GCS)
    az = rayAngles(1,:)';
    el = rayAngles(2,:)';

    % Azimuth rotation around a-axis: x --> y, y --> x, z stays
    azRot = rotz(-alpha);

    % Elevation rotation around y-axis: x --> z, z --> x, y stays
    elRot = roty(beta);

    % Local axes from the two rotations
    R = (elRot * azRot)';

    % Convert spherical angles in degrees from GCS to LCS
    angLCS = global2localcoord( ...
        [az(:), el(:), ones(length(az), 1)]', 'ss', zeros(3,1), R);

    % Get azimuth and elevation angles in LCS
    azElAngle = angLCS(1:2,:);
end