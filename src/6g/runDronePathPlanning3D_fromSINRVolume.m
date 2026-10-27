%% runDronePathPlanning3D_fromSINRVolume.m
% End-to-end 3D path planning driven by the precomputed continuous 3D SINR field.
%
% Inputs (on disk, already produced by your pipeline):
%   - Results/Data/<City>/<N>/SINR_3D_<City>_<N>_volumeField.mat
%       contains: xVec, yVec, zRefined, volField (Ny x Nx x Nz), isoLevels
%   - OSM/building data via RegionOfInterest + process_osm_buildings
%
% Outputs:
%   - planned paths (voxel indices + meters + lat/lon)
%   - figures + optional animation video
%
% Requirements on MATLAB path:
%   - RegionOfInterest.m, process_osm_buildings.m
%   - your existing A*, SW-A*, A*-PF code if you want to call it as adapters
%   - drone_Animation.m (from this page) available as a function file

close all; clear; clc;

%% ---------------- USER CONFIG ----------------
cityName  = "Chicago";   % "Tokyo" | "SaoPaulo" | "Chicago"
numberUEs = 1000;

resultsDir = sixgRepositoryPath('results');

% Coverage definition: a building is "inside coverage" if the SINR at its
% roof (x,y,z=height) is above this threshold (dB).
sinrCoverageThr_dB = 5;  % adjust (e.g., 0, 5, 10)

% Planner weights (shared)
wLen   = 1.0;   % path length weight
wObs   = 10.0;  % obstacle penalty weight
wSINR  = 2.0;   % SW-A* SINR penalty weight (only used by SW-A*)
wPF    = 2.0;   % A*-PF / PF field weight

% GPU PF solver config
gpuPF = struct();
gpuPF.maxIters        = 6000000;
gpuPF.stepSize        = 0.35;    % voxel units per iteration (will be clamped)
gpuPF.goalTol_vox     = 2.0;     % stop when within this distance in voxels
gpuPF.repulseSigmaVox = [2 2 2]; % smoothing for obstacle repulsion field
gpuPF.smoothSigmaVox  = [1 1 1]; % extra smoothing for the final potential
gpuPF.goalAttractGain = 2.5;     % attraction to goal
gpuPF.repulseGain     = 15.0;    % obstacle repulsion strength
gpuPF.sinrGain        = 3.0;     % "prefer high SINR" in PF (higher = stronger)

% Visualization / animation
doPlot3D     = true;
doAnimation  = true;   % uses drone_Animation.m (creates a figure animation)
sampleDt     = 0.02;   % seconds between frames (drone_Animation uses pause(0.02))

% 3D scene rendering options (buildings + SINR "cloud/shells")
scene = struct();
scene.showBuildings = true;
scene.showSINRShells = true;
scene.isoLevels_dB = [];          % [] = auto percentiles
scene.isoAlpha = [0.10 0.18 0.35];

% Quadcopter scale (visual). Scale by WIDTH because the drone looks too small.
% Current quad model span is ~b=0.6 m. Target width ~3.085 m => scale ~5.142x.
quadScale = struct();
quadScale.xy = 2*(3.085/0.6);
quadScale.z  = quadScale.xy;

%% ---------------- LOAD VOLUME FIELD ----------------
dataDir = fullfile(resultsDir, "Data", cityName, string(numberUEs));
volFile = fullfile(dataDir, sprintf("SINR_3D_%s_%d_volumeField.mat", cityName, numberUEs));
assert(isfile(volFile), "Missing volumeField file: %s", volFile);
V = load(volFile);   % xVec, yVec, zRefined, volField

xVec = V.xVec(:)';         % East (m), length Nx
yVec = V.yVec(:)';         % North (m), length Ny
zVec = V.zRefined(:)';     % Height (m), length Nz
volField = V.volField;     % Ny x Nx x Nz (single), SINR dB

[Ny, Nx, Nz] = size(volField);
fprintf("Loaded 3D SINR field: %dx%dx%d voxels\n", Ny, Nx, Nz);

% grid resolution (meters) inferred from axes
dx = median(diff(xVec)); dy = median(diff(yVec)); dz = median(diff(zVec));
fprintf("Grid resolution: dx=%.1fm, dy=%.1fm, dz=%.1fm\n", dx, dy, dz);

%% ---------------- LOAD BUILDINGS (OSM) ----------------
% Must match the exact ROI bounds used when you created the dataset.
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
        error("Unknown city: %s", cityName);
end

addpath(sixgRepositoryPath('maps'));
filename = fullfile(sixgRepositoryPath('maps'),filename);
ROI = RegionOfInterest(filename, latROILim, lonROILim);
ROI.buildings = process_osm_buildings(ROI.buildings);

% Convert lat/lon to local ENU meters consistent with plotSINR3D_volume.m
lat0 = mean(latROILim); lon0 = mean(lonROILim);
mPerDegLat = 111320;
mPerDegLon = 111320 * cosd(lat0);

%% ---------------- BUILDING-BASED START/END SELECTION ----------------
% Rule:
%   1) end: tallest building inside SINR coverage area (at its roof)
%   2) start: relative to that tallest: most distant AND smallest building (at its roof)
%
% We evaluate each building by a representative XY point:
%   use footprint centroid (in lat/lon) -> convert to meters (x,y).

% Extract building centroids + numeric heights.
% NOTE: ROI.buildings.Height is sometimes not numeric (can be string/cell),
% and ROI.buildings.Shape polygons can have NaN-separated rings. The code
% below is defensive and works across those variations.
nb = height(ROI.buildings);

