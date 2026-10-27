function plotSINR3D_volume(cityName, numberUEs, opts)
%PLOTSINR3D_VOLUME Continuous 3D SINR field ("coverage shells") from the
%volumetric dataset, instead of discrete scatter points.
%
%   plotSINR3D_volume("Tokyo", 2000)
%
%   Loads Results/Data/<City>/<N>/SINR_3D_<City>_<N>.mat and:
%     1) converts (lat,lon) to local ENU meters (flat-Earth approx, valid
%        at ROI scale) so horizontal/vertical axes are comparable
%     2) interpolates each height slice with 2D natural-neighbor onto a
%        regular XY grid (parfor across the K independent heights)
%     3) interpolates along z with PCHIP onto a refined height axis
%     4) masks voxels inside buildings using ROI.isIndoor
%     5) optionally GPU-smooths the volume (imgaussfilt3 on gpuArray)
%     6) renders FOUR separate figures, each over the extruded 3D buildings,
%        so different opacity/rendering approaches can be compared side by
%        side: isosurface "coverage shells" with fixed per-shell alpha
%        (VolumeField), the cutting planes alone (SlicePlanes), isosurface
%        shells with continuous per-vertex alpha (VolumeField_VertexAlpha),
%        and a direct transfer-function slice-stack volume render
%        (VolumeField_TransferFunction) -- each saved as its own .png + .fig
%
%   Requires on path: RegionOfInterest.m, process_osm_buildings.m and the
%   OSM files (same dependencies as runSINR3D.m / plotSINR3D_geo.m).

if nargin < 3, opts = struct(); end
opts = setDefault(opts, 'resultsDir',     sixgRepositoryPath('results'));
opts = setDefault(opts, 'gridResXY',      10);       % meters, matches task's 10 m spec
opts = setDefault(opts, 'zRes',           2);        % meters, refined vertical spacing
opts = setDefault(opts, 'isoLevels',      []);       % [] -> auto (p50/p75/p90 of SINR)
opts = setDefault(opts, 'useGPU',         []);       % [] = auto-detect
opts = setDefault(opts, 'smoothVolume',   true);
opts = setDefault(opts, 'smoothSigmaVox', [1 1 1]);  % voxels [x y z]
opts = setDefault(opts, 'showSlicePlane', true);
opts = setDefault(opts, 'sliceAt',        'center'); % 'center' or [lat lon]
opts = setDefault(opts, 'showBuildings',  true);
opts = setDefault(opts, 'isoAlpha',       [0.12 0.22 0.45]);
opts = setDefault(opts, 'showVertexAlpha',      true);   % Render #3: per-vertex alpha shells
opts = setDefault(opts, 'vertexAlphaLevels',    14);     % number of merged levels for Render #3
opts = setDefault(opts, 'showTransferFunction', true);   % Render #4: transfer-function slice volume
opts = setDefault(opts, 'tfNumSlices',          80);     % slice count for Render #4
opts = setDefault(opts, 'tfThreshold01',        0.35);   % normalized value below which alpha = 0
opts = setDefault(opts, 'tfGamma',              2);      % opacity ramp steepness above threshold
opts = setDefault(opts, 'tfMaxAlpha',           0.35);   % opacity cap per vertex/slice

cityName = string(cityName);

%% 1. Load dataset
dataDir = fullfile(opts.resultsDir, "Data", cityName, string(numberUEs));
figsDir = fullfile(opts.resultsDir, "Figures", cityName, string(numberUEs));
if ~exist(figsDir, 'dir'), mkdir(figsDir); end
matFile = fullfile(dataDir, sprintf('SINR_3D_%s_%d.mat', cityName, numberUEs));
S = load(matFile);
ueLocations = S.ueLocations;
heights_m   = S.heights_m(:)';   % 1xK row
SINR_dB     = S.SINR_dB;
K = numel(heights_m);
N = size(ueLocations, 1);

if K < 6
    warning('Only %d heights available - volumetric interpolation quality will be limited. Use a denser heights_m sweep (see task page) for a realistic continuous field.', K);
end

%% 2. City geometry (same deterministic mapping as runSINR3D / plotSINR3D_geo)
switch cityName
    case "Tokyo"
        filename  = "Tokyo.osm";
        latROILim = [35.68280 35.69460];
        lonROILim = [139.72856 139.75384];
    case "SaoPaulo"
        filename  = "SaoPaulo.osm";
        latROILim = [-23.569061 -23.560555];
        lonROILim = [-46.657155 -46.647595];
    case "Chicago"
        filename  = "chicago.osm";
        latROILim = [41.8781 41.8845];
        lonROILim = [-87.6354 -87.6279];
    otherwise
        error("City not recognized: %s", cityName);
