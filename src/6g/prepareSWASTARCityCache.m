function cacheInfo = prepareSWASTARCityCache(cfg, cityName)
%PREPARESWASTARCITYCACHE Build reusable CPU/RAM planning data for one city.
% Uses the same volume and OSM conventions as
% runDronePathPlanning3D_fromSINRVolume.m, but constructs finite-height
% building obstacles and multiple deterministic rooftop OD pairs.

arguments
    cfg struct
    cityName (1,1) string
end
C = cityDefinition(cityName,cfg);
b0File = fullfile(cfg.resultsDir,'Data',cityName,string(cfg.numberUEs), ...
    sprintf('SINR_3D_%s_%d_volumeField.mat',cityName,cfg.numberUEs));
b2File = fullfile(cfg.resultsDir,'B2_HybridVolume',cityName,string(cfg.numberUEs), ...
    sprintf('SINR_3D_%s_%d_B2Hybrid_volumeField.mat',cityName,cfg.numberUEs));
assert(isfile(b0File),'Missing B0 volume: %s',b0File);
assert(isfile(b2File),'Missing B2 hybrid volume: %s\nRun buildB2HybridVolumeFromResults first.',b2File);
B0 = load(b0File); B2 = load(b2File);
[xVec,yVec,zVec,b0Field] = unpackVolume(B0);
[x2,y2,z2,b2Field] = unpackVolume(B2);
assert(isequal(xVec,x2)&&isequal(yVec,y2)&&isequal(zVec,z2),'B0/B2 axes differ.');
assert(isequal(size(b0Field),size(b2Field)),'B0/B2 volume sizes differ.');
assert(all(b2Field(:)>=b0Field(:)-cfg.nonDegradationTolerance_dB | ...
    (~isfinite(b2Field(:))&~isfinite(b0Field(:)))), 'B2 hybrid field degrades B0.');

resourceDir = fullfile(cfg.projectRoot,'Dataset','6G','OpenStreetMaps');
addpath(resourceDir);
ROI = RegionOfInterest(fullfile(resourceDir,C.osmFile),C.latROILim,C.lonROILim);
ROI.buildings = process_osm_buildings(ROI.buildings);

lat0 = mean(C.latROILim); lon0 = mean(C.lonROILim);
mPerDegLat = 111320; mPerDegLon = 111320*cosd(lat0);
[buildingTable,rawHeights] = extractBuildings(ROI,lat0,lon0,mPerDegLat,mPerDegLon);
[Ny,Nx,Nz] = size(b0Field);
[Xg,Yg] = meshgrid(xVec,yVec);
latGrid = lat0+Yg/mPerDegLat;
lonGrid = lon0+Xg/mPerDegLon;

% Query building membership in chunks to avoid a very large nb-by-(Nx*Ny) array.
roofHeightGrid = zeros(Ny,Nx,'single');
latFlat = latGrid(:); lonFlat = lonGrid(:); roofFlat = roofHeightGrid(:);
chunk = cfg.obstacleMembershipChunk;
for first = 1:chunk:numel(latFlat)
    ids = first:min(first+chunk-1,numel(latFlat));
    M = ROI.isIndoor(latFlat(ids),lonFlat(ids));
    if isvector(M), M = reshape(M,[],numel(ids)); end
    if size(M,2) ~= numel(ids), M = M'; end
    nRows = min(size(M,1),numel(rawHeights));
    h = rawHeights(1:nRows);
    h(~isfinite(h)|h<0) = 0;
    weighted = single(M(1:nRows,:)).*single(h(:));
    roofFlat(ids) = max(weighted,[],1)';
end
roofHeightGrid = reshape(roofFlat,Ny,Nx);
obs = false(Ny,Nx,Nz);
for iz = 1:Nz
    obs(:,:,iz) = roofHeightGrid > single(zVec(iz)-cfg.roofClearance_m);
end

% Eligible endpoints are B0-covered rooftops, so B0/B2 comparisons use the
% same OD pairs and do not benefit from endpoint cherry-picking.
F0 = griddedInterpolant({yVec,xVec,zVec},double(b0Field),'linear','none');
roofSINR = F0(buildingTable.y_m,buildingTable.x_m,buildingTable.height_m);
keep = isfinite(roofSINR) & roofSINR>=cfg.sinrThreshold_dB & ...
    buildingTable.x_m>=min(xVec)&buildingTable.x_m<=max(xVec)& ...
    buildingTable.y_m>=min(yVec)&buildingTable.y_m<=max(yVec)& ...
    buildingTable.height_m>=min(zVec)&buildingTable.height_m<=max(zVec);
E = buildingTable(keep,:); E.b0RoofSINR_dB = roofSINR(keep);
assert(height(E)>=2,'Only %d interpolated-SINR-feasible rooftop endpoints remain.',height(E));

