function result = uavCostPlanGrid3D(caseData,startXYZ,goalXYZ,cfg,method,extraPenalty)
%UAVCOSTPLANGRID3D Benchmark graph search with head-node power objective.
% Adapted from kbsPlanGrid3D; benchmark methods retain original behavior.
if nargin<6 || isempty(extraPenalty), extraPenalty=zeros(size(caseData.obstacleMask)); end
method=string(method); totalTimer=tic; prepTimer=tic;
if ~isfield(caseData,'kbsCache'), caseData=kbsPrepareCaseCache(caseData); end
K=caseData.kbsCache; obs=K.obstacleMask; sinr=K.sinrField; op=K.obstaclePenalty;
dims=[size(obs,1) size(obs,2) size(obs,3)]; spacing=K.spacing_m; offsets=K.offsets; stepLengths=K.stepLengths;
[Ny,Nx,Nz]=size(obs); extraDims=[size(extraPenalty,1) size(extraPenalty,2) size(extraPenalty,3)]; assert(isequal(extraDims,dims));
startXYZ=round(double(startXYZ)); goalXYZ=round(double(goalXYZ));
start=sub2ind(dims,startXYZ(2),startXYZ(1),startXYZ(3));
goal=sub2ind(dims,goalXYZ(2),goalXYZ(1),goalXYZ(3));
hardSINR=method~="GeometricAStar";
if hardSINR
    free=~obs & isfinite(sinr) & sinr>=cfg.currentThreshold_dB;
else
    free=~obs;
end
if ~free(start) || ~free(goal)
    result=pack(false,zeros(0,3),Inf,0,0,toc(prepTimer),toc(totalTimer),"invalidEndpoint",hardSINR,0,0); return;
end
mode=getField(cfg,'signalPenaltyMode',"linear"); beta=getField(cfg,'signalPenaltyBeta',3);
risk=kbsSignalPenalty(sinr,cfg.currentThreshold_dB,cfg.sinrComfort_dB,mode,beta);
switch method
    case {"GeometricAStar","HardSINRAStar"}
        nodeW=ones(dims);
    case "CostAware"
        nodeW=cfg.wLen+double(extraPenalty);
    otherwise
        nodeW=cfg.wLen+cfg.wObstacle*op+cfg.wSINR*risk+double(extraPenalty);
end
heuristicWeight=1;
if method=="Dijkstra", heuristicWeight=0; end
if method=="WeightedSWASTAR", heuristicWeight=cfg.weightedHeuristicWeight; end
prep_s=toc(prepTimer); searchTimer=tic;
N=numel(obs); g=inf(N,1); parent=zeros(N,1,'uint32'); closed=false(N,1);
g(start)=0; heapNode=zeros(min(N,100000),1,'uint32'); heapKey=inf(size(heapNode)); heapN=0;
[heapNode,heapKey,heapN]=push(heapNode,heapKey,heapN,uint32(start),heuristic(start));
expanded=0; generated=1; peakOpen=1; found=false; timedOut=false;
maxRuntime=getField(cfg,'maxRuntime_s',Inf); checkEvery=getField(cfg,'timeoutCheckEvery',2048);
while heapN>0 && expanded<cfg.maxExpanded
    if mod(expanded,checkEvery)==0 && toc(searchTimer)>=maxRuntime, timedOut=true; break; end
    [u,~,heapNode,heapKey,heapN]=pop(heapNode,heapKey,heapN); u=double(u); if closed(u), continue; end
    closed(u)=true; expanded=expanded+1; if u==goal, found=true; break; end
    [uy,ux,uz]=ind2sub(dims,u);
    for k=1:size(offsets,1)
        o=offsets(k,:); vx=ux+o(1); vy=uy+o(2); vz=uz+o(3);
        if vx<1||vx>Nx||vy<1||vy>Ny||vz<1||vz>Nz, continue; end
        v=sub2ind(dims,vy,vx,vz); if ~free(v)||closed(v), continue; end
        if cfg.preventCornerCutting && sum(abs(o))>1 && ~axisClear(free,ux,uy,uz,o,dims), continue; end
        if method=="CostAware"
            tentative=g(u)+stepLengths(k)*nodeW(v);
        else
            tentative=g(u)+stepLengths(k)*0.5*(nodeW(u)+nodeW(v));
        end
        if tentative<g(v)
            g(v)=tentative; parent(v)=uint32(u); key=tentative+heuristicWeight*heuristic(v);
            [heapNode,heapKey,heapN]=push(heapNode,heapKey,heapN,uint32(v),key);
            generated=generated+1; peakOpen=max(peakOpen,heapN);
        end
    end
end
search_s=toc(searchTimer);
if ~found
    reason="openSetEmpty"; if timedOut, reason="timeLimit"; elseif expanded>=cfg.maxExpanded, reason="maxExpanded"; end
    result=pack(false,zeros(0,3),Inf,expanded,generated,prep_s,toc(totalTimer),reason,hardSINR,peakOpen,search_s); return;
end
nodes=goal; while nodes(end)~=start, nodes(end+1)=double(parent(nodes(end))); end %#ok<AGROW>
nodes=fliplr(nodes); [py,px,pz]=ind2sub(dims,nodes); path=[px(:) py(:) pz(:)];
result=pack(true,path,g(goal),expanded,generated,prep_s,toc(totalTimer),"success",hardSINR,peakOpen,search_s);
    function h=heuristic(idx)
        [yy,xx,zz]=ind2sub(dims,idx); h=norm(([xx yy zz]-goalXYZ).*spacing)*cfg.wLen;
    end
end
function tf=axisClear(free,x,y,z,o,dims)
tf=true;
for a=1:3
    if o(a)==0, continue; end
    q=[x y z]; q(a)=q(a)+o(a);
    if q(1)<1||q(1)>dims(2)||q(2)<1||q(2)>dims(1)||q(3)<1||q(3)>dims(3)||~free(q(2),q(1),q(3)), tf=false; return; end
end
end
function r=pack(ok,path,cost,expanded,generated,prep,runtime,reason,hard,peakOpen,search)
r=struct('success',ok,'pathXYZ',path,'cost',cost,'expandedNodes',expanded, ...
    'generatedNodes',generated,'peakOpenSet',peakOpen,'precompute_s',prep,'search_s',search, ...
    'runtime_s',runtime,'terminationReason',string(reason),'hardSINR',hard);
end
function v=getField(s,name,default)
if isfield(s,name), v=s.(name); else, v=default; end
end
function [hn,hk,n]=push(hn,hk,n,node,key)
n=n+1; if n>numel(hn), hn(end+100000)=uint32(0); hk(end+100000)=Inf; end
hn(n)=node; hk(n)=key; i=n;
while i>1, p=floor(i/2); if hk(p)<=hk(i), break; end
    [hk(p),hk(i)]=deal(hk(i),hk(p)); [hn(p),hn(i)]=deal(hn(i),hn(p)); i=p; end
end
function [node,key,hn,hk,n]=pop(hn,hk,n)
node=hn(1); key=hk(1); hn(1)=hn(n); hk(1)=hk(n); n=n-1; i=1;
while true
    l=2*i; rr=l+1; if l>n, break; end; c=l; if rr<=n&&hk(rr)<hk(l), c=rr; end
    if hk(i)<=hk(c), break; end
    [hk(i),hk(c)]=deal(hk(c),hk(i)); [hn(i),hn(c)]=deal(hn(c),hn(i)); i=c;
end
end