end
addpath(sixgRepositoryPath('maps'))
filename = fullfile(sixgRepositoryPath('maps'),filename);
ROI = RegionOfInterest(filename, latROILim, lonROILim);
ROI.buildings = process_osm_buildings(ROI.buildings);

%% 3. GPU + parallel pool detection (mirrors runSINR3D)
useGPU = opts.useGPU;
if isempty(useGPU)
    useGPU = gpuDeviceCount > 0;
end
if useGPU
    try
        gpu = gpuDevice(1);
        fprintf('GPU available for volume smoothing: %s (%.2f GB free)\n', gpu.Name, gpu.AvailableMemory/1e9);
    catch
        useGPU = false;
    end
end
poolobj = gcp('nocreate');
if isempty(poolobj)
    parpool('local', feature('numcores'));
end

%% 4. Local ENU meters conversion (flat-Earth approximation)
% Valid at ROI scale (<= a few km); avoids mixing degrees with meters
% when interpolating a field whose vertical axis is already in meters.
lat0 = mean(latROILim); lon0 = mean(lonROILim);
mPerDegLat = 111320;
mPerDegLon = 111320 * cosd(lat0);
ue_x = (ueLocations(:,2) - lon0) * mPerDegLon;   % east, meters
ue_y = (ueLocations(:,1) - lat0) * mPerDegLat;   % north, meters

roiHalfWidth_m  = 0.5 * abs(diff(lonROILim)) * mPerDegLon;
roiHalfHeight_m = 0.5 * abs(diff(latROILim)) * mPerDegLat;

%% 5. Regular XY grid (meters) at the task's 10 m resolution
xVec = -roiHalfWidth_m  : opts.gridResXY : roiHalfWidth_m;
yVec = -roiHalfHeight_m : opts.gridResXY : roiHalfHeight_m;
[Xg, Yg] = meshgrid(xVec, yVec);        % [Ny x Nx]
[Ny, Nx] = size(Xg);

%% 6. Per-height 2D natural-neighbor interpolation (parfor across heights)
sliceCell = cell(K, 1);
parfor k = 1:K
    validMask = ~isnan(SINR_dB(:,k));
    % Extrapolation is 'nearest' (not 'none'): 'none' leaves NaNs wherever
    % a grid point falls outside that height's convex hull, and since the
    % valid-UE hull can differ slightly per height, the NaN pattern varies
    % by column. interp1(...,'pchip') cannot cope with that when
    % interpolating many columns in one call (griddedInterpolant needs >=2
    % finite points per column), so every grid point must be finite at
    % every height before the z-interpolation step. Building interiors
    % are still correctly masked afterward in step 8, independent of this.
    F = scatteredInterpolant(ue_x(validMask), ue_y(validMask), ...
        double(SINR_dB(validMask,k)), 'natural', 'nearest');
    sliceCell{k} = single(F(Xg, Yg));
end
sliceStack = nan(Ny, Nx, K, 'single');
for k = 1:K
    sliceStack(:,:,k) = sliceCell{k};
end

