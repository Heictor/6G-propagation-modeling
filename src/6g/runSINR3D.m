function results = runSINR3D(cityName, numberUEs, heights_m, params)
%RUNSINR3D Generate the B0 volumetric dataset and B2 channel-cache inputs.
%
% B2-ready additions:
%   1. Retains Hdesired for every UE/height record.
%   2. Preserves the canonical height-major record order used by SINR_dB(:).
%   3. Optionally calculates array-aware interference covariance Rint_W.
%   4. Writes B2_ChannelCache_<City>_<N>.mat through saveB2ChannelCache.
%   5. Uses CPU/RAM-only execution: no GPU transfers or worker contention.
%   6. Uses one sliced parfor per channel pass and vectorized covariance.
%
% Required project files/toolboxes:
%   RegionOfInterest.m, process_osm_buildings.m, OSM files,
%   Communications Toolbox, 5G Toolbox, Phased Array System Toolbox,
%   RF Propagation, and Parallel Computing Toolbox.

if nargin < 4, params = struct(); end
params = setDefault(params,'seed','default');
params = setDefault(params,'useGPU',false); % retained for compatibility; GPU is intentionally disabled
params = setDefault(params,'rayBatchSize',[]);
params = setDefault(params,'batchesPerWorker',4);
params = setDefault(params,'exportCSV',true);
params = setDefault(params,'makePlots',true);
params = setDefault(params,'resultsDir',sixgRepositoryPath('results'));
params = setDefault(params,'saveB2Cache',true);
params = setDefault(params,'buildInterferenceCovariance',true);
params = setDefault(params,'skipExistingB2Cache',false);
params = setDefault(params,'reuseExistingB0Locations',true);

%% Fixed experiment configuration
fc = 14e9;
PtxdBm = 40;
PtxInterfdBm = 43;
Noc_dBmPerHz = -145;
NRB = 52;
maxNumReflections = 3;
maxNumDiffractions = 1;
txArraySize = [4 4];
rxArraySize = [2 2];
txHeight = 30;

cityName = canonicalCity(string(cityName));
heights_m = double(heights_m(:));
N = double(numberUEs);
K = numel(heights_m);
expectedHeights = [1.5 5:5:100]';

if params.saveB2Cache
    if K ~= numel(expectedHeights) || any(abs(heights_m-expectedHeights)>1e-9)
        error(['B2 cache generation must use the canonical 21-layer grid: ' ...
            '[1.5 5:5:100].']);
    end
end

%% City geometry
switch cityName
    case "Tokyo"
        filename = "Tokyo.osm";
        latROILim = [35.68280 35.69460];
        lonROILim = [139.72856 139.75384];
    case "SaoPaulo"
        filename = "SaoPaulo.osm";
        latROILim = [-23.569061 -23.560555];
        lonROILim = [-46.657155 -46.647595];
    case "Chicago"
        filename = "Chicago.osm";
        latROILim = [41.8781 41.8845];
        lonROILim = [-87.6354 -87.6279];
    otherwise
        error("Unsupported city: %s",cityName);
end

%% Compute resources — CPU/RAM only
% The dominant raytrace/channel APIs are CPU-bound. Small 4x16 page SVDs and
% covariance pages remain on CPU to avoid PCIe transfers and multi-worker GPU
% contention. A process-based pool is used because the radio/site objects are
% not guaranteed to support thread pools.
if params.useGPU
    warning('runSINR3D:B2CPUOnly', ...
        'params.useGPU is ignored. This B2 build intentionally uses CPU/RAM only.');
end
useGPU = false;
pool = gcp('nocreate');
if isempty(pool)
    pool = parpool('local',feature('numcores'));
end
if isempty(params.rayBatchSize)
    params.rayBatchSize = max(10,ceil(N/(pool.NumWorkers*params.batchesPerWorker)));
end
fprintf('CPU/RAM mode: %d process workers | ray batch size %d\n', ...
    pool.NumWorkers,params.rayBatchSize);

