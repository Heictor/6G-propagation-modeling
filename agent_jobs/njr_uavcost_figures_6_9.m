%% njr_uavcost_figures_6_9.m
% Render Figures 6-9 on the workstation at 600 dpi and save both .fig and .png.
% Inputs are the audited tables already present on the workstation:
%   work\uavcost\fig_600\uavcost_routes_final.csv  (846 routes with Length_m >= 100)
%   work\uavcost\figure_inputs\figure4_input.csv   (132-pair planner comparison)
%   work\uavcost\figure_inputs\figure5_input.csv   (132-pair selected candidates)
% Outputs: work\uavcost\fig_600\Fig6...Fig9 .fig and .png, copied to repo
% agent_jobs\figs and pushed to GitHub for retrieval.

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
fprintf('=== njr_uavcost_figures_6_9 ===\n');
work = 'C:\Users\Heictor\.notion-job-runner\work';
figDir = fullfile(work, 'uavcost', 'fig_600');
if ~isfolder(figDir), mkdir(figDir); end

routeFile = fullfile(figDir, 'uavcost_routes_final.csv');
if ~isfile(routeFile)
    routeFile = fullfile(work, 'uavcost', 'uavcost_routes_final.csv');
end
fig4File = fullfile(work, 'uavcost', 'figure_inputs', 'figure4_input.csv');
fig5File = fullfile(work, 'uavcost', 'figure_inputs', 'figure5_input.csv');
if ~isfile(routeFile), error('missing route table: %s', routeFile); end
if ~isfile(fig4File), error('missing figure4 input: %s', fig4File); end
if ~isfile(fig5File), error('missing figure5 input: %s', fig5File); end

R = readtable(routeFile, 'VariableNamingRule', 'preserve');
F4 = readtable(fig4File, 'VariableNamingRule', 'preserve');
F5 = readtable(fig5File, 'VariableNamingRule', 'preserve');
R = R(R.Length_m >= 100, :);
fprintf('routes >=100 m: %d; figure4 pairs: %d; figure5 pairs: %d\n', height(R), height(F4), height(F5));

set(groot, 'defaultAxesFontName', 'Arial', 'defaultTextFontName', 'Arial');
set(groot, 'defaultAxesFontSize', 9, 'defaultTextFontSize', 9);

cities = {'Chicago', 'SaoPaulo', 'Tokyo'};
cityLabels = {'Chicago', ['S' char(227) 'o Paulo'], 'Tokyo'};
cityCols = {[0.17 0.48 0.73], [0.84 0.38 0.42], [0.33 0.65 0.29]};

%% ---------------- Figure 6: switch rate vs DFT codebook share ----------------
x = R.codebook; y = R.sw_per_km; n = numel(x);
fig6 = figure('Color', 'w', 'Units', 'inches', 'Position', [0 0 8.8 3.8]);
ax6 = axes(fig6); hold(ax6, 'on');

% Linear fit and 95% CI band
pfit = polyfit(x, y, 1);
xg = linspace(min(x), max(x), 200)';
yhat = polyval(pfit, xg);
resid = y - polyval(pfit, x);
mse = sum(resid.^2) / max(n - 2, 1);
sxx = sum((x - mean(x)).^2);
se = sqrt(mse * (1/n + (xg - mean(x)).^2 / sxx));
hCI = fill(ax6, [xg; flipud(xg)], [yhat + 1.96*se; flipud(yhat - 1.96*se)], ...
    [0.55 0.55 0.55], 'FaceAlpha', 0.18, 'EdgeColor', 'none', 'DisplayName', '95% CI');

hCity = gobjects(1, 3);
for ci = 1:3
    idx = strcmp(string(R.city), cities{ci});
    hCity(ci) = scatter(ax6, x(idx), y(idx), 16, 'filled', ...
        'MarkerFaceColor', cityCols{ci}, 'MarkerFaceAlpha', 0.62, ...
        'MarkerEdgeColor', 'none', 'DisplayName', cityLabels{ci});
end
hFit = plot(ax6, xg, yhat, '-', 'Color', [0.13 0.13 0.13], 'LineWidth', 1.4, ...
    'DisplayName', 'Linear fit');