% 1) Heights -> numeric column vector bHeight_m
if ismember("Height", string(ROI.buildings.Properties.VariableNames))
    bHeightRaw = ROI.buildings.Height;
else
    error("ROI.buildings has no 'Height' field. Inspect process_osm_buildings output schema.");
end

if isnumeric(bHeightRaw)
    bHeight_m = double(bHeightRaw(:));
elseif isstring(bHeightRaw) || iscellstr(bHeightRaw) || iscell(bHeightRaw)
    bHeight_m = str2double(string(bHeightRaw(:)));
else
    % last-resort: try to cast
    bHeight_m = double(bHeightRaw(:));
end

% 2) Centroids from per-building vertex lists (more reliable than accessing
% shape.Latitude/Longitude directly, which can vary by MATLAB version/type).
bc_lat = nan(nb,1);
bc_lon = nan(nb,1);
try
    Tverts = geotable2table(ROI.buildings, ["latV","lonV"]); % each row: vertex arrays
    for i = 1:nb
        latV = Tverts.latV{i};
        lonV = Tverts.lonV{i};
        if isempty(latV) || isempty(lonV), continue; end
        valid = ~isnan(latV) & ~isnan(lonV);
        latV = latV(valid); lonV = lonV(valid);
        if numel(latV) < 3, continue; end
        bc_lat(i) = mean(latV);
        bc_lon(i) = mean(lonV);
    end
catch
    % Fallback: try polygon object access
    for i = 1:nb
        try
            [latC, lonC] = polyCentroidLatLon(ROI.buildings.Shape(i));
            bc_lat(i) = latC; bc_lon(i) = lonC;
        catch
        end
    end
end

validB  = isfinite(bc_lat) & isfinite(bc_lon) & isfinite(bHeight_m) & (bHeight_m > 0);
bc_lat = bc_lat(validB);
bc_lon = bc_lon(validB);
bHeight = bHeight_m(validB);
nb = numel(bHeight);
fprintf("Buildings with centroid+height: %d\n", nb);

bx = (bc_lon - lon0) * mPerDegLon;  % East (m)
by = (bc_lat - lat0) * mPerDegLat;  % North (m)
bz = bHeight(:);                    % roof height (m)

% Sample SINR at (bx,by,bz) from volField (trilinear).
% PERFORMANCE: cache an interpolant once (avoids allocating ndgrid arrays).
Fsinr = griddedInterpolant({yVec, xVec, zVec}, double(volField), 'linear', 'none'); % (y,x,z) order
sinrAtRoof = Fsinr(by, bx, bz);
inCoverage = sinrAtRoof >= sinrCoverageThr_dB & ~isnan(sinrAtRoof);

assert(any(inCoverage), "No buildings satisfy coverage threshold %.1f dB. Lower sinrCoverageThr_dB.", sinrCoverageThr_dB);

% (1) Tallest in coverage -> end
idxCov = find(inCoverage);
[~, kTall] = max(bz(idxCov));
idxTall = idxCov(kTall);

end_m = [bx(idxTall), by(idxTall), bz(idxTall)];

% (2) Farthest & smallest relative to tall building -> start
distToTall = sqrt((bx - end_m(1)).^2 + (by - end_m(2)).^2);

% "most distant and smallest": maximize distance, minimize height
% Use a score that prefers distance strongly but breaks ties by small height.
distNorm = (distToTall - min(distToTall)) / max(range(distToTall), eps);
heightNorm = (bz - min(bz)) / max(range(bz), eps);
score = 1.0*distNorm - 0.35*heightNorm;
score(~inCoverage) = -Inf;   % keep start inside coverage too (you can remove this if you want start anywhere)
score(idxTall) = -Inf;
[~, idxStart] = max(score);

start_m = [bx(idxStart), by(idxStart), bz(idxStart)];

fprintf("Start building height=%.1fm | End building height=%.1fm | coverageThr=%.1fdB\n", ...
    start_m(3), end_m(3), sinrCoverageThr_dB);

%% ---------------- VOXEL INDEXING ----------------
start_vox = metersToVox(start_m, xVec, yVec, zVec);
goal_vox  = metersToVox(end_m,   xVec, yVec, zVec);

%% ---------------- OBSTACLE GRID (3D) ----------------
% We treat footprints as obstacles up to their roof height.
% PERFORMANCE: the footprint "inside" mask does not depend on z in this
% current approximation, so compute it ONCE and replicate along z.
[Xg, Yg] = meshgrid(xVec, yVec);
latGrid = lat0 + Yg / mPerDegLat;
lonGrid = lon0 + Xg / mPerDegLon;
inside = any(ROI.isIndoor(latGrid(:), lonGrid(:)), 1);
inside = reshape(inside, Ny, Nx);
obs = repmat(inside, 1, 1, Nz);

% Clear start/goal voxels if they fall inside obstacle due to footprint ambiguity
obs(start_vox(2), start_vox(1), start_vox(3)) = false;
obs(goal_vox(2),  goal_vox(1),  goal_vox(3))  = false;

%% ---------------- COST VOLUMES ----------------
% SINR cost: prefer high SINR -> lower cost.
sinr = double(volField);
sinr(isnan(sinr)) = -Inf;
sinrMin = prctile(sinr(isfinite(sinr)), 5);
sinrMax = prctile(sinr(isfinite(sinr)), 95);
sinrNorm = min(max((sinr - sinrMin) / max(sinrMax - sinrMin, eps), 0), 1); % 0..1, higher=better
sinrPenalty = 1 - sinrNorm;  % 0=best, 1=worst
sinrPenalty(~isfinite(sinrPenalty)) = 1;

