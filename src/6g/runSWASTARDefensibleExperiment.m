function report = runSWASTARDefensibleExperiment(cfg)
%RUNSWASTARDEFENSIBLEEXPERIMENT CPEEE B0/B2 route and fleet experiment.
% CPU/RAM policy: cities are processed sequentially; independent OD/field
% jobs run in parfor. Each worker loads a city cache once through
% parallel.pool.Constant. Primary and secondary routes use SW-A* only.

arguments
    cfg struct
end
cfg = validateCfg(cfg);
if ~isfolder(cfg.outputDir), mkdir(cfg.outputDir); end
if cfg.useParallel
    p = gcp('nocreate');
    if isempty(p)
        if cfg.numWorkers>0, parpool('Processes',cfg.numWorkers); else, parpool('Processes'); end
    end
end

allSummary = table(); allPaths = struct([]); cityAudit = table();
for c = 1:numel(cfg.cities)
    city = cfg.cities(c);
    cacheFile = fullfile(cfg.outputDir,'Cache',sprintf('SWASTAR_Cache_%s_%d.mat',city,cfg.numberUEs));
    rebuild=cfg.rebuildCaches || ~isfile(cacheFile);
    if ~rebuild
        old=load(cacheFile,'pairs','metadata');
        rebuild=height(old.pairs)~=cfg.numODPairs || ...
            ~isfield(old.metadata,'sinrThreshold_dB') || ...
            old.metadata.sinrThreshold_dB~=cfg.sinrThreshold_dB || ...
            ~isfield(old.metadata,'randomSeed') || old.metadata.randomSeed~=cfg.randomSeed;
        if rebuild
            fprintf('Invalidating stale %s cache (pair count/threshold/seed changed).\n',city);
        end
    end
    if rebuild
        info = prepareSWASTARCityCache(cfg,city);
    else
        M=matfile(cacheFile);old=load(cacheFile,'pairs','metadata');
        info=struct('city',city,'cacheFile',string(cacheFile), ...
            'gridSize',size(M,'b0Field'), ...
            'eligibleEndpoints',old.metadata.eligibleEndpoints,'pairs',height(old.pairs));
    end
    cityAudit = [cityAudit; struct2table(info,'AsArray',true)]; %#ok<AGROW>
    K = load(cacheFile,'pairs'); nPairs = height(K.pairs);
    nJobs = nPairs*2; out = cell(nJobs,1);
    C = parallel.pool.Constant(@() load(cacheFile));
    if cfg.useParallel
        parfor j=1:nJobs
            out{j} = runRouteJob(C.Value,cfg,j);
        end
    else
        for j=1:nJobs, out{j}=runRouteJob(C.Value,cfg,j); end
    end
    delete(C);
    for j=1:nJobs
        allSummary = [allSummary; out{j}.summary]; %#ok<AGROW>
        % A no-field struct([]) cannot receive a struct with fields in some
        % MATLAB releases. Seed the array from the first completed job.
        if isempty(allPaths)
            allPaths = out{j}.paths;
        else
            allPaths(end+1) = out{j}.paths; %#ok<AGROW>
        end
    end
end

expectedRouteRows=numel(cfg.cities)*cfg.numODPairs*4;
assert(height(allSummary)==expectedRouteRows, ...
    'Expected %d route rows but produced %d.',expectedRouteRows,height(allSummary));
if cfg.hardSINRConstraint
    valid=allSummary.PathFound&isfinite(allSummary.BelowTargetFraction);
    assert(all(allSummary.BelowTargetFraction(valid)==0), ...
        'Hard-SINR validation failed: at least one returned path is below target.');
end

writetable(cityAudit,fullfile(cfg.outputDir,'SWASTAR_City_Audit.csv'));
writetable(allSummary,fullfile(cfg.outputDir,'SWASTAR_Route_Summary.csv'));
pairedComparison = makePairedComparison(allSummary);
writetable(pairedComparison,fullfile(cfg.outputDir,'SWASTAR_B0_B2_Paired_Comparison.csv'));
routePointDataset=buildSWASTARRoutePointDataset(allPaths,cfg);
writetable(routePointDataset,fullfile(cfg.outputDir,'SWASTAR_Route_Point_Dataset.csv'));
save(fullfile(cfg.outputDir,'SWASTAR_All_Paths.mat'),'allPaths','cfg','-v7.3');

