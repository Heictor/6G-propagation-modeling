close all; 
clear all; 
clc
%% General Configuration & Paths
% Add path to your helper files if necessary
% addpath('C:\Users\YourUser\Documents\GitHub\6G-propagation-modeling')
%% Specify System Parameters
numberUEs = 20;        % Reduced for faster visualization testing (increase back to 2000 later)
fc = 14e9;              % Carrier frequency
PtxdBm = 40;            % gNB transmit power in dBm
PtxInterfdBm = 43;      % Interfering gNB transmit power in dBm
Noc = -145;             % dBm/Hz from 3GPP TS 38.101
NRB = 52;               % Number of resource blocks
maxNumReflections = 3;  % Maximum number of ray tracing reflections
maxNumDiffractions = 1; % Maximum number of ray tracing diffractions
txArraySize = [4 4];    % Number of antennas (rows, columns) in transmitter (gNB) rectangular array
rxArraySize = [2 2];    % Number of antennas (rows, columns) in receiver (UE) rectangular array
rng("default");         % Random number generator default settings
place = "Tokyo";
%% Define Building Materials and Colors (Requirement 1)
% Dictionary associating R2025b materials with hex colors for visualization.
% Note: OSM data usually defaults to generic concrete. This defines the visual palette.
materialColors = dictionary(...
    "concrete", "#808080", ... % Gray
    "brick",    "#B22222", ... % Firebrick red
    "glass",    "#ADD8E6", ... % Light Blue
    "metal",    "#C0C0C0", ... % Silver
    "wood",     "#8B4513", ... % Saddle Brown
    "copper",   "#B87333", ... 
    "aluminium","#A9A9A9", ...
    "FR4",      "#006400", ... % Dark Green
    "teflon",   "#F5F5DC"  ... % Beige
);
% Create and save a legend figure for the materials
% createMaterialLegend(materialColors, place + "_MaterialLegend.png");
addpath('.\Resources\OpenStreetMaps\')
%% Specify Area of Interest
if place == "Tokyo"
    filename = "Tokyo.osm";
    latROILim = [35.69460 35.68280];
    lonROILim = [139.72856 139.75384];  
elseif place == "Chicago" 
    filename = "chicago.osm";
    latROILim = [41.8845 41.8781];
    lonROILim = [-87.6354 -87.6279];
elseif place == "Taquaral" 
    filename = "Taquaral.osm";
    latROILim = [-22.8889100 -22.8621400];
    lonROILim = [-47.0768900 -47.0263300];
elseif place == "Unicamp"
    filename = "Unicamp.osm";
    latROILim = [-22.8441400 -22.7905800];  
    lonROILim = [-47.1114300 -47.0103300];
elseif place == "Shinjuku"
    filename = "Shinjuku.osm";
    latROILim = [35.707144 35.701246];  
    lonROILim = [139.694778 139.707416]; 
else
    error("Place not recognized");
end
% Create RegionOfInterest instance
% Ensure RegionOfInterest.m is in your path.
ROI = RegionOfInterest(filename,latROILim,lonROILim);
% --- [INSERT START] Analysis of OSM Data Content ---
% 1. Find and Print Unique Materials
% Checks if the 'Material' column exists in the loaded data before accessing it
%% Analyze OSM Data Content
% This block now works because we moved 'buildings' to public properties in Step 1
% 1. Find and Print Unique Materials
if ismember('Material', ROI.buildings.Properties.VariableNames)
    uniqueMaterials = unique(ROI.buildings.Material);
    disp("Unique Materials found in OSM file:");
    disp(uniqueMaterials);
else
    disp("No 'Material' attribute found in this OSM file."); 
    disp("Visualization will use the manual color dictionary.");
end
% 2. Check for Terrain Data
potentialTerrainVars = ["Elevation", "Terrain", "GroundHeight"];
existingVars = ROI.buildings.Properties.VariableNames;
if any(ismember(potentialTerrainVars, existingVars))
    disp("Terrain/Elevation data DETECTED in OSM file.");
else
    disp("No explicit Terrain data found in OSM file attributes.");
end
% --- [INSERT END] ---
%% Generate Random Drops
ueLocations = ROI.GenerateRandomDrops(numberUEs);
%% Synthesize Data (Height & Materials)
% We use the real 'building_levels' from the OSM file to calculate height.
% Then we apply the logic: Tall -> Glass, Isolated -> Wood, Small -> Concrete/Brick.
fprintf("Processing building data...\n");
% --- 1. Retrieve Height (from 'building_levels') ---
% Check if the levels column exists (it should, based on your file)
if ismember('building_levels', ROI.buildings.Properties.VariableNames)
    % Extract levels, converting text to double
    rawLevels = ROI.buildings.building_levels;
    if iscellstr(rawLevels) || isstring(rawLevels)
        nFloors = str2double(rawLevels);
    else
        nFloors = double(rawLevels);
    end
    
    % Fill missing data (NaN) with a default (e.g., 2 floors)
    nFloors(isnan(nFloors)) = 2;
    
    % Convert floors to meters
    ROI.buildings.Height = nFloors * 3;
    fprintf("Height data derived from 'building:levels' tag.\n");
else
    % Fallback heuristic if levels are missing (Safety net)
    fprintf("Warning: 'building:levels' not found. Estimating height from footprint area.\n");
    bAreas = area(ROI.buildings.Shape);
    ROI.buildings.Height = sqrt(bAreas) * 0.8;
    ROI.buildings.Height(ROI.buildings.Height < 3) = 3; % Min 3m
end
% Export the ROI structure to a file named 'OSM_Debug_Data.mat'
save('OSM_Debug_Data.mat', 'ROI');
% If you also want a CSV to look at in Excel (Geometry will be lost/converted to text):
writetable(ROI.buildings, 'OSM_Debug_Data.csv');
% =========================================================================
%  REPLACEMENT FOR SECTION 3: DATA EXTRACTION & MATERIAL INFERENCE
% =========================================================================
% Check if the dictionary column exists
if ismember('other_tags_dictionary', ROI.buildings.Properties.VariableNames)
    numBuildings = height(ROI.buildings);
    
    % Initialize storage arrays
    extractedLevels = NaN(numBuildings, 1);
    extractedHeight = NaN(numBuildings, 1);
    extractedMaterial = strings(numBuildings, 1); 
    extractedColors = strings(numBuildings, 1); % Added for visualization
    
    % Get building types as string array for easier checking
    buildingTypes = string(ROI.buildings.building);
    
    % --- MAIN LOOP: Extract and Infer Data ---
    for i = 1:numBuildings
        % 1. SAFE UNPACK: Handle Cell vs Dictionary
        rawVal = ROI.buildings.other_tags_dictionary(i);
        if iscell(rawVal)
            dict = rawVal{1}; 
        else
            dict = rawVal;    
        end
        
        % 2. SKIP INVALID DICTIONARIES
        if ~isa(dict, 'dictionary') && ~isa(dict, 'containers.Map')
            continue; 
        end
        
        % 3. EXTRACT LEVELS (Check 'building:levels' and 'levels')
        if isKey(dict, "building:levels")
            extractedLevels(i) = str2double(dict("building:levels"));
        elseif isKey(dict, "levels")
             extractedLevels(i) = str2double(dict("levels"));
        end
        
        % 4. EXTRACT HEIGHT
        if isKey(dict, "height")
             val = dict("height");
             extractedHeight(i) = str2double(erase(val, "m"));
        end
        
        % 5. EXTRACT MATERIAL (Check 'building:material' and 'material')
        if isKey(dict, "building:material")
            extractedMaterial(i) = dict("building:material");
        elseif isKey(dict, "material")
            extractedMaterial(i) = dict("material");
        end
        
        % --- HEURISTIC RULES (Fill Gaps) ---
        if extractedMaterial(i) == "" || ismissing(extractedMaterial(i))
            switch lower(buildingTypes(i))
                case {'shrine', 'temple'}
                    extractedMaterial(i) = "wood";
                case {'house', 'residential', 'apartments', 'hotel', ...
                      'office', 'commercial', 'retail', 'school', ...
                      'university', 'hospital', 'public', 'train_station'}
                    extractedMaterial(i) = "concrete";
                case 'glass'
                    extractedMaterial(i) = "glass";
                otherwise
                    extractedMaterial(i) = "concrete"; 
            end
        end
        
        % --- ASSIGN COLORS BASED ON MATERIAL ---
        switch lower(extractedMaterial(i))
            case "wood"
                extractedColors(i) = "#8B4513"; % Saddle Brown
            case "glass"
                extractedColors(i) = "#ADD8E6"; % Light Blue
            case "brick"
                extractedColors(i) = "#B22222"; % Firebrick Red
            case "concrete"
                extractedColors(i) = "#808080"; % Gray
            otherwise
                extractedColors(i) = "#808080"; % Default Gray
        end
    end
    
    % --- SAVE RESULTS TO TABLE ---
    ROI.buildings.building_levels = extractedLevels;
    
    % Only update height if we found explicit data (preserve estimates otherwise)
    hasRealHeight = ~isnan(extractedHeight);
    ROI.buildings.Height(hasRealHeight) = extractedHeight(hasRealHeight);
    
    ROI.buildings.Material = extractedMaterial;
    ROI.buildings.Color = extractedColors;
    
    % Report Stats
    fprintf("Material Extraction & Inference Complete:\n");
    fprintf(" - Glass: %d\n", sum(extractedMaterial == "glass"));
    fprintf(" - Wood: %d\n", sum(extractedMaterial == "wood"));
    fprintf(" - Concrete: %d\n", sum(extractedMaterial == "concrete"));
    fprintf(" - Brick: %d\n", sum(extractedMaterial == "brick"));
end
%% Plot the Categorized Map
figure("Name", "Building Materials Map");
geoplot(ROI.buildings, "ColorVariable", "Color");
title("Building Materials (Logic-Based)");
geolimits(latROILim, lonROILim);
%% Visualize Building Heights (Data-Driven)
% Validated against Tokyo.osm: Uses 'building_levels' converted to meters.
%% Visualize Building Heights (Robust)
% Get list of variables
vars = ROI.buildings.Properties.VariableNames;
heightData = [];
heightSource = "";
% Strategy 1: Check for explicit 'MaxHeight' (and ensure it isn't all NaN)
if ismember('MaxHeight', vars)
    % Check if there is valid data (ignoring NaNs)
    if any(~isnan(ROI.buildings.MaxHeight))
        heightData = ROI.buildings.MaxHeight;
        heightSource = "MaxHeight";
    end
end
% Strategy 2: If MaxHeight failed/empty, check for 'building_levels'
if isempty(heightData) && ismember('building_levels', vars)
    rawLevels = ROI.buildings.building_levels;
    
    % Convert text to numbers
    if iscellstr(rawLevels) || isstring(rawLevels)
        val = str2double(rawLevels);
    else
        val = double(rawLevels);
    end
    
    % Approx 3 meters per floor
    heightData = val * 3;
    heightSource = "building_levels (estimated)";
end
% Plotting Logic
if ~isempty(heightData)
    % Fill NaNs with a default height (e.g., 3m) so they still appear on map
    heightData(isnan(heightData)) = 3;
    ROI.buildings.PlotHeight = heightData;
    
    figure("Name", "Building Height Map");
    geoplot(ROI.buildings, "ColorVariable", "PlotHeight");
    title("Building Heights (" + heightSource + ")");
    colormap sky;
    c = colorbar;
    c.Label.String = "Height (m)";
    geolimits(latROILim, lonROILim);
    fprintf("Height map generated using: %s\n", heightSource);
else
    warning("No valid height data found. 'MaxHeight' was empty/NaN and 'building_levels' was not found.");
end
%% Open Site Viewer
if exist("viewer","var") && isvalid(viewer)
    clearMap(viewer);
else
    % Note: We cannot easily apply the specific material colors to generic OSM 
    % buildings without custom data tags. The viewer will default to concrete gray.
    viewer = siteviewer(Basemap="openstreetmap",Buildings=filename);
end
%% Create gNB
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
%% Add Signal Coverage Plot (Requirement 2)
% Check for internet connection to determine if terrain data can be fetched.
hasInternet = false;
try
    java.net.InetAddress.getByName('www.google.com');
    hasInternet = true;
catch
    hasInternet = false;
end
if hasInternet
    fprintf("Internet connection detected. Fetching terrain and generating coverage plot...\n");
    % Use Longley-Rice for faster, terrain-aware area coverage visualization.
    % Full ray tracing coverage over a city is too slow.
    pmCoverage = propagationModel("longley-rice");
    % Plot coverage looking for signals down to -110dBm
    cov = coverage(tx, pmCoverage, SignalStrengths=-110:-70, MaxRange=2000);
else
    warning("Cannot generate coverage plot: Internet connection needed for terrain data.");
end
%% Create UEs
rx = rxsite(Latitude=ueLocations(:,1),Longitude=ueLocations(:,2),AntennaAngle=[0; 0]);
nUEs = length(rx);
for n = 1:nUEs
    rx(n).Antenna = phased.URA(Size=rxArraySize,ElementSpacing=0.5*lambda);
end
%% Perform Ray Tracing Analysis (For specific UEs)
pm = propagationModel("raytracing",MaxNumReflections=maxNumReflections,MaxNumDiffractions=maxNumDiffractions);
rays = raytrace(tx,rx,pm);
%% Calculate Precoding Weights
carrier = pre6GCarrierConfig(NSizeGrid=NRB);
H = calculateChannelMatrix(carrier,tx,rx,rays);
[Wrx,S,Wtx] = pagesvd(H);
%% Calculate UEs Received Signal Power
ueSignalPowerdBm = calculateSignalPower(tx,rx,rays,Wtx,Wrx);
ueSignalPowerW = dBm2W(ueSignalPowerdBm);
%% Create Interfering gNBs (Automatically Scaled)
interfBSTemplate = [41.884085,-87.637310; 41.885208,-87.625557; 41.877766,-87.635363; 41.877684,-87.625858];
origCenter = mean(interfBSTemplate);
origHeight = max(interfBSTemplate(:,1)) - min(interfBSTemplate(:,1));
origWidth  = max(interfBSTemplate(:,2)) - min(interfBSTemplate(:,2));
roiCenterLat = mean(latROILim);
roiCenterLon = mean(lonROILim);
roiHeight = abs(diff(latROILim));
roiWidth  = abs(diff(lonROILim));
scaleFactor = min(roiHeight/origHeight, roiWidth/origWidth);
buffer = 0.9;
finalScale = scaleFactor * buffer;
interfBS = (interfBSTemplate - origCenter) * finalScale + [roiCenterLat, roiCenterLon];
txInterf = txsite(Latitude=interfBS(:,1),Longitude=interfBS(:,2), ...
    TransmitterFrequency=fc, ...
    TransmitterPower=dBm2W(PtxInterfdBm));
show(txInterf)
%% Calculate UEs Interfering Power
isLoS = zeros(nUEs,1);
for ueIdx=1:nUEs
    wrx = Wrx(:,1,ueIdx).';
    rx(ueIdx).Antenna.Taper = conj(wrx);
    isLoS(ueIdx) = any([rays{ueIdx}.LineOfSight]);
end
numInterf = length(txInterf);
interfPowerdBm = zeros(nUEs,numInterf);
for n=1:numInterf
    interfPowerdBm(:,n) = sigstrength(rx,txInterf(n),pm);
end
interfPowerW = dBm2W(interfPowerdBm);
ueInterfPowerW = sum(interfPowerW,2);
%% Calculate SINR and Plot
noisePowerdBm = Noc+10*log10(carrier.NSizeGrid*12*carrier.SubcarrierSpacing*1e3);
noisePowerW = dBm2W(noisePowerdBm);
SINR = 10*log10(ueSignalPowerW./(ueInterfPowerW+noisePowerW));
varNames = ["UE" "UE signal power (dBm)" "LOS" "Interf power (dBm)" "Noise+Interf (dBm)" "SINR"];
SINRTable = table((1:nUEs).',ueSignalPowerdBm,isLoS,W2dBm(ueInterfPowerW),W2dBm(ueInterfPowerW+noisePowerW),SINR,VariableNames=varNames);
disp(SINRTable);
% Plot Map and get figure handle
ROI.plotMap(true,ueLocations,SINR,[tx.Latitude tx.Longitude],interfBS);
FigSINR = gcf; % Get handle to the current figure generated by plotMap
%% Saving Results (Requirement 3)
baseFilename = place + "_" + numberUEs + "UEs";
% 1. Save High Quality SINR Map Image
sinrImageName = baseFilename + "_SINRMap.png";
% Use exportgraphics for high quality output (Requires R2020a+)
try
    exportgraphics(FigSINR, sinrImageName, 'Resolution', 300);
    fprintf("High-quality SINR map saved to: %s\n", sinrImageName);
catch ME
    warning("Could not save high-quality image via exportgraphics. Using saveas instead. Error: %s", ME.message);
    saveas(FigSINR, baseFilename + "_SINRMap.fig");
end
% 2. Save Site Viewer Session (.sto file)
stoFilename = baseFilename + "_SiteViewer.sto";
try
    save(viewer, stoFilename);
    fprintf("Site Viewer session saved to: %s\n", stoFilename);
    fprintf("You can open this later using: viewer = siteviewer('%s');\n", stoFilename);
catch ME
     warning("Could not save Site Viewer session. Error: %s", ME.message);
end
%% Local Functions
% Helper to create and save the material legend figure
% function createMaterialLegend(materialDict, filename)
%     hf = figure('Name', 'Building Material Legend', 'NumberTitle', 'off', 'Visible', 'off', 'Color', 'w');
%     hold on;
%     matNames = keys(materialDict);
%     for i = 1:length(matNames)
%         hexVal = materialDict(matNames(i));
%         % FORCE CONVERSION to char to prevent "text scalar" error
%         hexChar = char(hexVal); 
% 
%         % Read RGB values skipping the first character (#)
%         rgbColor = sscanf(hexChar(2:end),'%2x%2x%2x',[1 3])/255;
% 
%         scatter(NaN,NaN, 150, rgbColor, 'filled', 'DisplayName', matNames(i));
%     end
%     %lgd = legend('Location', 'center');
%     %title(lgd, "Material Color Map");
%     axis off;
%     set(hf, 'Visible', 'on'); 
% 
%     try
%         exportgraphics(hf, filename, 'Resolution', 300);
%         fprintf("Material legend saved to: %s\n", filename);
%     catch
%          warning("Could not save material legend image.");
%     end
%     close(hf); 
% end
function yW = dBm2W(ydBm)
    % dBm to W conversion
    yW = 10.^((ydBm-30)/10);
end
function ydBm = W2dBm(yW)
    % W to dBm conversion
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