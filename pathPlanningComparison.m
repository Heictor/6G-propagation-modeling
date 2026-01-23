%% Path Planning Comparison: A*, SW-A*, A*-PF
% Complete script with animation and helper functions
clear; clc; close all;

rngState = rng;
fprintf('\n------------------------------------------------\n');
fprintf('Current Random Seed: %d\n', rngState.Seed);
fprintf('------------------------------------------------\n\n');

%% 1. Load Environment
dataDir = fullfile("Results", "Data");
if isfile(fullfile(dataDir, "OSM_Debug_Data.mat"))
    load(fullfile(dataDir, "OSM_Debug_Data.mat"), 'ROI');
else
    error("ROI Data not found. Run SINR6G.m first.");
end

%% 2. Define Mission
gridRes = 10;
[latLim, lonLim] = bounds(ROI.AreaOfInterest);
latGrid = latLim(1):km2deg(gridRes/1000):latLim(2);
lonGrid = lonLim(1):km2deg(gridRes/1000):lonLim(2);
[LON, LAT] = meshgrid(lonGrid, latGrid);
[nrows, ncols] = size(LAT);

startPos = [35.6921 139.7312];%ROI.GenerateRandomDrops(1);
goalPos = [35.684  139.7512];%ROI.GenerateRandomDrops(1);

buildingChecks = ROI.isIndoor(LAT(:), LON(:));
obsMap = reshape(any(buildingChecks, 1), nrows, ncols);

gNBPos = [mean(latLim), mean(lonLim)];
distMap = sqrt((LAT - gNBPos(1)).^2 + (LON - gNBPos(2)).^2);
SINR_Map = 100 ./ (distMap * 1e4 + 1) + 5 * randn(nrows, ncols);
SINR_Map(obsMap) = -100;

distToObs = bwdist(obsMap);
PF_Map = exp(-0.02 * distToObs);
PF_Map_Vis = sqrt(distToObs) / max(sqrt(distToObs(:)));
PF_Map_Vis(obsMap) = 0;

%% 3. Run Algorithms
fprintf("Running path planning algorithms...\n");
pathAStar = runAStar(obsMap, startPos, goalPos, LAT, LON, 'classic', []);
pathSWA = runAStar(obsMap, startPos, goalPos, LAT, LON, 'signal', SINR_Map);
pathPF = runAStar(obsMap, startPos, goalPos, LAT, LON, 'potential', PF_Map);

%% 4. Visualize
fig = figure('Color', 'w', 'Position', [100 100 1200 600]);
t = tiledlayout(1, 3, 'Padding', 'compact');
title(t, "Path Planning: Classic A* vs SW-A* vs A*-PF");

ax1 = nexttile;
plotEnvironment(ax1, ROI, obsMap, LAT, LON, "Classic A*");
%plot(ax1, pathAStar(:,2), pathAStar(:,1), 'b-', 'LineWidth', 2);
plot(ax1, startPos(2), startPos(1), 'go', 'MarkerSize', 10, 'LineWidth', 2);
plot(ax1, goalPos(2), goalPos(1), 'ro', 'MarkerSize', 10, 'LineWidth', 2);

ax2 = nexttile;
plotEnvironment(ax2, ROI, SINR_Map, LAT, LON, "SW-A*");
%plot(ax2, pathSWA(:,2), pathSWA(:,1), 'w-', 'LineWidth', 2);
plot(ax2, startPos(2), startPos(1), 'go', 'MarkerSize', 10, 'LineWidth', 2);
plot(ax2, goalPos(2), goalPos(1), 'ro', 'MarkerSize', 10, 'LineWidth', 2);

ax3 = nexttile;
plotEnvironment(ax3, ROI, PF_Map_Vis, LAT, LON, "A*-PF");
%plot(ax3, pathPF(:,2), pathPF(:,1), 'm-', 'LineWidth', 2);
plot(ax3, startPos(2), startPos(1), 'go', 'MarkerSize', 10, 'LineWidth', 2);
plot(ax3, goalPos(2), goalPos(1), 'ro', 'MarkerSize', 10, 'LineWidth', 2);

figsDir = fullfile("Results", "Figures");
if ~exist(figsDir, 'dir'), mkdir(figsDir); end

%% 5. Create Animated Visualization
maxLen = max([size(pathAStar,1), size(pathSWA,1), size(pathPF,1)]);

% MP4 Export
vidFile = fullfile(figsDir, "PathPlanning_Animation.mp4");
vidObj = VideoWriter(vidFile, 'MPEG-4');
vidObj.FrameRate = 10;
vidObj.Quality = 95;
open(vidObj);

hold(ax1, 'on'); hPath1 = plot(ax1, NaN, NaN, 'b-', 'LineWidth', 2);
hold(ax2, 'on'); hPath2 = plot(ax2, NaN, NaN, 'w-', 'LineWidth', 2);
hold(ax3, 'on'); hPath3 = plot(ax3, NaN, NaN, 'm-', 'LineWidth', 2);

