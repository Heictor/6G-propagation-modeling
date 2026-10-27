%%%% FILE: open_saved_siteviewer_with_rays.m %%%%
close all; clear; clc

% (1) Locate the saved recipe (stable path)
viewerRecipeFile = fullfile(fullfile(sixgRepositoryPath('results'),'ViewerSessions','Tokyo','4000','siteviewer_recipe_1.5_1.5.mat'));

% (Optional) Video output
outVideoFile = fullfile(sixgRepositoryPath('results'),'ViewerSessions','Tokyo','1000','raytrace_replay.mp4');

S = load(viewerRecipeFile, "viewerRecipe");
R = S.viewerRecipe;

% (2) Recreate viewer from OSM (interactive)
viewer = siteviewer(Basemap=R.basemap, Buildings=sixgResolveSavedMap(R.osmFile));

% (3) Restore camera (best-effort; some releases only expose getters)
try
    if isprop(viewer,'CameraPosition'), viewer.CameraPosition = R.campos; end
    if isprop(viewer,'CameraHeight'),   viewer.CameraHeight   = R.camheight; end
    if isprop(viewer,'CameraHeading'),  viewer.CameraHeading  = R.heading; end
    if isprop(viewer,'CameraPitch'),    viewer.CameraPitch    = R.pitch; end
    if isprop(viewer,'CameraRoll'),     viewer.CameraRoll     = R.roll; end
catch ME
    warning('Could not restore camera: %s', ME.message);
end
drawnow;

% (4) Recreate tx/rx for subset and rerun raytrace only for subset
fc = R.fc;
lambda = physconst('LightSpeed')/fc;

txArraySize = [4 4];
rxArraySize = [2 2];

gNBLatLon = [mean(R.latROILim) mean(R.lonROILim)];
txHeight = 30;

PtxdBm = 40;
PtxW = db2pow(PtxdBm - 30);

txArray = phased.URA(Size=txArraySize, ElementSpacing=0.5*lambda);
tx = txsite(Latitude=gNBLatLon(1), Longitude=gNBLatLon(2), ...
    TransmitterPower=PtxW, TransmitterFrequency=fc, ...
    Antenna=txArray, AntennaAngle=[90; 0], AntennaHeight=txHeight);

% Show gNB (and keep Site Viewer interactive)
try
    show(tx);
catch
end

drawnow;

idx = R.raySubsetIdx(:);
subsetLoc = R.ueLocations(idx, :);

% rxsite expects row vectors for Latitude/Longitude/AntennaHeight
ueHeights = 30 * ones(1, size(subsetLoc,1));

rx = rxsite(Latitude=subsetLoc(:,1).', Longitude=subsetLoc(:,2).', ...
    AntennaAngle=[0; 0], AntennaHeight=ueHeights);
for k = 1:numel(rx)
    rx(k).Antenna = phased.URA(Size=rxArraySize, ElementSpacing=0.5*lambda);
end

pm = propagationModel('raytracing', MaxNumReflections=3, MaxNumDiffractions=1);
raysSubset = raytrace(tx, rx, pm);

% (5) Dynamic drawing + video
v = VideoWriter(outVideoFile, 'MPEG-4');
v.FrameRate = 10;
v.Quality = 95;
open(v);

% Site Viewer often records blank frames with getframe(gcf).
% We capture from the Site Viewer figure when available, and fall back to
% exportgraphics->imread when getframe is blank.
fig = [];
try
    if isprop(viewer,'Figure') && ~isempty(viewer.Figure)
        fig = viewer.Figure;
    end
catch
end
if isempty(fig)
    fig = gcf;
end

clearMap(viewer);
for i = 1:numel(raysSubset)
    if ~isempty(raysSubset{i})
        plot(raysSubset{i}, 'Map', viewer);
        drawnow;

        for f = 1:3
            fr = getframe(fig);
            if isempty(fr.cdata)
                tmpPng = [tempname '.png'];
                exportgraphics(fig, tmpPng, 'Resolution', 150);
                im = imread(tmpPng);
                delete(tmpPng);
                writeVideo(v, im);
            else
                writeVideo(v, fr);
            end
        end
    end
end

for f = 1:v.FrameRate
    fr = getframe(fig);
    if isempty(fr.cdata)
        tmpPng = [tempname '.png'];
        exportgraphics(fig, tmpPng, 'Resolution', 150);
        im = imread(tmpPng);
        delete(tmpPng);
        writeVideo(v, im);
    else
        writeVideo(v, fr);
    end
end

close(v);
fprintf('✓ Replay saved: %s\n', outVideoFile);