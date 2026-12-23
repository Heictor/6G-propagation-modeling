%% njr_uavcost_figures.m
% Standardized scenario, SINR-slice and volumetric-field figures for the
% network-side-cost manuscript (Vehicular Communications, Elsevier CAS).
%
% Inputs on the workstation:
%   work\uavcost\fig_inputs\Dataset\6G\Results\Data\<City>\2000\
%       SINR_3D_<City>_2000_volumeField.mat   (xVec, yVec, zRefined, volField)
%   work\deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases\<City>_B0_Rooftop_05dB.mat
%       caseData.obstacleMask, caseData.spacing_m
%   OSM Carto tiles cached in work\uavcost\osm_cache
%
% Outputs: work\uavcost\fig_scen
%   Fig1_Scenarios_2D.png       plan-view building footprints on OSM Carto
%   Fig2_Scenarios_3D.png       3-D building geometry on an OSM Carto floor
%   Fig3_SINR_Slice_30m.png     SINR slice at ~30 m on OSM Carto
%   Fig4_SINR_VolumeField.png   3-D SINR shells (5, 10, 15 dB) over buildings

thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
if isempty(getenv('NJR_SELF_UPDATED')) && exist(fullfile(repoRoot, '.git'), 'dir') == 7
    try
        before = fileread(thisFile);
        [st, msg] = system(sprintf('git -C "%s" pull --ff-only', repoRoot));
        fprintf('--- git pull (exit %d) ---\n%s\n', st, msg);
        after = fileread(thisFile);
        if ~strcmp(before, after)
            fprintf('--- script changed on disk, re-running ---\n');
            setenv('NJR_SELF_UPDATED', '1');
            run(thisFile);
            return
        end
    catch ME
        fprintf('--- self-update skipped: %s ---\n', ME.message);
    end
end

t0 = tic;
fprintf('=== njr_uavcost_figures_600 ===\n');
work = 'C:\Users\Heictor\.notion-job-runner\work';
inRoot = fullfile(work, 'uavcost', 'fig_inputs', 'Dataset', '6G', 'Results', 'Data');
casesDir = fullfile(work, 'deposits', 'KBS_Cases_v1.0.0', 'Dataset', 'KBS', 'Cases');
figDir = fullfile(work, 'uavcost', 'fig_scen');
if ~isfolder(figDir), mkdir(figDir); end
tileDir = fullfile(work, 'uavcost', 'osm_cache');
if ~isfolder(tileDir), mkdir(tileDir); end

cities = {'Chicago', 'SaoPaulo', 'Tokyo'};
labels = {'Chicago', 'São Paulo', 'Tokyo'};
roiLat = {[41.8781 41.8845], [-23.569061 -23.560555], [35.68280 35.69460]};
roiLon = {[-87.6354 -87.6279], [-46.657155 -46.647595], [139.72856 139.75384]};
letters = 'abc';
attrib = '© OpenStreetMap contributors (OSM Carto)';
exag = 3;   % vertical exaggeration for the 3-D views

% Interfering base-station template (same deterministic geometry as engine)
interfTemplate = [41.884085, -87.637310; 41.885208, -87.625557; ...
                  41.877766, -87.635363; 41.877684, -87.625858];