fprintf("Creating MP4 animation...\n");
for k = 1:maxLen
    idx1 = min(k, size(pathAStar,1));
    idx2 = min(k, size(pathSWA,1));
    idx3 = min(k, size(pathPF,1));
    
    set(hPath1, 'XData', pathAStar(1:idx1,2), 'YData', pathAStar(1:idx1,1));
    set(hPath2, 'XData', pathSWA(1:idx2,2), 'YData', pathSWA(1:idx2,1));
    set(hPath3, 'XData', pathPF(1:idx3,2), 'YData', pathPF(1:idx3,1));
    
    drawnow;
    frame = getframe(fig);
    writeVideo(vidObj, frame);
end
close(vidObj);
fprintf("MP4 saved!\n");

% GIF Export
gifFile = fullfile(figsDir, "PathPlanning_Animation.gif");
fprintf("Creating GIF animation...\n");
for k = 1:maxLen
    idx1 = min(k, size(pathAStar,1));
    idx2 = min(k, size(pathSWA,1));
    idx3 = min(k, size(pathPF,1));
    
    set(hPath1, 'XData', pathAStar(1:idx1,2), 'YData', pathAStar(1:idx1,1));
    set(hPath2, 'XData', pathSWA(1:idx2,2), 'YData', pathSWA(1:idx2,1));
    set(hPath3, 'XData', pathPF(1:idx3,2), 'YData', pathPF(1:idx3,1));
    
    drawnow;
    frame = getframe(fig);
    im = frame2im(frame);
    [imind, cm] = rgb2ind(im, 256);
    
    if k == 1
        imwrite(imind, cm, gifFile, 'gif', 'Loopcount', inf, 'DelayTime', 0.1);
    else
        imwrite(imind, cm, gifFile, 'gif', 'WriteMode', 'append', 'DelayTime', 0.1);
    end
end
fprintf("GIF saved!\n");
% Save final frame as PNG
exportgraphics(fig, fullfile(figsDir, "PathPlanning.png"), 'Resolution', 600);
fprintf("Static PNG saved!\n");
fprintf("Done!\n");

%% Helper Functions
function plotEnvironment(ax, ROI, dataMap, LAT, LON, plotTitle)
    hold(ax, 'on');
    imagesc(ax, LON(1,:), LAT(:,1), dataMap);
    axis(ax, 'xy', 'equal', 'tight');
    colormap(ax, 'hot');
    title(ax, plotTitle);
    xlabel(ax, 'Longitude'); ylabel(ax, 'Latitude');
end

function path = runAStar(obsMap, startPos, goalPos, LAT, LON, mode, extraMap)
    [nrows, ncols] = size(obsMap);
    [~, startCol] = min(abs(LON(1,:) - startPos(2)));
    [~, startRow] = min(abs(LAT(:,1) - startPos(1)));
    [~, goalCol] = min(abs(LON(1,:) - goalPos(2)));
    [~, goalRow] = min(abs(LAT(:,1) - goalPos(1)));
    
    openSet = [startRow, startCol];
    closedSet = false(nrows, ncols);
    gScore = inf(nrows, ncols); gScore(startRow, startCol) = 0;
    fScore = inf(nrows, ncols);
    fScore(startRow, startCol) = norm([startRow, startCol] - [goalRow, goalCol]);
    cameFrom = cell(nrows, ncols);
    
    while ~isempty(openSet)
        [~, idx] = min(fScore(sub2ind([nrows, ncols], openSet(:,1), openSet(:,2))));
        current = openSet(idx, :);
        
        if isequal(current, [goalRow, goalCol])
            path = reconstructPath(cameFrom, current, LAT, LON);
            return;
        end
        
        openSet(idx, :) = [];
        closedSet(current(1), current(2)) = true;
        
        for dr = -1:1
            for dc = -1:1
                if dr == 0 && dc == 0, continue; end
                neighbor = current + [dr, dc];
                if neighbor(1) < 1 || neighbor(1) > nrows || neighbor(2) < 1 || neighbor(2) > ncols
                    continue;
                end
                if obsMap(neighbor(1), neighbor(2)) || closedSet(neighbor(1), neighbor(2))
                    continue;
                end
                
                moveCost = sqrt(dr^2 + dc^2);
                if strcmp(mode, 'signal')
                    sinrPenalty = max(0, 20 - extraMap(neighbor(1), neighbor(2))) / 20;
                    moveCost = moveCost * (1 + 5 * sinrPenalty);
                elseif strcmp(mode, 'potential')
                    moveCost = moveCost * (1 + 10 * extraMap(neighbor(1), neighbor(2)));
                end
                
                tentative_gScore = gScore(current(1), current(2)) + moveCost;
                if tentative_gScore < gScore(neighbor(1), neighbor(2))
                    cameFrom{neighbor(1), neighbor(2)} = current;
                    gScore(neighbor(1), neighbor(2)) = tentative_gScore;
                    fScore(neighbor(1), neighbor(2)) = tentative_gScore + norm(neighbor - [goalRow, goalCol]);
                    if ~any(ismember(openSet, neighbor, 'rows'))
                        openSet = [openSet; neighbor];
                    end
                end
            end
        end
    end
    path = [startPos; goalPos];
end

function path = reconstructPath(cameFrom, current, LAT, LON)
    path = [LAT(current(1), current(2)), LON(current(1), current(2))];
    while ~isempty(cameFrom{current(1), current(2)})
        current = cameFrom{current(1), current(2)};
        path = [LAT(current(1), current(2)), LON(current(1), current(2)); path];
    end
end