% Obstacle distance potential (for A*-PF and PF)
distToObs = bwdist(obs);  % in voxels (CPU); OK for now
distToObs = double(distToObs);
distToObs(distToObs==0) = 0.5;
obsPenalty = exp(-distToObs/3);  % near obstacles -> ~1, far -> ~0

% Unified traversal cost for A* variants
baseCost = wLen * ones(Ny, Nx, Nz);
costA  = baseCost + wObs*obsPenalty;
costSW = baseCost + wObs*obsPenalty + wSINR*sinrPenalty;
costPF = baseCost + wObs*obsPenalty + wPF*obsPenalty; % placeholder: A*-PF often uses a separate PF map

%% ---------------- PLANNERS ----------------

% Native 3D A* (provided below)
pathA_vox = astar3D(costA, obs, start_vox, goal_vox);

% Native 3D SW-A* (same as A* but uses costSW)
pathSW_vox = astar3D(costSW, obs, start_vox, goal_vox);

% Native 3D A*-PF (A* over costPF; replace costPF by your PF map if you already compute it)
pathPF_vox = astar3D(costPF, obs, start_vox, goal_vox);

% New GPU 3D Potential-Field planner (gradient descent in continuous space)
pathGPU_PF_vox = gpuPotentialFieldPlanner3D(volField, obs, start_vox, goal_vox, gpuPF);

% If PF got stuck early (common in local minima), fall back to SW-A* for animation
% and for any downstream code that expects a full path.
if size(pathGPU_PF_vox,1) < 5
    warning("PF path too short (%d pts). Using SW-A* path as fallback for animation.", size(pathGPU_PF_vox,1));
    pathGPU_PF_vox = pathSW_vox;
end

%% ---------------- CONVERT PATHS TO METERS ----------------
pathA_m       = voxPathToMeters(pathA_vox, xVec, yVec, zVec);
pathSW_m      = voxPathToMeters(pathSW_vox, xVec, yVec, zVec);
pathPF_m      = voxPathToMeters(pathPF_vox, xVec, yVec, zVec);
pathGPU_PF_m  = voxPathToMeters(pathGPU_PF_vox, xVec, yVec, zVec);

%% ---------------- 3D VISUALIZATION ----------------
if doPlot3D
    figure('Color','w'); hold on;
    title(sprintf("%s | 3D planners (start/end by buildings + coverage)", cityName));
    xlabel("East (m)"); ylabel("North (m)"); zlabel("Height (m)");
    grid on; view(45, 22);

    % Add the same main 3D elements used in SINR3D_*_VolumeField:
    % (1) extruded buildings (from OSM) in local ENU meters
    % (2) SINR volumetric shells from volField (isosurfaces)
    plotScene3D(volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene);

    % plot start/end (capture handles so legend markers match)
    hStart = plot3(start_m(1), start_m(2), start_m(3), 'go', 'MarkerSize', 10, 'LineWidth', 2);
    hEnd   = plot3(end_m(1),   end_m(2),   end_m(3),   'ro', 'MarkerSize', 10, 'LineWidth', 2);

    % plot paths (capture handles so legend line colors match)
    hA   = plot3(pathA_m(:,1),      pathA_m(:,2),      pathA_m(:,3),      '-', 'LineWidth', 2, 'Color', [0.2 0.2 0.2]);
    hSW  = plot3(pathSW_m(:,1),     pathSW_m(:,2),     pathSW_m(:,3),     '-', 'LineWidth', 2, 'Color', [0.0 0.45 0.74]);
    hPF  = plot3(pathPF_m(:,1),     pathPF_m(:,2),     pathPF_m(:,3),     '-', 'LineWidth', 2, 'Color', [0.85 0.33 0.10]);
    hGPF = plot3(pathGPU_PF_m(:,1), pathGPU_PF_m(:,2), pathGPU_PF_m(:,3), '-', 'LineWidth', 2, 'Color', [0.49 0.18 0.56]);

    legend([hStart hEnd hA hSW hPF hGPF], ...
        {"Start (small+far building roof)", "End (tallest covered roof)", "A* 3D", "SW-A* 3D", "A*-PF 3D", "GPU PF 3D"}, ...
        'Location', 'best');
    axis tight;
end

%% ---------------- ANIMATION (drone_Animation.m) ----------------
% drone_Animation expects roll/pitch/yaw arrays; we can provide zeros or
% compute yaw from path direction.
if doAnimation
    % Create 4 separated animations (one per planner) and save each to:
    %   - .fig (final state)
    %   - .gif (loopable)
    %   - .mp4
    animOutDir = fullfile(resultsDir, "Figures", cityName, string(numberUEs), "Animations");
    if ~exist(animOutDir, 'dir'), mkdir(animOutDir); end

    makeAndSavePlannerAnimation(animOutDir, cityName, "AStar3D",   pathA_m, volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene, quadScale);
    makeAndSavePlannerAnimation(animOutDir, cityName, "SWAStar3D", pathSW_m, volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene, quadScale);
    makeAndSavePlannerAnimation(animOutDir, cityName, "AStarPF3D", pathPF_m, volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene, quadScale);
    makeAndSavePlannerAnimation(animOutDir, cityName, "GPU_PF3D",  pathGPU_PF_m, volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene, quadScale);