%% Output folders and resume behavior
dataDir = fullfile(params.resultsDir,"Data",cityName,string(N));
figDir = fullfile(params.resultsDir,"Figures",cityName,string(N));
cacheDir = fullfile(params.resultsDir,"B2_ChannelCache");
if ~isfolder(dataDir), mkdir(dataDir); end
if ~isfolder(figDir), mkdir(figDir); end
if ~isfolder(cacheDir), mkdir(cacheDir); end
cacheFile = fullfile(cacheDir,sprintf('B2_ChannelCache_%s_%d.mat',cityName,N));
if params.saveB2Cache && params.skipExistingB2Cache && isfile(cacheFile)
    fprintf('Skipping existing cache: %s\n',cacheFile);
    results = struct('city',cityName,'numberUEs',N,'b2CacheFile',cacheFile,'skipped',true);
    return;
end

%% ROI and radio objects
addpath(sixgRepositoryPath('maps'));
filename = fullfile(sixgRepositoryPath('maps'),filename);
ROI = RegionOfInterest(filename,latROILim,lonROILim);
ROI.buildings = process_osm_buildings(ROI.buildings);

lambda = physconst('LightSpeed')/fc;
txArray = phased.URA(Size=txArraySize,ElementSpacing=0.5*lambda);
gNBLatLon = [mean(latROILim) mean(lonROILim)];

tx = txsite(Latitude=gNBLatLon(1),Longitude=gNBLatLon(2), ...
    TransmitterPower=dBm2W_local(PtxdBm),TransmitterFrequency=fc, ...
    Antenna=txArray,AntennaAngle=[90;0],AntennaHeight=txHeight);

% Interferer locations: identical scaled-template geometry used by B0.
interfTemplate = [41.884085,-87.637310;41.885208,-87.625557; ...
    41.877766,-87.635363;41.877684,-87.625858];
origCenter = mean(interfTemplate);
origHeight = range(interfTemplate(:,1));
origWidth = range(interfTemplate(:,2));
scale = min(abs(diff(latROILim))/origHeight,abs(diff(lonROILim))/origWidth)*0.9;
interfBS = (interfTemplate-origCenter)*scale+gNBLatLon;

% Scalar/isotropic sites preserve the frozen B0 interference definition.
txInterfScalar = txsite(Latitude=interfBS(:,1).',Longitude=interfBS(:,2).', ...
    TransmitterFrequency=fc,TransmitterPower=dBm2W_local(PtxInterfdBm));
numInterf = numel(txInterfScalar);

% Separate array-aware sites are used only to obtain spatial covariance.
txInterfArray = cell(1,numInterf);
if params.buildInterferenceCovariance
    for j=1:numInterf
        arrayJ = phased.URA(Size=txArraySize,ElementSpacing=0.5*lambda);
        txInterfArray{j} = txsite(Latitude=interfBS(j,1),Longitude=interfBS(j,2), ...
            TransmitterFrequency=fc,TransmitterPower=dBm2W_local(PtxInterfdBm), ...
            Antenna=arrayJ,AntennaAngle=[90;0],AntennaHeight=txHeight);
    end
end

pm = propagationModel('raytracing',MaxNumReflections=maxNumReflections, ...
    MaxNumDiffractions=maxNumDiffractions);
carrier = pre6GCarrierConfig(NSizeGrid=NRB);
bandwidth_Hz = carrier.NSizeGrid*12*carrier.SubcarrierSpacing*1e3;
noisePowerW = dBm2W_local(Noc_dBmPerHz+10*log10(bandwidth_Hz));

%% Freeze UE horizontal positions
% Reuse the original B0 locations whenever possible. This is safer than
% relying only on the random seed and guarantees B2/B0 row correspondence.
existingB0File = fullfile(dataDir,sprintf('SINR_3D_%s_%d.mat',cityName,N));
if params.reuseExistingB0Locations && isfile(existingB0File)
    B0 = load(existingB0File,'ueLocations');
    if ~isfield(B0,'ueLocations') || ~isequal(size(B0.ueLocations),[N 2])
        error('Existing B0 file has invalid ueLocations: %s',existingB0File);
    end
    ueLocations = B0.ueLocations;
    fprintf('Reusing B0 UE locations: %s\n',existingB0File);