vox = zeros(height(E),3);
for i=1:height(E)
    vox(i,:) = metersToVox([E.x_m(i),E.y_m(i),E.height_m(i)],xVec,yVec,zVec);
    % The roof surface is traversable; snap upward if discretization puts it inside.
    while obs(vox(i,2),vox(i,1),vox(i,3)) && vox(i,3)<Nz
        vox(i,3)=vox(i,3)+1;
    end
end
E.ix=vox(:,1); E.iy=vox(:,2); E.iz=vox(:,3);
[~,ia] = unique(vox,'rows','stable'); E=E(ia,:); vox=vox(ia,:);

% Enforce feasibility on the exact planning voxel, not only at the
% interpolated roof coordinate. This prevents start/goal exceptions below
% the hard SINR threshold.
linE=sub2ind(size(b0Field),vox(:,2),vox(:,1),vox(:,3));
voxelSINR=double(b0Field(linE));
keepVoxel=~obs(linE)&isfinite(voxelSINR)&voxelSINR>=cfg.sinrThreshold_dB;
E=E(keepVoxel,:);vox=vox(keepVoxel,:);E.b0VoxelSINR_dB=voxelSINR(keepVoxel);
assert(height(E)>=2, ...
    'Only %d exact-voxel-feasible rooftop endpoints remain.',height(E));
pairs = selectDiversePairs(E,vox,cfg.numODPairs,cfg.randomSeed);

% Static obstacle-proximity term is computed once and reused by every run.
distToObs = single(bwdist(obs));
distToObs(distToObs==0) = 0.5;
obsPenalty = exp(-distToObs/single(cfg.obstacleDecay_vox));

cacheDir = fullfile(cfg.outputDir,'Cache'); if ~isfolder(cacheDir),mkdir(cacheDir);end
cacheFile = fullfile(cacheDir,sprintf('SWASTAR_Cache_%s_%d.mat',cityName,cfg.numberUEs));
metadata = struct('city',cityName,'numberUEs',cfg.numberUEs,'b0File',b0File, ...
    'b2File',b2File,'sinrThreshold_dB',cfg.sinrThreshold_dB, ...
    'numODPairs',height(pairs),'eligibleEndpoints',height(E), ...
    'randomSeed',cfg.randomSeed,'created',datetime('now'), ...
    'obstacleModel','finite-height OSM footprints');
save(cacheFile,'xVec','yVec','zVec','b0Field','b2Field','obs','obsPenalty','roofHeightGrid', ...
    'pairs','metadata','-v7.3');
cacheInfo = struct('city',cityName,'cacheFile',string(cacheFile), ...
    'gridSize',[Ny Nx Nz],'eligibleEndpoints',height(E),'pairs',height(pairs));
end

function C=cityDefinition(city,cfg)
C=struct;
switch city
    case "Tokyo"
        C.osmFile="Tokyo.osm"; C.latROILim=[35.68280 35.69460]; C.lonROILim=[139.72856 139.75384];
    case "SaoPaulo"
        % Permit the resource filename to differ from canonical result naming.
        f1=fullfile(cfg.projectRoot,'Dataset','6G','OpenStreetMaps','SaoPaulo.osm');
        if isfile(f1), C.osmFile="SaoPaulo.osm"; else, C.osmFile="AvenidaPaulista.osm"; end
        C.latROILim=[-23.569061 -23.560555]; C.lonROILim=[-46.657155 -46.647595];
    case "Chicago"
        C.osmFile="chicago.osm"; C.latROILim=[41.8781 41.8845]; C.lonROILim=[-87.6354 -87.6279];
    otherwise, error('Unknown city %s.',city);
end
end

function [x,y,z,v]=unpackVolume(S)
x=double(S.xVec(:)'); y=double(S.yVec(:)');
if isfield(S,'zRefined'),z=double(S.zRefined(:)');else,z=double(S.zVec(:)');end
v=single(S.volField);
end

function [T,hRaw]=extractBuildings(ROI,lat0,lon0,mLat,mLon)
if ~ismember('Height',string(ROI.buildings.Properties.VariableNames)),error('Building Height missing.');end
hRaw=ROI.buildings.Height;
if ~isnumeric(hRaw),hRaw=str2double(string(hRaw));end
hRaw=double(hRaw(:)); nb=height(ROI.buildings);
lat=nan(nb,1);lon=nan(nb,1);
try
    V=geotable2table(ROI.buildings,["latV","lonV"]);
    for i=1:nb
        a=V.latV{i};b=V.lonV{i};good=isfinite(a)&isfinite(b);
        if nnz(good)>=3,lat(i)=mean(a(good));lon(i)=mean(b(good));end
    end