end

fprintf("Done.\n");

%% ====================== LOCAL FUNCTIONS ======================

function c = clamp(v, lo, hi), c = max(lo, min(hi, v)); end

function vox = metersToVox(p_m, xVec, yVec, zVec)
    % p_m = [x y z] in meters; returns [ix iy iz] voxel indices (1-based)
    ix = round(interp1(xVec, 1:numel(xVec), p_m(1), 'nearest', 'extrap'));
    iy = round(interp1(yVec, 1:numel(yVec), p_m(2), 'nearest', 'extrap'));
    iz = round(interp1(zVec, 1:numel(zVec), p_m(3), 'nearest', 'extrap'));
    ix = clamp(ix, 1, numel(xVec));
    iy = clamp(iy, 1, numel(yVec));
    iz = clamp(iz, 1, numel(zVec));
    vox = [ix iy iz];
end

function p_m = voxToMeters(vox, xVec, yVec, zVec)
    p_m = [xVec(vox(1)), yVec(vox(2)), zVec(vox(3))];
end

function drone_Animation_autoScale(x,y,z,roll,pitch,yaw)
    % Wrapper around drone_Animation that auto-scales axis limits to the path.
    % Keeps your original animation geometry, only fixes visualization.
    drone_Animation(x,y,z,roll,pitch,yaw);
    ax = gca;
    pad = 0.10;
    xlim(ax, [min(x) max(x)] + pad*[-range(x) range(x)] + 1e-6*[-1 1]);
    ylim(ax, [min(y) max(y)] + pad*[-range(y) range(y)] + 1e-6*[-1 1]);
    zlim(ax, [min(z) max(z)] + pad*[-range(z) range(z)] + 1e-6*[-1 1]);
    axis(ax, 'equal');
    view(ax, 45, 25);
    title(ax, '(Auto-scaled) Drone Animation');
end

function makeAndSavePlannerAnimation(outDir, cityName, plannerTag, path_m, volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene, quadScale)
    % Generates one animation for a given planner path and saves .fig, .gif, .mp4.
    % Loop closure requirement: ends at the same "wide" camera as it starts.
    if isempty(path_m) || size(path_m,1) < 2
        warning('%s: empty/short path, skipping animation.', plannerTag);
        return;
    end

    x = path_m(:,1); y = path_m(:,2); z = path_m(:,3);

    % ---- animation params ----
    fps = 30;
    framesZoomIn  = 45;   % ~1.5s
    framesZoomOut = 45;   % ~1.5s
    padZoom = 0.05;       % tight view
    padWide = 0.20;       % default wide view

    wideLim    = computeAxisLimits(x,y,z,padWide);
    zoomStart  = computeAxisLimitsAroundPoint(x,y,z,[x(1) y(1) z(1)], padZoom);
    zoomEnd    = computeAxisLimitsAroundPoint(x,y,z,[x(end) y(end) z(end)], padZoom);

    mp4File = fullfile(outDir, sprintf('DroneAnim_%s_%s.mp4', cityName, plannerTag));
    gifFile = fullfile(outDir, sprintf('DroneAnim_%s_%s.gif', cityName, plannerTag));
    figFile = fullfile(outDir, sprintf('DroneAnim_%s_%s.fig', cityName, plannerTag));

    v = VideoWriter(mp4File, 'MPEG-4');
    v.FrameRate = fps; v.Quality = 95;
    open(v);

    fig = figure('Color','w', 'Position', [100 100 1000 820]);
    ax = axes(fig);
    view(ax, 45, 25);
    grid(ax, 'on');
    axis(ax, 'equal');
    xlabel(ax,'East (m)'); ylabel(ax,'North (m)'); zlabel(ax,'Height (m)');
    title(ax, sprintf('%s — %s', cityName, plannerTag), 'Interpreter','none');
    hold(ax, 'on');

    % Render 3D context (buildings + SINR cloud/shells) like SINR3D_*_VolumeField
    plotScene3D(volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene);

    % Plot faint full path + animated trail
    plot3(ax, x, y, z, ':', 'Color', [0.35 0.35 0.35], 'LineWidth', 1.0);
    hTrail = plot3(ax, x(1), y(1), z(1), '-', 'LineWidth', 2.2, 'Color', [0 0 0]);

    % Quadcopter geometry (adapted from drone_Animation.m) on THIS axes
    quad = initQuadcopterOnAxes(ax, quadScale);

    frameIdx = 0;
    function pushFrame()
        drawnow;
        fr = getframe(fig);
        writeVideo(v, fr);
        frameIdx = frameIdx + 1;
        [A, map] = rgb2ind(fr.cdata, 256);
        if frameIdx == 1
            imwrite(A, map, gifFile, 'gif', 'LoopCount', Inf, 'DelayTime', 1/fps);
        else
            imwrite(A, map, gifFile, 'gif', 'WriteMode', 'append', 'DelayTime', 1/fps);
        end
    end

    % Start at wide view (so loop ends in same state)
    applyAxisLimits(ax, wideLim);

    % Zoom in before takeoff
    for k = 1:framesZoomIn
        a = (k-1)/(framesZoomIn-1);
        lim = lerpAxisLimits(wideLim, zoomStart, a);
        applyAxisLimits(ax, lim);
        pushFrame();
    end

    % Precompute attitude (simple yaw from XY heading; roll/pitch = 0)
    dxp = [diff(x); 0];
    dyp = [diff(y); 0];
    yaw = atan2d(dyp, dxp);
    roll = zeros(size(yaw));
    pitch = zeros(size(yaw));

    % Flight phase: follow drone with tight window
    for i = 1:numel(x)
        set(hTrail, 'XData', x(1:i), 'YData', y(1:i), 'ZData', z(1:i));
        limFollow = computeAxisLimitsAroundPoint(x,y,z,[x(i) y(i) z(i)], padZoom);
        applyAxisLimits(ax, limFollow);

        setQuadcopterPose(quad, x(i), y(i), z(i), roll(i), pitch(i), yaw(i));
        pushFrame();
    end

    % Zoom out after landing back to wide (loop closure)
    for k = 1:framesZoomOut
        a = (k-1)/(framesZoomOut-1);
        lim = lerpAxisLimits(zoomEnd, wideLim, a);
        applyAxisLimits(ax, lim);
        pushFrame();
    end

    savefig(fig, figFile);
    close(v);
    close(fig);
    fprintf('Saved animation: %s | %s | %s\n', figFile, gifFile, mp4File);