else
    rng(params.seed);
    ueLocations = ROI.GenerateRandomDrops(N);
    fprintf('Generated new reproducible UE locations for %s/%d.\n',cityName,N);
end

%% Dataset and B2 allocations
SINR_dB = NaN(N,K);
Signal_dBm = NaN(N,K);
Interference_dBm = NaN(N,K);
isLoS = false(N,K);
minPathLoss_dB = Inf(N,K);

nTx = prod(txArraySize);
nRx = prod(rxArraySize);
numRecords = N*K;
if params.saveB2Cache
    Hdesired = complex(zeros(nRx,nTx,numRecords,'single'));
    if params.buildInterferenceCovariance
        Rint_W = complex(zeros(nRx,nRx,numRecords,'single'));
    else
        Rint_W = [];
    end
else
    Hdesired = [];
    Rint_W = [];
end

perfStats = struct();
perfStats.useGPU = false;
perfStats.executionMode = 'CPU_RAM_ONLY';
perfStats.numWorkers = pool.NumWorkers;
perfStats.buildInterferenceCovariance = params.buildInterferenceCovariance;
perfStats.perHeight = struct('height_m',{},'servingRayTime',{}, ...
    'servingChannelTime',{},'svdTime',{},'signalTime',{}, ...
    'scalarInterferenceTime',{},'covarianceTime',{});
totalTimer = tic;

%% Height sweep
for k=1:K
    z = heights_m(k);
    fprintf('\n%s / %d UEs / height %d of %d (%.1f m)\n',cityName,N,k,K,z);

    rx = rxsite(Latitude=ueLocations(:,1).',Longitude=ueLocations(:,2).', ...
        AntennaAngle=[0;0],AntennaHeight=z*ones(1,N));
    for u=1:N
        rx(u).Antenna = phased.URA(Size=rxArraySize,ElementSpacing=0.5*lambda);
    end

    t=tic;
    rays = batchedRaytrace(tx,rx,pm,params.rayBatchSize);
    servingRayTime=toc(t);

    t=tic;
    H = calculateChannelMatrixParallel(carrier,tx,rx,rays);
    servingChannelTime=toc(t);

    % Preserve exact flattened order: all UEs at each successive height.
    recordIdx = (k-1)*N+(1:N);
    if params.saveB2Cache
        Hdesired(:,:,recordIdx)=single(H);
    end

    t=tic;
    [Wrx,~,Wtx]=pagesvd(H); % CPU page SVD; avoids GPU transfer overhead
    svdTime=toc(t);

    t=tic;
    sig_dBm=calculateSignalPowerBatched(tx,rx,rays,Wtx,Wrx);
    signalTime=toc(t);

    % Frozen B0 interference remains scalar sigstrength-based.
    t=tic;
    interfEach_dBm=zeros(N,numInterf);
    for j=1:numInterf
        interfEach_dBm(:,j)=sigstrength(rx,txInterfScalar(j),pm);
    end
    aggregateInterf_W=sum(dBm2W_local(interfEach_dBm),2);
    scalarInterferenceTime=toc(t);

    % Optional spatial covariance for interference-aware B2 receive beams.
    covarianceTime=0;
    if params.saveB2Cache && params.buildInterferenceCovariance
        t=tic;
        Rheight=complex(zeros(nRx,nRx,N,'single'));
        for j=1:numInterf
            fprintf('  covariance interferer %d/%d\n',j,numInterf);
            raysJ=batchedRaytrace(txInterfArray{j},rx,pm,params.rayBatchSize);
            Hj=calculateChannelMatrixParallel(carrier,txInterfArray{j},rx,raysJ);

            % Vectorized CPU page multiplication replaces N serial 4x16
            % products. Single precision reduces RAM traffic; B2 uses only
            % covariance ratios, while absolute interference remains anchored
            % to the frozen B0 scalar value.
            HjSingle=single(Hj);
            Rj=pagemtimes(HjSingle,'none',HjSingle,'ctranspose');
            Rheight=Rheight+Rj/single(size(HjSingle,2));
            clear Hj HjSingle Rj raysJ;
        end
        Rint_W(:,:,recordIdx)=Rheight;
        covarianceTime=toc(t);
    end

    signalW=dBm2W_local(sig_dBm);
    sinr=10*log10(signalW./(aggregateInterf_W+noisePowerW));
    SINR_dB(:,k)=sinr;
    Signal_dBm(:,k)=sig_dBm;
    Interference_dBm(:,k)=W2dBm_local(aggregateInterf_W);
    for u=1:N
        if ~isempty(rays{u})
            isLoS(u,k)=any([rays{u}.LineOfSight]);
            minPathLoss_dB(u,k)=min([rays{u}.PathLoss]);
        end
    end

    perfStats.perHeight(k)=struct('height_m',z, ...
        'servingRayTime',servingRayTime,'servingChannelTime',servingChannelTime, ...
        'svdTime',svdTime,'signalTime',signalTime, ...
        'scalarInterferenceTime',scalarInterferenceTime,'covarianceTime',covarianceTime);
    fprintf('  done: rays %.1fs | H %.1fs | SVD %.2fs | signal %.1fs | I %.1fs | Rint %.1fs\n', ...
        servingRayTime,servingChannelTime,svdTime,signalTime,scalarInterferenceTime,covarianceTime);