if cfg.runFleet
    fleetSummary=evaluateSWAStarFleet(allPaths,cfg);
    writetable(fleetSummary,fullfile(cfg.outputDir,'SWASTAR_Fleet_Conflict_Summary.csv'));
else
    fleetSummary=table();
end

aggregate = aggregateResults(allSummary,fleetSummary);
writetable(aggregate.routes,fullfile(cfg.outputDir,'SWASTAR_Route_Aggregates.csv'));
if ~isempty(aggregate.fleet)
    writetable(aggregate.fleet,fullfile(cfg.outputDir,'SWASTAR_Fleet_Aggregates.csv'));
end
paperFigureManifest=table();mediaManifest=table();
save(fullfile(cfg.outputDir,'SWASTAR_Experiment_Report.mat'), ...
    'allSummary','pairedComparison','routePointDataset','fleetSummary', ...
    'aggregate','cityAudit','cfg','paperFigureManifest','mediaManifest','-v7.3');
writeTextSummary(cfg,allSummary,fleetSummary,aggregate);

% Save numeric outputs before media generation. Figures and codecs run
% sequentially for stability and can be resumed independently.
if cfg.exportPaperFigures
    paperFigureManifest=exportSWASTARPaperFigures(allSummary,pairedComparison,fleetSummary,cfg);
end
if cfg.exportPerSimulationMedia
    mediaManifest=exportSWASTARSimulationMedia(allPaths,cfg);
end
save(fullfile(cfg.outputDir,'SWASTAR_Experiment_Report.mat'), ...
    'allSummary','pairedComparison','routePointDataset','fleetSummary', ...
    'aggregate','cityAudit','cfg','paperFigureManifest','mediaManifest','-v7.3');
report = struct('routes',allSummary,'pairedComparison',pairedComparison, ...
    'routePoints',routePointDataset,'fleet',fleetSummary,'aggregate',aggregate, ...
    'paperFigureManifest',paperFigureManifest,'mediaManifest',mediaManifest, ...
    'outputDir',cfg.outputDir);
end

function out=runRouteJob(D,cfg,jobId)
pairId=ceil(jobId/2); fieldId=1+mod(jobId-1,2);
if fieldId==1, fieldName="B0"; field=D.b0Field; else, fieldName="B2Hybrid"; field=D.b2Field; end
P=D.pairs(pairId,:);
start=[P.start_ix P.start_iy P.start_iz]; goal=[P.goal_ix P.goal_iy P.goal_iz];
spacing=[median(diff(D.xVec)) median(diff(D.yVec)) median(diff(D.zVec))];
[cost,blocked]=makeCost(field,D.obs,D.obsPenalty,start,goal,cfg);
aCfg=struct('spacing_m',spacing,'heuristicWeight',cfg.heuristicWeight, ...
    'maxExpanded',cfg.maxExpanded,'preventCornerCutting',cfg.preventCornerCutting);
[primary,s1]=swaStar3DHeap(cost,blocked,start,goal,aCfg);

secondary=zeros(0,3);s2=emptyStats();
if ~isempty(primary)
    [cost2,blocked2]=applyDiversity(cost,blocked,primary,start,goal,cfg);
    [secondary,s2]=swaStar3DHeap(cost2,blocked2,start,goal,aCfg);
end
m1=routeMetrics(primary,field,D.b0Field,D.b2Field,D.xVec,D.yVec,D.zVec, ...
    cfg.sinrThreshold_dB,zeros(0,3));
m2=routeMetrics(secondary,field,D.b0Field,D.b2Field,D.xVec,D.yVec,D.zVec, ...
    cfg.sinrThreshold_dB,primary);
summary=[metricsRow(D.metadata.city,D.metadata.numberUEs,pairId,fieldName,"Primary",m1,s1); ...
         metricsRow(D.metadata.city,D.metadata.numberUEs,pairId,fieldName,"Secondary",m2,s2)];