end

function quad = initQuadcopterOnAxes(ax, quadScale)
    % Create the quadcopter geometry from drone_Animation.m, but parented to a provided axes.
    D2R = pi/180;
    b   = 0.6;
    a   = b/3;
    H   = 0.06;
    H_m = H+H/2;
    r_p = b/4;

    ro = 45*D2R;
    Ri = [cos(ro) -sin(ro) 0;
          sin(ro)  cos(ro) 0;
          0        0       1];
    base_co = [-a/2  a/2 a/2 -a/2;
               -a/2 -a/2 a/2  a/2;
                0     0   0    0];
    base = Ri*base_co;

    to = linspace(0, 2*pi);
    xp = r_p*cos(to);
    yp = r_p*sin(to);
    zp = zeros(1,length(to));

    drone = gobjects(12,1);
    drone(1) = patch(ax, base(1,:), base(2,:), base(3,:), 'r');
    drone(2) = patch(ax, base(1,:), base(2,:), base(3,:)+H, 'r');
    alpha(drone(1:2),0.7);
    [xc, yc, zc] = cylinder([H/2 H/2]);
    drone(3) = surface(ax, b*zc-b/2, yc, xc+H/2,'facecolor','b','edgecolor','none');
    drone(4) = surface(ax, yc, b*zc-b/2, xc+H/2,'facecolor','b','edgecolor','none');
    alpha(drone(3:4),0.6);
    drone(5) = surface(ax, xc+b/2, yc, H_m*zc+H/2,'facecolor','r','edgecolor','none');
    drone(6) = surface(ax, xc-b/2, yc, H_m*zc+H/2,'facecolor','r','edgecolor','none');
    drone(7) = surface(ax, xc, yc+b/2, H_m*zc+H/2,'facecolor','r','edgecolor','none');
    drone(8) = surface(ax, xc, yc-b/2, H_m*zc+H/2,'facecolor','r','edgecolor','none');
    alpha(drone(5:8),0.7);
    drone(9)  = patch(ax, xp+b/2, yp, zp+(H_m+H/2),'c','LineWidth',0.5);
    drone(10) = patch(ax, xp-b/2, yp, zp+(H_m+H/2),'c','LineWidth',0.5);
    drone(11) = patch(ax, xp, yp+b/2, zp+(H_m+H/2),'m','LineWidth',0.5);
    drone(12) = patch(ax, xp, yp-b/2, zp+(H_m+H/2),'m','LineWidth',0.5);
    alpha(drone(9:12),0.3);

    hg = hgtransform('Parent', ax);
    set(drone,'Parent',hg);
    if nargin < 2 || isempty(quadScale)
        quadScale = struct('xy', 1, 'z', 1);
    end
    quad = struct('hg', hg, 'scale', quadScale);
end

function setQuadcopterPose(quad, x, y, z, roll, pitch, yaw)
    if ~isfield(quad,'scale') || isempty(quad.scale)
        quad.scale = struct('xy',1,'z',1);
    end
    S = makehgtform('scale', [quad.scale.xy quad.scale.xy quad.scale.z]);
    translation = makehgtform('translate', [x y z]);
    rotation1 = makehgtform('xrotate',(pi/180)*(roll));
    rotation2 = makehgtform('yrotate',(pi/180)*(pitch));
    rotation3 = makehgtform('zrotate',(pi/180)*(yaw));
    set(quad.hg, 'Matrix', translation*rotation3*rotation2*rotation1*S);
end

function lim = computeAxisLimits(x,y,z,padFrac)
    xr = [min(x) max(x)]; yr = [min(y) max(y)]; zr = [min(z) max(z)];
    lim = struct();
    lim.x = xr + padFrac*[-range(xr) range(xr)] + 1e-6*[-1 1];
    lim.y = yr + padFrac*[-range(yr) range(yr)] + 1e-6*[-1 1];
    lim.z = zr + padFrac*[-range(zr) range(zr)] + 1e-6*[-1 1];
end

function lim = computeAxisLimitsAroundPoint(x,y,z,p, padFrac)
    % p = [x0 y0 z0]
    rx = range(x); ry = range(y); rz = range(z);
    wx = max(40, 0.20*rx);
    wy = max(40, 0.20*ry);
    wz = max(20, 0.25*rz);
    wx = (1+padFrac)*wx; wy = (1+padFrac)*wy; wz = (1+padFrac)*wz;
    lim = struct();
    lim.x = [p(1)-wx/2, p(1)+wx/2];
    lim.y = [p(2)-wy/2, p(2)+wy/2];
    lim.z = [max(0, p(3)-wz/2), p(3)+wz/2];
