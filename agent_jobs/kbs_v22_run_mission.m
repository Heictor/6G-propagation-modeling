function rec = kbs_v22_run_mission(caseFile,threshold_dB,pairRow,spacingOverride,obsOverride,sinrOverride)
%KBS_V22_RUN_MISSION Corrected node-objective LCB-A* for one mission.
% Uses exact bisection over distinct node SINR values; the trial floor is
% applied to route nodes only, while diagonal intermediate voxels must be
% obstacle-free (strict no-corner-cutting, no intermediate SINR floor).
t0=tic;
C=kbsStage2LoadCase(caseFile,threshold_dB);
if nargin>=4 && ~isempty(spacingOverride), C.spacing=spacingOverride; end
if nargin>=5 && ~isempty(obsOverride), C.obs=obsOverride; end
if nargin>=6 && ~isempty(sinrOverride), C.sinr_dB=sinrOverride; end
[pairID,s,g]=kbsStage2GetPair(C.pairs,pairRow);
cfg=kbsStage2Config('full');
maxExpanded=double(cfg.astarMaxExpanded); ratio=double(cfg.lengthBudgetRatio);
base=kbsStage2AStarNodeFloor(C.obs,C.sinr_dB,s,g,C.spacing,threshold_dB,maxExpanded,threshold_dB);
rec=struct('Case',C.caseName,'PairID',string(pairID),'Threshold_dB',double(threshold_dB), ...
    'BaselineSuccess',logical(base.success),'BaselineLength_m',double(base.length_m), ...
    'BaselineExpanded',double(base.expanded),'BaselineRuntime_s',double(base.runtime_s), ...
    'BaselineReason',string(base.terminationReason),'Success',false,'Complete',false, ...
    'L0_m',NaN,'Lmax_m',NaN,'Length_m',NaN,'LengthRatio',NaN,'Floor_dB',NaN, ...
    'MinSINR_dB',NaN,'P05SINR_dB',NaN,'P10SINR_dB',NaN,'MeanSINR_dB',NaN, ...
    'Gain_dB',NaN,'Searches',0,'TotalExpanded',double(base.expanded), ...
    'TotalRuntime_s',NaN,'StopReason',"",'RouteValidation',"", ...
    'History',{{}});
if ~base.success
    rec.TotalRuntime_s=toc(t0); rec.StopReason="baseline_failed";
    return
end
mBase=kbsStage2PathMetrics(base.pathXYZ,C.sinr_dB,C.spacing,threshold_dB);
L0=mBase.length_m; Lmax=ratio*L0;
baseNodes=sub2ind(size(C.sinr_dB),base.pathXYZ(:,2),base.pathXYZ(:,1),base.pathXYZ(:,3));
baseFloor=min(double(C.sinr_dB(baseNodes)));
lo=max(double(threshold_dB),baseFloor);
sid=sub2ind(size(C.sinr_dB),s(2),s(1),s(3)); gid=sub2ind(size(C.sinr_dB),g(2),g(1),g(3));
hi=min(double([C.sinr_dB(sid),C.sinr_dB(gid)]));
vals=unique(double(C.sinr_dB(~C.obs & isfinite(C.sinr_dB) & C.sinr_dB>=lo & C.sinr_dB<=hi)));
vals=sort(vals(:));
if isempty(vals), vals=lo; end
if vals(1)>lo, vals=[lo;vals]; end
if vals(end)<hi, vals=[vals;hi]; end
loIdx=find(vals<=lo+1e-12,1,'last'); if isempty(loIdx), loIdx=1; end
hiIdx=numel(vals);
best=base; bestMetrics=mBase; bestFloor=lo;
history=repmat(struct('Floor_dB',NaN,'Success',false,'WithinBudget',false,'Length_m',NaN, ...
    'Expanded',0,'Runtime_s',NaN,'Reason',""),0,1);
searches=0; maxSearches=25; complete=false; stopReason="";
% Test upper bound first; if feasible it is the exact optimum.
[test, tm, within]=testFloor(vals(hiIdx));
if test.success && within
    best=test; bestMetrics=tm; bestFloor=vals(hiIdx); complete=true; stopReason="upper_bound_feasible";
