function summary = generateDynaSlicerPaperFigures(cfg)
%GENERATEDYNASLICERPAPERFIGURES Publication-ready B0/B1/B2 coverage figures.
%
% Creates one B0/B1/B2 SINR3D coverage-volume comparison per city and one
% 2D + one 3D equivalent geometric-gain figure per city. Every figure is
% saved as MATLAB FIG and 600-DPI PNG.

% A plain scalar struct is used instead of a dotted-name arguments block.
% Dotted names in an arguments block are interpreted as name-value syntax by
% some MATLAB releases and cause "Invalid argument ... A name is expected."
if nargin < 1 || isempty(cfg), cfg = struct(); end
if ~isstruct(cfg) || ~isscalar(cfg)
    error('Input cfg must be a scalar struct.');
end
cfg = setDefault(cfg,'projectRoot',string(sixgRepositoryPath('root')));
cfg = setDefault(cfg,'outputRoot',fullfile(string(sixgRepositoryPath('root')),"Dataset","6G","Results","PaperFigures_B0_B1_B2"));
cfg = setDefault(cfg,'ueCount',4000);
cfg = setDefault(cfg,'sinrTarget_dB',5);
cfg = setDefault(cfg,'gridSizeXY',[72 72]);
cfg = setDefault(cfg,'alpha',0.30);
cfg = setDefault(cfg,'showGainedPanel',true);
cfg = setDefault(cfg,'exportDPI',600);
cfg = setDefault(cfg,'basemap','osm');
cfg = setDefault(cfg,'defaultBuildingHeight_m',15);
cfg = setDefault(cfg,'useParallel',true);
cfg = setDefault(cfg,'numWorkers',[]);

cfg.projectRoot = string(cfg.projectRoot);
cfg.outputRoot = string(cfg.outputRoot);
validateattributes(cfg.ueCount,{'numeric'},{'scalar'});
if ~ismember(cfg.ueCount,[1000 2000 4000])
    error('cfg.ueCount must be 1000, 2000, or 4000.');
end
validateattributes(cfg.sinrTarget_dB,{'numeric'},{'scalar','real','finite'});
validateattributes(cfg.gridSizeXY,{'numeric'},{'vector','numel',2,'integer','positive'});
validateattributes(cfg.alpha,{'numeric'},{'scalar','>=',0,'<=',1});
validateattributes(cfg.showGainedPanel,{'logical','numeric'},{'scalar'});
cfg.showGainedPanel = logical(cfg.showGainedPanel);
validateattributes(cfg.exportDPI,{'numeric'},{'scalar','positive'});
validateattributes(cfg.useParallel,{'logical','numeric'},{'scalar'});
cfg.useParallel = logical(cfg.useParallel);
if ~isempty(cfg.numWorkers), validateattributes(cfg.numWorkers,{'numeric'},{'scalar','integer','positive'}); end

cities = ["Tokyo","SaoPaulo","Chicago"];
roiArea_m2 = [2996000, 922000, 442000];
gainedArea_m2 = [44222, 33039, 17110];
gainedVolume_m3 = [4355867, 3254342, 1685335];
altitudeSpan_m = 98.5;
noise_dBm = -75.287242;
powerGrid_dBm = 30:1:40;

set1Root = fullfile(cfg.outputRoot,"Set1_VolumeFields");
set2Root = fullfile(cfg.outputRoot,"Set2_GeometricGain");
if ~isfolder(set1Root), mkdir(set1Root); end
if ~isfolder(set2Root), mkdir(set2Root); end

rowCells = cell(numel(cities),1);
if cfg.useParallel && ~isempty(ver('parallel'))
    try
        pool = gcp('nocreate');
        if isempty(pool)
            if isempty(cfg.numWorkers)
                parpool('local');
            else
                parpool('local',cfg.numWorkers);
            end
        end
    catch ME
        warning('Parallel pool could not be started (%s). Falling back to serial execution.',ME.message);
        cfg.useParallel = false;
    end
else
    cfg.useParallel = false;
end

if cfg.useParallel
    fprintf('Generating the three city figure sets in parallel.\n');
    parfor i = 1:numel(cities)
        rowCells{i} = generateOneCityFigures(i,cities,roiArea_m2,gainedArea_m2, ...
            gainedVolume_m3,altitudeSpan_m,noise_dBm,powerGrid_dBm,cfg,set1Root,set2Root);
    end