out=struct;
out.summary=summary;
out.paths=struct('city',D.metadata.city,'numberUEs',D.metadata.numberUEs, ...
    'pairId',pairId,'field',fieldName,'startVox',start,'goalVox',goal, ...
    'primaryVox',primary,'secondaryVox',secondary, ...
    'primary_m',voxToMeters(primary,D.xVec,D.yVec,D.zVec), ...
    'secondary_m',voxToMeters(secondary,D.xVec,D.yVec,D.zVec), ...
    'primaryFieldSINR_dB',samplePath(primary,field), ...
    'secondaryFieldSINR_dB',samplePath(secondary,field), ...
    'primaryB0SINR_dB',samplePath(primary,D.b0Field), ...
    'secondaryB0SINR_dB',samplePath(secondary,D.b0Field), ...
    'primaryB2SINR_dB',samplePath(primary,D.b2Field), ...
    'secondaryB2SINR_dB',samplePath(secondary,D.b2Field));
end

function [cost,blocked]=makeCost(field,obs,obsPenalty,start,goal,cfg)
x=double(field); finite=isfinite(x);
switch lower(string(cfg.sinrCostMode))
    case "physical"
        assert(cfg.sinrComfort_dB>cfg.sinrThreshold_dB, ...
            'cfg.sinrComfort_dB must exceed cfg.sinrThreshold_dB.');
        % Common physical mapping for B0 and B2. Absolute B2 SINR gains are
        % preserved instead of being cancelled by per-field percentiles.
        normSinr=(x-cfg.sinrThreshold_dB) ./ ...
            (cfg.sinrComfort_dB-cfg.sinrThreshold_dB);
        normSinr=min(max(normSinr,0),1);
    case "percentile"
        vals=x(finite);lo=prctile(vals,5);hi=prctile(vals,95);
        normSinr=min(max((x-lo)/max(hi-lo,eps),0),1);
    otherwise
        error('Unknown cfg.sinrCostMode: %s',cfg.sinrCostMode);
end
sinrPenalty=1-normSinr;sinrPenalty(~finite)=1;
cost=single(cfg.wLen+cfg.wObstacle*double(obsPenalty)+cfg.wSINR*sinrPenalty);
blocked=logical(obs)|~finite;
if cfg.hardSINRConstraint, blocked=blocked|(x<cfg.sinrThreshold_dB);end
assert(~blocked(start(2),start(1),start(3)), ...
    'Start voxel violates obstacle/SINR constraints. Rebuild the city cache.');
assert(~blocked(goal(2),goal(1),goal(3)), ...
    'Goal voxel violates obstacle/SINR constraints. Rebuild the city cache.');
end

function [cost2,blocked2]=applyDiversity(cost,blocked,path,start,goal,cfg)
mask=false(size(blocked));
idx=sub2ind(size(mask),path(:,2),path(:,1),path(:,3));mask(idx)=true;
d=single(bwdist(mask));
release=endpointReleaseMask(size(mask),start,goal,cfg.endpointReleaseRadius_vox);
if cfg.diversityMode=="hard"
    blocked2=blocked|(d<=cfg.diversityRadius_vox & ~release);
    cost2=cost;
else
    blocked2=blocked;
    cost2=cost+single(cfg.wDiversity)*exp(-d/max(single(cfg.diversityRadius_vox),eps('single')));
end
blocked2(start(2),start(1),start(3))=false;blocked2(goal(2),goal(1),goal(3))=false;
end

function release=endpointReleaseMask(sz,start,goal,r)
% Mark only two small local cubes; avoid allocating full-grid coordinate arrays.
release=false(sz);
releaseOne(start);releaseOne(goal);
    function releaseOne(v)
        xr=max(1,v(1)-r):min(sz(2),v(1)+r);
        yr=max(1,v(2)-r):min(sz(1),v(2)+r);
        zr=max(1,v(3)-r):min(sz(3),v(3)+r);
        [yy,xx,zz]=ndgrid(yr,xr,zr);
        local=(xx-v(1)).^2+(yy-v(2)).^2+(zz-v(3)).^2<=r^2;
        tmp=release(yr,xr,zr);tmp(local)=true;release(yr,xr,zr)=tmp;
    end
end

function m=routeMetrics(path,field,b0,b2,x,y,z,thr,primary)
m=struct('found',~isempty(path),'nodes',size(path,1),'length_m',NaN, ...
    'minSINR_dB',NaN,'p05SINR_dB',NaN,'meanSINR_dB',NaN,'belowTargetFraction',NaN, ...
    'recoveredVoxelFraction',NaN,'exactPrimaryOverlap',NaN,'minSeparation_m',NaN);
