%% run_KBS_Fig06_routes
% Targeted regeneration and export for KBS Figure 6.
% Place this file in the KBS_SWASTAR_Benchmark project root and run it there.
% It regenerates only three selected missions: Hard-SINR A*, LCB-A*, and
% one registered SSWO-FR seed per mission. It does NOT run the full campaign.

clearvars; clc;

projectRoot = fileparts(mfilename('fullpath'));
if strlength(string(projectRoot)) == 0
    projectRoot = pwd;
end

assert(isfile(fullfile(projectRoot,'kbsStage2AStar.m')), ...
    'Place this script in the KBS_SWASTAR_Benchmark project root.');

% Root only: do not add Backup_* or _install_* copies that can shadow files.
cd(projectRoot);
addpath(projectRoot,'-begin');
clear kbsStage2AStar kbsStage2LCBPlan kbsSSWOPlan3D;

assert(strcmp(which('kbsStage2AStar'),fullfile(projectRoot,'kbsStage2AStar.m')), ...
    'MATLAB is not resolving the root kbsStage2AStar.m.');
assert(strcmp(which('kbsStage2LCBPlan'),fullfile(projectRoot,'kbsStage2LCBPlan.m')), ...
    'MATLAB is not resolving the root kbsStage2LCBPlan.m.');
assert(strcmp(which('kbsSSWOPlan3D'),fullfile(projectRoot,'kbsSSWOPlan3D.m')), ...
    'MATLAB is not resolving the root kbsSSWOPlan3D.m.');

caseRoot = kbsRepositoryPath('cases');
outDir = kbsRepositoryPath('results','KBS_Fig06_Routes_v1');
if ~isfolder(outDir), mkdir(outDir); end

% Frozen configuration from Stage 2 v10.1.2.
cfg = struct;
cfg.lengthBudgetRatio = 1.10;
cfg.floorTolerance_dB = 0.10;
cfg.astarMaxExpanded = 2e6;
cfg.lcbMaxSearches = 12;

cfg.sswo = struct;
cfg.sswo.populationSize = 50;
cfg.sswo.maxIterations = 500;
cfg.sswo.minPopulation = 50;
cfg.sswo.TR = 0.7;
cfg.sswo.Cr = 0.02;
cfg.sswo.totalWaypoints = 22;
cfg.sswo.replicates = 25;
cfg.sswo.sampleStepFraction = 0.5;
cfg.sswo.lengthBudgetRatio = 1.10;
cfg.sswo.allowWarmStartFallback = true;
cfg.sswo.representation = "baseline_anchor_spherical_offsets_v1";
cfg.sswo.maxOffset_m = 80;
cfg.sswo.projectionRadius_vox = 5;
cfg.sswo.localDetourRatio = 1.50;
cfg.sswo.noMovePenalty = 1000;
cfg.sswo.astarMaxExpanded = cfg.astarMaxExpanded;
cfg.sswo.maxExpanded = cfg.astarMaxExpanded;

% Recover the exact frozen objective weights from the completed Stage 2
% report instead of guessing or silently changing the SSWO-FR objective.
cfg.sswo = hydrateSSWOConfig(cfg.sswo,projectRoot);

% Expected scalar outputs from the frozen campaign, used only for audit.
missions = struct( ...
    'file', { ...
        'Chicago_B2Hybrid_Rooftop_08dB.mat', ...
        'SaoPaulo_B2Hybrid_Rooftop_10dB.mat', ...
        'Tokyo_B2Hybrid_Rooftop_05dB.mat'}, ...
    'caseId', { ...
        'Chicago_B2Hybrid_Rooftop_08dB', ...
        'SaoPaulo_B2Hybrid_Rooftop_10dB', ...
        'Tokyo_B2Hybrid_Rooftop_05dB'}, ...
    'cityLabel', {'Chicago','Sao Paulo','Tokyo'}, ...
    'pairId', {'T08_015','T10_003','6'}, ...
    'threshold', {8,10,5}, ...
    'seed', {21285931,21713931,20916951}, ...
    'expectedHard', { ...
        [439.685933,8.104372,8.633937], ...
        [379.284282,10.178240,10.298240], ...
        [1204.864636,5.342047,7.034202]}, ...
    'expectedLCB', { ...
        [483.073228,11.865119,11.970549], ...
        [404.131438,13.590215,13.694073], ...
        [1232.576121,8.945314,9.472943]}, ...
    'expectedSSWO', { ...
        [439.630029,8.793676,10.056948], ...
        [378.159842,10.371999,10.443990], ...
        [1281.982907,8.439251,8.670871]});