catch
    for i=1:nb
        try
            a=ROI.buildings.Shape(i).Latitude;b=ROI.buildings.Shape(i).Longitude;
            good=isfinite(a)&isfinite(b);lat(i)=mean(a(good));lon(i)=mean(b(good));
        catch
        end
    end
end
good=isfinite(lat)&isfinite(lon)&isfinite(hRaw)&hRaw>0;
T=table(find(good),lat(good),lon(good),(lon(good)-lon0)*mLon, ...
    (lat(good)-lat0)*mLat,hRaw(good), ...
    'VariableNames',{'building_id','lat','lon','x_m','y_m','height_m'});
end

function v=metersToVox(p,x,y,z)
[~,ix]=min(abs(x-p(1)));[~,iy]=min(abs(y-p(2)));[~,iz]=min(abs(z-p(3)));v=[ix iy iz];
end

function P=selectDiversePairs(E,vox,nPairs,seed)
rng(seed,'twister'); n=height(E);
if n>400
    keep=randperm(n,400); E=E(keep,:);vox=vox(keep,:);n=height(E);
end
% Compute candidate pair distances directly. Avoid pdist/squareform because
% project folders can shadow MATLAB's pdist and cause input-signature errors.
[i,j]=find(triu(true(n),1));
dx=E.x_m(i)-E.x_m(j);dy=E.y_m(i)-E.y_m(j);dz=E.height_m(i)-E.height_m(j);
d=sqrt(dx.^2+dy.^2+dz.^2);
% Stratify lengths: 50% long, 25% medium, 25% short.
q33=prctile(d,33);q67=prctile(d,67);
long=find(d>=q67);mid=find(d>q33&d<q67);short=find(d<=q33);
[~,o]=sort(d(long),'descend');long=long(o);
[~,o]=sort(abs(d(mid)-median(d(mid))),'ascend');mid=mid(o);
[~,o]=sort(d(short),'ascend');short=short(o);
target=[ceil(.50*nPairs),floor(.25*nPairs)];target(3)=nPairs-sum(target);
usage=zeros(n,1);selected=false(numel(d),1);chosen=zeros(nPairs,2);candidate=zeros(nPairs,1);labels=strings(nPairs,1);k=0;
[k,usage,selected,chosen,candidate,labels]=takeCandidates(long,"Long",target(1),k,usage,selected,chosen,candidate,labels,i,j);
[k,usage,selected,chosen,candidate,labels]=takeCandidates(mid,"Medium",target(2),k,usage,selected,chosen,candidate,labels,i,j);
[k,usage,selected,chosen,candidate,labels]=takeCandidates(short,"Short",target(3),k,usage,selected,chosen,candidate,labels,i,j);
if k<nPairs
    [~,ord]=sort(d,'descend');
    [k,usage,selected,chosen,candidate,labels]=takeCandidates(ord,"Supplemental",nPairs-k,k,usage,selected,chosen,candidate,labels,i,j);
end
assert(k==nPairs,'Could not form %d distinct OD pairs.',nPairs);
P=table((1:nPairs)',E.building_id(chosen(:,1)),E.building_id(chosen(:,2)), ...
    E.x_m(chosen(:,1)),E.y_m(chosen(:,1)),E.height_m(chosen(:,1)), ...
    E.x_m(chosen(:,2)),E.y_m(chosen(:,2)),E.height_m(chosen(:,2)), ...
    vox(chosen(:,1),1),vox(chosen(:,1),2),vox(chosen(:,1),3), ...
    vox(chosen(:,2),1),vox(chosen(:,2),2),vox(chosen(:,2),3),d(candidate),labels, ...
    'VariableNames',{'pair_id','start_building','goal_building','start_x_m','start_y_m','start_z_m', ...
    'goal_x_m','goal_y_m','goal_z_m','start_ix','start_iy','start_iz','goal_ix','goal_iy','goal_iz', ...
    'direct_distance_m','distance_class'});
end

function [k,usage,selected,chosen,candidate,labels]=takeCandidates(order,label,wanted,k,usage,selected,chosen,candidate,labels,i,j)
% Select distinct OD pairs while minimizing endpoint reuse. Reuse is allowed
% when a city has fewer than 2*numODPairs feasible rooftops (e.g. Chicago).
added=0;
while added<wanted
    available=order(~selected(order));
    if isempty(available),break;end
    reuseScore=usage(i(available))+usage(j(available));
    [~,best]=min(reuseScore);q=available(best);a=i(q);b=j(q);
    k=k+1;added=added+1;chosen(k,:)=[a b];candidate(k)=q;labels(k)=label;
    selected(q)=true;usage(a)=usage(a)+1;usage(b)=usage(b)+1;
end
end