if isempty(path),return;end
P=voxToMeters(path,x,y,z); if size(P,1)>1,m.length_m=sum(vecnorm(diff(P),2,2));else,m.length_m=0;end
idx=sub2ind(size(field),path(:,2),path(:,1),path(:,3));s=double(field(idx));
m.minSINR_dB=min(s);m.p05SINR_dB=prctile(s,5);m.meanSINR_dB=mean(s);m.belowTargetFraction=mean(s<thr);
m.recoveredVoxelFraction=mean(double(b0(idx))<thr & double(b2(idx))>=thr);
if ~isempty(primary)
    ip=sub2ind(size(field),primary(:,2),primary(:,1),primary(:,3));
    m.exactPrimaryOverlap=mean(ismember(idx,ip));
    A=P;B=voxToMeters(primary,x,y,z);
    trim=min(3,floor((min(size(A,1),size(B,1))-1)/2));
    if trim>0,A=A(1+trim:end-trim,:);B=B(1+trim:end-trim,:);end
    if ~isempty(A)&&~isempty(B)
        best=Inf;
        for q=1:size(A,1),best=min(best,min(vecnorm(B-A(q,:),2,2)));end
        m.minSeparation_m=best;
    end
end
end

function T=metricsRow(city,n,pairId,field,route,m,s)
T=table(string(city),n,pairId,string(field),string(route),m.found,m.nodes,m.length_m, ...
    m.minSINR_dB,m.p05SINR_dB,m.meanSINR_dB,m.belowTargetFraction, ...
    m.recoveredVoxelFraction,m.exactPrimaryOverlap,m.minSeparation_m, ...
    s.expandedNodes,s.generatedEntries,s.pathCost,s.runtime_s,string(s.termination), ...
    'VariableNames',{'City','UECount','PairID','RadioField','RouteType','PathFound','PathNodes', ...
    'Length_m','MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction', ...
    'RecoveredVoxelFraction','ExactPrimaryOverlap','MinSeparation_m','ExpandedNodes', ...
    'GeneratedEntries','PathCost','Runtime_s','Termination'});
end

function s=emptyStats()
s=struct('reachedGoal',false,'expandedNodes',0,'generatedEntries',0,'pathCost',Inf,'runtime_s',0,'termination',"primaryMissing");
end

