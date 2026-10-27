function rows = kbsDiverseCorridors(caseData,startXYZ,goalXYZ,cfg,primary)
%KBSDIVERSECORRIDORS Timed corridor policies with endpoint-excluded metrics.
modes=cfg.diversityModes; rows=struct([]);
releaseRadius=getField(cfg,'endpointReleaseRadius_vox',3);
highThreshold=getField(cfg,'highOverlapThreshold',0.90);
diversityBudget=getField(cfg,'diversityMaxRuntime_s',Inf);
for i=1:numel(modes)
    mode=modes(i); modeTimer=tic; searchRuntime=0; calls=0; candidates=0;
    extra=zeros(size(caseData.obstacleMask)); C=caseData;
    switch mode
        case "PrimaryOnly"
            r=primary; r.runtime_s=0;
        case "UnconstrainedSecond"
            extra=pathTube(primary.pathXYZ,size(extra),0,1e-6,releaseRadius);
            r=runSearch(C,extra); calls=1; candidates=double(r.success); searchRuntime=r.runtime_s;
        case "SoftOverlap"
            extra=pathTube(primary.pathXYZ,size(extra),cfg.diversityRadius_vox,cfg.softOverlapWeight,releaseRadius);
            r=runSearch(C,extra); calls=1; candidates=double(r.success); searchRuntime=r.runtime_s;
        case "HardDiversity"
            blocked=pathTube(primary.pathXYZ,size(extra),cfg.diversityRadius_vox,1,releaseRadius)>0;
            C.obstacleMask=C.obstacleMask|blocked; release=endpointBalls(size(blocked),startXYZ,goalXYZ,releaseRadius);
            C.obstacleMask(release)=caseData.obstacleMask(release); C=kbsPrepareCaseCache(C);
            r=runSearch(C,extra); calls=1; candidates=double(r.success); searchRuntime=r.runtime_s;
        case "KAlternatives"
            best=[]; bestOverlap=Inf; penalty=zeros(size(extra)); lastReason="noAlternative";
            for k=1:cfg.numAlternatives
                remaining=diversityBudget-toc(modeTimer); if remaining<=0, lastReason="diversityTimeLimit"; break; end
                qcfg=cfg; qcfg.maxRuntime_s=min(getField(cfg,'maxRuntime_s',Inf),remaining);
                q=kbsPlanGrid3D(C,startXYZ,goalXYZ,qcfg,"SWASTAR",penalty); calls=calls+1; searchRuntime=searchRuntime+q.runtime_s;
                if ~q.success, lastReason=q.terminationReason; break; end
                candidates=candidates+1; Dq=kbsDiversityMetrics(primary.pathXYZ,q.pathXYZ,caseData.spacing_m,releaseRadius,highThreshold);
                score=Dq.NodeOverlap; if ~isfinite(score), score=Inf; end
                if isempty(best)||score<bestOverlap, best=q; bestOverlap=score; end
                penalty=penalty+pathTube(q.pathXYZ,size(extra),cfg.diversityRadius_vox,cfg.softOverlapWeight,releaseRadius);
            end
            if isempty(best)
                r=primary; r.success=false; r.pathXYZ=zeros(0,3); r.terminationReason=lastReason; r.runtime_s=searchRuntime;
            else
                r=best; r.runtime_s=searchRuntime;
            end
        otherwise
            error('KBS:Diversity','Unknown diversity mode %s',mode);
    end
    D=kbsDiversityMetrics(primary.pathXYZ,r.pathXYZ,caseData.spacing_m,releaseRadius,highThreshold);
    row=struct('Mode',mode,'Success',r.success,'PathXYZ',r.pathXYZ,'Cost',r.cost, ...
        'Runtime_s',searchRuntime,'SearchRuntime_s',searchRuntime,'TotalRuntime_s',toc(modeTimer),'SearchCalls',calls, ...
        'CandidateCount',candidates,'RawNodeOverlap',D.RawNodeOverlap,'NodeOverlap',D.NodeOverlap, ...
        'EdgeOverlap',D.EdgeOverlap,'MeanSeparation_m',D.MeanSeparation_m, ...
        'P05Separation_m',D.P05Separation_m,'MinSeparation_m',D.MinSeparation_m, ...
        'InteriorNodesPrimary',D.InteriorNodesPrimary,'InteriorNodesSecondary',D.InteriorNodesSecondary, ...
        'HighOverlap',D.HighOverlap,'TerminationReason',r.terminationReason);
    if isempty(rows), rows=row; else, rows(end+1)=row; end %#ok<AGROW>
end
    function q=runSearch(localCase,penalty)
        q=kbsPlanGrid3D(localCase,startXYZ,goalXYZ,cfg,"SWASTAR",penalty);
    end
end
function P=pathTube(path,dims,radius,value,releaseRadius)
P=zeros(dims); if isempty(path), return; end
core=false(dims); idx=sub2ind(dims,path(:,2),path(:,1),path(:,3)); core(idx)=true;
[dy,dx,dz]=ndgrid(-radius:radius,-radius:radius,-radius:radius); K=(dx.^2+dy.^2+dz.^2)<=radius^2;
P(convn(double(core),double(K),'same')>0)=value;
if releaseRadius>0, release=endpointBalls(dims,path(1,:),path(end,:),releaseRadius); P(release)=0; end
end
function v=getField(s,name,default)
if isfield(s,name), v=s.(name); else, v=default; end
end
function B=endpointBalls(dims,a,b,r)
[Y,X,Z]=ndgrid(1:dims(1),1:dims(2),1:dims(3));
B=(X-a(1)).^2+(Y-a(2)).^2+(Z-a(3)).^2<=r^2 | (X-b(1)).^2+(Y-b(2)).^2+(Z-b(3)).^2<=r^2;
end