else
    for i = 1:numel(cities)
        rowCells{i} = generateOneCityFigures(i,cities,roiArea_m2,gainedArea_m2, ...
            gainedVolume_m3,altitudeSpan_m,noise_dBm,powerGrid_dBm,cfg,set1Root,set2Root);
    end
end
rows = vertcat(rowCells{:});

writetable(rows,fullfile(cfg.outputRoot,"Figure_Generation_Summary.csv"));
summary = rows;
fprintf("\nDone. Figures saved under %s\n",cfg.outputRoot);
end

function row = generateOneCityFigures(i,cities,roiArea_m2,gainedArea_m2, ...
    gainedVolume_m3,altitudeSpan_m,noise_dBm,powerGrid_dBm,cfg,set1Root,set2Root)
city = cities(i);
fprintf("\n[%s] Generating figures...\n",city);
b0File = findScenarioFile(cfg.projectRoot, ...
    ["Dataset/6G/Results/DataEnriched","Dataset/6G/Results/DataEnriched_B0_Frozen"], ...
    city,cfg.ueCount,"*enriched*.csv");
aspect = 1; B0 = table(); set1Status = "SKIPPED: input not found";
if strlength(b0File) > 0
    B0 = readtable(b0File,VariableNamingRule="preserve");
    B0 = normalizeB0(B0);
    aspect = roiAspectFromLatLon(B0.lat,B0.lon);
    b2File = findScenarioFile(cfg.projectRoot, ...
        ["Dataset/6G/Results/B2_Hybrid_SVD_DFT","Dataset/6G/Results/B2_Hybrid_SVD_DFT_Frozen"], ...
        city,cfg.ueCount,"*.csv");
    if strlength(b2File) > 0
        B2raw = readtable(b2File,VariableNamingRule="preserve");
        B2 = normalizeB2(B2raw); D = joinB0B2(B0,B2);
        [b1Sinr,b1Power] = reconstructB1(D.signal_dBm,D.interference_dBm, ...
            noise_dBm,powerGrid_dBm,cfg.sinrTarget_dB,D.b0Sinr_dB);
        D.b1Sinr_dB = b1Sinr; D.b1Power_dBm = b1Power;
        plotVolumeComparison(D,city,roiArea_m2(i),cfg,set1Root);
        set1Status = "CREATED";
    else
        warning("No B2 hybrid per-record CSV found for %s / %d UEs. Set 1 skipped.",city,cfg.ueCount);
    end
else
    warning("No enriched B0 CSV found for %s / %d UEs. Set 1 skipped; Set 2 uses square ROI fallback.",city,cfg.ueCount);
end
plotEquivalentArea(city,roiArea_m2(i),gainedArea_m2(i),B0,aspect,cfg,set2Root);
plotEquivalentVolume(city,roiArea_m2(i),gainedVolume_m3(i),altitudeSpan_m,B0,aspect,cfg,set2Root);
row = table(city,cfg.ueCount,cfg.sinrTarget_dB,roiArea_m2(i), ...
    gainedArea_m2(i),gainedVolume_m3(i),sqrt(gainedArea_m2(i)), ...
    nthroot(gainedVolume_m3(i),3),set1Status, ...
    'VariableNames',{'City','UECount','SINRTarget_dB','ROIArea_m2', ...
    'GainedArea_m2','GainedVolume_m3','EquivalentSquareSide_m', ...
    'EquivalentCubeSide_m','VolumeFigureStatus'});
end

function T = normalizeB0(T)
T.ue_id = numericVar(T,pickVar(T,["ue_id","UE_ID","ueid","UEId"]));
T.height_m = numericVar(T,pickVar(T,["height_m","Height_m","height","Height"]));
T.lat = numericVar(T,pickVar(T,["lat","Lat","latitude","Latitude"]));
T.lon = numericVar(T,pickVar(T,["lon","Lon","longitude","Longitude"]));
T.b0Sinr_dB = numericVar(T,pickVar(T,["sinr_dB","SINR_dB","b0_sinr_db","B0_SINR_dB"]));
T.signal_dBm = numericVar(T,pickVar(T,["Signal_dBm","signal_dbm","signal_dBm"]));
T.interference_dBm = numericVar(T,pickVar(T,["Interference_dBm","interference_dbm","interference_dBm"]));
T = T(:,{'ue_id','height_m','lat','lon','b0Sinr_dB','signal_dBm','interference_dBm'});
end

