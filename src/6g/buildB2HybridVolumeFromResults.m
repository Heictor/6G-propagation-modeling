function report = buildB2HybridVolumeFromResults(b0VolumeFile, enrichedB0Csv, b2PerRecordCsv, outputFile)
%BUILDB2HYBRIDVOLUMEFROMRESULTS Interpolate nonnegative B2 gain onto B0 grid.
% The B0 volume is preserved exactly and only the safe hybrid gain
% max(SINR_DFT-SINR_B0,0) is interpolated. This is not a B3 power/beam model.
%
% The enriched CSV must provide ue_id, height_m, lat, lon and baseline SINR.
% The B2 per-record CSV must provide ue_id, height_m and either hybrid SINR
% or both B0 and DFT64 SINR. Column aliases are detected case-insensitively.

arguments
    b0VolumeFile (1,1) string
    enrichedB0Csv (1,1) string
    b2PerRecordCsv (1,1) string
    outputFile (1,1) string
end
assert(isfile(b0VolumeFile),'Missing B0 volume: %s',b0VolumeFile);
assert(isfile(enrichedB0Csv),'Missing enriched B0 CSV: %s',enrichedB0Csv);
assert(isfile(b2PerRecordCsv),'Missing B2 per-record CSV: %s',b2PerRecordCsv);

