function plotSINR3D_geo(cityName, numberUEs, opts)
%PLOTSINR3D_GEO Geographic visual aids for the volumetric SINR dataset.
%
%   plotSINR3D_geo("Tokyo", 2000)
%
%   Loads Results/Data/<City>/<N>/SINR_3D_<City>_<N>.mat and produces:
%     (1) Per-height SINR slice maps on the real OSM basemap
%     (2) Animated height sweep (MP4 + GIF) on the basemap
%     (3) 3D volumetric scatter (lon/lat/height) with building ground layer
%
%   Requires on path: RegionOfInterest.m, process_osm_buildings.m and the
%   OSM files (same dependencies as runSINR3D.m).

if nargin < 3, opts = struct(); end
opts = setDefault(opts, 'resultsDir',    sixgRepositoryPath('results'));
opts = setDefault(opts, 'slicesToPlot',  []);    % [] = all K heights
opts = setDefault(opts, 'makeAnimation', true);
opts = setDefault(opts, 'make3DScatter', true);
opts = setDefault(opts, 'framesPerHeight', 8);   % animation dwell per height
opts = setDefault(opts, 'markerSize',    30);

cityName = string(cityName);

%% 1. Load dataset
dataDir = fullfile(opts.resultsDir, "Data", cityName, string(numberUEs));
figsDir = fullfile(opts.resultsDir, "Figures", cityName, string(numberUEs));
if ~exist(figsDir, 'dir'), mkdir(figsDir); end
matFile = fullfile(dataDir, sprintf('SINR_3D_%s_%d.mat', cityName, numberUEs));
S = load(matFile);
ueLocations = S.ueLocations;
heights_m   = S.heights_m;
SINR_dB     = S.SINR_dB;
K = numel(heights_m);
N = size(ueLocations, 1);

%% 2. Rebuild geographic context (same deterministic mapping as runSINR3D)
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

% Serving gNB + interferers (identical deterministic geometry as the engine)
gNBLatLon = [mean(latROILim) mean(lonROILim)];
interfBSTemplate = [41.884085,-87.637310; 41.885208,-87.625557; ...
                    41.877766,-87.635363; 41.877684,-87.625858];
origCenter = mean(interfBSTemplate);
origHeight = max(interfBSTemplate(:,1)) - min(interfBSTemplate(:,1));
origWidth  = max(interfBSTemplate(:,2)) - min(interfBSTemplate(:,2));
finalScale = min(abs(diff(latROILim))/origHeight, abs(diff(lonROILim))/origWidth) * 0.9;
interfBS   = (interfBSTemplate - origCenter) * finalScale + gNBLatLon;

% Common color scale across ALL heights (percentiles avoid outlier washout)
clims = [prctile(SINR_dB(:), 1), prctile(SINR_dB(:), 99)];

%% 3. Per-height SINR slice maps on the real basemap
slices = opts.slicesToPlot;
if isempty(slices), slices = 1:K; end
for k = slices(:)'
    % ROI.plotMap draws: OSM basemap + gray buildings + AOI + UEs colored
    % by SINR + serving gNB (red pentagram) + interferers (magenta)
    ROI.plotMap(true, ueLocations, SINR_dB(:,k), gNBLatLon, interfBS);
    fig = gcf;
    set(gca, 'CLim', clims);   % shared color scale -> slices are comparable
    title(sprintf('%s \x2014 SINR map at UE height %.1f m', cityName, heights_m(k)));
    outFile = fullfile(figsDir, sprintf('SINR3D_%s_Slice_h%03.0fm.png', cityName, heights_m(k)));
    exportgraphics(fig, outFile, 'Resolution', 300);
    savefig(fig, char(fullfile(figsDir, sprintf('SINR3D_%s_Slice_h%03.0fm.fig', cityName, heights_m(k)))));
    close(fig);
    fprintf('\x2713 Slice map saved: %s\n', outFile);
end

%% 4. Animated height sweep on the basemap (MP4 + GIF)
if opts.makeAnimation
    fig = figure('Color', 'w', 'Position', [100 100 850 750]);
    geobasemap('osm');                                   % custom basemap added by RegionOfInterest
    hold on;
    geoplot(ROI.buildings, FaceColor="#808080", FaceAlpha=1);
    geoplot(ROI.AreaOfInterest, FaceColor="m", FaceAlpha=0.1, EdgeColor="m");
    geoscatter(gNBLatLon(1), gNBLatLon(2), 16^2, "red", "filled", "pentagram");
    geoscatter(interfBS(:,1), interfBS(:,2), 16^2, "magenta", "filled", "pentagram");
    geolimits(latROILim, lonROILim);
    c = colorbar; c.Label.String = 'SINR (dB)';
    set(gca, 'CLim', clims);

    videoFile = char(fullfile(figsDir, sprintf('SINR3D_%s_HeightSweep.mp4', cityName)));
    gifFile   = char(fullfile(figsDir, sprintf('SINR3D_%s_HeightSweep.gif', cityName)));
    v = VideoWriter(videoFile, 'MPEG-4');
    v.FrameRate = 10; v.Quality = 95;
    open(v);

    hPts = [];
    frameIdx = 0;
    for k = 1:K
        if ~isempty(hPts), delete(hPts); end
        hPts = geoscatter(ueLocations(:,1), ueLocations(:,2), opts.markerSize, ...
                          SINR_dB(:,k), 'filled', 'MarkerFaceAlpha', 0.85);
        set(gca, 'CLim', clims);
        title(sprintf('%s \x2014 SINR at UE height %.1f m (%d/%d)', ...
              cityName, heights_m(k), k, K));
        drawnow;

        frame = getframe(fig);
        for f = 1:opts.framesPerHeight
            writeVideo(v, frame);
            frameIdx = frameIdx + 1;
            [A, map] = rgb2ind(frame.cdata, 256);
            if frameIdx == 1
                imwrite(A, map, gifFile, 'gif', 'LoopCount', Inf, 'DelayTime', 0.1);
            else
                imwrite(A, map, gifFile, 'gif', 'WriteMode', 'append', 'DelayTime', 0.1);
            end
        end
    end
    close(v);
    savefig(fig, char(fullfile(figsDir, sprintf('SINR3D_%s_HeightSweep_lastFrame.fig', cityName))));
    close(fig);
    fprintf('\x2713 Height-sweep animation saved (MP4 + GIF + .fig of last frame)\n');