else
    while hiIdx-loIdx>1 && searches<maxSearches
        mid=floor((loIdx+hiIdx)/2);
        [test,tm,within]=testFloor(vals(mid));
        if test.success && within
            loIdx=mid; best=test; bestMetrics=tm; bestFloor=vals(mid);
        else
            hiIdx=mid;
        end
    end
    if hiIdx-loIdx<=1, complete=true; stopReason="exact_node_value"; else, stopReason="search_cap"; end
end
rec.Success=logical(best.success);
rec.Complete=logical(complete);
rec.L0_m=L0; rec.Lmax_m=Lmax; rec.Length_m=bestMetrics.length_m;
rec.LengthRatio=bestMetrics.length_m/L0; rec.Floor_dB=bestFloor;
rec.MinSINR_dB=bestMetrics.minSINR_dB; rec.P05SINR_dB=bestMetrics.p05SINR_dB;
rec.P10SINR_dB=bestMetrics.p10SINR_dB; rec.MeanSINR_dB=bestMetrics.meanSINR_dB;
rec.Gain_dB=bestMetrics.minSINR_dB-mBase.minSINR_dB;
rec.Searches=searches; rec.TotalExpanded=base.expanded+sum([history.Expanded]);
rec.TotalRuntime_s=toc(t0); rec.StopReason=stopReason;
rec.History=history;
% Route validation under the corrected node-only rule.
rec.RouteValidation=validateRoute(C.obs,C.sinr_dB,best.pathXYZ,threshold_dB,bestFloor);
rec.FloorBracketLow_dB=vals(loIdx); rec.FloorBracketHigh_dB=vals(hiIdx);
rec.BaselineMinSINR_dB=mBase.minSINR_dB; rec.BaselineFloor_dB=baseFloor;
rec.Path=best.pathXYZ; rec.BaselinePath=base.pathXYZ;

    function [r,m,within]=testFloor(f)
        localFloor=double(f);
        r=kbsStage2AStarNodeFloor(C.obs,C.sinr_dB,s,g,C.spacing,localFloor,maxExpanded,threshold_dB);
        searches=searches+1;
        m=kbsStage2PathMetrics(r.pathXYZ,C.sinr_dB,C.spacing,threshold_dB);
        within=r.success && m.length_m<=Lmax+1e-7;
        history(end+1,1)=struct('Floor_dB',localFloor,'Success',logical(r.success), ...
            'WithinBudget',logical(within),'Length_m',double(r.length_m), ...
            'Expanded',double(r.expanded),'Runtime_s',double(r.runtime_s), ...
            'Reason',string(r.terminationReason)); %#ok<AGROW>
    end
end

function msg=validateRoute(obs,sinr,path,threshold,floor)
if isempty(path), msg="empty_path"; return; end
dims=size(sinr); ok=true; why="ok";
idx=sub2ind(dims,path(:,2),path(:,1),path(:,3));
v=double(sinr(idx));
if any(obs(idx)), ok=false; why="node_obstacle"; end
if any(~isfinite(v))||any(v<threshold-1e-9), ok=false; why="node_threshold"; end
if any(v<floor-1e-9), ok=false; why="node_floor"; end
for i=1:size(path,1)-1
    d=path(i+1,:)-path(i,:);
    if max(abs(d))>1 || any(d~=round(d)), ok=false; why="nonadjacent_step"; break; end
    axes=find(d~=0); off=zeros(0,3);
    if numel(axes)>1
        for mask=1:(2^numel(axes)-2)
            o=[0 0 0]; for a=1:numel(axes), if bitget(mask,a), o(axes(a))=d(axes(a)); end, end
            off(end+1,:)=o; %#ok<AGROW>
        end
    end
    for ci=1:size(off,1)
        q=path(i,:)+off(ci,:);
        if q(1)<1||q(1)>dims(2)||q(2)<1||q(2)>dims(1)||q(3)<1||q(3)>dims(3)
            ok=false; why="intermediate_out_of_bounds"; break;
        end
        if obs(q(2),q(1),q(3)), ok=false; why="intermediate_obstacle"; break; end
        iv=double(sinr(q(2),q(1),q(3)));
        if ~isfinite(iv) || iv<threshold-1e-9, ok=false; why="intermediate_threshold"; break; end
    end
    if ~ok, break; end
end
if ok, msg="ok"; else, msg=why; end
end