% Binned means +/- standard error (8 equal-width bins)
edges = linspace(min(x), max(x), 9);
bx = []; by = []; bse = [];
for bi = 1:8
    if bi == 8
        m = (x >= edges(bi)) & (x <= edges(bi+1));
    else
        m = (x >= edges(bi)) & (x < edges(bi+1));
    end
    if sum(m) >= 5
        bx(end+1,1) = mean(x(m)); %#ok<SAGROW>
        by(end+1,1) = mean(y(m)); %#ok<SAGROW>
        bse(end+1,1) = std(y(m)) / sqrt(sum(m)); %#ok<SAGROW>
    end
end
hBin = errorbar(ax6, bx, by, bse, 's', 'MarkerEdgeColor', [0.07 0.07 0.07], ...
    'MarkerFaceColor', 'w', 'LineWidth', 1.1, 'CapSize', 3, ...
    'DisplayName', 'Binned mean \pm SE');

rr = corrcoef(x, y); r = rr(1,2);
df = n - 2; tt = abs(r) * sqrt(df / (1 - r^2));
pval = betainc(df / (df + tt^2), df / 2, 0.5);
if pval < 0.001
    title(ax6, sprintf('r = %.3f, p < 0.001 (n = %d)', r, n), 'FontWeight', 'normal', 'FontSize', 9);
else
    title(ax6, sprintf('r = %.3f, p = %.3f (n = %d)', r, pval, n), 'FontWeight', 'normal', 'FontSize', 9);