V = load(b0VolumeFile);
required = ["xVec","yVec","volField"];
for q = required, assert(isfield(V,q),'B0 volume lacks %s.',q); end
if isfield(V,'zRefined'), zVec = double(V.zRefined(:)');
elseif isfield(V,'zVec'), zVec = double(V.zVec(:)');
else, error('B0 volume lacks zRefined/zVec.'); end
xVec = double(V.xVec(:)'); yVec = double(V.yVec(:)');
b0Volume = single(V.volField);

E = readtable(enrichedB0Csv,'VariableNamingRule','preserve');
A = readtable(b2PerRecordCsv,'VariableNamingRule','preserve');

Ekey = canonicalNumeric(E,{'ue_id','UE_ID','UEId','ueId'});
Eh = canonicalNumeric(E,{'height_m','Height_m','height','Height'});
Elat = canonicalNumeric(E,{'lat','latitude','Latitude'});
Elon = canonicalNumeric(E,{'lon','longitude','Longitude'});
Eb0 = canonicalNumeric(E,{'sinr_dB','SINR_dB','sinr_db','B0SINR_dB','SINR_B0_dB'});
Akey = canonicalNumeric(A,{'ue_id','UE_ID','UEId','ueId'});
Ah = canonicalNumeric(A,{'height_m','Height_m','height','Height'});

hybridName = findVariable(A,{'HybridSINR_dB','SINR_Hybrid_dB','Hybrid_SINR_dB','hybrid_sinr_db'},false);
if strlength(hybridName) > 0
    Ahybrid = double(A.(hybridName));
else
    Adft = canonicalNumeric(A,{'B2SINR_dB','DFTSINR_dB','DFT64SINR_dB','SINR_DFT_dB','SINR_B2_dB','SelectedSINR_dB'});
    aB0Name = findVariable(A,{'B0SINR_dB','SINR_B0_dB','BaselineSINR_dB','sinr_B0'},false);
    if strlength(aB0Name) > 0
        Ab0 = double(A.(aB0Name));
        Ahybrid = max(Adft,Ab0);
    else
        % The enriched table supplies the matching B0 value after the join.
        Ahybrid = Adft;
    end
end

TE = table(Ekey(:),Eh(:),Elat(:),Elon(:),Eb0(:), ...
    'VariableNames',{'ue_id','height_m','lat','lon','b0_sinr'});
TA = table(Akey(:),Ah(:),Ahybrid(:),'VariableNames',{'ue_id','height_m','hybrid_sinr'});
TE = rmmissing(TE);
TA = rmmissing(TA,'DataVariables',{'ue_id','height_m','hybrid_sinr'});
assert(height(unique(TE(:,{'ue_id','height_m'}),'rows')) == height(TE), ...
    'Duplicate keys in enriched B0 CSV.');
assert(height(unique(TA(:,{'ue_id','height_m'}),'rows')) == height(TA), ...
    'Duplicate keys in B2 CSV.');
T = innerjoin(TE,TA,'Keys',{'ue_id','height_m'});
assert(~isempty(T),'No matching (ue_id,height_m) keys between B0 and B2 files.');

% Enforce the safe supervisory policy after alignment, whether the B2 CSV
% carried a baseline column or only the selected DFT64 SINR.
bad = ~isfinite(T.hybrid_sinr);
T.hybrid_sinr(bad) = T.b0_sinr(bad);
T.hybrid_sinr = max(T.hybrid_sinr,T.b0_sinr);
T.delta_dB = max(0,T.hybrid_sinr-T.b0_sinr);

[lat0,lon0] = knownOrInferredOrigin(E,Elat,Elon,xVec,yVec);
mPerDegLat = 111320;
mPerDegLon = 111320*cosd(lat0);
T.x_m = (T.lon-lon0)*mPerDegLon;
T.y_m = (T.lat-lat0)*mPerDegLat;

sourceHeights = sort(unique(T.height_m(isfinite(T.height_m))));
[Ny,Nx,Nz] = size(b0Volume);
[Xg,Yg] = meshgrid(xVec,yVec);
deltaCoarse = zeros(Ny,Nx,numel(sourceHeights),'single');
for k = 1:numel(sourceHeights)
    Q = T(abs(T.height_m-sourceHeights(k)) < 1e-8,:);
    good = isfinite(Q.x_m)&isfinite(Q.y_m)&isfinite(Q.delta_dB);
    assert(nnz(good)>=3,'Too few records at height %.3f m.',sourceHeights(k));
    F = scatteredInterpolant(Q.x_m(good),Q.y_m(good),Q.delta_dB(good), ...
        'natural','nearest');
    deltaCoarse(:,:,k) = single(max(0,F(Xg,Yg)));
end

% Linear altitude interpolation without a large temporary matrix.
deltaVolume = zeros(Ny,Nx,Nz,'single');
for iz = 1:Nz
    z = zVec(iz);
    if z <= sourceHeights(1)
        deltaVolume(:,:,iz) = deltaCoarse(:,:,1);
    elseif z >= sourceHeights(end)
        deltaVolume(:,:,iz) = deltaCoarse(:,:,end);
    else
        hi = find(sourceHeights>=z,1,'first'); lo = hi-1;
        a = (z-sourceHeights(lo))/(sourceHeights(hi)-sourceHeights(lo));
        deltaVolume(:,:,iz) = (1-single(a))*deltaCoarse(:,:,lo)+single(a)*deltaCoarse(:,:,hi);
    end
end
volField = b0Volume + deltaVolume; %#ok<NASGU>
zRefined = zVec; %#ok<NASGU>
metadata = struct('method','B0 plus interpolated nonnegative hybrid gain', ...
    'b0VolumeFile',b0VolumeFile,'enrichedB0Csv',enrichedB0Csv, ...
    'b2PerRecordCsv',b2PerRecordCsv,'matchedRecords',height(T), ...
    'meanRecordGain_dB',mean(T.delta_dB),'maxRecordGain_dB',max(T.delta_dB), ...
    'nondegradationTolerance_dB',1e-6); %#ok<NASGU>

outDir = fileparts(outputFile); if strlength(outDir)>0 && ~isfolder(outDir), mkdir(outDir); end
save(outputFile,'xVec','yVec','zRefined','volField','deltaVolume','metadata','-v7.3');
report = metadata;
report.outputFile = outputFile;
report.minGridGain_dB = double(min(deltaVolume,[],'all'));
report.maxGridGain_dB = double(max(deltaVolume,[],'all'));
assert(report.minGridGain_dB >= -1e-6,'Hybrid interpolation violated nondegradation.');
end

function x = canonicalNumeric(T,aliases)
name = findVariable(T,aliases,true);
x = T.(name);
if ~isnumeric(x), x = str2double(string(x)); else, x = double(x); end
x = x(:);
end

function name = findVariable(T,aliases,required)
names = string(T.Properties.VariableNames);
canon = lower(regexprep(names,'[^a-zA-Z0-9]',''));
want = lower(regexprep(string(aliases),'[^a-zA-Z0-9]',''));
idx = find(ismember(canon,want),1);
if isempty(idx)
    if required, error('Missing required column. Accepted aliases: %s',strjoin(string(aliases),', ')); end
    name = "";
else
    name = names(idx);
end
end

function [lat0,lon0] = knownOrInferredOrigin(E,lat,lon,xVec,yVec)
cityName=findVariable(E,{'city','City'},false);
city="";
if strlength(cityName)>0
    cityValues=E.(cityName);
    city=lower(regexprep(string(cityValues(1)),'[^a-zA-Z]',''));
end
switch city
    case "tokyo", lat0=mean([35.68280 35.69460]);lon0=mean([139.72856 139.75384]);
    case {"saopaulo","avenidapaulista","anevindapaulista"}, lat0=mean([-23.569061 -23.560555]);lon0=mean([-46.657155 -46.647595]);
    case "chicago", lat0=mean([41.8781 41.8845]);lon0=mean([-87.6354 -87.6279]);
    otherwise
        % Fallback when city metadata is absent.
        latMed=median(lat,'omitnan');lonMed=median(lon,'omitnan');
        lat0=latMed-median(yVec,'omitnan')/111320;
        lon0=lonMed-median(xVec,'omitnan')/(111320*cosd(lat0));
end
end