%% 7. 1D PCHIP interpolation along z onto a refined axis (vectorized)
zRefined = (min(heights_m) : opts.zRes : max(heights_m))';
Nz = numel(zRefined);
% Use interp1(...,'pchip') instead of calling pchip() directly: pchip's
% own chckxy has an unreliable/ambiguous convention for large 2-D Y
% arrays, while interp1 unambiguously matches rows of Y to x and
% interpolates each column (each grid point) independently.
flatSlices = reshape(sliceStack, Ny*Nx, K)';                            % [K x Ny*Nx]
flatVol    = interp1(heights_m, double(flatSlices), zRefined, 'pchip'); % [Nz x Ny*Nx]
volField   = single(reshape(flatVol', Ny, Nx, Nz));

%% 8. Mask voxels inside buildings (ground truth from ROI.isIndoor)
latGrid = lat0 + Yg / mPerDegLat;
lonGrid = lon0 + Xg / mPerDegLon;
buildingMaskXY = false(Ny, Nx);
parfor iy = 1:Ny
    buildingMaskXY(iy, :) = any(ROI.isIndoor(latGrid(iy,:), lonGrid(iy,:)), 1);
end
for iz = 1:Nz
    if zRefined(iz) < 3   % only near-ground voxels count as "inside" a footprint
        slice = volField(:,:,iz);
        slice(buildingMaskXY) = NaN;
        volField(:,:,iz) = slice;
    end
end

%% 9. Optional GPU-accelerated smoothing (RTX 3060 Ti, 8 GB VRAM)
if opts.smoothVolume
    if useGPU
        try
            volGPU = gpuArray(volField);
            volGPU = imgaussfilt3(volGPU, opts.smoothSigmaVox, 'FilterDomain', 'spatial');
            volField = gather(volGPU);
            fprintf('Volume smoothed on GPU (imgaussfilt3).\n');
        catch ME
            warning('GPU smoothing failed (%s). Falling back to CPU.', ME.message);
            volField = imgaussfilt3(volField, opts.smoothSigmaVox);
        end
    else
        volField = imgaussfilt3(volField, opts.smoothSigmaVox);
    end
end

%% 10. Iso levels (auto if not provided)
if isempty(opts.isoLevels)
    validVals = volField(~isnan(volField));
    opts.isoLevels = prctile(validVals, [50 75 90]);
end
opts.isoLevels = sort(opts.isoLevels);
nLevels = numel(opts.isoLevels);
if numel(opts.isoAlpha) ~= nLevels
    opts.isoAlpha = linspace(0.1, 0.5, nLevels);
end

%% 11. Render #1: extruded buildings + isosurface "coverage shells" (VolumeField)
fig = figure('Color', 'w', 'Position', [100 100 1000 850]);
hold on;

if opts.showBuildings
    plotExtrudedBuildingsLocal(ROI, lat0, lon0, mPerDegLat, mPerDegLon);
end

% isosurface/isonormals accept 1-D axis vectors directly: length(x)
% must match size(V,2), length(y) must match size(V,1), length(z) must
% match size(V,3). Using xVec/yVec/zRefined avoids needing a full 3-D
% X/Y/Z grid (which caused a size mismatch when paired with 2-D Xg/Yg).
cmap = turbo(256);
for i = 1:nLevels
    lvl = opts.isoLevels(i);
    vTemp = volField;
    vTemp(isnan(vTemp)) = -Inf;   % keep building voxels out of every shell
    fv = isosurface(xVec, yVec, zRefined, vTemp, lvl);
    if isempty(fv.vertices), continue; end
    colorIdx = max(1, min(256, round((lvl - min(opts.isoLevels)) / ...
        max(range(opts.isoLevels), eps) * 255) + 1));
    p = patch(fv, 'FaceColor', cmap(colorIdx,:), 'EdgeColor', 'none', ...
        'FaceAlpha', opts.isoAlpha(i));
    isonormals(xVec, yVec, zRefined, vTemp, p);
end

colormap(turbo);
cb = colorbar; cb.Label.String = 'SINR (dB)';
clim([min(opts.isoLevels) max(opts.isoLevels)]);
xlabel('East (m)'); ylabel('North (m)'); zlabel('Height (m)');
title(sprintf('%s \x2014 Continuous volumetric SINR field (shells at %s dB)', ...
      cityName, mat2str(round(opts.isoLevels,1))));
grid on; view(45, 22); axis vis3d;
camlight('headlight'); lighting gouraud;

outFile = fullfile(figsDir, sprintf('SINR3D_%s_VolumeField.png', cityName));
exportgraphics(fig, outFile, 'Resolution', 300);
savefig(fig, char(fullfile(figsDir, sprintf('SINR3D_%s_VolumeField.fig', cityName))));
close(fig);
fprintf('\x2713 Continuous volume field saved: %s (+ .fig)\n', outFile);

%% 11b. Render #2: cutting planes only (SlicePlanes), its own figure
% Kept separate from the isosurface shells above: two full-height,
% opaque, perpendicular planes form a "+" cross that visually dominates
% and competes with the more subtle cloudy isosurface shells when drawn
% in the same figure.
if opts.showSlicePlane
    figSlice = figure('Color', 'w', 'Position', [100 100 1000 850]);
    hold on;

    if opts.showBuildings
        plotExtrudedBuildingsLocal(ROI, lat0, lon0, mPerDegLat, mPerDegLon);
    end

    if ischar(opts.sliceAt) && strcmp(opts.sliceAt, 'center')
        xSlice = 0; ySlice = 0;
    else
        xSlice = (opts.sliceAt(2) - lon0) * mPerDegLon;
        ySlice = (opts.sliceAt(1) - lat0) * mPerDegLat;
    end
    % MATLAB's slice() throws an internal invalid-index error for this
    % axis-aligned case regardless of vector or full-grid X/Y/Z input, so
    % the two cutting planes are built manually instead: interp3 samples
    % volField directly onto each plane, drawn via a texture-mapped surface.
    [Xg3, Yg3, Zg3] = meshgrid(xVec, yVec, zRefined);

    [Yp, Zp] = meshgrid(yVec, zRefined);              % [Nz x Ny]
    Xp = xSlice * ones(size(Yp));
    Cx = interp3(Xg3, Yg3, Zg3, volField, Xp, Yp, Zp);
    surface(Xp, Yp, Zp, Cx, 'EdgeColor', 'none', ...
        'FaceColor', 'texturemap', 'FaceAlpha', 0.85);

    [Xp2, Zp2] = meshgrid(xVec, zRefined);            % [Nz x Nx]
    Yp2 = ySlice * ones(size(Xp2));
    Cy = interp3(Xg3, Yg3, Zg3, volField, Xp2, Yp2, Zp2);
    surface(Xp2, Yp2, Zp2, Cy, 'EdgeColor', 'none', ...
        'FaceColor', 'texturemap', 'FaceAlpha', 0.85);

    colormap(turbo);
    cbS = colorbar; cbS.Label.String = 'SINR (dB)';
    clim([min(opts.isoLevels) max(opts.isoLevels)]);
    xlabel('East (m)'); ylabel('North (m)'); zlabel('Height (m)');
    title(sprintf('%s \x2014 SINR cutting planes (x=%.0fm, y=%.0fm)', ...
          cityName, xSlice, ySlice));
    grid on; view(45, 22); axis vis3d;
    camlight('headlight'); lighting gouraud;

    outFileSlice = fullfile(figsDir, sprintf('SINR3D_%s_SlicePlanes.png', cityName));
    exportgraphics(figSlice, outFileSlice, 'Resolution', 300);
    savefig(figSlice, char(fullfile(figsDir, sprintf('SINR3D_%s_SlicePlanes.fig', cityName))));
    close(figSlice);
    fprintf('\x2713 Slice-plane figure saved: %s (+ .fig)\n', outFileSlice);
end

%% 11c. Render #3: isosurface shells with continuous PER-VERTEX alpha
% Unlike Render #1 (fixed alpha per discrete shell), this merges many
% finely-spaced isosurface levels into ONE patch and assigns each
% vertex its own alpha value: a base opacity from evaluating a
% value->alpha transfer function at that vertex's (known, since it sits
% on a level set) SINR value, modulated by the LOCAL GRADIENT MAGNITUDE
% of the field at that vertex (steep transitions -> more opaque, flat
% regions -> more transparent). Still surface-based (only renders where
% the field crosses one of the sampled levels), but looks continuous
% because the levels are dense and every vertex is shaded individually.
if opts.showVertexAlpha
    validVals = volField(~isnan(volField));
    valRange = [min(validVals), max(validVals)];

    [Gx, Gy, Gz] = gradient(volField, opts.gridResXY, opts.gridResXY, opts.zRes);
    gradMag = sqrt(Gx.^2 + Gy.^2 + Gz.^2);
    gradMag(isnan(gradMag)) = 0;
    gValid = gradMag(gradMag > 0);
    if isempty(gValid)
        gradNorm = zeros(size(gradMag));
    else
        gLo = prctile(gValid, 5); gHi = prctile(gValid, 95);
        gradNorm = min(max((gradMag - gLo) / max(gHi - gLo, eps), 0), 1);
    end

    vertexLevels = linspace(prctile(validVals, 5), prctile(validVals, 95), opts.vertexAlphaLevels);
    [Xg3, Yg3, Zg3] = meshgrid(xVec, yVec, zRefined);

    allV = zeros(0, 3); allF = zeros(0, 3); allC = zeros(0, 1);
    allA = zeros(0, 1); allN = zeros(0, 3);
    for lvl = vertexLevels
        vTemp = volField;
        vTemp(isnan(vTemp)) = -Inf;
        fv = isosurface(xVec, yVec, zRefined, vTemp, lvl);
        if isempty(fv.vertices), continue; end
        nrm = isonormals(xVec, yVec, zRefined, vTemp, fv.vertices);

        sharpness = interp3(Xg3, Yg3, Zg3, gradNorm, ...
            fv.vertices(:,1), fv.vertices(:,2), fv.vertices(:,3), 'linear', 0);
        tfBase = transferFunctionAlpha(lvl, valRange, opts.tfThreshold01, opts.tfGamma, opts.tfMaxAlpha);
        vAlpha = tfBase * (0.4 + 0.6 * sharpness);

        offset = size(allV, 1);
        allV = [allV; fv.vertices];
        allF = [allF; fv.faces + offset];
        allC = [allC; repmat(lvl, size(fv.vertices,1), 1)];
        allA = [allA; vAlpha];
        allN = [allN; nrm];
    end

    fig3 = figure('Color', 'w', 'Position', [100 100 1000 850]);
    hold on;
    if opts.showBuildings
        plotExtrudedBuildingsLocal(ROI, lat0, lon0, mPerDegLat, mPerDegLon);
    end
    if ~isempty(allV)
        patch('Vertices', allV, 'Faces', allF, 'VertexNormals', allN, ...
            'FaceVertexCData', allC, 'FaceColor', 'interp', ...
            'FaceVertexAlphaData', allA, 'FaceAlpha', 'interp', ...
            'EdgeColor', 'none');
    end
    colormap(turbo);
    cb3 = colorbar; cb3.Label.String = 'SINR (dB)';
    clim(valRange);
    xlabel('East (m)'); ylabel('North (m)'); zlabel('Height (m)');
    title(sprintf('%s \x2014 Coverage field, per-vertex alpha (%d levels, gradient-modulated)', ...
          cityName, opts.vertexAlphaLevels));
    grid on; view(45, 22); axis vis3d;
    camlight('headlight'); lighting gouraud;

    outFileVA = fullfile(figsDir, sprintf('SINR3D_%s_VolumeField_VertexAlpha.png', cityName));
    exportgraphics(fig3, outFileVA, 'Resolution', 300);
    savefig(fig3, char(fullfile(figsDir, sprintf('SINR3D_%s_VolumeField_VertexAlpha.fig', cityName))));
    close(fig3);
    fprintf('\x2713 Per-vertex-alpha figure saved: %s (+ .fig)\n', outFileVA);
end

%% 11d. Render #4: transfer-function-style direct volume rendering
% True voxel-based rendering (not surface-based): stacks many
% semi-transparent, texture-mapped slices along the East (X) axis, each
% pixel's opacity set DIRECTLY from the same value->alpha transfer
% function evaluated at that voxel's SINR value (AlphaDataMapping =
% 'none' -> alpha used as-is, no extra scaling). Unlike the isosurface
% renders above, this shows the full continuous field -- including the
% "fog" between shells -- not just the surfaces where the field crosses
% a handful of chosen levels.
% NOTE: slices are drawn in increasing-X order; MATLAB's OpenGL renderer
% blends transparency by draw order, not true depth-sorting, so rotating
% far from the default view may reveal minor blending artifacts -- a
% known limitation of this manual slice-stack technique versus true
% ray-marched volume rendering (e.g. volshow, which needs a different
% toolbox/license than what's used here).
if opts.showTransferFunction
    validVals = volField(~isnan(volField));
    valRange = [min(validVals), max(validVals)];

    numSlices = min(opts.tfNumSlices, Nx);
    sliceIdx = round(linspace(1, Nx, numSlices));
    [Yp, Zp] = meshgrid(yVec, zRefined); % [Nz x Ny], reused for every slice

    fig4 = figure('Color', 'w', 'Position', [100 100 1000 850]);
    hold on;
    if opts.showBuildings
        plotExtrudedBuildingsLocal(ROI, lat0, lon0, mPerDegLat, mPerDegLon);
    end
    for ix = sliceIdx
        Cslice = squeeze(volField(:, ix, :))';   % [Nz x Ny]
        Aslice = transferFunctionAlpha(Cslice, valRange, opts.tfThreshold01, opts.tfGamma, opts.tfMaxAlpha);
        Aslice(isnan(Cslice)) = 0;
        Cslice(isnan(Cslice)) = valRange(1);     % avoid colormap-lookup holes; alpha already 0 there
        Xp = xVec(ix) * ones(size(Yp));
        surface(Xp, Yp, Zp, Cslice, 'EdgeColor', 'none', ...
            'FaceColor', 'texturemap', 'FaceAlpha', 'texturemap', ...
            'AlphaData', Aslice, 'AlphaDataMapping', 'none');
    end
    colormap(turbo);
    cb4 = colorbar; cb4.Label.String = 'SINR (dB)';
    clim(valRange);
    xlabel('East (m)'); ylabel('North (m)'); zlabel('Height (m)');
    title(sprintf('%s \x2014 Coverage field, transfer-function volume render (%d slices)', ...
          cityName, numSlices));
    grid on; view(45, 22); axis vis3d;
    camlight('headlight'); lighting gouraud;

    outFileTF = fullfile(figsDir, sprintf('SINR3D_%s_VolumeField_TransferFunction.png', cityName));
    exportgraphics(fig4, outFileTF, 'Resolution', 300);
    savefig(fig4, char(fullfile(figsDir, sprintf('SINR3D_%s_VolumeField_TransferFunction.fig', cityName))));
    close(fig4);
    fprintf('\x2713 Transfer-function volume render saved: %s (+ .fig)\n', outFileTF);
end

%% 12. Cache the interpolated field (reusable without recomputing)
volOut = struct('xVec', xVec, 'yVec', yVec, 'zRefined', zRefined, ...
    'volField', volField, 'isoLevels', opts.isoLevels);
volMatFile = fullfile(dataDir, sprintf('SINR_3D_%s_%d_volumeField.mat', cityName, numberUEs));
save(volMatFile, '-struct', 'volOut');
fprintf('\x2713 Interpolated volume field cached: %s\n', volMatFile);
end

%% ----- Local helpers -----
function opts = setDefault(opts, name, value)
    if ~isfield(opts, name) || isempty(opts.(name))
        opts.(name) = value;
    end
end

function plotExtrudedBuildingsLocal(ROI, lat0, lon0, mPerDegLat, mPerDegLon)
    % Same extrusion logic as plotSINR3D_geo's Volumetric3D block, but
    % drawn in local ENU meters to match the interpolated field's axes.
    try
        clipped = geoclip(ROI.buildings.Shape, ROI.AreaOfInterest);
        idxAOI  = find(clipped.NumRegions > 0);
        tGeo = geotable2table(ROI.buildings(idxAOI, :), ["latV", "lonV"]);
        for i = 1:numel(idxAOI)
            bHeight = ROI.buildings.Height(idxAOI(i));
            if isnan(bHeight) || bHeight <= 0, bHeight = 6; end
            bColor = char(string(ROI.buildings.Color(idxAOI(i))));
            if isempty(bColor) || bColor(1) ~= '#', bColor = '#808080'; end
            latV = tGeo.latV{i}; lonV = tGeo.lonV{i};
            ringBreaks = [0; find(isnan(latV(:))); numel(latV) + 1];
            for r = 1:numel(ringBreaks) - 1
                seg = ringBreaks(r)+1 : ringBreaks(r+1)-1;
                if numel(seg) < 3, continue; end
                lo = lonV(seg); lo = lo(:).';
                la = latV(seg); la = la(:).';
                if lo(1) ~= lo(end) || la(1) ~= la(end)
                    lo = [lo lo(1)]; la = [la la(1)];
                end
                xM = (lo - lon0) * mPerDegLon;
                yM = (la - lat0) * mPerDegLat;
                surf([xM; xM], [yM; yM], [zeros(size(xM)); bHeight*ones(size(xM))], ...
                     'FaceColor', bColor, 'EdgeColor', 'none', 'FaceAlpha', 0.9);
                patch('XData', xM, 'YData', yM, 'ZData', bHeight*ones(size(xM)), ...
                      'FaceColor', bColor, 'EdgeColor', 'none', 'FaceAlpha', 0.95);
            end
        end
    catch ME
        warning('Building extrusion in volume plot failed (%s). Skipping buildings.', ME.message);
    end
end

function a = transferFunctionAlpha(vals, valRange, threshold01, gamma, maxAlpha)
    % Maps scalar field values to opacity via a simple ramp transfer
    % function: values below the (normalized) threshold are fully
    % transparent; opacity ramps up nonlinearly (gamma) above it, capped
    % at maxAlpha. Shared by Render #3 (per-vertex alpha) and Render #4
    % (transfer-function slice volume) so both figures use the same
    % value->opacity mapping and are directly comparable.
    vNorm = (vals - valRange(1)) / max(valRange(2) - valRange(1), eps);
    vNorm = min(max(vNorm, 0), 1);
    a = maxAlpha * (max(0, (vNorm - threshold01) / max(1 - threshold01, eps))) .^ gamma;
    a(isnan(vals)) = 0;
end