function T = normalizeB2(T)
T.ue_id = numericVar(T,pickVar(T,["ue_id","UE_ID","ueid","UEId"]));
T.height_m = numericVar(T,pickVar(T,["height_m","Height_m","height","Height"]));
T.b2Sinr_dB = numericVar(T,pickVar(T,["hybrid_sinr_db","HybridSINR_dB", ...
    "SINR_Hybrid_dB","selected_sinr_db","SelectedSINR_dB","B2_Hybrid_SINR_dB"]));
T = T(:,{'ue_id','height_m','b2Sinr_dB'});
end

function D = joinB0B2(B0,B2)
if height(unique(B0(:,{'ue_id','height_m'}),'rows')) ~= height(B0)
    error("B0 contains duplicate (ue_id,height_m) keys.");
end
if height(unique(B2(:,{'ue_id','height_m'}),'rows')) ~= height(B2)
    error("B2 contains duplicate (ue_id,height_m) keys.");
end
D = innerjoin(B0,B2,Keys={'ue_id','height_m'});
if height(D) ~= height(B0)
    error("B0/B2 key mismatch: matched %d of %d B0 records.",height(D),height(B0));
end
end

function [sinrOut,powerOut] = reconstructB1(signal_dBm,interference_dBm,noise_dBm,powerGrid,target,b0Sinr)
IplusN_W = 10.^(interference_dBm/10)/1000 + 10.^(noise_dBm/10)/1000;
sinrActions = nan(numel(signal_dBm),numel(powerGrid));
for k = 1:numel(powerGrid)
    sW = 10.^((signal_dBm + powerGrid(k)-40)/10)/1000;
    sinrActions(:,k) = 10*log10(sW ./ IplusN_W);