end

function applyAxisLimits(ax, lim)
    xlim(ax, lim.x); ylim(ax, lim.y); zlim(ax, lim.z);
end

function lim = lerpAxisLimits(a, b, t)
    lim = struct();
    lim.x = (1-t)*a.x + t*b.x;
    lim.y = (1-t)*a.y + t*b.y;
    lim.z = (1-t)*a.z + t*b.z;
end

function plotScene3D(volField, xVec, yVec, zVec, ROI, lat0, lon0, mPerDegLat, mPerDegLon, scene)
    % Draw extruded buildings + SINR volumetric shells in local ENU meters.
    if nargin < 10 || isempty(scene), scene = struct(); end
    if ~isfield(scene,'showBuildings'), scene.showBuildings = true; end
    if ~isfield(scene,'showSINRShells'), scene.showSINRShells = true; end
    if ~isfield(scene,'isoLevels_dB'), scene.isoLevels_dB = []; end
    if ~isfield(scene,'isoAlpha'), scene.isoAlpha = [0.10 0.18 0.35]; end

    % --- Buildings ---
    if scene.showBuildings
        try
            clipped = geoclip(ROI.buildings.Shape, ROI.AreaOfInterest);
            idxAOI  = find(clipped.NumRegions > 0);
            Tverts = geotable2table(ROI.buildings(idxAOI,:), ["latV","lonV"]);
            for i = 1:numel(idxAOI)
                bHeight = ROI.buildings.Height(idxAOI(i));
                if ~isnumeric(bHeight)
                    bHeight = str2double(string(bHeight));
                end
                if isnan(bHeight) || bHeight <= 0, bHeight = 6; end
                bColor = char(string(ROI.buildings.Color(idxAOI(i))));
                if isempty(bColor) || bColor(1) ~= '#', bColor = '#808080'; end
                latV = Tverts.latV{i};
                lonV = Tverts.lonV{i};
                if isempty(latV) || isempty(lonV), continue; end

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
                        'FaceColor', bColor, 'EdgeColor', 'none', 'FaceAlpha', 0.85);
                    patch('XData', xM, 'YData', yM, 'ZData', bHeight*ones(size(xM)), ...
                        'FaceColor', bColor, 'EdgeColor', 'none', 'FaceAlpha', 0.90);
                end
            end
        catch ME
            warning('Building extrusion failed in plotScene3D: %s', ME.message);
        end
    end

    % --- SINR volumetric "cloud" via isosurface shells ---
    if scene.showSINRShells
        V = double(volField);
        validVals = V(isfinite(V));
        if isempty(scene.isoLevels_dB)
            scene.isoLevels_dB = prctile(validVals, [50 75 90]);
        end
        isoLevels = sort(scene.isoLevels_dB);
        if numel(scene.isoAlpha) ~= numel(isoLevels)
            scene.isoAlpha = linspace(0.10, 0.40, numel(isoLevels));
        end
        V(~isfinite(V)) = -Inf;

        cmap = turbo(256);
        for i = 1:numel(isoLevels)
            lvl = isoLevels(i);
            fv = isosurface(xVec, yVec, zVec, V, lvl);
            if isempty(fv.vertices), continue; end
            colorIdx = max(1, min(256, round((i-1)/(max(numel(isoLevels)-1,1))*255) + 1));
            p = patch(fv, 'FaceColor', cmap(colorIdx,:), 'EdgeColor', 'none', 'FaceAlpha', scene.isoAlpha(i));
            isonormals(xVec, yVec, zVec, V, p);
        end
        colormap(turbo);
        cb = colorbar; cb.Label.String = 'SINR (dB)';
        clim([min(isoLevels) max(isoLevels)]);
        camlight('headlight'); lighting gouraud;
    end
end

function P_m = voxPathToMeters(P_vox, xVec, yVec, zVec)
    if isempty(P_vox), P_m = zeros(0,3); return; end
    P_m = zeros(size(P_vox,1),3);
    for i = 1:size(P_vox,1)
        P_m(i,:) = voxToMeters(P_vox(i,:), xVec, yVec, zVec);
    end
end

function sinr = sampleVolFieldTrilinear(volField, xVec, yVec, zVec, xq, yq, zq)
    % volField is Ny x Nx x Nz. query at arrays xq/yq/zq (meters).
    % Convert meters -> fractional indices
    ix = interp1(xVec, 1:numel(xVec), xq, 'linear', 'extrap');
    iy = interp1(yVec, 1:numel(yVec), yq, 'linear', 'extrap');
    iz = interp1(zVec, 1:numel(zVec), zq, 'linear', 'extrap');
    ix = max(1, min(numel(xVec), ix));
    iy = max(1, min(numel(yVec), iy));
    iz = max(1, min(numel(zVec), iz));
    % Use interpn on index grid
    [X, Y, Z] = ndgrid(1:numel(yVec), 1:numel(xVec), 1:numel(zVec));
    sinr = interpn(X, Y, Z, double(volField), iy, ix, iz, 'linear', NaN);
end

function [latC, lonC] = polyCentroidLatLon(shape)
    % Works for geopolyshape-ish with NaN breaks
    latV = shape.Latitude;
    lonV = shape.Longitude;
    valid = ~isnan(latV) & ~isnan(lonV);
    latV = latV(valid); lonV = lonV(valid);
    if numel(latV) < 3, error("Polygon too small"); end
    % Simple centroid approximation in lat/lon (OK at ROI scale)
    latC = mean(latV);
    lonC = mean(lonV);
