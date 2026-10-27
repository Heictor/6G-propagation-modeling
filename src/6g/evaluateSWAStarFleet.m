function results = evaluateSWAStarFleet(allPaths,cfg)
%EVALUATESWASTARFLEET Lightweight fleet replay on SW-A* routes.
% Policies: PrimaryOnly and Balanced. This measures space-time conflict
% indicators; it is not a collision-avoidance controller.

% Initialize an empty structure with the final field schema. A fieldless
% struct([]) cannot receive populated structures in some MATLAB releases.
jobTemplate=struct('pathIndex',0,'fleetSize',0,'seed',0,'policy',"");
jobs=repmat(jobTemplate,0,1);q=0;
for p=1:numel(allPaths)
    A=allPaths(p);
    if isempty(A.primary_m),continue;end
    for n=cfg.fleetSizes(:)'
        for seed=cfg.fleetSeeds(:)'
            q=q+1;jobs(q)=struct('pathIndex',p,'fleetSize',n,'seed',seed,'policy',"PrimaryOnly"); %#ok<AGROW>
            if ~isempty(A.secondary_m)
                q=q+1;jobs(q)=struct('pathIndex',p,'fleetSize',n,'seed',seed,'policy',"Balanced"); %#ok<AGROW>
            end
        end
    end
end
if isempty(jobs),results=table();return;end
out=cell(numel(jobs),1);
if cfg.useParallel
    parfor j=1:numel(jobs),out{j}=oneReplay(allPaths(jobs(j).pathIndex),jobs(j),cfg);end
else
    for j=1:numel(jobs),out{j}=oneReplay(allPaths(jobs(j).pathIndex),jobs(j),cfg);end
end
results=vertcat(out{:});
end

function T=oneReplay(A,J,cfg)
rng(cfg.randomSeed+100000*J.pathIndex+100*J.fleetSize+J.seed,'twister');
n=J.fleetSize;
if J.policy=="PrimaryOnly"
    routeId=ones(n,1);
else
    routeId=1+mod((0:n-1)',2);
    routeId=routeId(randperm(n));
end
departure=sort(cfg.departureWindow_s*rand(n,1));
route1=parameterize(A.primary_m);route2=parameterize(A.secondary_m);
duration=max(route1.length_m,route2.length_m)/cfg.droneSpeed_mps;
tEnd=max(departure)+duration;
times=0:cfg.fleetDt_s:tEnd;
conflictPairTime=0; minDist=Inf; peakOccupancy=0; activeSamples=0;
for t=times
    pos=nan(n,3); progress=nan(n,1); active=false(n,1);
    for d=1:n
        elapsed=t-departure(d);
        if elapsed<0,continue;end
        R=route1;if routeId(d)==2,R=route2;end
        if R.length_m<=0||elapsed>R.length_m/cfg.droneSpeed_mps,continue;end
        s=min(R.length_m,elapsed*cfg.droneSpeed_mps);
        pos(d,:)=interpRoute(R,s);progress(d)=s/max(R.length_m,eps);active(d)=true;
    end
    ids=find(active);activeSamples=activeSamples+numel(ids);
    if numel(ids)>=2
        % Direct pair distances avoid dependency or name conflicts with pdist.
        [ia,ib]=find(triu(true(numel(ids)),1));
        delta=pos(ids(ia),:)-pos(ids(ib),:);
        distances=sqrt(sum(delta.^2,2));
        conflictPairTime=conflictPairTime+sum(distances<cfg.safetyDistance_m);
        minDist=min(minDist,min(distances));
    end
    for r=1:2
        u=find(active&routeId==r);
        if isempty(u),continue;end
        bins=min(cfg.occupancySegments,max(1,1+floor(progress(u)*cfg.occupancySegments)));
        counts=accumarray(bins,1,[cfg.occupancySegments 1]);
        peakOccupancy=max(peakOccupancy,max(counts));
    end
end
if isinf(minDist),minDist=NaN;end
T=table(string(A.city),A.numberUEs,A.pairId,string(A.field),J.policy,n,J.seed, ...
    mean(routeId==2),conflictPairTime,minDist,peakOccupancy,activeSamples,numel(times), ...
    'VariableNames',{'City','UECount','PairID','RadioField','Policy','FleetSize','Seed', ...
    'SecondaryAssignmentFraction','ConflictPairTimeCount','MinPairDistance_m', ...
    'PeakSegmentOccupancy','ActiveDroneSamples','TimeSamples'});
end

function R=parameterize(P)
if isempty(P),R=struct('P',zeros(0,3),'s',0,'length_m',0);return;end
ds=[0;cumsum(vecnorm(diff(P),2,2))];
[ds,ia]=unique(ds,'stable');P=P(ia,:);
R=struct('P',P,'s',ds,'length_m',ds(end));
end

function p=interpRoute(R,s)
if size(R.P,1)==1,p=R.P(1,:);return;end
p=[interp1(R.s,R.P(:,1),s,'linear'),interp1(R.s,R.P(:,2),s,'linear'),interp1(R.s,R.P(:,3),s,'linear')];
end