D = cell(1, 3);
for ci = 1:3
    city = cities{ci};
    latLim = roiLat{ci}; lonLim = roiLon{ci};
    latC = mean(latLim); lonC = mean(lonLim);
    kx = 111320 * cosd(latC); ky = 111320;

    V = load(fullfile(inRoot, city, '2000', sprintf('SINR_3D_%s_2000_volumeField.mat', city)));
    xVec = double(V.xVec(:)).'; yVec = double(V.yVec(:)).'; zRef = double(V.zRefined(:)).';
    vol = double(V.volField);

    C = load(fullfile(casesDir, sprintf('%s_B0_Rooftop_05dB.mat', city)), 'caseData');
    cd0 = C.caseData;
    if isfield(cd0, 'obstacleMask'), ob = logical(cd0.obstacleMask); else, ob = logical(cd0.obs); end
    if isfield(cd0, 'spacing_m'), sp = double(cd0.spacing_m(:)).'; else, sp = double(cd0.spacing(:)).'; end
    sp = sp(1:3);
    fprintf('%s: vol %s  obstacleMask %s  spacing %s  zRef %g..%g\n', city, mat2str(size(vol)), ...
        mat2str(size(ob)), mat2str(sp), min(zRef), max(zRef));

    if size(ob, 1) == numel(yVec) && size(ob, 2) == numel(xVec)
        xo = xVec; yo = yVec;
    else
        xo = ((1:size(ob, 2)) - 1) * sp(1) - (size(ob, 2) - 1) * sp(1) / 2 + mean(xVec);
        yo = ((1:size(ob, 1)) - 1) * sp(2) - (size(ob, 1) - 1) * sp(2) / 2 + mean(yVec);
        fprintf('  note: obstacle grid differs from volume grid; recentred on volume-grid mean\n');
    end
    zo = ((1:size(ob, 3)) - 1) * sp(3) + sp(3) / 2;

    [bM, bx, by, bmiss] = fetchCarto(latC, lonC, [min(xVec) max(xVec)], [min(yVec) max(yVec)], 19, tileDir);
    fprintf('  basemap %d x %d px, missing tiles %d\n', size(bM, 2), size(bM, 1), bmiss);

    origCenter = mean(interfTemplate, 1);
    origHeight = max(interfTemplate(:, 1)) - min(interfTemplate(:, 1));
    origWidth  = max(interfTemplate(:, 2)) - min(interfTemplate(:, 2));
    finalScale = min(abs(diff(latLim)) / origHeight, abs(diff(lonLim)) / origWidth) * 0.9;
    ib = (interfTemplate - origCenter) * finalScale + [latC lonC];
    ibx = (ib(:, 2) - lonC) * kx;
    iby = (ib(:, 1) - latC) * ky;

    D{ci} = struct('city', city, 'label', labels{ci}, 'x', xVec, 'y', yVec, 'z', zRef, ...
        'vol', vol, 'xo', xo, 'yo', yo, 'zo', zo, 'sp', sp, 'ob', ob, 'fp', any(ob, 3), ...
        'bm', struct('M', bM, 'x', bx, 'y', by), ...
        'xlim', [min(xVec) max(xVec)], 'ylim', [min(yVec) max(yVec)], ...
        'ibx', ibx, 'iby', iby);
end