end
perfStats.totalTime=toc(totalTimer);

%% Save B0-compatible dataset
matFile=fullfile(dataDir,sprintf('SINR_3D_%s_%d.mat',cityName,N));
save(matFile,'ueLocations','heights_m','SINR_dB','Signal_dBm', ...
    'Interference_dBm','isLoS','minPathLoss_dB','perfStats','-v7.3');

if params.exportCSV
    ue_id=repmat((1:N).',K,1);
    lat=repmat(ueLocations(:,1),K,1);
    lon=repmat(ueLocations(:,2),K,1);
    height_m=repelem(heights_m,N);
    T=table(repmat(cityName,N*K,1),repmat(N,N*K,1),ue_id,lat,lon,height_m, ...
        SINR_dB(:),Signal_dBm(:),Interference_dBm(:),isLoS(:),minPathLoss_dB(:), ...
        'VariableNames',{'city','ue_count','ue_id','lat','lon','height_m','sinr_dB', ...
        'Signal_dBm','Interference_dBm','isLoS','minPathLoss_dB'});
    csvFile=fullfile(dataDir,sprintf('SINR_3D_%s_%d_enriched.csv',cityName,N));
    writetable(T,csvFile);
else
    csvFile="";
end

%% Save B2 cache
if params.saveB2Cache
    ue_id=repmat((1:N).',K,1);
    height_m=repelem(heights_m,N);
    recordKeys=table(ue_id,height_m);
    saveB2ChannelCache(cacheFile,cityName,N,recordKeys,Hdesired,Rint_W);
else
    cacheFile="";
end

%% Lightweight sanity plots
if params.makePlots
    f=figure('Color','w');
    plot(heights_m,SINR_dB(1,:),'-o','LineWidth',1.5); grid on;
    xlabel('Height (m)'); ylabel('SINR (dB)');
    title(sprintf('%s — UE 1 SINR versus height',cityName));
    exportgraphics(f,fullfile(figDir,sprintf('SINR3D_%s_UE1.png',cityName)),'Resolution',200);
    close(f);
end

results=struct('city',cityName,'numberUEs',N,'ueLocations',ueLocations, ...
    'heights_m',heights_m,'SINR_dB',SINR_dB,'Signal_dBm',Signal_dBm, ...
    'Interference_dBm',Interference_dBm,'isLoS',isLoS, ...
    'minPathLoss_dB',minPathLoss_dB,'perfStats',perfStats, ...
    'matFile',matFile,'csvFile',csvFile,'b2CacheFile',cacheFile,'skipped',false);
fprintf('\nSaved B0 dataset: %s\n',matFile);
if params.saveB2Cache, fprintf('Saved B2 cache: %s\n',cacheFile); end
end

%% Helpers
function params=setDefault(params,name,value)
if ~isfield(params,name)||isempty(params.(name)), params.(name)=value; end
end

function city=canonicalCity(city)
token=lower(regexprep(city,'[^a-zA-Z]',''));
if token=="tokyo", city="Tokyo";
elseif token=="saopaulo"||token=="avenidapaulista"||token=="anevindapaulista", city="SaoPaulo";
elseif token=="chicago", city="Chicago";
else, error('Unknown city token: %s',city); end
end

function rays=batchedRaytrace(tx,rx,pm,batchSize)
N=numel(rx); B=ceil(N/batchSize); parts=cell(B,1);
parfor b=1:B
    i1=(b-1)*batchSize+1; i2=min(b*batchSize,N);
    q=raytrace(tx,rx(i1:i2),pm); parts{b}=q(:);
end
rays=cell(N,1);
for b=1:B
    i1=(b-1)*batchSize+1; i2=min(b*batchSize,N);
    rays(i1:i2)=parts{b};
end
end

function H=calculateChannelMatrixParallel(carrier,tx,rx,rays)
% One sliced parfor over all UEs. This removes repeated batch-level parfor
% startup/barrier costs and lets MATLAB dynamically balance variable ray counts.
ofdmInfo=nrOFDMInfo(carrier); fs=ofdmInfo.SampleRate;
nTx=prod(tx.Antenna.Size); nRx=prod(rx(1).Antenna.Size);
PtxPerAnt=tx.TransmitterPower/nTx; N=numel(rx);
numSamples=sum(ofdmInfo.SymbolLengths(1:14));
Kfft=ofdmInfo.Nfft.^2/(carrier.NSizeGrid*12);
H=complex(zeros(nRx,nTx,N));
parfor u=1:N
    if isempty(rays{u}), continue; end
    try
        ch=comm.RayTracingChannel(rays{u},tx,rx(u));
        ch.SampleRate=fs; ch.NormalizeImpulseResponses=false;
        ch.NormalizeChannelOutputs=false; ch.ChannelFiltering=false;
        ch.NumSamples=numSamples;
        cir=ch(); info=ch.info(); filters=info.ChannelFilterCoefficients;
        hest=sqrt(nTx)*sqrt(PtxPerAnt)*sqrt(Kfft)* ...
            nrPerfectChannelEstimate(carrier,cir,filters.');
        H(:,:,u)=squeeze(mean(hest,[1 2]));
    catch ME
        warning('Channel failed for UE %d: %s',u,ME.message);
    end
end
end

function signal_dBm=calculateSignalPowerBatched(tx,rx,rays,Wtx,Wrx)
N=numel(rx); fc=tx.TransmitterFrequency; PtxdBm=W2dBm_local(tx.TransmitterPower);
signal_dBm=-inf(N,1); tx.Antenna.Taper=1;
parfor u=1:N
    if isempty(rays{u}), continue; end
    try
        r=rx(u); r.Antenna.Taper=1;
        AoD=rotateAnglesLocal(tx.AntennaAngle,[rays{u}.AngleOfDeparture]);
        AoA=rotateAnglesLocal(r.AntennaAngle,[rays{u}.AngleOfArrival]);
        wtx=Wtx(:,1,u); wrx=Wrx(:,1,u);
        dtx=directivity(tx.Antenna,fc,AoD,'Weights',wtx);
        drx=directivity(r.Antenna,fc,AoA,'Weights',wrx);
        pathLoss=[rays{u}.PathLoss]; phase=[rays{u}.PhaseShift];
        p_dBW=PtxdBm-30+dtx.'+drx.'-pathLoss;
        level=exp(1i*phase).*10.^(p_dBW/20);
        signal_dBm(u)=W2dBm_local(abs(sum(level)).^2);
    catch ME
        warning('Signal power failed for UE %d: %s',u,ME.message);
    end
end
end

function out=rotateAnglesLocal(arrayAngle,rayAngles)
alpha=arrayAngle(1); beta=arrayAngle(2);
R=(roty(beta)*rotz(-alpha))';
az=rayAngles(1,:)'; el=rayAngles(2,:)';
local=global2localcoord([az(:),el(:),ones(numel(az),1)]','ss',zeros(3,1),R);
out=local(1:2,:);
end

function y=dBm2W_local(x), y=10.^((x-30)/10); end
function y=W2dBm_local(x), y=pow2db(x)+30; end
