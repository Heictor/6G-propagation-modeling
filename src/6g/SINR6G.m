close all; 
clear all; 
clc

%% 1. General Configuration & Paths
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
numberUEs = 2000;        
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

place = "Chicago";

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

tx = txsite(Latitude=gNBLatLon(1),Longitude=gNBLatLon(2), ...
    TransmitterPower=PtxW, ...
    TransmitterFrequency=fc, ...
    Antenna=txArray, ...
    AntennaAngle=[90; 0]);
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
rx = rxsite(Latitude=ueLocations(:,1),Longitude=ueLocations(:,2),AntennaAngle=[0; 0]);
nUEs = length(rx);
for n = 1:nUEs
    rx(n).Antenna = phased.URA(Size=rxArraySize,ElementSpacing=0.5*lambda);
end

% Ray Tracing
pm = propagationModel("raytracing", ...
    MaxNumReflections=maxNumReflections, ...
    MaxNumDiffractions=maxNumDiffractions);
rays = raytrace(tx,rx,pm);

%% 11. 6G Signal Processing (Precoding & SINR)
carrier = pre6GCarrierConfig(NSizeGrid=NRB);
H = calculateChannelMatrix(carrier,tx,rx,rays);
[Wrx,S,Wtx] = pagesvd(H);

ueSignalPowerdBm = calculateSignalPower(tx,rx,rays,Wtx,Wrx);
ueSignalPowerW = dBm2W(ueSignalPowerdBm);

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

% Calculate Interference
numInterf = length(txInterf);
interfPowerdBm = zeros(nUEs,numInterf);
for n=1:numInterf
    interfPowerdBm(:,n) = sigstrength(rx,txInterf(n),pm);
end
ueInterfPowerW = sum(dBm2W(interfPowerdBm),2);

%% 12. Results & Plotting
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

% 2. Save Site Viewer Session (Data)
try
    save(viewer, fullfile(dataDir, baseFilename + "_SiteViewer.sto"));
catch
    warning("Could not save Site Viewer session.");
end
fprintf("Simulation Complete. Results saved in %s\n", resultsDir);

%% --- LOCAL FUNCTIONS (Physics) ---
function yW = dBm2W(ydBm)
    yW = 10.^((ydBm-30)/10);
end
function ydBm = W2dBm(yW)
    ydBm = pow2db(yW)+30;
end

function H = calculateChannelMatrix(carrier,tx,rx,rays)
    % Calculate the channel matrices for all links between the gNB and all
    % receivers using the result of the ray tracing analysis.
    
    % Obtain sampling rate and OFDM FFT size
    ofdmInfo = nrOFDMInfo(carrier);
    fs = ofdmInfo.SampleRate;
    
    % Number of transmit and receive antennas
    nTx = prod(tx.Antenna.Size);
    nRx = prod(rx(1).Antenna.Size); % Assume all receivers have the same number of antennas
    
    % Tx power per antenna
    PtxPerAnt = tx.TransmitterPower/nTx;
    
    % Calculate channel matrix
    nUEs = length(rx);
    H = zeros(nRx,nTx,nUEs);
    for ueIdx=1:nUEs
        if ~isempty(rays{ueIdx})
            % Create channel object
            ch = comm.RayTracingChannel(rays{ueIdx},tx,rx(ueIdx));
            ch.SampleRate = fs;
            ch.NormalizeImpulseResponses = false; % maintain path loss information
            ch.NormalizeChannelOutputs = false;
            ch.ChannelFiltering = false;
            ch.NumSamples = sum(ofdmInfo.SymbolLengths(1:14)); % one slot
            
            cir = ch(); % channel impulse response
            chInfo = ch.info(); % OFDM channel response
            pathFilters = chInfo.ChannelFilterCoefficients;
            K = ofdmInfo.Nfft.^2/(carrier.NSizeGrid*12);
            hest = sqrt(nTx)*sqrt(PtxPerAnt)*sqrt(K)*nrPerfectChannelEstimate(carrier,cir,pathFilters.');
            
            % Average channel response over time and freq
            H(:,:,ueIdx) = squeeze(mean(hest(:,:,:,:),[1 2]));
        end
    end
end
function ueSignalPowerdBm = calculateSignalPower(tx,rx,rays,Wtx,Wrx)
    % Calculate the received signal power given a txsite, nUEs rxsites
    % (rx), using the rays between the transmitter and receivers.
    
    nUEs = length(rx);
    fc = tx.TransmitterFrequency;
    PtxdBm = W2dBm(tx.TransmitterPower);
    ueSignalPowerdBm = zeros(nUEs,1);
    
    for ueIdx=1:nUEs
        if ~isempty(rays{ueIdx})
            % AoD and AoA angles relative to the array broadside
            AoD = rotateAngles(tx.AntennaAngle,[rays{ueIdx}.AngleOfDeparture]);
            AoA = rotateAngles(rx(ueIdx).AntennaAngle,[rays{ueIdx}.AngleOfArrival]);
            
            % Make sure tx and rx array has no taper, as weights are
            % specified as an argument when calling the directivity()
            % function, and not as part of the array taper property.
            tx.Antenna.Taper = 1;
            rx(ueIdx).Antenna.Taper = 1;
            
            % Precoding and combining weights corresponding to this gNB to UE link
            wtx = Wtx(:,1,ueIdx).'; % Weights from strongest singular value
            wrx = Wrx(:,1,ueIdx).'; % Weights from strongest singular value
            
            % Calculate the received signal power per UE
            txDirectivity = directivity(tx.Antenna, fc, AoD,"Weights",wtx.');
            rxDirectivity = directivity(rx(ueIdx).Antenna, fc, AoA,"Weights",wrx.');
            
            rxPowerdBW = PtxdBm - 30 + txDirectivity' + rxDirectivity' - [rays{ueIdx}.PathLoss]; % in dBW
            rxSignalLevel = exp(1i*[rays{ueIdx}.PhaseShift]) .* 10.^(rxPowerdBW/20); % in V
            ueSignalPowerdBm(ueIdx) = W2dBm(abs(sum(rxSignalLevel)).^2); % dBm
        else
            ueSignalPowerdBm(ueIdx) = -Inf;
        end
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