%% ---------------- Figure 1: plan-view scenarios on OSM Carto ----------------
fig1 = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 7.2 3.05]);
tlo1 = tiledlayout(fig1, 2, 1, 'TileSpacing', 'none', 'Padding', 'compact');
tl1 = tiledlayout(tlo1, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
for ci = 1:3
    d = D{ci}; ax = nexttile(tl1, ci); hold(ax, 'on');
    drawBase(ax, d.bm, d.xlim, d.ylim);
    contourf(ax, d.xo, d.yo, double(d.fp), [0.5 0.5], 'FaceColor', [0.34 0.31 0.39], ...
        'FaceAlpha', 0.58, 'LineColor', [0.16 0.16 0.18], 'LineWidth', 0.25);
    drawScaleBar(ax, d.xlim, d.ylim);
    title(ax, sprintf('(%s) %s', letters(ci), d.label), 'FontWeight', 'normal', 'FontSize', 9, ...
        'Interpreter', 'none');
    xlabel(ax, 'East (m)', 'FontSize', 8);
    if ci == 1, ylabel(ax, 'North (m)', 'FontSize', 8); else, set(ax, 'YTickLabel', []); end
    set(ax, 'FontName', 'Arial', 'FontSize', 7.5, 'TickDir', 'out', 'Box', 'on');
end
axf = nexttile(tlo1, 2); axis(axf, 'off');
text(axf, 0.5, 0.5, attrib, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
    'FontName', 'Arial', 'FontSize', 6.5, 'Interpreter', 'none', 'Color', [0.30 0.30 0.30]);
exportgraphics(fig1, fullfile(figDir, 'Fig1_Scenarios_2D.png'), 'Resolution', 600);
info = imfinfo(fullfile(figDir, 'Fig1_Scenarios_2D.png')); fprintf('verified Fig1_Scenarios_2D.png %dx%d px, %d bytes\n', info.Width, info.Height, info.FileSize);
close(fig1);
fprintf('saved Fig1_Scenarios_2D.png (%.1f s)\n', toc(t0));

%% ---------------- Figure 2: 3-D building geometry on OSM Carto floor -------
fig2 = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 7.2 3.5]);
tlo2 = tiledlayout(fig2, 2, 1, 'TileSpacing', 'none', 'Padding', 'compact');
tl2 = tiledlayout(tlo2, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
for ci = 1:3
    d = D{ci}; ax = nexttile(tl2, ci); hold(ax, 'on');
    drawFloor(ax, d.bm);
    [F, Vv] = buildingSurface(d.ob, d.xo, d.yo, d.zo, d.sp);
    Vv(:, 3) = Vv(:, 3) * exag;
    patch(ax, 'Faces', F, 'Vertices', Vv, 'FaceColor', [0.42 0.42 0.48], 'FaceAlpha', 0.88, ...
        'EdgeColor', [0.18 0.18 0.20], 'LineWidth', 0.05, 'HandleVisibility', 'off');
    title(ax, sprintf('(%s) %s', letters(ci), d.label), 'FontWeight', 'normal', 'FontSize', 9, ...
        'Interpreter', 'none');
    xlabel(ax, 'East (m)', 'FontSize', 7.5); ylabel(ax, 'North (m)', 'FontSize', 7.5);
    if ci == 1, zlabel(ax, 'Height (m)', 'FontSize', 7.5); else, set(ax, 'ZTickLabel', []); end
    set3Daxes(ax, d, exag);
end
axf = nexttile(tlo2, 2); axis(axf, 'off');
text(axf, 0.5, 0.5, attrib, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
    'FontName', 'Arial', 'FontSize', 6.5, 'Interpreter', 'none', 'Color', [0.30 0.30 0.30]);
exportgraphics(fig2, fullfile(figDir, 'Fig2_Scenarios_3D.png'), 'Resolution', 600);
info = imfinfo(fullfile(figDir, 'Fig2_Scenarios_3D.png')); fprintf('verified Fig2_Scenarios_3D.png %dx%d px, %d bytes\n', info.Width, info.Height, info.FileSize);
close(fig2);
fprintf('saved Fig2_Scenarios_3D.png (%.1f s)\n', toc(t0));

%% ---------------- Figure 3: SINR slice at ~30 m ---------------------------
zTarget = 30;
kslice = zeros(1, 3);
for ci = 1:3
    [~, k] = min(abs(D{ci}.z - zTarget));
    kslice(ci) = k;
end
allv = [];
for ci = 1:3
    S = D{ci}.vol(:, :, kslice(ci));
    allv = [allv; S(isfinite(S))]; %#ok<AGROW>
end
fprintf('slice heights: %s m; pooled p1 %.2f p50 %.2f p99 %.2f dB\n', ...
    mat2str(cellfun(@(d, k) d.z(k), D, num2cell(kslice)), 4), prctile(allv, 1), ...
    prctile(allv, 50), prctile(allv, 99));
clim = [-15 25];

fig3 = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 7.6 3.15]);
tlo3 = tiledlayout(fig3, 2, 1, 'TileSpacing', 'none', 'Padding', 'compact');
tl3 = tiledlayout(tlo3, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
cmap = parula(256);
axLast = [];
for ci = 1:3
    d = D{ci}; ax = nexttile(tl3, ci); hold(ax, 'on');
    drawBase(ax, d.bm, d.xlim, d.ylim);
    contourf(ax, d.xo, d.yo, double(d.fp), [0.5 0.5], 'FaceColor', [0.56 0.56 0.60], ...
        'FaceAlpha', 0.55, 'LineColor', 'none');
    S = d.vol(:, :, kslice(ci));
    S(~isfinite(S)) = NaN;
    hS = imagesc(ax, d.x, d.y, S);
    set(hS, 'AlphaData', double(isfinite(S)) * 0.66);
    contour(ax, d.xo, d.yo, double(d.fp), [0.5 0.5], 'LineColor', [0.15 0.15 0.15], 'LineWidth', 0.2);
    plot(ax, 0, 0, 'p', 'MarkerSize', 9, 'MarkerFaceColor', [1 0.1 0.1], ...
        'MarkerEdgeColor', 'k', 'LineWidth', 0.4, 'LineStyle', 'none', 'HandleVisibility', 'off');
    plot(ax, d.ibx, d.iby, 'p', 'MarkerSize', 7, 'MarkerFaceColor', [1 0 1], ...
        'MarkerEdgeColor', 'k', 'LineWidth', 0.4, 'LineStyle', 'none', 'HandleVisibility', 'off');
    set(ax, 'CLim', clim);
    colormap(ax, cmap);
    if ci == 1
        hb1 = plot(ax, NaN, NaN, 'p', 'MarkerSize', 8, 'MarkerFaceColor', [1 0.1 0.1], ...
            'MarkerEdgeColor', 'k', 'LineStyle', 'none');
        hb2 = plot(ax, NaN, NaN, 'p', 'MarkerSize', 7, 'MarkerFaceColor', [1 0 1], ...
            'MarkerEdgeColor', 'k', 'LineStyle', 'none');
        lg = legend(ax, [hb1 hb2], {'Serving BS', 'Interfering BS'}, 'Orientation', 'horizontal', ...
            'FontSize', 7, 'Box', 'off');
        lg.Layout.Tile = 'south';
    end
    drawScaleBar(ax, d.xlim, d.ylim);
    title(ax, sprintf('(%s) %s', letters(ci), d.label), 'FontWeight', 'normal', 'FontSize', 9, ...
        'Interpreter', 'none');
    xlabel(ax, 'East (m)', 'FontSize', 8);
    if ci == 1, ylabel(ax, 'North (m)', 'FontSize', 8); else, set(ax, 'YTickLabel', []); end
    set(ax, 'FontName', 'Arial', 'FontSize', 7.5, 'TickDir', 'out', 'Box', 'on');
    axLast = ax;
end
axf = nexttile(tlo3, 2); axis(axf, 'off');
text(axf, 0.5, 0.5, attrib, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
    'FontName', 'Arial', 'FontSize', 6.5, 'Interpreter', 'none', 'Color', [0.30 0.30 0.30]);
cb = colorbar(axLast);
cb.Layout.Tile = 'east';
cb.Label.String = 'SINR (dB)';
cb.FontName = 'Arial'; cb.FontSize = 7.5;
exportgraphics(fig3, fullfile(figDir, 'Fig3_SINR_Slice_30m.png'), 'Resolution', 600);
info = imfinfo(fullfile(figDir, 'Fig3_SINR_Slice_30m.png')); fprintf('verified Fig3_SINR_Slice_30m.png %dx%d px, %d bytes\n', info.Width, info.Height, info.FileSize);
close(fig3);
fprintf('saved Fig3_SINR_Slice_30m.png (%.1f s)\n', toc(t0));

%% ---------------- Figure 4: 3-D SINR volume shells ------------------------
lev = [5 10 15];
shellCols = {[0.00 0.62 0.58], [0.96 0.62 0.06], [0.66 0.09 0.22]};
shellAlpha = [0.22 0.28 0.34];

fig4 = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 7.2 3.65]);
tlo4 = tiledlayout(fig4, 2, 1, 'TileSpacing', 'none', 'Padding', 'compact');
tl4 = tiledlayout(tlo4, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
for ci = 1:3
    d = D{ci}; ax = nexttile(tl4, ci); hold(ax, 'on');
    drawFloor(ax, d.bm);
    [F, Vv] = buildingSurface(d.ob, d.xo, d.yo, d.zo, d.sp);
    Vv(:, 3) = Vv(:, 3) * exag;
    patch(ax, 'Faces', F, 'Vertices', Vv, 'FaceColor', [0.45 0.45 0.50], 'FaceAlpha', 0.86, ...
        'EdgeColor', [0.18 0.18 0.20], 'LineWidth', 0.04, 'HandleVisibility', 'off');
    volp = d.vol; volp(~isfinite(volp)) = -100;
    hs = gobjects(1, 3);
    for q = 1:3
        fv = isosurface(d.x, d.y, d.z * exag, volp, lev(q));
        if isempty(fv.vertices)
            hs(q) = plot3(ax, NaN, NaN, NaN);
        else
            hs(q) = patch(ax, 'Faces', fv.faces, 'Vertices', fv.vertices, 'FaceColor', shellCols{q}, ...
                'FaceAlpha', shellAlpha(q), 'EdgeColor', 'none');
        end
    end
    if ci == 1
        lg = legend(ax, hs, {'5 dB', '10 dB', '15 dB'}, 'Orientation', 'horizontal', ...
            'FontSize', 7, 'Box', 'off');
        lg.Layout.Tile = 'south';
    end
    title(ax, sprintf('(%s) %s', letters(ci), d.label), 'FontWeight', 'normal', 'FontSize', 9, ...
        'Interpreter', 'none');
    xlabel(ax, 'East (m)', 'FontSize', 7.5); ylabel(ax, 'North (m)', 'FontSize', 7.5);
    if ci == 1, zlabel(ax, 'Height (m)', 'FontSize', 7.5); else, set(ax, 'ZTickLabel', []); end
    set3Daxes(ax, d, exag);
end
axf = nexttile(tlo4, 2); axis(axf, 'off');
text(axf, 0.5, 0.5, attrib, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
    'FontName', 'Arial', 'FontSize', 6.5, 'Interpreter', 'none', 'Color', [0.30 0.30 0.30]);
exportgraphics(fig4, fullfile(figDir, 'Fig4_SINR_VolumeField.png'), 'Resolution', 600);
info = imfinfo(fullfile(figDir, 'Fig4_SINR_VolumeField.png')); fprintf('verified Fig4_SINR_VolumeField.png %dx%d px, %d bytes\n', info.Width, info.Height, info.FileSize);
close(fig4);
fprintf('saved Fig4_SINR_VolumeField.png (%.1f s)\n', toc(t0));

fprintf('all figures done in %.1f s\n', toc(t0));
fprintf('=== done ===\n');

%% ======================= local functions ================================
function [M, xlim2, ylim2, miss] = fetchCarto(latC, lonC, xr, yr, z, cacheDir)
    kx = 111320 * cosd(latC); ky = 111320;
    lonW = lonC + xr(1) / kx; lonE = lonC + xr(2) / kx;
    latS = latC + yr(1) / ky; latN = latC + yr(2) / ky;
    n = 2^z;
    xt0 = floor((lonW + 180) / 360 * n); xt1 = floor((lonE + 180) / 360 * n);
    yt0 = floor((1 - log(tand(latN) + secd(latN)) / pi) / 2 * n);
    yt1 = floor((1 - log(tand(latS) + secd(latS)) / pi) / 2 * n);
    xt0 = max(xt0, 0); xt1 = min(xt1, n - 1); yt0 = max(yt0, 0); yt1 = min(yt1, n - 1);
    M = uint8(242 * ones((yt1 - yt0 + 1) * 256, (xt1 - xt0 + 1) * 256, 3));
    opts = weboptions('Timeout', 30, ...
        'UserAgent', 'Mozilla/5.0 (compatible; UNICAMP-research-figures/1.0)');
    hosts = {'https://tile.openstreetmap.org', 'https://a.tile.openstreetmap.org', ...
             'https://b.tile.openstreetmap.org'};
    miss = 0;
    for xt = xt0:xt1
        for yt = yt0:yt1
            fn = fullfile(cacheDir, sprintf('%d_%d_%d.png', z, xt, yt));
            ok = isfile(fn) && dir(fn).bytes > 100;
            if ~ok
                for h = 1:numel(hosts)
                    try
                        websave(fn, sprintf('%s/%d/%d/%d.png', hosts{h}, z, xt, yt), opts);
                        if isfile(fn) && dir(fn).bytes > 100, ok = true; break; end
                    catch
                    end
                    pause(0.2);
                end
            end
            if ~ok, miss = miss + 1; continue; end
            try
                [T, cmap] = imread(fn);
                if ~isempty(cmap)
                    T = uint8(255 * ind2rgb(T, cmap));
                end
                if size(T, 3) == 1
                    T = repmat(T, 1, 1, 3);
                elseif size(T, 3) == 4
                    T = T(:, :, 1:3);
                end
                T = uint8(T);
                if size(T, 1) ~= 256 || size(T, 2) ~= 256, miss = miss + 1; continue; end
                r = (yt - yt0) * 256 + (1:256); c = (xt - xt0) * 256 + (1:256);
                M(r, c, :) = T;
            catch
                miss = miss + 1;
            end
        end
    end
    M = flipud(M);
    lonL = xt0 / n * 360 - 180; lonR = (xt1 + 1) / n * 360 - 180;
    latT = atand(sinh(pi * (1 - 2 * yt0 / n)));
    latB = atand(sinh(pi * (1 - 2 * (yt1 + 1) / n)));
    xL = (lonL - lonC) * kx; xR = (lonR - lonC) * kx;
    yB = (latB - latC) * ky; yT = (latT - latC) * ky;
    xlim2 = [xL xR];
    ylim2 = [yB yT];
end

function drawBase(ax, bm, xl, yl)
    image(ax, 'XData', bm.x, 'YData', bm.y, 'CData', bm.M, 'HandleVisibility', 'off');
    set(ax, 'YDir', 'normal', 'XLim', xl, 'YLim', yl, 'DataAspectRatio', [1 1 1], ...
        'DataAspectRatioMode', 'manual', 'Layer', 'top', 'TickDir', 'out', 'Box', 'on', ...
        'FontName', 'Arial', 'FontSize', 7.5);
end

function drawFloor(ax, bm)
    [ny, nx, ~] = size(bm.M);
    xs = linspace(bm.x(1), bm.x(2), nx);
    ys = linspace(bm.y(1), bm.y(2), ny);
    [XX, YY] = meshgrid(xs, ys);
    surface(ax, 'XData', XX, 'YData', YY, 'ZData', zeros(ny, nx), 'CData', bm.M, ...
        'FaceColor', 'texturemap', 'EdgeColor', 'none', 'HandleVisibility', 'off');
end

function set3Daxes(ax, d, exag)
    view(ax, -37.5, 32);
    xlim(ax, d.xlim); ylim(ax, d.ylim); zlim(ax, [0 100 * exag]);
    grid(ax, 'on'); box(ax, 'on');
    set(ax, 'FontName', 'Arial', 'FontSize', 7, 'TickDir', 'out', 'ZDir', 'normal');
    set(ax, 'ZTick', [0 50 100] * exag, 'ZTickLabel', {'0', '50', '100'});
    set(ax, 'DataAspectRatioMode', 'manual', 'DataAspectRatio', [1 1 1]);
end

function [F, V] = buildingSurface(ob, xo, yo, zo, sp)
    xv = [xo(1) - sp(1), xo, xo(end) + sp(1)];
    yv = [yo(1) - sp(2), yo, yo(end) + sp(2)];
    zv = [zo(1) - sp(3), zo, zo(end) + sp(3)];
    Vp = false(size(ob) + 2);
    Vp(2:end-1, 2:end-1, 2:end-1) = ob;
    [Xg, Yg, Zg] = meshgrid(xv, yv, zv);
    fv = isosurface(Xg, Yg, Zg, double(Vp), 0.5);
    F = fv.faces; V = fv.vertices;
end

function drawScaleBar(ax, xl, yl)
    if diff(xl) > 1500, len = 500; else, len = 200; end
    x0 = xl(1) + 0.04 * diff(xl); y0 = yl(1) + 0.07 * diff(yl);
    h = 0.018 * diff(yl);
    plot(ax, [x0 x0 + len], [y0 y0], '-k', 'LineWidth', 1.1, 'HandleVisibility', 'off');
    plot(ax, [x0 x0], [y0 - h y0 + h], '-k', 'LineWidth', 0.7, 'HandleVisibility', 'off');
    plot(ax, [x0 + len x0 + len], [y0 - h y0 + h], '-k', 'LineWidth', 0.7, 'HandleVisibility', 'off');
    text(ax, x0 + len / 2, y0 + 1.4 * h, sprintf('%d m', len), 'HorizontalAlignment', 'center', ...
        'VerticalAlignment', 'bottom', 'FontSize', 6.5, 'FontName', 'Arial', 'Color', 'k', ...
        'HandleVisibility', 'off');
end