end
feasible = sinrActions >= target;
firstIdx = sum(cumprod(~feasible,2),2) + 1;
hasAction = any(feasible,2);
firstIdx(~hasAction) = numel(powerGrid);
lin = sub2ind(size(sinrActions),(1:size(sinrActions,1))',firstIdx);
sinrOut = sinrActions(lin);
powerOut = powerGrid(firstIdx)';
% Infeasible points remain at the validated 40 dBm B0 condition.
sinrOut(~hasAction) = b0Sinr(~hasAction);
powerOut(~hasAction) = 40;
end

function plotVolumeComparison(D,city,roiArea,cfg,outRoot)
[xm,ym] = localMeters(D.lat,D.lon);
scale = sqrt(roiArea / max(eps,(max(xm)-min(xm))*(max(ym)-min(ym))));
xm = (xm-min(xm))*scale; ym = (ym-min(ym))*scale;
z = D.height_m;

xv = linspace(min(xm),max(xm),cfg.gridSizeXY(1));
yv = linspace(min(ym),max(ym),cfg.gridSizeXY(2));
zv = unique(z(:))';
[X,Y,Z] = meshgrid(xv,yv,zv);

m0 = D.b0Sinr_dB >= cfg.sinrTarget_dB;
m1 = D.b1Sinr_dB >= cfg.sinrTarget_dB;
m2 = D.b2Sinr_dB >= cfg.sinrTarget_dB;
mg = m2 & ~m0;
volumes = {interpMask(xm,ym,z,m0,X,Y,Z),interpMask(xm,ym,z,m1,X,Y,Z), ...
    interpMask(xm,ym,z,m2,X,Y,Z),interpMask(xm,ym,z,mg,X,Y,Z)};
labels = ["B0: fixed SVD","B1: minimum power","B2: safe hybrid","Hybrid gain over B0"];
colors = [0.153 0.514 0.871; 0.835 0.502 0.231; 0.275 0.631 0.443; 0.749 0.557 0.855];
rates = 100*[mean(m0),mean(m1),mean(m2),mean(mg)];

% Keep the 24 x 18 cm canvas, but use deliberately smaller manual axes.
% MATLAB 3D axes often protrude beyond tiledlayout cells; fixed positions
% reserve real gutters around every plot and prevent title/label collisions.
f = figure('Color','w','Units','centimeters','Position',[1 1 24 18], ...
    'Renderer','opengl','Resize','off','Visible','off');
positions = [0.080 0.610 0.300 0.235; ...
             0.620 0.610 0.300 0.235; ...
             0.080 0.120 0.300 0.235; ...
             0.620 0.120 0.300 0.235];
for k = 1:4
    ax = axes(f,'Units','normalized','Position',positions(k,:)); hold(ax,'on');
    drawVolume(ax,X,Y,Z,volumes{k},colors(k,:),cfg.alpha);
    formatVolumeAxes(ax,max(xm),max(ym),min(z),max(z));
    title(ax,{char(labels(k)),sprintf('Coverage: %.2f%%',rates(k))}, ...
        'Interpreter','none','FontName','Arial','FontSize',7.5,'FontWeight','normal');
end
mainTitle = sprintf('%s | Volumetric coverage | SINR >= %.0f dB', ...
    char(displayCity(city)),cfg.sinrTarget_dB);
annotation(f,'textbox',[0.05 0.935 0.90 0.045],'String',mainTitle, ...
    'Interpreter','none','FontName','Arial','FontSize',12,'FontWeight','bold', ...
    'HorizontalAlignment','center','VerticalAlignment','middle', ...
    'EdgeColor','none','Margin',0);

base = fullfile(outRoot,sprintf('Fig_Volume_B0_B1_B2_%s_%ddB',city,round(cfg.sinrTarget_dB)));
savePublicationFigure(f,[],base,cfg.exportDPI);
close(f);
end

function V = interpMask(x,y,z,mask,X,Y,Z)
F = scatteredInterpolant(x,y,z,double(mask),'natural','nearest');
V = F(X,Y,Z);
V = min(max(V,0),1);
end

function drawVolume(ax,X,Y,Z,V,color,alphaValue)
if all(V(:)<0.5)
    text(ax,0.5,0.5,0.5,'No covered volume','Units','normalized', ...
        'HorizontalAlignment','center','FontName','Arial','FontSize',8);
    return;
end
p = patch(ax,isosurface(X,Y,Z,V,0.5));
isonormals(X,Y,Z,V,p);
p.FaceColor = color; p.EdgeColor = 'none'; p.FaceAlpha = alphaValue;
camlight(ax,'headlight'); lighting(ax,'gouraud');
end

function formatVolumeAxes(ax,xmax,ymax,zmin,zmax)
axis(ax,[0 xmax 0 ymax zmin zmax]); axis(ax,'vis3d'); box(ax,'on'); grid(ax,'on');
view(ax,38,24); ax.FontName='Arial'; ax.FontSize=7.5; ax.LineWidth=0.7;
ax.GridAlpha=0.14; ax.MinorGridAlpha=0.08;
xlabel(ax,'East (m)'); ylabel(ax,'North (m)'); zlabel(ax,'Altitude (m)');
pbaspect(ax,[max(xmax,1) max(ymax,1) max((zmax-zmin)*4,1)]);
end

function plotEquivalentArea(city,roiArea,gainArea,B0,aspect,cfg,outRoot)
side = sqrt(gainArea);
f = figure('Color','w','Units','centimeters','Position',[2 2 17.8 13.0], ...
    'Renderer','opengl','Resize','off','Visible','off');

if ~isempty(B0)
    latlim = [min(B0.lat) max(B0.lat)]; lonlim = [min(B0.lon) max(B0.lon)];
    ga = geoaxes(f,'Position',[0.09 0.10 0.84 0.79]);
    geolimits(ga,latlim,lonlim);
    try
        geobasemap(ga,cfg.basemap);
    catch ME
        warning('Basemap could not be loaded (%s). Using streets-light fallback.',ME.message);
        geobasemap(ga,'streets-light');
    end
    hold(ga,'on');
    [sqLat,sqLon] = metricSquareOnGeoMap(latlim,lonlim,side);
    % Filled square rendered as dense transparent geographic points; no SINR samples.
    [fillLat,fillLon] = squareFillPoints(sqLat,sqLon,42);
    geoscatter(ga,fillLat,fillLon,20,[0.275 0.631 0.443],'filled', ...
        'MarkerFaceAlpha',min(0.22,cfg.alpha),'MarkerEdgeAlpha',0);
    geoplot(ga,sqLat,sqLon,'Color',[0.12 0.42 0.28],'LineWidth',2.0);
    title(ga,{sprintf('%s | Hybrid gained-area equivalent',char(displayCity(city))), ...
        sprintf('Area = %s m^2 | equivalent square side = %.1f m', ...
        formatInteger(gainArea),side)},'Interpreter','none', ...
        'FontName','Arial','FontSize',11,'FontWeight','bold');
else
    [roiW,roiH] = dimensionsFromArea(roiArea,aspect);
    ax=axes(f); hold(ax,'on');
    rectangle(ax,'Position',[0 0 roiW roiH],'FaceColor',[0.965 0.961 0.953], ...
        'EdgeColor',[0.49 0.48 0.46],'LineWidth',1.0);
    x0=(roiW-side)/2; y0=(roiH-side)/2;
    patch(ax,[x0 x0+side x0+side x0],[y0 y0 y0+side y0+side], ...
        [0.275 0.631 0.443],'FaceAlpha',cfg.alpha,'EdgeColor',[0.12 0.42 0.28],'LineWidth',1.4);
    axis(ax,'equal'); axis(ax,[0 roiW 0 roiH]); box(ax,'on');
    xlabel(ax,'East (m)'); ylabel(ax,'North (m)');
end
base = fullfile(outRoot,sprintf('Fig_Equivalent_Gained_Area_2D_%s',city));
savePublicationFigure(f,[],base,cfg.exportDPI); close(f);
end

function plotEquivalentVolume(city,roiArea,gainVolume,zSpan,B0,aspect,cfg,outRoot)
side = nthroot(gainVolume,3);
if isempty(B0)
    [roiW,roiH] = dimensionsFromArea(roiArea,aspect);
    latlim=[]; lonlim=[];
else
    latlim=[min(B0.lat) max(B0.lat)]; lonlim=[min(B0.lon) max(B0.lon)];
    [xm,ym]=localMeters(B0.lat,B0.lon);
    scale=sqrt(roiArea/max(eps,(max(xm)-min(xm))*(max(ym)-min(ym))));
    roiW=(max(xm)-min(xm))*scale; roiH=(max(ym)-min(ym))*scale;
end

f=figure('Color','w','Units','centimeters','Position',[2 2 17.8 13.0], ...
    'Renderer','opengl','Resize','off','Visible','off');
ax=axes(f,'Position',[0.08 0.10 0.84 0.78]); hold(ax,'on');
drawROIPrism(ax,roiW,roiH,zSpan);

% Prefer the exact building patches already used by the original SINR3D
% VolumeField FIG. This preserves the established city geometry and also
% handles projects whose OSM resource filename does not include the city.
buildingCount = drawBuildingsFromReferenceFigure(ax,cfg.projectRoot,city,roiW,roiH);
if buildingCount == 0
    osmFile=findOSMFile(cfg.projectRoot,city);
    if strlength(osmFile)>0 && ~isempty(latlim)
        buildings=readOSMBuildings(osmFile,latlim,lonlim,cfg.defaultBuildingHeight_m);
        drawOSMBuildings(ax,buildings,latlim,lonlim,roiW,roiH);
        buildingCount=numel(buildings);
    end
end
if buildingCount == 0
    warning(['No reusable VolumeField FIG or matching OSM/XML building file was found for %s. ' ...
        'The 3D figure will contain the ROI and gain cube only.'],city);
end

x0=(roiW-side)/2; y0=(roiH-side)/2;
drawCube(ax,[x0 y0 0],side,[0.275 0.631 0.443],cfg.alpha);
axis(ax,[0 roiW 0 roiH 0 max([zSpan side 120])]); axis(ax,'vis3d'); box(ax,'on'); grid(ax,'on');
view(ax,42,27); ax.FontName='Arial'; ax.FontSize=9; ax.LineWidth=0.8; ax.GridAlpha=0.12;
xlabel(ax,'East (m)'); ylabel(ax,'North (m)'); zlabel(ax,'Height (m)');
title(ax,{sprintf('%s | Hybrid gained-volume equivalent',char(displayCity(city))), ...
    sprintf('Volume = %s m^3 | equivalent cube side = %.1f m', ...
    formatInteger(gainVolume),side)},'Interpreter','none', ...
    'FontName','Arial','FontSize',11,'FontWeight','bold');
% Preserve the cube's physical 1:1:1 geometry.
daspect(ax,[1 1 1]); camlight(ax,'headlight'); lighting(ax,'gouraud');
base=fullfile(outRoot,sprintf('Fig_Equivalent_Gained_Volume_3D_%s',city));
savePublicationFigure(f,[],base,cfg.exportDPI); close(f);
end

function addContextGrid(ax,w,h)
for u = linspace(0,w,7)
    plot(ax,[u u],[0 h],'-','Color',[0.88 0.87 0.85],'LineWidth',0.45);
end
for v = linspace(0,h,6)
    plot(ax,[0 w],[v v],'-','Color',[0.88 0.87 0.85],'LineWidth',0.45);
end
end

function drawROIPrism(ax,w,h,z)
V=[0 0 0;w 0 0;w h 0;0 h 0;0 0 z;w 0 z;w h z;0 h z];
F=[1 2 3 4;5 6 7 8;1 2 6 5;2 3 7 6;3 4 8 7;4 1 5 8];
patch(ax,'Vertices',V,'Faces',F,'FaceColor',[0.94 0.94 0.93], ...
    'FaceAlpha',0.06,'EdgeColor',[0.55 0.54 0.52],'LineWidth',0.65);
end

function drawCube(ax,origin,s,color,alphaValue)
x=origin(1); y=origin(2); z=origin(3);
V=[x y z;x+s y z;x+s y+s z;x y+s z;x y z+s;x+s y z+s;x+s y+s z+s;x y+s z+s];
F=[1 2 3 4;5 6 7 8;1 2 6 5;2 3 7 6;3 4 8 7;4 1 5 8];
patch(ax,'Vertices',V,'Faces',F,'FaceColor',color,'FaceAlpha',alphaValue, ...
    'EdgeColor',[0.12 0.42 0.28],'LineWidth',1.15);
end

function savePublicationFigure(f,layoutHandle,base,dpi)
set(f,'InvertHardcopy','off','PaperPositionMode','auto');
drawnow;
savefig(f,base + ".fig");
% Export the tiled layout when present; it computes a tight, uncropped extent.
if ~isempty(layoutHandle)
    exportgraphics(layoutHandle,base + ".png",'Resolution',dpi,'BackgroundColor','white');
else
    exportgraphics(f,base + ".png",'Resolution',dpi,'BackgroundColor','white');
end
end

function [x,y] = localMeters(lat,lon)
lat=double(lat(:)); lon=double(lon(:)); lat0=mean(lat,'omitnan'); lon0=mean(lon,'omitnan');
x=(lon-lon0).*111320.*cosd(lat0); y=(lat-lat0).*110540;
end

function aspect = roiAspectFromLatLon(lat,lon)
[x,y]=localMeters(lat,lon); w=max(x)-min(x); h=max(y)-min(y);
aspect=max(0.25,min(4,w/max(h,eps)));
end

function [w,h] = dimensionsFromArea(area,aspect)
w=sqrt(area*aspect); h=area/w;
end

function file = findScenarioFile(root,relativeRoots,city,n,pattern)
file="";
for r = relativeRoots
    folder=fullfile(root,r);
    if ~isfolder(folder), continue; end
    D=dir(fullfile(folder,"**",pattern));
    if isempty(D), continue; end
    names=string({D.name});
    hit=contains(lower(names),lower(city)) & contains(names,string(n));
    D=D(hit);
    if ~isempty(D)
        [~,idx]=max([D.bytes]);
        file=string(fullfile(D(idx).folder,D(idx).name)); return;
    end
end
end

function name = pickVar(T,candidates)
names=string(T.Properties.VariableNames);
for c=candidates
    idx=find(strcmpi(names,c),1);
    if ~isempty(idx), name=names(idx); return; end
end
error("Required column not found. Tried: %s. Available: %s", ...
    strjoin(candidates,", "),strjoin(names,", "));
end

function x = numericVar(T,name)
x=T.(name);
if ~isnumeric(x), x=str2double(string(x)); end
x=double(x(:));
end

function s = displayCity(city)
if city=="SaoPaulo", s="São Paulo"; else, s=city; end
end

function [sqLat,sqLon] = metricSquareOnGeoMap(latlim,lonlim,side_m)
lat0=mean(latlim); lon0=mean(lonlim);
dLat=(side_m/2)/110540; dLon=(side_m/2)/(111320*cosd(lat0));
sqLat=[lat0-dLat lat0-dLat lat0+dLat lat0+dLat lat0-dLat];
sqLon=[lon0-dLon lon0+dLon lon0+dLon lon0-dLon lon0-dLon];
end

function [lat,lon] = squareFillPoints(sqLat,sqLon,n)
latv=linspace(min(sqLat),max(sqLat),n); lonv=linspace(min(sqLon),max(sqLon),n);
[lonGrid,latGrid]=meshgrid(lonv,latv); lat=latGrid(:); lon=lonGrid(:);
end

function count=drawBuildingsFromReferenceFigure(ax,root,city,roiW,roiH)
% Reconstruct closed 3D solids from the top-face polygons in the original
% SINR3D VolumeField FIG. Copying those patches directly produces floating
% horizontal slices; each retained footprint is therefore extruded to z=0.
count=0; D=dir(fullfile(root,"**","*.fig"));
if isempty(D), return; end
paths=lower(string(fullfile({D.folder},{D.name})));
if city=="SaoPaulo"
    cityHit=contains(paths,"saopaulo") | contains(paths,"avenidapaulista") | contains(paths,"paulista");
else
    cityHit=contains(paths,lower(city));
end
hit=cityHit & contains(paths,"sinr3d") & contains(paths,"volumefield") & ...
    ~contains(paths,"paperfigures_b0_b1_b2");
D=D(hit); if isempty(D), return; end
[~,k]=max([D.bytes]); sourceFile=fullfile(D(k).folder,D(k).name);
src=openfig(sourceFile,'invisible'); cleanup=onCleanup(@() close(src));
patches=findobj(src,'Type','patch'); keep=false(size(patches));
for i=1:numel(patches)
    fc=patches(i).FaceColor; fa=patches(i).FaceAlpha;
    xd=double(patches(i).XData(:)); yd=double(patches(i).YData(:)); zd=double(patches(i).ZData(:));
    finite=isfinite(xd)&isfinite(yd)&isfinite(zd);
    flatTop=any(finite) && range(zd(finite))<1e-6 && max(zd(finite))>0;
    if isnumeric(fc) && numel(fc)==3 && isnumeric(fa) && isscalar(fa)
        keep(i)=flatTop && (max(fc)-min(fc)<0.16) && mean(fc)<0.72 && fa>=0.65;
    end
end
patches=patches(keep); if isempty(patches), return; end
allX=[]; allY=[];
for i=1:numel(patches)
    allX=[allX;double(patches(i).XData(:))]; %#ok<AGROW>
    allY=[allY;double(patches(i).YData(:))]; %#ok<AGROW>
end
allX=allX(isfinite(allX)); allY=allY(isfinite(allY));
if isempty(allX) || range(allX)<=0 || range(allY)<=0, return; end
xmin=min(allX); xmax=max(allX); ymin=min(allY); ymax=max(allY);
for i=1:numel(patches)
    x=(double(patches(i).XData(:))-xmin)/(xmax-xmin)*roiW;
    y=(double(patches(i).YData(:))-ymin)/(ymax-ymin)*roiH;
    z=double(patches(i).ZData(:)); h=max(z(isfinite(z)));
    count=count+extrudeNaNSeparatedFootprints(ax,x,y,h);
end
clear cleanup
end

function added=extrudeNaNSeparatedFootprints(ax,x,y,h)
added=0; separators=find(~isfinite(x)|~isfinite(y)); bounds=[0;separators;numel(x)+1];
for b=1:numel(bounds)-1
    idx=(bounds(b)+1):(bounds(b+1)-1);
    if numel(idx)<3, continue; end
    xx=x(idx); yy=y(idx);
    if xx(1)~=xx(end) || yy(1)~=yy(end), xx(end+1)=xx(1); yy(end+1)=yy(1); end
    % Remove consecutive duplicate vertices, which create degenerate walls.
    take=[true; hypot(diff(xx),diff(yy))>1e-9]; xx=xx(take); yy=yy(take);
    if numel(xx)<4, continue; end
    n=numel(xx)-1;
    patch(ax,xx(1:n),yy(1:n),h*ones(1,n),[0.33 0.33 0.33], ...
        'EdgeColor',[0.16 0.16 0.16],'LineWidth',0.25,'FaceAlpha',0.94);
    for j=1:n
        patch(ax,[xx(j) xx(j+1) xx(j+1) xx(j)], ...
            [yy(j) yy(j+1) yy(j+1) yy(j)],[0 0 h h], ...
            [0.42 0.42 0.42],'EdgeColor',[0.20 0.20 0.20], ...
            'LineWidth',0.20,'FaceAlpha',0.94);
    end
    added=added+1;
end
end

function file=findOSMFile(root,city)
file="";
D1=dir(fullfile(root,"**","*.osm"));
D2=dir(fullfile(root,"**","*.xml"));
D=[D1;D2];
if isempty(D), return; end
paths=lower(string(fullfile({D.folder},{D.name})));
if city=="SaoPaulo"
    hit=contains(paths,"saopaulo") | contains(paths,"avenidapaulista") | contains(paths,"paulista");
else
    hit=contains(paths,lower(city));
end
D=D(hit);
if ~isempty(D), [~,k]=max([D.bytes]); file=string(fullfile(D(k).folder,D(k).name)); end
end

function B=readOSMBuildings(osmFile,latlim,lonlim,defaultHeight)
% Minimal OpenStreetMap XML reader for closed ways tagged building=*.
persistent cacheFile cacheBuildings
if ~isempty(cacheFile) && cacheFile==osmFile
    B=cacheBuildings; return;
end
doc=xmlread(char(osmFile)); nodes=doc.getElementsByTagName('node');
M=containers.Map('KeyType','char','ValueType','any');
for i=0:nodes.getLength-1
    q=nodes.item(i); lat=str2double(char(q.getAttribute('lat'))); lon=str2double(char(q.getAttribute('lon')));
    if lat>=latlim(1)-0.002 && lat<=latlim(2)+0.002 && lon>=lonlim(1)-0.002 && lon<=lonlim(2)+0.002
        M(char(q.getAttribute('id')))=[lat lon];
    end
end
ways=doc.getElementsByTagName('way'); B=struct('lat',{},'lon',{},'height',{});
for i=0:ways.getLength-1
    w=ways.item(i); tags=w.getElementsByTagName('tag'); isBuilding=false; h=NaN; levels=NaN;
    for j=0:tags.getLength-1
        t=tags.item(j); key=char(t.getAttribute('k')); val=char(t.getAttribute('v'));
        if strcmp(key,'building') && ~strcmp(val,'no'), isBuilding=true; end
        if strcmp(key,'height'), h=str2double(regexprep(val,'[^0-9.]','')); end
        if strcmp(key,'building:levels'), levels=str2double(regexprep(val,'[^0-9.]','')); end
    end
    if ~isBuilding, continue; end
    nd=w.getElementsByTagName('nd'); lat=[]; lon=[];
    for j=0:nd.getLength-1
        ref=char(nd.item(j).getAttribute('ref'));
        if isKey(M,ref), v=M(ref); lat(end+1)=v(1); lon(end+1)=v(2); end %#ok<AGROW>
    end
    if numel(lat)<4 || max(lat)<latlim(1) || min(lat)>latlim(2) || max(lon)<lonlim(1) || min(lon)>lonlim(2), continue; end
    if ~isfinite(h), h=levels*3.2; end
    if ~isfinite(h) || h<=0, h=defaultHeight; end
    B(end+1)=struct('lat',lat,'lon',lon,'height',min(h,250)); %#ok<AGROW>
end
cacheFile=osmFile; cacheBuildings=B;
end

function drawOSMBuildings(ax,B,latlim,lonlim,roiW,roiH)
lat0=mean(latlim); lon0=mean(lonlim);
rawW=(lonlim(2)-lonlim(1))*111320*cosd(lat0); rawH=(latlim(2)-latlim(1))*110540;
sx=roiW/max(rawW,eps); sy=roiH/max(rawH,eps);
for i=1:numel(B)
    x=(B(i).lon-lonlim(1))*111320*cosd(lat0)*sx;
    y=(B(i).lat-latlim(1))*110540*sy;
    if x(1)~=x(end) || y(1)~=y(end), x(end+1)=x(1); y(end+1)=y(1); end
    n=numel(x)-1; z=B(i).height;
    patch(ax,x(1:end-1),y(1:end-1),z*ones(1,n),[0.33 0.33 0.33], ...
        'EdgeColor',[0.18 0.18 0.18],'LineWidth',0.25,'FaceAlpha',0.92);
    for j=1:n
        patch(ax,[x(j) x(j+1) x(j+1) x(j)],[y(j) y(j+1) y(j+1) y(j)], ...
            [0 0 z z],[0.42 0.42 0.42],'EdgeColor',[0.22 0.22 0.22], ...
            'LineWidth',0.20,'FaceAlpha',0.92);
    end
end
end

function s=formatInteger(x)
s=char(string(round(x))); s=regexprep(s,'(?<=\d)(?=(\d{3})+$)',',');
end

function S = setDefault(S,name,value)
if ~isfield(S,name) || isempty(S.(name))
    S.(name) = value;
end
end