end

function path = astar3D(cost, obs, startV, goalV)
    % Minimal 3D A* over a dense voxel grid.
    % cost: Ny x Nx x Nz (positive)
    % obs:  Ny x Nx x Nz logical
    % startV/goalV: [ix iy iz] (1-based)
    %
    % Returns path as [ix iy iz] rows.

    % Convert to linear indices (MATLAB order: (iy,ix,iz))
    startIdx = sub2ind(size(obs), startV(2), startV(1), startV(3));
    goalIdx  = sub2ind(size(obs), goalV(2),  goalV(1),  goalV(3));

    if obs(startIdx) || obs(goalIdx)
        error("Start or goal inside obstacle.");
    end

    % 26-connected neighborhood
    [dx,dy,dz] = ndgrid(-1:1, -1:1, -1:1);
    neigh = [dx(:),dy(:),dz(:)];
    neigh(all(neigh==0,2),:) = [];

    nNodes = numel(obs);
    gScore = inf(nNodes,1);
    fScore = inf(nNodes,1);
    cameFrom = zeros(nNodes,1,'uint32');
    openSet = false(nNodes,1);

    gScore(startIdx) = 0;
    fScore(startIdx) = heuristic3D(startV, goalV);
    openSet(startIdx) = true;

    % Use a simple "scan for min fScore" open set (OK for prototyping; replace with a binary heap for speed)
    maxIter = 2e6;
    iter = 0;
    sz = size(obs);

    while any(openSet)
        iter = iter + 1;
        if iter > maxIter
            warning("A* hit maxIter. Returning partial path.");
            break;
        end
        idxOpen = find(openSet);
        [~, k] = min(fScore(idxOpen));
        current = idxOpen(k);
        if current == goalIdx
            break;
        end
        openSet(current) = false;

        [cy,cx,cz] = ind2sub(sz, current);
        curV = [cx cy cz];

        for n = 1:size(neigh,1)
            nv = curV + neigh(n,:);
            if nv(1) < 1 || nv(1) > sz(2) || nv(2) < 1 || nv(2) > sz(1) || nv(3) < 1 || nv(3) > sz(3)
                continue;
            end
            nIdx = sub2ind(sz, nv(2), nv(1), nv(3));
            if obs(nIdx), continue; end
            stepLen = norm(neigh(n,:));   % 1, sqrt2, sqrt3
            tentative = gScore(current) + stepLen * cost(nv(2), nv(1), nv(3));
            if tentative < gScore(nIdx)
                cameFrom(nIdx) = uint32(current);
                gScore(nIdx) = tentative;
                fScore(nIdx) = tentative + heuristic3D(nv, goalV);
                openSet(nIdx) = true;
            end
        end
    end

    % Reconstruct
    if cameFrom(goalIdx) == 0
        warning("No path found by A*.");
        path = zeros(0,3);
        return;
    end
    pathLin = uint32(goalIdx);
    while pathLin(1) ~= startIdx && cameFrom(pathLin(1)) ~= 0
        pathLin = [cameFrom(pathLin(1)); pathLin];
    end
    % Convert to [ix iy iz]
    path = zeros(numel(pathLin),3);
    for i = 1:numel(pathLin)
        [py,px,pz] = ind2sub(sz, double(pathLin(i)));
        path(i,:) = [px py pz];
    end
end

function h = heuristic3D(v, goalV)
    % Euclidean in voxel units
    h = norm(double(v) - double(goalV));
end