function P=voxToMeters(V,x,y,z)
if isempty(V),P=zeros(0,3);else,P=[x(V(:,1))' y(V(:,2))' z(V(:,3))'];end
end

function values=samplePath(path,volume)
if isempty(path),values=zeros(0,1);return;end
idx=sub2ind(size(volume),path(:,2),path(:,1),path(:,3));
values=double(volume(idx));
end

function P=makePairedComparison(R)
B0=R(R.RadioField=="B0",:);B2=R(R.RadioField=="B2Hybrid",:);
rows=cell(height(B0),1);
for i=1:height(B0)
    j=find(B2.City==B0.City(i)&B2.PairID==B0.PairID(i)&B2.RouteType==B0.RouteType(i),1);
    assert(~isempty(j),'Missing paired B2 row.');
    rows{i}=table(B0.City(i),B0.UECount(i),B0.PairID(i),B0.RouteType(i), ...
        B0.PathFound(i),B2.PathFound(j),~B0.PathFound(i)&B2.PathFound(j), ...
        B0.Length_m(i),B2.Length_m(j),B2.Length_m(j)-B0.Length_m(i), ...
        B0.P05SINR_dB(i),B2.P05SINR_dB(j),B2.RecoveredVoxelFraction(j), ...
        'VariableNames',{'City','UECount','PairID','RouteType','B0Found','B2Found', ...
        'NewlyConnectedByB2','B0Length_m','B2Length_m','LengthChange_m', ...
        'B0P05SINR_dB','B2P05SINR_dB','B2RecoveredVoxelFraction'});
end
P=vertcat(rows{:});
end

function agg=aggregateResults(R,F)
[g,city,field,route]=findgroups(R.City,R.RadioField,R.RouteType);
agg.routes=table(city,field,route,splitapply(@numel,R.PairID,g), ...
    splitapply(@mean,R.PathFound,g),splitapply(@mean,R.Length_m,g), ...
    splitapply(@mean,R.P05SINR_dB,g),splitapply(@mean,R.RecoveredVoxelFraction,g), ...
    splitapply(@mean,R.ExactPrimaryOverlap,g),splitapply(@mean,R.Runtime_s,g), ...
    'VariableNames',{'City','RadioField','RouteType','Runs','PathExistenceRate','MeanLength_m', ...
    'MeanP05SINR_dB','MeanRecoveredVoxelFraction','MeanPrimaryOverlap','MeanRuntime_s'});
if isempty(F),agg.fleet=table();return;end
[g,city,field,policy,fleet]=findgroups(F.City,F.RadioField,F.Policy,F.FleetSize);
agg.fleet=table(city,field,policy,fleet,splitapply(@mean,F.ConflictPairTimeCount,g), ...
    splitapply(@mean,F.MinPairDistance_m,g),splitapply(@mean,F.PeakSegmentOccupancy,g), ...
    'VariableNames',{'City','RadioField','Policy','FleetSize','MeanConflictPairTimeCount', ...
    'MeanMinPairDistance_m','MeanPeakSegmentOccupancy'});
end

function writeTextSummary(cfg,R,F,A)
f=fullfile(cfg.outputDir,'SWASTAR_Experiment_Summary.txt');fid=fopen(f,'w');c=onCleanup(@()fclose(fid));
fprintf(fid,'CPEEE SW-A* B0/B2 experiment\nGenerated: %s\n\n',string(datetime('now')));
fprintf(fid,'Cities: %s\n',strjoin(cfg.cities,', '));fprintf(fid,'UE density: %d\n',cfg.numberUEs);
fprintf(fid,'OD pairs per city: %d\nSINR target: %.1f dB\n',cfg.numODPairs,cfg.sinrThreshold_dB);
fprintf(fid,'SINR cost mode: %s\nSINR comfort level: %.1f dB\n',cfg.sinrCostMode,cfg.sinrComfort_dB);
fprintf(fid,'Route rows: %d\nFleet replay rows: %d\n',height(R),height(F));
fprintf(fid,'Hard SINR constraint: %d\nDiversity mode/radius: %s / %.1f voxels\n', ...
    cfg.hardSINRConstraint,cfg.diversityMode,cfg.diversityRadius_vox);
fprintf(fid,'\nInterpretation: fleet results are conflict indicators, not certified collision avoidance.\n');
clear c
end

function cfg=validateCfg(cfg)
required={'projectRoot','resultsDir','outputDir','cities','numberUEs','numODPairs'};
for k=1:numel(required),assert(isfield(cfg,required{k}),'Missing cfg.%s',required{k});end
defaults=struct('useParallel',true,'numWorkers',0,'rebuildCaches',false,'sinrThreshold_dB',5, ...
    'sinrCostMode',"physical",'sinrComfort_dB',15,'runFleet',true, ...
    'wLen',1,'wObstacle',10,'wSINR',2,'obstacleDecay_vox',3,'hardSINRConstraint',true, ...
    'diversityMode',"hard",'diversityRadius_vox',2,'endpointReleaseRadius_vox',3, ...
    'wDiversity',20,'heuristicWeight',1,'maxExpanded',2e6,'preventCornerCutting',true, ...
    'roofClearance_m',0,'obstacleMembershipChunk',4000,'randomSeed',20260909, ...
    'nonDegradationTolerance_dB',1e-5,'fleetSizes',[10 25 50],'fleetSeeds',1:5, ...
    'droneSpeed_mps',12,'departureWindow_s',30,'fleetDt_s',1, ...
    'safetyDistance_m',10,'occupancySegments',20, ...
    'exportPaperFigures',true,'exportPerSimulationMedia',true, ...
    'exportAnimations',true,'resumeMedia',false,'mediaVisible',"off", ...
    'staticResolutionDPI',220,'animationFleetSize',10, ...
    'animationDepartureSpan_s',24,'animationFrames',72,'animationFPS',12);
names=fieldnames(defaults);for k=1:numel(names),if ~isfield(cfg,names{k}),cfg.(names{k})=defaults.(names{k});end,end
cfg.cities=string(cfg.cities);cfg.projectRoot=string(cfg.projectRoot);cfg.resultsDir=string(cfg.resultsDir);cfg.outputDir=string(cfg.outputDir);
end