end
xlabel(ax6, 'DFT codebook share');
ylabel(ax6, 'Beam switches per km');
xlim(ax6, [-0.02 0.98]); ylim(ax6, [4 39]);
ax6.XGrid = 'on'; ax6.YGrid = 'on'; ax6.GridAlpha = 0.15; ax6.Box = 'off';
lgd6 = legend(ax6, [hCity(:)' hFit hCI hBin], ...
    [cityLabels, {'Linear fit', '95% CI', 'Binned mean \pm SE'}], ...
    'Box', 'off', 'FontSize', 8);
set(ax6, 'Position', [0.08 0.16 0.61 0.78]);
lgd6.Position = [0.71 0.20 0.27 0.60];
save_figure_pair(fig6, fullfile(figDir, 'Fig6_switches_vs_dft'));

%% ---------------- Figure 7: altitude regimes ----------------
fig7 = figure('Color', 'w', 'Units', 'inches', 'Position', [0 0 7.4 3.7]);
tl7 = tiledlayout(fig7, 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
bands = 10:10:100;
metrics = {R.codebook, R.sw_per_km};
ylims = {[0.16 0.47], [14 25.5]};
ylabs = {'DFT codebook share', 'Beam switches per km'};
ax7 = gobjects(1, 2);
hAll = gobjects(1, 2); hBlue = gobjects(1, 2); hOrange = gobjects(1, 2);
for panel = 1:2
    ax = nexttile(tl7); ax7(panel) = ax; hold(ax, 'on');
    % Binned means per 10 m altitude band
    mAlt = []; mVal = [];
    for bi = 1:numel(bands)-1
        m = (R.alt >= bands(bi)) & (R.alt < bands(bi+1));
        if sum(m) > 0
            mAlt(end+1,1) = mean(R.alt(m)); %#ok<SAGROW>
            mVal(end+1,1) = mean(metrics{panel}(m)); %#ok<SAGROW>
        end
    end
    patch(ax, [20 65 65 20], [ylims{panel}(1) ylims{panel}(1) ylims{panel}(2) ylims{panel}(2)], ...
        [0.30 0.45 0.69], 'FaceAlpha', 0.08, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    patch(ax, [65 100 100 65], [ylims{panel}(1) ylims{panel}(1) ylims{panel}(2) ylims{panel}(2)], ...
        [0.87 0.52 0.32], 'FaceAlpha', 0.09, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    plot(ax, [65.1 65.1], ylims{panel}, '--', 'Color', [0.47 0.47 0.47], 'LineWidth', 0.9, 'HandleVisibility', 'off');
    hAll(panel) = plot(ax, mAlt, mVal, '-o', 'Color', [0.33 0.33 0.33], 'LineWidth', 1.1, ...
        'MarkerSize', 4, 'MarkerFaceColor', 'w', 'DisplayName', 'All bands');
    hBlue(panel) = plot(ax, mAlt(2:6), mVal(2:6), '-o', 'Color', [0.17 0.42 0.69], 'LineWidth', 2.0, ...
        'MarkerSize', 4.5, 'MarkerFaceColor', [0.17 0.42 0.69], 'DisplayName', '20-65 m segment');
    hOrange(panel) = plot(ax, mAlt(6:9), mVal(6:9), '-o', 'Color', [0.75 0.34 0.13], 'LineWidth', 2.0, ...
        'MarkerSize', 4.5, 'MarkerFaceColor', [0.75 0.34 0.13], 'DisplayName', '65-95 m segment');
    xlabel(ax, 'Route mean altitude (m)');
    ylabel(ax, ylabs{panel});
    xlim(ax, [10 100]); ylim(ax, ylims{panel});
    ax.XGrid = 'on'; ax.YGrid = 'on'; ax.GridAlpha = 0.15; ax.Box = 'off';
end
% Text labels in empty headroom, without arrows or overlap with data.
text(ax7(1), 28, 0.452, 'rising', 'Color', [0.17 0.42 0.69], 'FontSize', 8, 'FontWeight', 'bold');
text(ax7(1), 76, 0.452, 'flat', 'Color', [0.75 0.34 0.13], 'FontSize', 8, 'FontWeight', 'bold');
text(ax7(2), 27, 24.65, 'oscillating plateau', 'Color', [0.17 0.42 0.69], 'FontSize', 8, 'FontWeight', 'bold');
text(ax7(2), 80, 24.65, 'falling', 'Color', [0.75 0.34 0.13], 'FontSize', 8, 'FontWeight', 'bold');
lgd7 = legend(ax7(1), [hAll(1) hBlue(1) hOrange(1)], ...
    {'All bands', '20-65 m segment', '65-95 m segment'}, ...
    'Orientation', 'horizontal', 'Box', 'off');
lgd7.Layout.Tile = 'south';
save_figure_pair(fig7, fullfile(figDir, 'Fig7_altitude'));

%% ---------------- Figure 8: planner saving vs length increase ----------------
fig8 = figure('Color', 'w', 'Units', 'inches', 'Position', [0 0 7.2 4.0]);
ax8 = axes(fig8); hold(ax8, 'on');
x8 = F4.length_increase_pct; y8 = F4.saving_pct;
patch(ax8, [7.5 10 10 7.5], [40 40 60 60], [0.96 0.76 0.48], ...
    'FaceAlpha', 0.38, 'EdgeColor', [0.69 0.35 0.07], 'LineStyle', '--', ...
    'LineWidth', 1.0, 'HandleVisibility', 'off');
hSc8 = scatter(ax8, x8, y8, 18, 'filled', 'MarkerFaceColor', [0.88 0.54 0.24], ...
    'MarkerFaceAlpha', 0.85, 'MarkerEdgeColor', [0.69 0.35 0.07], ...
    'DisplayName', 'Case-pairs (n = 132)');
hMedX = plot(ax8, [median(x8) median(x8)], [0 80], ':', 'Color', [0.33 0.33 0.33], ...
    'LineWidth', 1.0, 'DisplayName', 'Median length (+6.94%)');
hMedY = plot(ax8, [0 12.5], [median(y8) median(y8)], '-.', 'Color', [0.33 0.33 0.33], ...
    'LineWidth', 1.0, 'DisplayName', 'Median saving (48.7%)');
xlim(ax8, [0 12.5]); ylim(ax8, [0 80]);
xlabel(ax8, 'Length increase from deposited route (%)');
ylabel(ax8, 'Reduction in power integral (%)');
title(ax8, {'Shaded box: 36 of 132 pairs (27.3%)', '7.5-10% length increase, 40-60% saving'}, ...
    'FontWeight', 'normal', 'FontSize', 8.5);
ax8.XGrid = 'on'; ax8.YGrid = 'on'; ax8.GridAlpha = 0.15; ax8.Box = 'off';
legend(ax8, [hSc8 hMedX hMedY], ...
    {'Case-pairs (n = 132)', 'Median length (+6.94%)', 'Median saving (48.7%)'}, ...
    'Location', 'southoutside', 'Orientation', 'horizontal', 'Box', 'off');
save_figure_pair(fig8, fullfile(figDir, 'Fig8_planner'));

%% ---------------- Figure 9: planning versus choosing ----------------
fig9 = figure('Color', 'w', 'Units', 'inches', 'Position', [0 0 7.2 4.0]);
ax9 = axes(fig9); hold(ax9, 'on');
x9 = F5.length_increase_pct; y9 = F5.saving_pct;
pos9 = y9 > 0;
patch(ax9, [4 6 6 4], [0 0 65 65], [0.96 0.76 0.48], 'FaceAlpha', 0.32, ...
    'EdgeColor', 'none', 'HandleVisibility', 'off');
hPos9 = scatter(ax9, x9(pos9), y9(pos9), 18, 'filled', 'MarkerFaceColor', [0.88 0.54 0.24], ...
    'MarkerFaceAlpha', 0.85, 'MarkerEdgeColor', [0.69 0.35 0.07], ...
    'DisplayName', 'Positive saving (49 pairs)');
hZero9 = scatter(ax9, 0, 0, 110, 'MarkerEdgeColor', [0.55 0.23 0], ...
    'MarkerFaceColor', 'none', 'LineWidth', 1.4, ...
    'DisplayName', '83 pairs at origin');
text(ax9, 0.35, 63, {'83 of 132 pairs overlap', 'at 0% saving and 0% length'}, ...
    'FontSize', 7.8, 'VerticalAlignment', 'top', 'BackgroundColor', 'w', 'Margin', 3);
text(ax9, 5.7, 63, {'Largest savings near 4-6% length', '(48.6% at 4.5%, 48.5% at 5.9%)'}, ...
    'FontSize', 7.8, 'VerticalAlignment', 'top', 'BackgroundColor', 'w', 'Margin', 3);
xlim(ax9, [-0.2 12.5]); ylim(ax9, [0 68]);
xlabel(ax9, 'Length change from deposited Hard-SINR route (%)');
ylabel(ax9, 'Reduction in power integral (%)');
ax9.XGrid = 'on'; ax9.YGrid = 'on'; ax9.GridAlpha = 0.15; ax9.Box = 'off';
legend(ax9, [hPos9 hZero9], ...
    {'Positive saving (49 pairs)', '83 pairs at origin'}, ...
    'Location', 'southoutside', 'Orientation', 'horizontal', 'Box', 'off');
save_figure_pair(fig9, fullfile(figDir, 'Fig9_selection'));

%% ---------------- Copy to repo and push ----------------
outNames = {'Fig6_switches_vs_dft.fig', 'Fig6_switches_vs_dft.png', ...
            'Fig7_altitude.fig', 'Fig7_altitude.png', ...
            'Fig8_planner.fig', 'Fig8_planner.png', ...
            'Fig9_selection.fig', 'Fig9_selection.png'};
repoFigs = fullfile(repoRoot, 'agent_jobs', 'figs');
if ~isfolder(repoFigs), mkdir(repoFigs); end
for k = 1:numel(outNames)
    src = fullfile(figDir, outNames{k});
    if isfile(src)
        copyfile(src, fullfile(repoFigs, outNames{k}));
    end
end
fprintf('--- git add/commit/push ---\n');
[st, out] = system(sprintf('git -C "%s" add agent_jobs/figs', repoRoot));
fprintf('%s\n', out);
[st, out] = system(sprintf('git -C "%s" commit -m "Add MATLAB-rendered figures 6-9 with .fig and 600-dpi PNG"', repoRoot));
fprintf('commit exit %d\n%s\n', st, out);
[st, out] = system(sprintf('git -C "%s" push origin HEAD:main', repoRoot));
fprintf('push exit %d\n%s\n', st, out);
fprintf('=== figures 6-9 done in %.1f s ===\n', toc(t0));

function save_figure_pair(fig, base)
    figPath = [base '.fig'];
    pngPath = [base '.png'];
    savefig(fig, figPath);
    exportgraphics(fig, pngPath, 'Resolution', 600);
    info = imfinfo(pngPath);
    d = dir(figPath);
    fprintf('SAVED %s (%d bytes) | %s (%d bytes, %dx%d px)\n', ...
        figPath, d.bytes, pngPath, info.FileSize, info.Width, info.Height);
end
