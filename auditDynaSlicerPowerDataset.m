function audit = auditDynaSlicerPowerDataset(dataRoot, outputRoot)
%AUDITDYNASLICERPOWERDATASET Validate and summarize the baseline 3D SINR dataset.
%
% Example:
%   audit = auditDynaSlicerPowerDataset( ...
%       fullfile("Results","Data"), ...
%       fullfile("Results","DatasetAudit"));
%
% Required CSV schema produced by the current volumetric exporter:
%   city, ue_id, lat, lon, height_m, sinr_dB
%
% Expected experiment design:
%   Cities: Tokyo, AvenidaPaulista, Chicago
%   UEs:    1000, 2000, 4000
%   Heights [m]: 1.5, then 5:5:100 (21 layers)
%
% Outputs:
%   Dataset_Audit_Report.csv
%   Dataset_Height_Summary.csv
%   Dataset_Validation_Issues.csv
%   Dataset_Artifact_Inventory.csv
%   Dataset_Canonical_All.mat
%   Dataset_Audit_Summary.txt
%   Figures/*.png and *.fig
%
% Notes:
% - The audit is intentionally CSV-first because those are the files uploaded
%   to Notion. Optional diagnostic columns are used when present.
% - It does not modify the raw data.
% - It fails only when no usable CSV exists; individual bad scenarios are
%   recorded in the issue and audit tables so the remaining files can run.

arguments
    dataRoot (1,1) string
    outputRoot (1,1) string = fullfile(dataRoot,"DatasetAudit")
end

%% 1. Canonical experiment definition
expectedCities = ["Tokyo","AvenidaPaulista","Chicago"];
expectedUECounts = [1000 2000 4000];
expectedHeights = [1.5 5:5:100];
sinrThresholds_dB = [0 5 10];
coordinateTolerance_deg = 1e-10;
heightTolerance_m = 1e-9;

if ~isfolder(dataRoot)
    error("Dataset folder does not exist: %s", dataRoot);
end
if ~isfolder(outputRoot), mkdir(outputRoot); end
figRoot = fullfile(outputRoot,"Figures");
if ~isfolder(figRoot), mkdir(figRoot); end

%% 2. Discover the volumetric CSV files
allCsv = dir(fullfile(dataRoot,"**","*.csv"));
keep = false(numel(allCsv),1);
for k = 1:numel(allCsv)
    keep(k) = startsWith(string(allCsv(k).name),"SINR_3D_",IgnoreCase=true);
end
csvFiles = allCsv(keep);

if isempty(csvFiles)
    error("No SINR_3D_*.csv files were found recursively under %s", dataRoot);
end

fprintf("Found %d candidate volumetric CSV files.\n", numel(csvFiles));

allData = table();
auditRows = table();
issues = table();

%% 3. Read, normalize, and validate every scenario
for f = 1:numel(csvFiles)
    filePath = string(fullfile(csvFiles(f).folder,csvFiles(f).name));
    [cityFromName,nFromName,nameOK] = parseScenarioFilename(csvFiles(f).name);

    try
        opts = detectImportOptions(filePath);
        opts.VariableNamingRule = "preserve";
        T = readtable(filePath,opts);
    catch ME
        issues = addIssue(issues,filePath,"ERROR","READ_FAILURE",ME.message);
        continue;
    end

    T = canonicalizeColumns(T);
    required = ["city","ue_id","lat","lon","height_m","sinr_db"];
    missingColumns = required(~ismember(required,string(T.Properties.VariableNames)));

    if ~isempty(missingColumns)
        issues = addIssue(issues,filePath,"ERROR","MISSING_COLUMNS", ...
            "Missing: " + strjoin(missingColumns,", "));
        continue;
    end

    % Convert imported text/categorical values to canonical types.
    T.city     = string(T.city);
    T.ue_id    = toNumeric(T.ue_id);
    T.lat      = toNumeric(T.lat);
    T.lon      = toNumeric(T.lon);
    T.height_m = toNumeric(T.height_m);
    T.sinr_db  = toNumeric(T.sinr_db);

    % Prefer filename metadata when the CSV field is blank or inconsistent.
    if nameOK
        blankCity = ismissing(T.city) | strlength(strtrim(T.city)) == 0;
        T.city(blankCity) = cityFromName;
        scenarioCity = cityFromName;
        scenarioN = nFromName;
    else
        scenarioCity = normalizeCity(T.city(1));
        scenarioN = numel(unique(T.ue_id(isfinite(T.ue_id))));
        issues = addIssue(issues,filePath,"WARNING","NONSTANDARD_FILENAME", ...
            "Could not parse city and UE count from the filename.");
    end

    T.city(:) = normalizeCity(scenarioCity);
    T.ue_count = repmat(scenarioN,height(T),1);
    T.source_file = repmat(string(csvFiles(f).name),height(T),1);

    % Optional columns exported by the MAT pipeline or a richer CSV exporter.
    optionalNumeric = ["signal_dbm","interference_dbm","min_path_loss_db"];
    for q = 1:numel(optionalNumeric)
        v = optionalNumeric(q);
        if ismember(v,string(T.Properties.VariableNames))
            T.(v) = toNumeric(T.(v));
        end
    end
    if ismember("is_los",string(T.Properties.VariableNames))
        T.is_los = toLogical(T.is_los);
    end

    observedRows = height(T);
    expectedRows = scenarioN * numel(expectedHeights);
    uniqueUEs = numel(unique(T.ue_id(isfinite(T.ue_id))));
    observedHeights = sort(unique(T.height_m(isfinite(T.height_m))))';
    heightGridOK = sameNumericSet(observedHeights,expectedHeights,heightTolerance_m);

    missingRequiredRows = sum( ...
        ismissing(T.city) | ~isfinite(T.ue_id) | ~isfinite(T.lat) | ...
        ~isfinite(T.lon) | ~isfinite(T.height_m) | isnan(T.sinr_db));
    nonfiniteSINR = sum(~isfinite(T.sinr_db));

    pairTable = T(:,["ue_id","height_m"]);
    duplicatePairs = height(pairTable) - height(unique(pairTable,"rows"));

    % The same UE must retain identical horizontal coordinates at all heights.
    finiteCoord = isfinite(T.ue_id) & isfinite(T.lat) & isfinite(T.lon);
    coordViolations = 0;
    if any(finiteCoord)
        G = findgroups(T.ue_id(finiteCoord));
        latSpan = splitapply(@(x) max(x)-min(x),T.lat(finiteCoord),G);
        lonSpan = splitapply(@(x) max(x)-min(x),T.lon(finiteCoord),G);
        coordViolations = sum(latSpan > coordinateTolerance_deg | ...
                              lonSpan > coordinateTolerance_deg);
    end

    cityOK = any(normalizeCity(scenarioCity) == expectedCities);
    nOK = any(scenarioN == expectedUECounts);
    pass = cityOK && nOK && observedRows == expectedRows && ...
        uniqueUEs == scenarioN && heightGridOK && ...
        missingRequiredRows == 0 && nonfiniteSINR == 0 && ...
        duplicatePairs == 0 && coordViolations == 0;

    row = table(normalizeCity(scenarioCity),scenarioN,string(csvFiles(f).name), ...
        expectedRows,observedRows,uniqueUEs,numel(observedHeights), ...
        missingRequiredRows,nonfiniteSINR,duplicatePairs,coordViolations, ...
        heightGridOK,pass, ...
        'VariableNames',{'City','UECount','File','ExpectedRows','ObservedRows', ...
        'UniqueUEs','UniqueHeights','MissingRequiredRows','NonfiniteSINR', ...
        'DuplicateUEHeightPairs','CoordinateViolations','HeightGridMatches','Pass'});
    auditRows = [auditRows; row]; %#ok<AGROW>

    if observedRows ~= expectedRows
        issues = addIssue(issues,filePath,"ERROR","ROW_COUNT", ...
            sprintf("Expected %d rows; observed %d.",expectedRows,observedRows));
    end
    if uniqueUEs ~= scenarioN
        issues = addIssue(issues,filePath,"ERROR","UE_COUNT", ...
            sprintf("Expected %d unique UEs; observed %d.",scenarioN,uniqueUEs));
    end
    if ~heightGridOK
        issues = addIssue(issues,filePath,"ERROR","HEIGHT_GRID", ...
            "Observed heights do not match [1.5 5:5:100] m.");
    end
    if duplicatePairs > 0
        issues = addIssue(issues,filePath,"ERROR","DUPLICATE_KEYS", ...
            sprintf("%d duplicated (ue_id,height_m) pairs.",duplicatePairs));
    end
    if coordViolations > 0
        issues = addIssue(issues,filePath,"ERROR","COORDINATE_DRIFT", ...
            sprintf("%d UEs change latitude/longitude across heights.",coordViolations));
    end
    if nonfiniteSINR > 0
        issues = addIssue(issues,filePath,"WARNING","NONFINITE_SINR", ...
            sprintf("%d SINR values are NaN or Inf.",nonfiniteSINR));
    end

    allData = [allData; alignForConcatenation(allData,T)]; %#ok<AGROW>
end

if isempty(allData)
    error("No CSV passed the minimum schema check. Review Dataset_Validation_Issues.csv.");
end

%% 4. Check whether all nine expected scenarios exist exactly once
for c = expectedCities
    for n = expectedUECounts
        matches = sum(auditRows.City == c & auditRows.UECount == n);
        if matches == 0
            issues = addIssue(issues,dataRoot,"ERROR","MISSING_SCENARIO", ...
                sprintf("Missing scenario %s / %d UEs.",c,n));
        elseif matches > 1
            issues = addIssue(issues,dataRoot,"ERROR","DUPLICATE_SCENARIO", ...
                sprintf("Found %d files for %s / %d UEs.",matches,c,n));
        end
    end
end

%% 5. Height-level descriptive and coverage statistics
summaryRows = table();
validScenario = isfinite(allData.ue_count) & isfinite(allData.height_m);
[G,cityKey,nKey,hKey] = findgroups( ...
    allData.city(validScenario), ...
    allData.ue_count(validScenario), ...
    allData.height_m(validScenario));

rowIndex = find(validScenario);
for g = 1:max(G)
    idx = rowIndex(G == g);
    x = allData.sinr_db(idx);
    x = x(isfinite(x));
    if isempty(x), continue; end

    coverage = zeros(1,numel(sinrThresholds_dB));
    for s = 1:numel(sinrThresholds_dB)
        coverage(s) = mean(x >= sinrThresholds_dB(s));
    end

    base = table(cityKey(g),nKey(g),hKey(g),numel(x), ...
        mean(x),median(x),std(x),min(x),max(x), ...
        quantile(x,0.05),quantile(x,0.25),quantile(x,0.75),quantile(x,0.95), ...
        'VariableNames',{'City','UECount','Height_m','ValidSamples', ...
        'MeanSINR_dB','MedianSINR_dB','StdSINR_dB','MinSINR_dB','MaxSINR_dB', ...
        'P05SINR_dB','P25SINR_dB','P75SINR_dB','P95SINR_dB'});
    base.Coverage_ge_0dB  = coverage(1);
    base.Coverage_ge_5dB  = coverage(2);
    base.Coverage_ge_10dB = coverage(3);

    if ismember("signal_dbm",string(allData.Properties.VariableNames))
        base.MeanSignal_dBm = mean(allData.signal_dbm(idx),'omitnan');
    end
    if ismember("interference_dbm",string(allData.Properties.VariableNames))
        base.MeanInterference_dBm = mean(allData.interference_dbm(idx),'omitnan');
    end
    if ismember("is_los",string(allData.Properties.VariableNames))
        base.LoSRate = mean(allData.is_los(idx),'omitnan');
    end
    if ismember("min_path_loss_db",string(allData.Properties.VariableNames))
        base.MeanMinPathLoss_dB = mean(allData.min_path_loss_db(idx),'omitnan');
    end

    summaryRows = [summaryRows; alignForConcatenation(summaryRows,base)]; %#ok<AGROW>
end
summaryRows = sortrows(summaryRows,["City","UECount","Height_m"]);
auditRows = sortrows(auditRows,["City","UECount"]);

%% 6. Inventory numerical and visual artifacts
artifactInventory = inventoryArtifacts(fileparts(dataRoot));

%% 7. Save machine-readable audit outputs
writetable(auditRows,fullfile(outputRoot,"Dataset_Audit_Report.csv"));
writetable(summaryRows,fullfile(outputRoot,"Dataset_Height_Summary.csv"));
if isempty(issues)
    issues = table("INFO","NO_ISSUES","No validation issues detected.","", ...
        'VariableNames',{'Severity','Code','Message','Source'});
end
writetable(issues,fullfile(outputRoot,"Dataset_Validation_Issues.csv"));
writetable(artifactInventory,fullfile(outputRoot,"Dataset_Artifact_Inventory.csv"));
save(fullfile(outputRoot,"Dataset_Canonical_All.mat"), ...
    "allData","auditRows","summaryRows","artifactInventory", ...
    "expectedCities","expectedUECounts","expectedHeights", ...
    "sinrThresholds_dB","-v7.3");

%% 8. Generate baseline figures
makeSINRHeightFigure(summaryRows,expectedCities,expectedUECounts,figRoot);
makeCoverageHeightFigure(summaryRows,expectedCities,expectedUECounts,figRoot);
makeRepresentativeBoxplots(allData,expectedCities,figRoot);
makeCityHeatmaps(summaryRows,expectedCities,expectedUECounts,expectedHeights,figRoot);

%% 9. Human-readable summary
summaryFile = fullfile(outputRoot,"Dataset_Audit_Summary.txt");
fid = fopen(summaryFile,"w");
cleanup = onCleanup(@() fclose(fid));
fprintf(fid,"DynaSlicer-Power baseline dataset audit\n");
fprintf(fid,"Generated: %s\n\n",string(datetime("now")));
fprintf(fid,"CSV scenarios discovered: %d\n",height(auditRows));
fprintf(fid,"Scenarios passing all checks: %d/%d\n",sum(auditRows.Pass),height(auditRows));
fprintf(fid,"Canonical rows loaded: %d\n",height(allData));
fprintf(fid,"Expected complete rows: 441000\n");
fprintf(fid,"Validation issues: %d\n",height(issues));
fprintf(fid,"Optional Signal_dBm present: %s\n", ...
    string(ismember("signal_dbm",string(allData.Properties.VariableNames))));
fprintf(fid,"Optional Interference_dBm present: %s\n", ...
    string(ismember("interference_dbm",string(allData.Properties.VariableNames))));
fprintf(fid,"Optional isLoS present: %s\n", ...
    string(ismember("is_los",string(allData.Properties.VariableNames))));
fprintf(fid,"\nReview Dataset_Validation_Issues.csv before using the data for control.\n");

%% 10. Return results
clear cleanup; % closes the text file through onCleanup
audit = struct();
audit.report = auditRows;
audit.summary = summaryRows;
audit.issues = issues;
audit.artifacts = artifactInventory;
audit.data = allData;
audit.outputRoot = outputRoot;

fprintf("\nDataset audit complete.\n");
fprintf("Passed scenarios: %d/%d\n",sum(auditRows.Pass),height(auditRows));
fprintf("Canonical rows: %d\n",height(allData));
fprintf("Outputs: %s\n",outputRoot);
end

%% ========================= Helper functions =========================

function T = canonicalizeColumns(T)
% Normalize the known names from the volumetric exporter and common variants.
raw = string(T.Properties.VariableNames);
normalized = lower(regexprep(strtrim(raw),'[^a-zA-Z0-9]+','_'));
normalized = regexprep(normalized,'^_|_$','');
normalized = matlab.lang.makeUniqueStrings(matlab.lang.makeValidName(normalized));
T.Properties.VariableNames = cellstr(normalized);

aliases = {
    "sinrdb", "sinr_db";
    "sinr_db", "sinr_db";
    "height", "height_m";
    "heights_m", "height_m";
    "latitude", "lat";
    "longitude", "lon";
    "ue", "ue_id";
    "ueid", "ue_id";
    "signaldbm", "signal_dbm";
    "interferencedbm", "interference_dbm";
    "islos", "is_los";
    "minpathloss_db", "min_path_loss_db";
    "minpathlossdb", "min_path_loss_db"};

for k = 1:size(aliases,1)
    source = aliases{k,1}; target = aliases{k,2};
    names = string(T.Properties.VariableNames);
    if ismember(source,names) && ~ismember(target,names)
        T.Properties.VariableNames(names == source) = cellstr(target);
    end
end
end

function x = toNumeric(x)
if isnumeric(x)
    x = double(x);
else
    x = str2double(string(x));
end
x = x(:);
end

function x = toLogical(x)
if islogical(x)
    x = x(:);
elseif isnumeric(x)
    x = logical(x(:));
else
    s = lower(strtrim(string(x)));
    x = s == "true" | s == "1" | s == "yes" | s == "los";
end
end

function city = normalizeCity(city)
s = lower(regexprep(string(city),'[^a-zA-Z]',''));
city = strings(size(s));
city(s == "tokyo") = "Tokyo";
city(s == "avenidapaulista" | s == "paulista" | s == "saopaulo") = "AvenidaPaulista";
city(s == "chicago") = "Chicago";
city(city == "") = string(city(city == ""));
if isscalar(city) && city == ""
    city = string(city); % retain an explicit empty value for validation
end
end

function [city,n,ok] = parseScenarioFilename(fileName)
tok = regexp(string(fileName), ...
    '^SINR_3D_(?<city>.+)_(?<n>\d+)\.csv$','names','once','ignorecase');
if isempty(tok)
    city = ""; n = NaN; ok = false;
else
    city = normalizeCity(string(tok.city));
    n = str2double(tok.n);
    ok = strlength(city) > 0 && isfinite(n);
end
end

function tf = sameNumericSet(a,b,tol)
a = sort(double(a(:)));
b = sort(double(b(:)));
tf = numel(a) == numel(b) && all(abs(a-b) <= tol);
end

function issues = addIssue(issues,source,severity,code,message)
row = table(string(severity),string(code),string(message),string(source), ...
    'VariableNames',{'Severity','Code','Message','Source'});
issues = [issues; row];
end

function Tout = alignForConcatenation(Tbase,Tnew)
% Add missing variables to either table so vertical concatenation is stable.
if isempty(Tbase)
    Tout = Tnew;
    return;
end
baseNames = string(Tbase.Properties.VariableNames);
newNames = string(Tnew.Properties.VariableNames);
for v = setdiff(baseNames,newNames,'stable')
    Tnew.(v) = missingColumnLike(Tbase.(v),height(Tnew));
end
for v = setdiff(newNames,baseNames,'stable')
    Tbase.(v) = missingColumnLike(Tnew.(v),height(Tbase)); %#ok<NASGU>
end
% Keep existing base order followed by genuinely new variables.
order = [baseNames,setdiff(string(Tnew.Properties.VariableNames),baseNames,'stable')];
for v = setdiff(order,string(Tnew.Properties.VariableNames),'stable')
    Tnew.(v) = repmat(missing,height(Tnew),1);
end
Tout = Tnew(:,cellstr(order));
end

function x = missingColumnLike(template,n)
if isnumeric(template)
    x = nan(n,size(template,2));
elseif islogical(template)
    x = false(n,size(template,2));
elseif isstring(template)
    x = strings(n,size(template,2)); x(:) = missing;
elseif iscategorical(template)
    x = categorical(repmat(missing,n,size(template,2)));
else
    x = repmat(missing,n,size(template,2));
end
end

function inventory = inventoryArtifacts(rootFolder)
extensions = [".csv",".mat",".png",".fig",".gif",".mp4"];
D = dir(fullfile(rootFolder,"**","*"));
D = D(~[D.isdir]);
rows = table();
for k = 1:numel(D)
    [~,~,ext] = fileparts(D(k).name);
    if ~any(lower(string(ext)) == extensions), continue; end
    fullPath = string(fullfile(D(k).folder,D(k).name));
    rel = erase(fullPath,string(rootFolder) + filesep);
    row = table(string(D(k).name),lower(string(ext)),D(k).bytes, ...
        datetime(D(k).datenum,'ConvertFrom','datenum'),rel, ...
        'VariableNames',{'File','Extension','Bytes','Modified','RelativePath'});
    rows = [rows; row]; %#ok<AGROW>
end
inventory = rows;
end

function makeSINRHeightFigure(S,cities,nValues,figRoot)
f = figure('Color','w','Position',[100 100 1450 450]);
tiledlayout(1,3,'Padding','compact','TileSpacing','compact');
colors = lines(numel(nValues));
for c = 1:numel(cities)
    nexttile; hold on;
    for j = 1:numel(nValues)
        Q = S(S.City == cities(c) & S.UECount == nValues(j),:);
        Q = sortrows(Q,'Height_m');
        if isempty(Q), continue; end
        fill([Q.Height_m;flipud(Q.Height_m)], ...
             [Q.P25SINR_dB;flipud(Q.P75SINR_dB)],colors(j,:), ...
             'FaceAlpha',0.12,'EdgeColor','none','HandleVisibility','off');
        plot(Q.Height_m,Q.MedianSINR_dB,'-o','Color',colors(j,:), ...
             'LineWidth',1.7,'MarkerSize',3, ...
             'DisplayName',sprintf('%d UEs',nValues(j)));
    end
    grid on; xlabel('Height (m)'); ylabel('SINR (dB)');
    title(strrep(cities(c),'AvenidaPaulista','Avenida Paulista'));
    legend('Location','best');
end
sgtitle('Median SINR versus height (shaded region: IQR)');
exportgraphics(f,fullfile(figRoot,'Audit_1_SINR_vs_Height.png'),'Resolution',300);
savefig(f,fullfile(figRoot,'Audit_1_SINR_vs_Height.fig')); close(f);
end

function makeCoverageHeightFigure(S,cities,nValues,figRoot)
f = figure('Color','w','Position',[100 100 1450 450]);
tiledlayout(1,3,'Padding','compact','TileSpacing','compact');
colors = lines(numel(nValues));
for c = 1:numel(cities)
    nexttile; hold on;
    for j = 1:numel(nValues)
        Q = S(S.City == cities(c) & S.UECount == nValues(j),:);
        Q = sortrows(Q,'Height_m');
        if isempty(Q), continue; end
        plot(Q.Height_m,100*Q.Coverage_ge_5dB,'-o', ...
            'Color',colors(j,:),'LineWidth',1.7,'MarkerSize',3, ...
            'DisplayName',sprintf('%d UEs',nValues(j)));
    end
    grid on; ylim([0 100]);
    xlabel('Height (m)'); ylabel('Coverage at SINR >= 5 dB (%)');
    title(strrep(cities(c),'AvenidaPaulista','Avenida Paulista'));
    legend('Location','best');
end
sgtitle('Baseline 5 dB coverage probability');
exportgraphics(f,fullfile(figRoot,'Audit_2_Coverage_vs_Height.png'),'Resolution',300);
savefig(f,fullfile(figRoot,'Audit_2_Coverage_vs_Height.fig')); close(f);
end

function makeRepresentativeBoxplots(T,cities,figRoot)
representativeHeights = [1.5 30 60 100];
keep = ismember(T.height_m,representativeHeights) & isfinite(T.sinr_db);
Q = T(keep,:);
if isempty(Q), return; end
f = figure('Color','w','Position',[100 100 1450 450]);
tiledlayout(1,3,'Padding','compact','TileSpacing','compact');
for c = 1:numel(cities)
    nexttile;
    R = Q(Q.city == cities(c),:);
    if isempty(R), continue; end
    labels = categorical("h=" + string(R.height_m) + "m, N=" + string(R.ue_count));
    boxchart(labels,R.sinr_db,'MarkerStyle','.');
    grid on; ylabel('SINR (dB)'); xtickangle(45);
    title(strrep(cities(c),'AvenidaPaulista','Avenida Paulista'));
end
sgtitle('SINR distributions at representative heights');
exportgraphics(f,fullfile(figRoot,'Audit_3_Representative_Boxplots.png'),'Resolution',300);
savefig(f,fullfile(figRoot,'Audit_3_Representative_Boxplots.fig')); close(f);
end

function makeCityHeatmaps(S,cities,nValues,heights,figRoot)
for c = 1:numel(cities)
    M = nan(numel(nValues),numel(heights));
    for i = 1:numel(nValues)
        for j = 1:numel(heights)
            idx = S.City == cities(c) & S.UECount == nValues(i) & ...
                  abs(S.Height_m-heights(j)) < 1e-9;
            if any(idx), M(i,j) = S.MedianSINR_dB(find(idx,1)); end
        end
    end
    f = figure('Color','w','Position',[100 100 1200 420]);
    imagesc(heights,nValues,M); axis xy;
    colormap(turbo); cb = colorbar; cb.Label.String = 'Median SINR (dB)';
    xlabel('Height (m)'); ylabel('UE count');
    title(strrep(cities(c),'AvenidaPaulista','Avenida Paulista') + ...
          " — median SINR by height and density");
    fileTag = regexprep(cities(c),'[^a-zA-Z0-9]','');
    exportgraphics(f,fullfile(figRoot,"Audit_4_Heatmap_"+fileTag+".png"),'Resolution',300);
    savefig(f,fullfile(figRoot,"Audit_4_Heatmap_"+fileTag+".fig")); close(f);
end
end