function path = gpuPotentialFieldPlanner3D(volField, obs, startV, goalV, cfg)
    % GPU 3D potential-field planner:
    %   - builds a potential U = U_goal + U_obs + U_sinr
    %   - computes gradient of U on GPU
    %   - integrates a trajectory in continuous voxel coordinates
    %
    % volField: Ny x Nx x Nz (SINR dB); high is good.

    useGPU = (gpuDeviceCount > 0);
    if ~useGPU
        warning("No GPU available; running PF on CPU (still works).");
    end

    % Convert to double for stability
    sinr = double(volField);
    sinr(isnan(sinr)) = -Inf;
    sinrMin = prctile(sinr(isfinite(sinr)), 5);
    sinrMax = prctile(sinr(isfinite(sinr)), 95);
    sinrNorm = min(max((sinr - sinrMin) / max(sinrMax - sinrMin, eps), 0), 1); % 0..1

    % Obstacle indicator (1 in obstacles)
    obsD = double(obs);

    if useGPU
        sinrG = gpuArray(sinrNorm);
        obsG  = gpuArray(obsD);
    else
        sinrG = sinrNorm;
        obsG  = obsD;
    end

    % Smooth obstacle field on GPU to create a soft repulsion potential
    obsBlur = imgaussfilt3(obsG, cfg.repulseSigmaVox, 'FilterDomain', 'spatial');
    obsBlur = obsBlur ./ max(obsBlur(:) + eps);

    % Smooth SINR field to avoid noisy gradients
    sinrBlur = imgaussfilt3(sinrG, cfg.smoothSigmaVox, 'FilterDomain', 'spatial');

    % Build potentials (lower is better)
    % - Goal attraction: squared distance field (computed analytically during integration, not as a full volume)
    % - Obstacle repulsion: higher near obstacles
    % - SINR preference: lower potential where SINR is higher
    Uobs  = cfg.repulseGain * obsBlur;
    Usinr = cfg.sinrGain * (1 - sinrBlur);

    U = Uobs + Usinr;
    % Gradient on GPU
    [dUy, dUx, dUz] = gradient(U);  % note order: y,x,z because matrix dims

    % PERFORMANCE: avoid GPU<->CPU sync every iteration.
    % The field here is relatively small (Ny~100, Nx~100, Nz~50), so it's
    % faster to gather gradients ONCE and then integrate on CPU.
    if useGPU
        dUx = gather(dUx);
        dUy = gather(dUy);
        dUz = gather(dUz);
    end

    % Integrate in continuous voxel coordinates
    p = double(startV(:)');   % [ix iy iz]
    goal = double(goalV(:)');
    path = zeros(cfg.maxIters, 3);

    for t = 1:cfg.maxIters
        % Store continuous position. We'll snap to valid integer voxels before returning.
        path(t,:) = p;
        if norm(p - goal) <= cfg.goalTol_vox
            path = path(1:t,:);
            path = snapPathToVoxels(path, obs);
            return;
        end

        % Sample gradient at current point (nearest neighbor for speed)
        ix = clamp(round(p(1)), 1, size(obs,2));
        iy = clamp(round(p(2)), 1, size(obs,1));
        iz = clamp(round(p(3)), 1, size(obs,3));

        % If current point is inside an obstacle (can happen due to rounding),
        % snap and stop so the caller never receives invalid indices.
        if obs(iy,ix,iz)
            warning("PF entered obstacle. Stopping.");
            path = path(1:t,:);
            path = snapPathToVoxels(path, obs);
            return;
        end

        gU = [dUx(iy,ix,iz), dUy(iy,ix,iz), dUz(iy,ix,iz)];

        % Add explicit goal attraction term in gradient form
        gGoal = cfg.goalAttractGain * (p - goal);

        % Descent direction
        dir = -(gU + gGoal);
        if norm(dir) < 1e-9
            warning("PF gradient vanished. Stopping.");
            path = path(1:t,:);
            return;
        end
        dir = dir / norm(dir);

        % Step and clamp to grid bounds
        pNew = p + cfg.stepSize * dir;
        pNew(1) = clamp(pNew(1), 1, size(obs,2));
        pNew(2) = clamp(pNew(2), 1, size(obs,1));
        pNew(3) = clamp(pNew(3), 1, size(obs,3));

        % Simple obstacle avoidance: if new point would land in obstacle, reduce step
        for backoff = 1:10
            ix2 = clamp(round(pNew(1)), 1, size(obs,2));
            iy2 = clamp(round(pNew(2)), 1, size(obs,1));
            iz2 = clamp(round(pNew(3)), 1, size(obs,3));
            if ~obs(iy2,ix2,iz2), break; end
            pNew = p + 0.5*(pNew - p);
        end
        % If we still landed in an obstacle after backoff, try a local discrete
        % projection to the nearest free voxel around the candidate.
        ix2 = clamp(round(pNew(1)), 1, size(obs,2));
        iy2 = clamp(round(pNew(2)), 1, size(obs,1));
        iz2 = clamp(round(pNew(3)), 1, size(obs,3));
        if obs(iy2,ix2,iz2)
            [ok, vFree] = nearestFreeVoxel([ix2 iy2 iz2], obs, 3);
            if ok
                pNew = double(vFree); % snap to free voxel
            else
                warning("PF could not find a collision-free step. Stopping.");
                path = path(1:t,:);
                path = snapPathToVoxels(path, obs);
                return;
            end
        end

        p = pNew;
    end
    warning("PF hit maxIters.");
    path = snapPathToVoxels(path, obs);
end

function [ok, vFree] = nearestFreeVoxel(v, obs, rMax)
    % Search a small cube neighborhood for the nearest free voxel.
    % v = [ix iy iz] integer.
    ok = false;
    vFree = v;
    bestD = inf;
    for r = 1:rMax
        for dx = -r:r
            for dy = -r:r
                for dz = -r:r
                    ix = v(1)+dx; iy = v(2)+dy; iz = v(3)+dz;
                    if ix<1||iy<1||iz<1||ix>size(obs,2)||iy>size(obs,1)||iz>size(obs,3)
                        continue;
                    end
                    if ~obs(iy,ix,iz)
                        d = dx*dx+dy*dy+dz*dz;
                        if d < bestD
                            bestD = d;
                            vFree = [ix iy iz];
                            ok = true;
                        end
                    end
                end
            end
        end
        if ok, return; end
    end
end

function Pvox = snapPathToVoxels(Pcont, obs)
    % Convert a continuous PF trajectory to a valid integer voxel path
    % safe for indexing (>=1) and not inside obstacles.
    if isempty(Pcont)
        Pvox = zeros(0,3);
        return;
    end

    P = round(Pcont);
    P(:,1) = max(1, min(size(obs,2), P(:,1)));
    P(:,2) = max(1, min(size(obs,1), P(:,2)));
    P(:,3) = max(1, min(size(obs,3), P(:,3)));

    % Drop any points that are inside obstacles
    keep = true(size(P,1),1);
    for i = 1:size(P,1)
        if obs(P(i,2), P(i,1), P(i,3))
            keep(i) = false;
        end
    end
    P = P(keep,:);
    if isempty(P)
        Pvox = zeros(0,3);
        return;
    end

    % Remove consecutive duplicates
    d = [true; any(diff(P,1,1)~=0,2)];
    Pvox = P(d,:);
end