routes = struct('Case',{},'PairID',{},'Method',{},'Seed',{}, ...
    'PathXYZ',{},'Stats',{});
allRows = table;
summaryRows = table;
casePlot = struct('Case',{},'CityLabel',{},'PairID',{}, ...
    'Threshold_dB',{},'Obs',{},'Sinr_dB',{},'Spacing',{}, ...
    'ArrayOrder',{},'Paths',{},'Stats',{},'PairRow',{});

for i = 1:numel(missions)
    M = missions(i);
    caseFile = fullfile(caseRoot,M.file);
    assert(isfile(caseFile),'Missing case file: %s',caseFile);

    fprintf('\n============================================================\n');
    fprintf('%s | pair %s | threshold %.0f dB\n',M.caseId,M.pairId,M.threshold);
    fprintf('============================================================\n');

    S = load(caseFile,'caseData');
    C = normalizeCase(S.caseData,M.caseId,M.threshold);
    [pairRow,startXYZ,goalXYZ] = selectPair(C.pairs,M.pairId);

    fprintf('Start: [%g %g %g] | Goal: [%g %g %g]\n',startXYZ,goalXYZ);
    assert(all(startXYZ >= 1) && all(goalXYZ >= 1), ...
        'Endpoint indices must be positive.');

    cacheFile = fullfile(outDir,sprintf('Checkpoint_%s_%s_seed%.0f.mat', ...
        M.caseId,M.pairId,M.seed));
    if isfile(cacheFile)
        fprintf('Resuming completed mission from %s\n',cacheFile);
        K=load(cacheFile);
        needed={'hardOut','hardPath','hardStats','lcbOut','lcbPath', ...
            'lcbStats','sswoOut','sswoPath','sswoStats','arrayOrder'};
        assert(all(isfield(K,needed)),'Incomplete Figure 6 mission checkpoint.');
        hardOut=K.hardOut; hardPath=K.hardPath; hardStats=K.hardStats;
        lcbOut=K.lcbOut; lcbPath=K.lcbPath; lcbStats=K.lcbStats;
        sswoOut=K.sswoOut; sswoPath=K.sswoPath; sswoStats=K.sswoStats;
        arrayOrder=K.arrayOrder;
        auditStats('Hard-SINR A*',hardStats,M.expectedHard);
        auditStats('LCB-A*',lcbStats,M.expectedLCB);
        auditStats('SSWO-FR',sswoStats,M.expectedSSWO);
    else
        % Hard-SINR A*.
        fprintf('[1/3] Running Hard-SINR A*...\n');
        hardOut = kbsStage2AStar(C.obs,C.sinr_dB,startXYZ,goalXYZ, ...
            C.spacing,M.threshold,cfg.astarMaxExpanded);
        hardPath = extractRoute(hardOut,size(C.sinr_dB));
        arrayOrder = detectArrayOrder(hardPath,C.sinr_dB,C.spacing, ...
            M.threshold,M.expectedHard);
        fprintf('  selected SINR array index order: [%d %d %d]\n',arrayOrder);
        hardStats = routeStats(hardPath,C.sinr_dB,C.spacing,M.threshold,arrayOrder);
        auditStats('Hard-SINR A*',hardStats,M.expectedHard);

        % LCB-A*.
        fprintf('[2/3] Running LCB-A*...\n');
        lcbOut = kbsStage2LCBPlan(C.obs,C.sinr_dB,startXYZ,goalXYZ, ...
            C.spacing,M.threshold,cfg,hardOut);
        lcbPath = extractRoute(lcbOut,size(C.sinr_dB));
        lcbStats = routeStats(lcbPath,C.sinr_dB,C.spacing,M.threshold,arrayOrder);
        auditStats('LCB-A*',lcbStats,M.expectedLCB);

        % SSWO-FR, one registered seed only.
        fprintf('[3/3] Running SSWO-FR seed %.0f...\n',M.seed);
        sswoOut = kbsSSWOPlan3D(C.obs,C.sinr_dB,startXYZ,goalXYZ, ...
            C.spacing,M.threshold,hardStats.Length_m,hardPath,cfg.sswo,M.seed);
        sswoPath = extractRoute(sswoOut,size(C.sinr_dB));
        sswoStats = routeStats(sswoPath,C.sinr_dB,C.spacing,M.threshold,arrayOrder);
        auditStats('SSWO-FR',sswoStats,M.expectedSSWO);
        save(cacheFile,'hardOut','hardPath','hardStats','lcbOut','lcbPath', ...
            'lcbStats','sswoOut','sswoPath','sswoStats','arrayOrder','-v7.3');
        fprintf('Saved mission checkpoint: %s\n',cacheFile);
    end

    methods = {'Hard-SINR A*','LCB-A*','SSWO-FR'};
    paths = {hardPath,lcbPath,sswoPath};
    stats = {hardStats,lcbStats,sswoStats};
    seeds = [NaN,NaN,M.seed];
    expected = {M.expectedHard,M.expectedLCB,M.expectedSSWO};

    for j = 1:3
        T = routeTable(M.caseId,M.pairId,methods{j},seeds(j), ...
            paths{j},C.sinr_dB,C.spacing,arrayOrder);
        allRows = [allRows; T]; %#ok<AGROW>

        safeMethod = regexprep(methods{j},'[^A-Za-z0-9]+','_');
        routeFile = fullfile(outDir,sprintf('%s__Pair_%s__%s.csv', ...
            M.caseId,M.pairId,safeMethod));
        writetable(T,routeFile);

        E = expected{j}; R = stats{j};
        one = table(string(M.caseId),string(M.pairId),string(methods{j}), ...
            seeds(j),R.Length_m,R.MinSINR_dB,R.P05SINR_dB,R.NodeCount, ...
            E(1),E(2),E(3),R.Length_m-E(1),R.MinSINR_dB-E(2), ...
            R.P05SINR_dB-E(3), ...
            'VariableNames',{'Case','PairID','Method','Seed','Length_m', ...
            'MinSINR_dB','P05SINR_dB','NodeCount','ExpectedLength_m', ...
            'ExpectedMinSINR_dB','ExpectedP05SINR_dB','LengthError_m', ...
            'MinSINRError_dB','P05SINRError_dB'});
        summaryRows = [summaryRows; one]; %#ok<AGROW>

        r = struct;
        r.Case = M.caseId; r.PairID = M.pairId; r.Method = methods{j};
        r.Seed = seeds(j); r.PathXYZ = paths{j}; r.Stats = stats{j};
        routes(end+1,1) = r; %#ok<SAGROW>
    end

    cp = struct;
    cp.Case = M.caseId; cp.CityLabel = M.cityLabel; cp.PairID = M.pairId;
    cp.Threshold_dB = M.threshold; cp.Obs = C.obs;
    cp.Sinr_dB = C.sinr_dB; cp.Spacing = C.spacing;
    cp.ArrayOrder = arrayOrder;
    cp.Paths = paths; cp.Stats = stats; cp.PairRow = pairRow;
    casePlot(end+1,1) = cp; %#ok<SAGROW>