end

%% 5. 3D volumetric scatter with extruded OSM buildings
if opts.make3DScatter
    fig = figure('Color', 'w', 'Position', [100 100 950 800]);
    hold on;

    % --- Extruded 3D buildings from OSM footprints + inferred heights ---
    % Clip footprints to the AOI (same criterion as RegionOfInterest ctor),
    % then raise each footprint to its Height (from process_osm_buildings:
    % explicit OSM height, or levels x 3 m, default 2 floors) and color it
    % by its inferred Material color.
    try
        clipped = geoclip(ROI.buildings.Shape, ROI.AreaOfInterest);
        idxAOI  = find(clipped.NumRegions > 0);
        tGeo = geotable2table(ROI.buildings(idxAOI, :), ["latV", "lonV"]);
        for i = 1:numel(idxAOI)
            bHeight = ROI.buildings.Height(idxAOI(i));
            if isnan(bHeight) || bHeight <= 0, bHeight = 6; end
            bColor = char(string(ROI.buildings.Color(idxAOI(i))));
            if isempty(bColor) || bColor(1) ~= '#', bColor = '#808080'; end
            latV = tGeo.latV{i};
            lonV = tGeo.lonV{i};
            % Footprints may contain several NaN-separated rings
            ringBreaks = [0; find(isnan(latV(:))); numel(latV) + 1];
            for r = 1:numel(ringBreaks) - 1
                seg = ringBreaks(r)+1 : ringBreaks(r+1)-1;
                if numel(seg) < 3, continue; end
                lo = lonV(seg); lo = lo(:).';
                la = latV(seg); la = la(:).';
                if lo(1) ~= lo(end) || la(1) ~= la(end)   % close the ring
                    lo = [lo lo(1)]; la = [la la(1)];
                end
                % Walls: one surf per ring (2xM grid, z = 0 -> Height)
                surf([lo; lo], [la; la], ...
                     [zeros(size(lo)); bHeight*ones(size(lo))], ...
                     'FaceColor', bColor, 'EdgeColor', 'none', 'FaceAlpha', 0.9);
                % Roof: flat patch at z = Height
                patch('XData', lo, 'YData', la, 'ZData', bHeight*ones(size(lo)), ...
                      'FaceColor', bColor, 'EdgeColor', 'none', 'FaceAlpha', 0.95);
            end
        end
    catch ME
        % Fallback: flat 10 m occupancy grid if vertex extraction fails
        warning('3D building extrusion failed (%s). Using flat ground layer.', ME.message);
        gridRes = 10;
        latGrid = latROILim(1):km2deg(gridRes/1000):latROILim(2);
        lonGrid = lonROILim(1):km2deg(gridRes/1000):lonROILim(2);
        [LON, LAT] = meshgrid(lonGrid, latGrid);
        obsMap = reshape(any(ROI.isIndoor(LAT(:), LON(:)), 1), size(LAT));
        scatter3(LON(obsMap), LAT(obsMap), zeros(nnz(obsMap), 1), 4, ...
                 [0.35 0.35 0.35], 'filled', 'MarkerFaceAlpha', 0.5);
    end

    % Volumetric SINR cloud: N x K samples
    lonAll = repmat(ueLocations(:,2), K, 1);
    latAll = repmat(ueLocations(:,1), K, 1);
    zAll   = repelem(heights_m(:), N);
    scatter3(lonAll, latAll, zAll, 14, SINR_dB(:), 'filled', 'MarkerFaceAlpha', 0.6);

    % Base stations
    plot3(gNBLatLon(2), gNBLatLon(1), 30, 'rp', 'MarkerSize', 18, 'MarkerFaceColor', 'r');
    plot3(interfBS(:,2), interfBS(:,1), 30*ones(size(interfBS,1),1), 'mp', ...
          'MarkerSize', 14, 'MarkerFaceColor', 'm');

    colormap(turbo);
    set(gca, 'CLim', clims);
    c = colorbar; c.Label.String = 'SINR (dB)';
    xlabel('Longitude'); ylabel('Latitude'); zlabel('UE height (m)');
    title(sprintf('%s \x2014 Volumetric SINR dataset (%d UEs \x00d7 %d heights)', ...
          cityName, N, K));
    grid on; view(45, 25);
    camlight('headlight'); lighting gouraud; material dull;

    outFile = fullfile(figsDir, sprintf('SINR3D_%s_Volumetric3D.png', cityName));
    exportgraphics(fig, outFile, 'Resolution', 300);
    savefig(fig, char(fullfile(figsDir, sprintf('SINR3D_%s_Volumetric3D.fig', cityName))));
    close(fig);
    fprintf('\x2713 3D volumetric scatter saved: %s (+ .fig)\n', outFile);
end
end

%% ----- Local helper -----
function opts = setDefault(opts, name, value)
    if ~isfield(opts, name) || isempty(opts.(name))
        opts.(name) = value;
    end
end
