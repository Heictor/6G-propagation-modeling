%% Path Planning Statistical Comparison: A*, SW-A*, A*-PF
% Enhanced version with location-based organization and comprehensive analysis
clear; clc; close all;

fprintf('\n========================================\n');
fprintf('PATH PLANNING STATISTICAL ANALYSIS\n');
fprintf('========================================\n\n');

%% 1. Load Environment and Extract Metadata
dataDir = fullfile(sixgRepositoryPath('results'), "Data");
if isfile(fullfile(dataDir, "OSM_Debug_Data.mat"))
    load(fullfile(dataDir, "OSM_Debug_Data.mat"), 'ROI');
else
    error("ROI Data not found. Run SINR6G.m first.");
end

% Extract location name from ROI data (assuming it's stored or derive from folder)
% For this example, we'll try to extract from the filename or set manually
% You should set this based on your SINR6G.m configuration
locationName = "Tokyo";  % CHANGE THIS to match your simulation location
numberUEs = 4000;        % CHANGE THIS to match your simulation

% Create location-specific subdirectories
baseFilename = sprintf('%s_%d', locationName, numberUEs);
figsDir = fullfile(sixgRepositoryPath('results'), "Figures", locationName, sprintf('%d', numberUEs));
dataDir = fullfile(sixgRepositoryPath('results'), "Data", locationName, sprintf('%d', numberUEs));

if ~exist(figsDir, 'dir'), mkdir(figsDir); end
if ~exist(dataDir, 'dir'), mkdir(dataDir); end

fprintf('Output directory: %s\n', figsDir);
fprintf('Data directory: %s\n\n', dataDir);

%% 2. Simulation Parameters
numRuns = 30;  % Number of Monte Carlo runs
gridRes = 10;
droneSpeed = 15;  % m/s
batteryCapacity = 5000;  % mAh
energyPerMeter = 0.8;  % mAh/m

%% 3. Setup Parallel Computing
poolobj = gcp('nocreate');
if isempty(poolobj)
    fprintf('Starting parallel pool...\n');
    parpool('local', min(8, feature('numcores')));
    fprintf('✓ Parallel pool active\n');
else
    fprintf('✓ Using existing parallel pool (%d workers)\n', poolobj.NumWorkers);
end

%% 4. Define Environment
[latLim, lonLim] = bounds(ROI.AreaOfInterest);
latGrid = latLim(1):km2deg(gridRes/1000):latLim(2);
lonGrid = lonLim(1):km2deg(gridRes/1000):lonLim(2);
[LON, LAT] = meshgrid(lonGrid, latGrid);
[nrows, ncols] = size(LAT);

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

%% 5. Pre-generate Start/Goal Positions
metricNames = {'Processing Time (s)', 'Path Length (m)', 'Travel Time (s)', ...
               'Battery Usage (mAh)', 'Signal Risk', 'Path Smoothness', 'Obstacle Proximity'};
algorithmNames = {'A*', 'SW-A*', 'A*-PF'};

fprintf('Pre-generating %d start/goal pairs...\n', numRuns);
allStartPos = zeros(numRuns, 2);
allGoalPos = zeros(numRuns, 2);
for run = 1:numRuns
    allStartPos(run, :) = ROI.GenerateRandomDrops(1);
    allGoalPos(run, :) = ROI.GenerateRandomDrops(1);
end
fprintf('✓ Position generation complete\n\n');

%% 6. Parallel Monte Carlo Simulation
fprintf('Running %d Monte Carlo simulations...\n', numRuns);

metricsAStar = zeros(numRuns, 7);
metricsSWA = zeros(numRuns, 7);
metricsPF = zeros(numRuns, 7);

pathsAStar = cell(numRuns, 1);
pathsSWA = cell(numRuns, 1);
pathsPF = cell(numRuns, 1);

parfor run = 1:numRuns
    startPos = allStartPos(run, :);
    goalPos = allGoalPos(run, :);

    % Run A* (Classic)
    tic;
    [pathAStar, ~] = runAStarWithMetrics(obsMap, startPos, goalPos, LAT, LON, 'classic', [], SINR_Map);
    procTime1 = toc;
    pathsAStar{run} = pathAStar;

    % Run SW-A* (Signal-Weighted)
    tic;
    [pathSWA, ~] = runAStarWithMetrics(obsMap, startPos, goalPos, LAT, LON, 'signal', SINR_Map, SINR_Map);
    procTime2 = toc;
    pathsSWA{run} = pathSWA;

    % Run A*-PF (Potential Field)
    tic;
    [pathPF, ~] = runAStarWithMetrics(obsMap, startPos, goalPos, LAT, LON, 'potential', PF_Map, SINR_Map);
    procTime3 = toc;
    pathsPF{run} = pathPF;

    % Calculate ALL metrics in single assignment
    metricsAStar(run, :) = [procTime1, calculatePathMetrics(pathAStar, SINR_Map, obsMap, LAT, LON, droneSpeed, energyPerMeter)];
    metricsSWA(run, :) = [procTime2, calculatePathMetrics(pathSWA, SINR_Map, obsMap, LAT, LON, droneSpeed, energyPerMeter)];
    metricsPF(run, :) = [procTime3, calculatePathMetrics(pathPF, SINR_Map, obsMap, LAT, LON, droneSpeed, energyPerMeter)];
end

fprintf('\n✓ Monte Carlo simulation completed!\n\n');

%% 7. Statistical Analysis
fprintf('========================================\n');
fprintf('DESCRIPTIVE STATISTICS\n');
fprintf('========================================\n\n');

for i = 1:7
    fprintf('Metric: %s\n', metricNames{i});
    fprintf('%-10s | Mean ± Std | Median | Min | Max\n', 'Algorithm');
    fprintf('-----------------------------------------------------\n');
    
    for alg = 1:3
        if alg == 1, data = metricsAStar(:, i);
        elseif alg == 2, data = metricsSWA(:, i);
        else, data = metricsPF(:, i); end
        
        fprintf('%-10s | %.3f ± %.3f | %.3f | %.3f | %.3f\n', ...
                algorithmNames{alg}, mean(data), std(data), median(data), min(data), max(data));
    end
    fprintf('\n');
end

%% 8. Non-Parametric Statistical Tests
fprintf('========================================\n');
fprintf('NON-PARAMETRIC TESTS\n');
fprintf('========================================\n\n');

fprintf('--- Friedman Test (All Algorithms) ---\n');
for i = 1:7
    dataMatrix = [metricsAStar(:,i), metricsSWA(:,i), metricsPF(:,i)];
    [p, tbl, ~] = friedman(dataMatrix, 1, 'off');
    
    fprintf('%s:\n', metricNames{i});
    fprintf('  Chi-square = %.4f, p-value = %.4e', tbl{2,5}, p);
    if p < 0.05
        fprintf(' ***\n');
    elseif p < 0.1
        fprintf(' *\n');
    else
        fprintf(' (not significant)\n');
    end
end
fprintf('\n');

fprintf('--- Wilcoxon Signed-Rank Test (Pairwise) ---\n');
comparisons = {'A* vs SW-A*', 'A* vs A*-PF', 'SW-A* vs A*-PF'};
pairs = {[1,2], [1,3], [2,3]};

for i = 1:7
    fprintf('\n%s:\n', metricNames{i});
    for c = 1:3
        if pairs{c}(1) == 1, data1 = metricsAStar(:,i); label1 = 'A*';
        elseif pairs{c}(1) == 2, data1 = metricsSWA(:,i); label1 = 'SW-A*';
        else, data1 = metricsPF(:,i); label1 = 'A*-PF'; end
        
        if pairs{c}(2) == 1, data2 = metricsAStar(:,i); label2 = 'A*';
        elseif pairs{c}(2) == 2, data2 = metricsSWA(:,i); label2 = 'SW-A*';
        else, data2 = metricsPF(:,i); label2 = 'A*-PF'; end
        
        [p, ~, ~] = signrank(data1, data2);
        fprintf('  %s: p = %.4e', comparisons{c}, p);
        
        if p < 0.05
            if median(data1) < median(data2)
                fprintf(' *** (%s BETTER)\n', label1);
            else
                fprintf(' *** (%s BETTER)\n', label2);
            end
        else
            fprintf(' (no significant difference)\n');
        end
    end
end
fprintf('\n');

%% 9. Individual Figures Generation
fprintf('Generating individual visualization figures...\n');

% Box plots - Individual figures for each metric
for i = 1:7
    fig = figure('Color', 'w', 'Position', [100 100 600 500]);
    dataMatrix = [metricsAStar(:,i), metricsSWA(:,i), metricsPF(:,i)];
    boxplot(dataMatrix, 'Labels', algorithmNames, 'Colors', 'rbm');
    ylabel(metricNames{i}, 'FontSize', 12, 'FontWeight', 'bold');
    title(sprintf('%s Comparison', metricNames{i}), 'FontSize', 14, 'FontWeight', 'bold');
    grid on;
    set(gca, 'FontSize', 11);
    
    filename = sprintf('%s_BoxPlot_%d_%s.png', baseFilename, i, strrep(metricNames{i}, ' ', '_'));
    exportgraphics(fig, fullfile(figsDir, filename), 'Resolution', 300);
    close(fig);
end

% Violin plots - Individual figures for each metric
for i = 1:7
    fig = figure('Color', 'w', 'Position', [100 100 600 500]);
    dataAll = [metricsAStar(:,i); metricsSWA(:,i); metricsPF(:,i)];
    groupLabels = [repmat({'A*'}, numRuns, 1); repmat({'SW-A*'}, numRuns, 1); repmat({'A*-PF'}, numRuns, 1)];
    violinplot(dataAll, groupLabels, 'ViolinColor', [0.2 0.6 0.8]);
    ylabel(metricNames{i}, 'FontSize', 12, 'FontWeight', 'bold');
    title(sprintf('%s Distribution', metricNames{i}), 'FontSize', 14, 'FontWeight', 'bold');
    grid on;
    set(gca, 'FontSize', 11);
    
    filename = sprintf('%s_ViolinPlot_%d_%s.png', baseFilename, i, strrep(metricNames{i}, ' ', '_'));
    exportgraphics(fig, fullfile(figsDir, filename), 'Resolution', 300);
    close(fig);
end

% Radar chart
fig = figure('Color', 'w', 'Position', [150 150 800 800]);
meanMetricsNorm = zeros(3, 7);
for i = 1:7
    meanMetricsNorm(1, i) = mean(metricsAStar(:,i));
    meanMetricsNorm(2, i) = mean(metricsSWA(:,i));
    meanMetricsNorm(3, i) = mean(metricsPF(:,i));
end
for i = 1:7
    maxVal = max(meanMetricsNorm(:, i));
    minVal = min(meanMetricsNorm(:, i));
    if maxVal > minVal
        meanMetricsNorm(:, i) = (meanMetricsNorm(:, i) - minVal) / (maxVal - minVal);
    end
end
radarChart(meanMetricsNorm, metricNames, algorithmNames);
title('Multi-Criteria Performance Comparison (Radar Chart)', 'FontSize', 14, 'FontWeight', 'bold');
exportgraphics(fig, fullfile(figsDir, sprintf('%s_RadarChart.png', baseFilename)), 'Resolution', 300);
close(fig);

% Trade-off scatter plots - Individual figures
fig1 = figure('Color', 'w', 'Position', [200 200 700 600]);
hold on;
scatter(metricsAStar(:,2), metricsAStar(:,3), 100, 'r', 'filled', 'o', 'MarkerFaceAlpha', 0.6);
scatter(metricsSWA(:,2), metricsSWA(:,3), 100, 'b', 'filled', 's', 'MarkerFaceAlpha', 0.6);
scatter(metricsPF(:,2), metricsPF(:,3), 100, 'm', 'filled', '^', 'MarkerFaceAlpha', 0.6);
xlabel('Path Length (m)', 'FontSize', 12, 'FontWeight', 'bold');
ylabel('Travel Time (s)', 'FontSize', 12, 'FontWeight', 'bold');
title('Path Length vs Travel Time', 'FontSize', 14, 'FontWeight', 'bold');
legend(algorithmNames, 'Location', 'best', 'FontSize', 11);
grid on;
set(gca, 'FontSize', 11);
exportgraphics(fig1, fullfile(figsDir, sprintf('%s_TradeOff_Length_Time.png', baseFilename)), 'Resolution', 300);
close(fig1);

fig2 = figure('Color', 'w', 'Position', [200 200 700 600]);
hold on;
scatter(metricsAStar(:,4), metricsAStar(:,5), 100, 'r', 'filled', 'o', 'MarkerFaceAlpha', 0.6);
scatter(metricsSWA(:,4), metricsSWA(:,5), 100, 'b', 'filled', 's', 'MarkerFaceAlpha', 0.6);
scatter(metricsPF(:,4), metricsPF(:,5), 100, 'm', 'filled', '^', 'MarkerFaceAlpha', 0.6);
xlabel('Battery Usage (mAh)', 'FontSize', 12, 'FontWeight', 'bold');
ylabel('Signal Risk', 'FontSize', 12, 'FontWeight', 'bold');
title('Battery Usage vs Signal Risk', 'FontSize', 14, 'FontWeight', 'bold');
legend(algorithmNames, 'Location', 'best', 'FontSize', 11);
grid on;
set(gca, 'FontSize', 11);
exportgraphics(fig2, fullfile(figsDir, sprintf('%s_TradeOff_Battery_Risk.png', baseFilename)), 'Resolution', 300);
close(fig2);

% Performance ranking heatmap
fig = figure('Color', 'w', 'Position', [300 300 1000 700]);
rankings = zeros(3, 7);
for i = 1:7
    [~, idx] = sort([mean(metricsAStar(:,i)), mean(metricsSWA(:,i)), mean(metricsPF(:,i))]);
    rankings(idx(1), i) = 1;
    rankings(idx(2), i) = 2;
    rankings(idx(3), i) = 3;
end

imagesc(rankings);
colormap(flipud(hot));
colorbar('Ticks', [1, 2, 3], 'TickLabels', {'1st', '2nd', '3rd'});
xticks(1:7);
xticklabels(metricNames);
xtickangle(45);
yticks(1:3);
yticklabels(algorithmNames);
title('Algorithm Ranking by Metric (1st = Best)', 'FontSize', 14, 'FontWeight', 'bold');
set(gca, 'FontSize', 11);

for i = 1:3
    for j = 1:7
        text(j, i, sprintf('%d', rankings(i,j)), 'HorizontalAlignment', 'center', ...
             'Color', 'w', 'FontSize', 12, 'FontWeight', 'bold');
    end
end
exportgraphics(fig, fullfile(figsDir, sprintf('%s_Rankings.png', baseFilename)), 'Resolution', 300);
close(fig);

fprintf('✓ Individual figures saved\n\n');

%% 10. Path Visualization - Use Longest Distance Run
fprintf('Generating path visualizations (using longest distance run)...\n');

% Find the run with longest path for each algorithm
[~, longestAStar] = max(metricsAStar(:,2));
[~, longestSWA] = max(metricsSWA(:,2));
[~, longestPF] = max(metricsPF(:,2));

% Use the overall longest path
allLengths = [metricsAStar(:,2); metricsSWA(:,2); metricsPF(:,2)];
[~, maxIdx] = max(allLengths);
if maxIdx <= numRuns
    visualRunIdx = longestAStar;
    fprintf('  Using A* longest run: #%d (%.1fm)\n', visualRunIdx, metricsAStar(visualRunIdx,2));
elseif maxIdx <= 2*numRuns
    visualRunIdx = longestSWA;
    fprintf('  Using SW-A* longest run: #%d (%.1fm)\n', visualRunIdx, metricsSWA(visualRunIdx,2));
else
    visualRunIdx = longestPF;
    fprintf('  Using A*-PF longest run: #%d (%.1fm)\n', visualRunIdx, metricsPF(visualRunIdx,2));
end

% Static PNG with all three paths
fig = figure('Color', 'w', 'Position', [250 250 1200 600]);
t = tiledlayout(1, 3, 'Padding', 'compact');

ax1 = nexttile;
plotEnvironment(ax1, ROI, obsMap, LAT, LON, sprintf('Classic A* (%.1fm)', metricsAStar(visualRunIdx,2)));
plot(ax1, pathsAStar{visualRunIdx}(:,2), pathsAStar{visualRunIdx}(:,1), 'b-', 'LineWidth', 2.5);
plot(ax1, pathsAStar{visualRunIdx}(1,2), pathsAStar{visualRunIdx}(1,1), 'go', 'MarkerSize', 12, 'LineWidth', 2, 'MarkerFaceColor', 'g');
plot(ax1, pathsAStar{visualRunIdx}(end,2), pathsAStar{visualRunIdx}(end,1), 'ro', 'MarkerSize', 12, 'LineWidth', 2, 'MarkerFaceColor', 'r');

ax2 = nexttile;
plotEnvironment(ax2, ROI, SINR_Map, LAT, LON, sprintf('SW-A* (%.1fm)', metricsSWA(visualRunIdx,2)));
plot(ax2, pathsSWA{visualRunIdx}(:,2), pathsSWA{visualRunIdx}(:,1), 'w-', 'LineWidth', 2.5);
plot(ax2, pathsSWA{visualRunIdx}(1,2), pathsSWA{visualRunIdx}(1,1), 'go', 'MarkerSize', 12, 'LineWidth', 2, 'MarkerFaceColor', 'g');
plot(ax2, pathsSWA{visualRunIdx}(end,2), pathsSWA{visualRunIdx}(end,1), 'ro', 'MarkerSize', 12, 'LineWidth', 2, 'MarkerFaceColor', 'r');

ax3 = nexttile;
plotEnvironment(ax3, ROI, PF_Map_Vis, LAT, LON, sprintf('A*-PF (%.1fm)', metricsPF(visualRunIdx,2)));
plot(ax3, pathsPF{visualRunIdx}(:,2), pathsPF{visualRunIdx}(:,1), 'm-', 'LineWidth', 2.5);
plot(ax3, pathsPF{visualRunIdx}(1,2), pathsPF{visualRunIdx}(1,1), 'go', 'MarkerSize', 12, 'LineWidth', 2, 'MarkerFaceColor', 'g');
plot(ax3, pathsPF{visualRunIdx}(end,2), pathsPF{visualRunIdx}(end,1), 'ro', 'MarkerSize', 12, 'LineWidth', 2, 'MarkerFaceColor', 'r');

sgtitle('Sample Path Comparison (Longest Distance Run)', 'FontSize', 14, 'FontWeight', 'bold');
exportgraphics(fig, fullfile(figsDir, sprintf('%s_PathPlanning_Static.png', baseFilename)), 'Resolution', 600);
close(fig);

%% 11. Animated Path Visualization
fprintf('Generating animated path visualizations...\n');

% Classic A*
generateAnimatedPath(pathsAStar{visualRunIdx}, obsMap, LAT, LON, ROI, 'Classic A*', 'blue', ...
                     fullfile(figsDir, sprintf('%s_PathPlanning_AStar', baseFilename)));

% SW-A*
generateAnimatedPath(pathsSWA{visualRunIdx}, SINR_Map, LAT, LON, ROI, 'SW-A*', 'white', ...
                     fullfile(figsDir, sprintf('%s_PathPlanning_SWA', baseFilename)));

% A*-PF
generateAnimatedPath(pathsPF{visualRunIdx}, PF_Map_Vis, LAT, LON, ROI, 'A*-PF', 'magenta', ...
                     fullfile(figsDir, sprintf('%s_PathPlanning_PF', baseFilename)));

fprintf('✓ Animated visualizations complete\n\n');

%% 12. Save Results
results = struct();
results.metricsAStar = metricsAStar;
results.metricsSWA = metricsSWA;
results.metricsPF = metricsPF;
results.pathsAStar = pathsAStar;
results.pathsSWA = pathsSWA;
results.pathsPF = pathsPF;
results.metricNames = metricNames;
results.algorithmNames = algorithmNames;
results.numRuns = numRuns;
results.locationName = locationName;
results.numberUEs = numberUEs;

save(fullfile(dataDir, sprintf('%s_PathPlanning_StatisticalAnalysis.mat', baseFilename)), 'results');
fprintf('✓ Results saved to %s\n', fullfile(dataDir, sprintf('%s_PathPlanning_StatisticalAnalysis.mat', baseFilename)));

fprintf('\n========================================\n');
fprintf('ANALYSIS COMPLETE\n');
fprintf('========================================\n');
fprintf('Location: %s\n', locationName);
fprintf('Number of UEs: %d\n', numberUEs);
fprintf('Output directory: %s\n', figsDir);
fprintf('========================================\n');

%% ===== HELPER FUNCTIONS =====

function plotEnvironment(ax, ROI, dataMap, LAT, LON, plotTitle)
    hold(ax, 'on');
    imagesc(ax, LON(1,:), LAT(:,1), dataMap);
    axis(ax, 'xy', 'equal', 'tight');
    colormap(ax, 'hot');
    title(ax, plotTitle, 'FontSize', 12, 'FontWeight', 'bold');
    xlabel(ax, 'Longitude'); 
    ylabel(ax, 'Latitude');
end

function generateAnimatedPath(path, backgroundMap, LAT, LON, ROI, algorithmName, pathColor, baseFilename)
    % Generate MP4 and GIF animations
    % CRITICAL FIX: Convert baseFilename to char to ensure compatibility
    baseFilename = char(baseFilename);
    
    fig = figure('Color', 'w', 'Position', [100 100 800 800]);
    ax = axes(fig);
    
    % Setup environment
    hold(ax, 'on');
    imagesc(ax, LON(1,:), LAT(:,1), backgroundMap);
    axis(ax, 'xy', 'equal', 'tight');
    colormap(ax, 'hot');
    title(ax, algorithmName, 'FontSize', 14, 'FontWeight', 'bold');
    xlabel(ax, 'Longitude');
    ylabel(ax, 'Latitude');
    
    % Plot start and goal
    plot(ax, path(1,2), path(1,1), 'go', 'MarkerSize', 14, 'LineWidth', 2, 'MarkerFaceColor', 'g');
    plot(ax, path(end,2), path(end,1), 'ro', 'MarkerSize', 14, 'LineWidth', 2, 'MarkerFaceColor', 'r');
    
    % Initialize path line
    pathLine = plot(ax, path(1,2), path(1,1), '-', 'Color', pathColor, 'LineWidth', 2.5);
    drawnow;
    
    % Setup video writer
    videoFile = [baseFilename '.mp4'];
    v = VideoWriter(videoFile, 'MPEG-4');
    v.FrameRate = 10;
    v.Quality = 95;
    open(v);
    
    % Capture frames
    numFrames = size(path, 1);
    frames = cell(numFrames, 1);
    
    for i = 1:numFrames
        % Update path progressively
        set(pathLine, 'XData', path(1:i, 2), 'YData', path(1:i, 1));
        drawnow;
        
        % Capture frame
        frame = getframe(fig);
        frames{i} = frame;
        writeVideo(v, frame);
    end
    
    close(v);
    
    % Generate GIF
    gifFile = [baseFilename '.gif'];
    for i = 1:numFrames
        [A, map] = rgb2ind(frames{i}.cdata, 256);
        if i == 1
            imwrite(A, map, gifFile, 'gif', 'LoopCount', Inf, 'DelayTime', 0.1);
        else
            imwrite(A, map, gifFile, 'gif', 'WriteMode', 'append', 'DelayTime', 0.1);
        end
    end
    
    close(fig);
    fprintf('  ✓ %s animation saved (MP4 + GIF)\n', algorithmName);
end

function [path, nodesExpanded] = runAStarWithMetrics(obsMap, startPos, goalPos, LAT, LON, mode, extraMap, sinrMap)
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
    nodesExpanded = 0;
    
    while ~isempty(openSet)
        [~, idx] = min(fScore(sub2ind([nrows, ncols], openSet(:,1), openSet(:,2))));
        current = openSet(idx, :);
        nodesExpanded = nodesExpanded + 1;
        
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

function metrics = calculatePathMetrics(path, sinrMap, obsMap, LAT, LON, droneSpeed, energyPerMeter)
    if size(path, 1) < 2
        metrics = [0, 0, 0, 1, 0, 0];
        return;
    end
    
    pathLength = 0;
    for i = 1:size(path,1)-1
        dist = lldistkm(path(i,:), path(i+1,:)) * 1000;
        pathLength = pathLength + dist;
    end
    
    travelTime = pathLength / droneSpeed;
    batteryUsage = pathLength * energyPerMeter;
    
    signalRisk = 0;
    for i = 1:size(path,1)
        [~, col] = min(abs(LON(1,:) - path(i,2)));
        [~, row] = min(abs(LAT(:,1) - path(i,1)));
        if row >= 1 && row <= size(sinrMap,1) && col >= 1 && col <= size(sinrMap,2)
            sinr = sinrMap(row, col);
            if sinr < 10
                signalRisk = signalRisk + (10 - sinr) / 10;
            end
        end
    end
    signalRisk = signalRisk / size(path,1);
    
    smoothness = 0;
    if size(path,1) >= 3
        for i = 2:size(path,1)-1
            v1 = path(i,:) - path(i-1,:);
            v2 = path(i+1,:) - path(i,:);
            angle = acosd(dot(v1,v2) / (norm(v1)*norm(v2) + eps));
            smoothness = smoothness + abs(angle);
        end
    end
    
    distToObs = bwdist(obsMap);
    obstacleProx = 0;
    for i = 1:size(path,1)
        [~, col] = min(abs(LON(1,:) - path(i,2)));
        [~, row] = min(abs(LAT(:,1) - path(i,1)));
        if row >= 1 && row <= size(distToObs,1) && col >= 1 && col <= size(distToObs,2)
            obstacleProx = obstacleProx + distToObs(row, col);
        end
    end
    obstacleProx = obstacleProx / size(path,1);
    
    metrics = [pathLength, travelTime, batteryUsage, signalRisk, smoothness, obstacleProx];
end

function distance = lldistkm(latlon1, latlon2)
    R = 6371;
    lat1 = deg2rad(latlon1(1));
    lon1 = deg2rad(latlon1(2));
    lat2 = deg2rad(latlon2(1));
    lon2 = deg2rad(latlon2(2));
    
    dlat = lat2 - lat1;
    dlon = lon2 - lon1;
    
    a = sin(dlat/2)^2 + cos(lat1) * cos(lat2) * sin(dlon/2)^2;
    c = 2 * atan2(sqrt(a), sqrt(1-a));
    distance = R * c;
end

function radarChart(data, labels, legendLabels)
    numVars = size(data, 2);
    angles = linspace(0, 2*pi, numVars+1);
    
    clf;
    pax = polaraxes;
    hold(pax, 'on');
    colors = [1 0 0; 0 0 1; 1 0 1];
    
    for i = 1:size(data, 1)
        vals = [data(i, :), data(i, 1)];
        polarplot(pax, angles, vals, '-o', 'LineWidth', 2.5, ...
                  'MarkerSize', 8, 'Color', colors(i,:), ...
                  'MarkerFaceColor', colors(i,:));
    end
    
    pax.ThetaTick = rad2deg(angles(1:end-1));
    pax.ThetaTickLabel = labels;
    pax.RLim = [0, 1];
    legend(pax, legendLabels, 'Location', 'best', 'FontSize', 11);
    grid(pax, 'on');
end

function violinplot(data, groups, varargin)
    uniqueGroups = unique(groups, 'stable');
    numGroups = length(uniqueGroups);
    
    hold on;
    for i = 1:numGroups
        groupData = data(strcmp(groups, uniqueGroups{i}));
        
        [f, xi] = ksdensity(groupData);
        f = f / max(f) * 0.4;
        
        fill([i - f, i + flip(f)], [xi, flip(xi)], [0.2 0.6 0.8], ...
             'FaceAlpha', 0.6, 'EdgeColor', 'none');
        
        plot([i-0.4, i+0.4], [median(groupData), median(groupData)], ...
             'k-', 'LineWidth', 2);
        
        q25 = prctile(groupData, 25);
        q75 = prctile(groupData, 75);
        plot([i-0.2, i+0.2], [q25, q25], 'k-', 'LineWidth', 1);
        plot([i-0.2, i+0.2], [q75, q75], 'k-', 'LineWidth', 1);
    end
    
    xlim([0.5, numGroups + 0.5]);
    xticks(1:numGroups);
    xticklabels(uniqueGroups);
    grid on;
end