end

writetable(allRows,fullfile(outDir,'Fig06_All_Route_Coordinates.csv'));
writetable(summaryRows,fullfile(outDir,'Fig06_Route_Audit.csv'));
save(fullfile(outDir,'Fig06_Route_Data.mat'), ...
    'routes','summaryRows','missions','cfg','-v7.3');

makeFigure6(casePlot,outDir);

fprintf('\nPASS: Figure 6 route bundle written to:\n%s\n',outDir);
fprintf('Upload these files back to the manuscript workflow:\n');
fprintf('  Fig06_Representative_Routes.pdf\n');
fprintf('  Fig06_Representative_Routes.png\n');
fprintf('  Fig06_All_Route_Coordinates.csv\n');
fprintf('  Fig06_Route_Audit.csv\n');
fprintf('  Fig06_Route_Data.mat\n');

%% Local helpers
function C = normalizeCase(raw,caseId,threshold)
    C = struct;
    if isfield(raw,'obs'), C.obs = logical(raw.obs);
    elseif isfield(raw,'obstacleMask'), C.obs = logical(raw.obstacleMask);
    else, error('No obstacle mask found in %s.',caseId); end

    if isfield(raw,'sinr_dB'), C.sinr_dB = double(raw.sinr_dB);
    elseif isfield(raw,'sinrField'), C.sinr_dB = double(raw.sinrField);
    else, error('No SINR field found in %s.',caseId); end

    if isfield(raw,'spacing'), C.spacing = double(raw.spacing(:).');
    elseif isfield(raw,'spacing_m'), C.spacing = double(raw.spacing_m(:).');
    else, error('No spacing found in %s.',caseId); end

    if isfield(raw,'pairs'), C.pairs = raw.pairs;
    elseif isfield(raw,'odPairs'), C.pairs = raw.odPairs;
    else, error('No pair table found in %s.',caseId); end

    C.caseId = caseId; C.threshold = threshold;
    assert(isequal(size(C.obs),size(C.sinr_dB)), ...
        'Obstacle and SINR arrays differ in size for %s.',caseId);
    assert(numel(C.spacing)==3,'Spacing must contain three values.');
end

function [row,startXYZ,goalXYZ] = selectPair(P,targetId)
    assert(istable(P),'Expected a table of OD pairs.');
    vars = string(P.Properties.VariableNames);
    idName = findVar(vars,["pair_id","PairID","pairId","id"]);
    ids = string(P.(char(idName)));
    target = string(targetId);
    hit = find(strcmpi(ids,target),1);

    if isempty(hit)
        targetNum = str2double(regexprep(target,'\D',''));
        idNums = nan(height(P),1);
        for k=1:height(P)
            idNums(k)=str2double(regexprep(ids(k),'\D',''));
        end
        hit = find(idNums==targetNum,1);
    end
    assert(~isempty(hit),'Pair %s not found.',target);
    row = P(hit,:);

    sx=findVar(vars,["start_ix","StartX","start_x","startX","sx"]);
    sy=findVar(vars,["start_iy","StartY","start_y","startY","sy"]);
    sz=findVar(vars,["start_iz","StartZ","start_z","startZ","sz"]);
    gx=findVar(vars,["goal_ix","GoalX","goal_x","goalX","gx"]);
    gy=findVar(vars,["goal_iy","GoalY","goal_y","goalY","gy"]);
    gz=findVar(vars,["goal_iz","GoalZ","goal_z","goalZ","gz"]);
    sxv=P.(char(sx)); syv=P.(char(sy)); szv=P.(char(sz));
    gxv=P.(char(gx)); gyv=P.(char(gy)); gzv=P.(char(gz));
    startXYZ = double([sxv(hit),syv(hit),szv(hit)]);
    goalXYZ  = double([gxv(hit),gyv(hit),gzv(hit)]);
end

function name = findVar(vars,candidates)
    name = "";
    for c = candidates
        k = find(strcmpi(vars,c),1);
        if ~isempty(k), name=vars(k); return; end
    end
    error('None of these variables was found: %s',strjoin(candidates,', '));
end

function path = extractRoute(out,dims)
    priority = ["selectedPathXYZ","bestPathXYZ","pathXYZ", ...
        "routeXYZ","bestPath","selectedPath","path","route", ...
        "PathXYZ","Path","Route"];
    path = searchValue(out,dims,priority,0);
    assert(~isempty(path),'No route coordinate array was found in planner output.');
    if size(path,1)==3 && size(path,2)>3, path=path.'; end
    assert(size(path,2)==3,'Extracted route is not N-by-3.');
    path = double(path);
    assert(all(isfinite(path),'all'),'Route contains nonfinite coordinates.');
    assert(all(abs(path-round(path))<1e-9,'all'), ...
        'Route coordinates are not integer voxel indices.');
    path = round(path);
    directOK = all(path(:,1)<=dims(1)) && all(path(:,2)<=dims(2)) && ...
        all(path(:,3)<=dims(3));
    swappedOK = all(path(:,2)<=dims(1)) && all(path(:,1)<=dims(2)) && ...
        all(path(:,3)<=dims(3));
    assert(all(path>=1,'all') && (directOK || swappedOK), ...
        'Extracted route coordinates are outside the volume under both XY conventions.');
end

function path = searchValue(x,dims,priority,depth)
    path = [];
    if depth>8 || isempty(x), return; end
    if isnumeric(x)
        if ismatrix(x) && (size(x,2)==3 || size(x,1)==3) && numel(x)>=6
            path=double(x); return;
        elseif isvector(x) && numel(x)>3 && all(x>=1) && all(x<=prod(dims))
            [a,b,c]=ind2sub(dims,double(x(:)));
            path=[a,b,c]; return;
        end
        return;
    end
    if istable(x)
        vn=string(x.Properties.VariableNames);
        try
            ix=findVar(vn,["ix","x","X","voxel_x"]);
            iy=findVar(vn,["iy","y","Y","voxel_y"]);
            iz=findVar(vn,["iz","z","Z","voxel_z"]);
            path=double([x.(char(ix)),x.(char(iy)),x.(char(iz))]); return;
        catch
            return;
        end
    end
    if iscell(x)
        for k=1:numel(x)
            path=searchValue(x{k},dims,priority,depth+1);
            if ~isempty(path), return; end
        end
        return;
    end
    if isstruct(x)
        if numel(x)>1, x=x(1); end
        fn=string(fieldnames(x));
        for p=priority
            k=find(strcmpi(fn,p),1);
            if ~isempty(k)
                path=searchValue(x.(char(fn(k))),dims,priority,depth+1);
                if ~isempty(path), return; end
            end
        end
        for k=1:numel(fn)
            n=lower(fn(k));
            if contains(n,'path') || contains(n,'route')
                path=searchValue(x.(char(fn(k))),dims,priority,depth+1);
                if ~isempty(path), return; end
            end
        end
    end
end

function sswo = hydrateSSWOConfig(sswo,projectRoot)
    required = {'penaltyObstacle','penaltyBelowThreshold','penaltyLength', ...
        'penaltyBoundary','tieLength','tieSmooth'};
    if all(isfield(sswo,required)), return; end

    preferred = { ...
        kbsRepositoryPath('results','KBS_Stage2_Full_v10_1_2', ...
            'KBS_Stage2_Report.mat'), ...
        kbsRepositoryPath('results','KBS_Stage2_Confirmation_v10_1_1', ...
            'KBS_Stage2_Report.mat'), ...
        kbsRepositoryPath('results','KBS_Stage2_Full_v10_1_2','KBS_Stage2_Report.mat')};
    discovered = dir(kbsRepositoryPath('results','**','*Stage2*Report*.mat'));
    files = preferred;
    for k=1:numel(discovered)
        files{end+1}=fullfile(discovered(k).folder,discovered(k).name); %#ok<AGROW>
    end
    files=unique(files,'stable');

    for k=1:numel(files)
        if ~isfile(files{k}), continue; end
        fprintf('Loading frozen SSWO-FR weights from %s\n',files{k});
        reportData=load(files{k});
        [node,where]=findConfigNode(reportData,required,"report",0);
        if ~isempty(node)
            for q=1:numel(required)
                sswo.(required{q})=node.(required{q});
                fprintf('  %s = %s\n',required{q},mat2str(node.(required{q})));
            end
            fprintf('  recovered from %s\n',where);
            return;
        end
    end

    error(['Could not recover the six frozen SSWO-FR objective weights. ', ...
        'Keep KBS_Stage2_Report.mat under Results/KBS_Stage2_Full_v10_1_2 ', ...
        'or copy the complete cfg.sswo structure into this exporter.']);
end

function [hit,where] = findConfigNode(x,required,where,depth)
    hit=[];
    if depth>10, return; end
    if isstruct(x)
        for n=1:min(numel(x),3)
            if all(isfield(x(n),required))
                hit=x(n); return;
            end
            fn=fieldnames(x(n));
            for j=1:numel(fn)
                child=x(n).(fn{j});
                if isstruct(child) || iscell(child)
                    [hit,childWhere]=findConfigNode(child,required, ...
                        where+"."+string(fn{j}),depth+1);
                    if ~isempty(hit), where=childWhere; return; end
                end
            end
        end
    elseif iscell(x)
        for n=1:min(numel(x),10)
            [hit,childWhere]=findConfigNode(x{n},required, ...
                where+"{"+string(n)+"}",depth+1);
            if ~isempty(hit), where=childWhere; return; end
        end
    end
end

function order = detectArrayOrder(path,sinr_dB,spacing,threshold,expected)
    % Case files may store volumes as (x,y,z) or conventional MATLAB
    % (row=y,column=x,z), while planners expose route coordinates as XYZ.
    candidates = [1 2 3; 2 1 3];
    scores = inf(2,1); violations = inf(2,1);
    for k=1:2
        try
            idx=routeLinearIndex(path,size(sinr_dB),candidates(k,:));
            vals=double(sinr_dB(idx));
            minv=min(vals); p05=p05Value(vals);
            violations(k)=nnz(vals < threshold-1e-9);
            scores(k)=1e6*violations(k) + 100*abs(minv-expected(2)) + ...
                10*abs(p05-expected(3));
            fprintf('  order [%d %d %d]: min=%.6f, P05=%.6f, violations=%d\n', ...
                candidates(k,:),minv,p05,violations(k));
        catch ME
            fprintf('  order [%d %d %d]: invalid (%s)\n', ...
                candidates(k,:),ME.message);
        end
    end
    [~,best]=min(scores); order=candidates(best,:);
    assert(isfinite(scores(best)), ...
        'Route is outside the SINR volume under both XY indexing conventions.');
    assert(violations(best)==0, ...
        'Neither XY indexing convention produces a threshold-feasible route.');
end

function idx = routeLinearIndex(path,dims,arrayOrder)
    q=path(:,arrayOrder);
    assert(all(q>=1,'all') && all(q(:,1)<=dims(1)) && ...
        all(q(:,2)<=dims(2)) && all(q(:,3)<=dims(3)), ...
        'Route is outside the volume for array order [%d %d %d].',arrayOrder);
    idx=sub2ind(dims,q(:,1),q(:,2),q(:,3));
end

function q = p05Value(vals)
    try
        q=prctile(vals,5);
    catch
        v=sort(vals); q=v(max(1,ceil(.05*numel(v))));
    end
end

function R = routeStats(path,sinr_dB,spacing,threshold,arrayOrder)
    d=diff(path,1,1).*spacing;
    R.Length_m=sum(sqrt(sum(d.^2,2)));
    idx=routeLinearIndex(path,size(sinr_dB),arrayOrder);
    vals=double(sinr_dB(idx));
    R.MinSINR_dB=min(vals);
    R.P05SINR_dB=p05Value(vals);
    R.NodeCount=size(path,1);
    R.Threshold_dB=threshold;
    assert(all(vals>=threshold-1e-9), ...
        'Regenerated route violates its SINR threshold.');
end

function auditStats(method,R,E)
    fprintf('%s: L=%.6f m | min=%.6f dB | P05=%.6f dB | nodes=%d\n', ...
        method,R.Length_m,R.MinSINR_dB,R.P05SINR_dB,R.NodeCount);
    fprintf('  frozen differences: dL=%+.6f m | dMin=%+.6f dB | dP05=%+.6f dB\n', ...
        R.Length_m-E(1),R.MinSINR_dB-E(2),R.P05SINR_dB-E(3));
    if abs(R.Length_m-E(1))>1e-3 || abs(R.MinSINR_dB-E(2))>1e-3
        warning('%s differs from the frozen scalar record; inspect code/path resolution.',method);
    end
end

function T = routeTable(caseId,pairId,method,seed,path,sinr_dB,spacing,arrayOrder)
    n=size(path,1); idx=routeLinearIndex(path,size(sinr_dB),arrayOrder);
    s=double(sinr_dB(idx)); d=[0;sqrt(sum((diff(path).*spacing).^2,2))];
    xyz=(path-1).*spacing;
    T=table(repmat(string(caseId),n,1),repmat(string(pairId),n,1), ...
        repmat(string(method),n,1),repmat(seed,n,1),(1:n).', ...
        path(:,1),path(:,2),path(:,3),xyz(:,1),xyz(:,2),xyz(:,3), ...
        s,cumsum(d),'VariableNames',{'Case','PairID','Method','Seed', ...
        'SequenceIndex','ix','iy','iz','x_m','y_m','z_m','SINR_dB', ...
        'CumulativeDistance_m'});
end

function plotBuildingVolume(ax,obs,spacing,arrayOrder)
    % Convert the obstacle array to conventional graphics order (y,x,z),
    % retaining the planner's physical XYZ coordinates.
    if isequal(arrayOrder,[2 1 3])
        V=logical(obs);
    else
        V=permute(logical(obs),[2 1 3]);
    end
    [ny,nx,nz]=size(V);

    % Zero padding closes buildings that touch a map boundary. Coordinate
    % samples are voxel centers; the 0.5 isosurface lies on voxel faces.
    Vp=false(ny+2,nx+2,nz+2);
    Vp(2:end-1,2:end-1,2:end-1)=V;
    xv=(-1:nx)*spacing(1);
    yv=(-1:ny)*spacing(2);
    zv=(-1:nz)*spacing(3);
    [X,Y,Z]=meshgrid(xv,yv,zv);
    fv=isosurface(X,Y,Z,double(Vp),0.5);
    if isempty(fv.vertices), return; end

    p=patch(ax,'Faces',fv.faces,'Vertices',fv.vertices, ...
        'FaceColor',[0.18 0.18 0.18], ...
        'FaceAlpha',0.13, ...
        'EdgeColor',[0.12 0.12 0.12], ...
        'LineWidth',0.20, ...
        'HandleVisibility','off');
    try
        p.EdgeAlpha=0.08;
    catch
        p.EdgeColor='none';
    end
end

function makeFigure6(Cases,outDir)
    colors=[0.20 0.45 0.70;0.90 0.40 0.10;0.20 0.62 0.35];
    names={'Hard-SINR A*','LCB-A*','SSWO-FR'};
    fig=figure('Color','w','Position',[60 40 1700 920]);
    tl=tiledlayout(fig,2,3,'TileSpacing','compact','Padding','compact');
    routeHandles=gobjects(1,3); startH=gobjects(1); goalH=gobjects(1);
    weakH=gobjects(1); floorH=gobjects(1);

    for i=1:3
        C=Cases(i); sp=C.Spacing; dims=size(C.Sinr_dB);

        ax=nexttile(tl,i); hold(ax,'on');
        % Render the actual 3-D obstacle volume as a block-building mesh,
        % matching the gained-volume visual language but with low opacity.
        plotBuildingVolume(ax,C.Obs,sp,C.ArrayOrder);
        for j=1:3
            P=C.Paths{j}; xyz=(P-1).*sp;
            routeHandles(j)=plot3(ax,xyz(:,1),xyz(:,2),xyz(:,3), ...
                'LineWidth',3.0,'Color',colors(j,:),'DisplayName',names{j});
            idx=routeLinearIndex(P,size(C.Sinr_dB),C.ArrayOrder);
            [~,q]=min(C.Sinr_dB(idx));
            weakH=scatter3(ax,xyz(q,1),xyz(q,2),xyz(q,3),48,colors(j,:), ...
                'd','filled','MarkerEdgeColor','k','DisplayName','Route bottleneck');
        end
        P0=C.Paths{1}; xyz0=(P0-1).*sp;
        startH=scatter3(ax,xyz0(1,1),xyz0(1,2),xyz0(1,3),75,'k','o','filled', ...
            'DisplayName','Start');
        goalH=scatter3(ax,xyz0(end,1),xyz0(end,2),xyz0(end,3),90,'k','p','filled', ...
            'DisplayName','Goal');
        title(ax,sprintf('%s: %s at %.0f dB',C.CityLabel,C.PairID,C.Threshold_dB), ...
            'Interpreter','none');
        xlabel(ax,'x (m)'); ylabel(ax,'y (m)'); zlabel(ax,'z (m)');
        grid(ax,'on'); axis(ax,'tight'); view(ax,42,27);

        ax2=nexttile(tl,3+i); hold(ax2,'on');
        for j=1:3
            P=C.Paths{j}; idx=routeLinearIndex(P,size(C.Sinr_dB),C.ArrayOrder);
            vals=double(C.Sinr_dB(idx));
            dist=[0;cumsum(sqrt(sum((diff(P).*sp).^2,2)))];
            plot(ax2,dist,vals,'LineWidth',1.8,'Color',colors(j,:));
        end
        floorH=yline(ax2,C.Threshold_dB,'--','Color',[.25 .25 .25], ...
            'LineWidth',1.3,'DisplayName','Service threshold');
        xlabel(ax2,'Cumulative route distance (m)'); ylabel(ax2,'SINR (dB)');
        title(ax2,'Route SINR profiles'); grid(ax2,'on');
    end

    title(tl,'Representative communication-robust routes and SINR profiles', ...
        'FontWeight','bold');
    lg=legend([routeHandles,startH,goalH,weakH,floorH], ...
        {'Hard-SINR A*','LCB-A*','SSWO-FR','Start','Goal', ...
        'Route bottleneck','Service threshold'}, ...
        'Orientation','horizontal','Box','on','Color','white');
    try
        lg.Layout.Tile='south';
    catch
        lg.Location='southoutside';
    end

    exportgraphics(fig,fullfile(outDir,'Fig06_Representative_Routes.pdf'), ...
        'ContentType','vector');
    exportgraphics(fig,fullfile(outDir,'Fig06_Representative_Routes.png'), ...
        'Resolution',300);
    savefig(fig,fullfile(outDir,'Fig06_Representative_Routes.fig'));
    close(fig);
end
