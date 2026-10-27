function result = kbsLengthConstrainedBottleneck3D(caseData,startXYZ,goalXYZ,cfg)
%KBSLENGTHCONSTRAINEDBOTTLENECK3D Maximize enforced SINR floor under a length budget.
% The reference length is the shortest Hard-SINR path at currentThreshold_dB.
% Feasibility is monotone in the enforced SINR floor, so binary search is valid.
if ~isfield(cfg,'stage1c'), error('KBS:Stage1cConfig','Missing cfg.stage1c.'); end
if ~isfield(caseData,'kbsCache'), caseData=kbsPrepareCaseCache(caseData); end
S=cfg.stage1c; totalTimer=tic; baseFloor=double(cfg.currentThreshold_dB);
ratio=double(S.lengthBudgetRatio); tol=double(S.floorTolerance_dB);
maxEvals=double(S.maxEvaluations); totalLimit=double(S.maxRuntime_s);
history=struct('Threshold_dB',{},'Success',{},'WithinBudget',{},'Length_m',{}, ...
    'ExpandedNodes',{},'GeneratedNodes',{},'PeakOpenSet',{}, ...
    'Precompute_s',{},'Search_s',{},'Runtime_s',{},'TerminationReason',{});

[base,baseMetrics,~]=evaluateFloor(baseFloor,Inf);
if ~base.success
    result=decorate(base,NaN,NaN,NaN,baseFloor,baseFloor,false,"baselineFailed");
    return;
end
L0=double(baseMetrics.Length_m); Lmax=ratio*L0;
best=base; bestMetrics=baseMetrics; low=baseFloor;
K=caseData.kbsCache; dims=K.dims; sinr=K.sinrField; obs=K.obstacleMask;
s=round(double(startXYZ)); g=round(double(goalXYZ));
si=sub2ind(dims,s(2),s(1),s(3)); gi=sub2ind(dims,g(2),g(1),g(3));
finiteFree=sinr(isfinite(sinr)&~obs);
if isempty(finiteFree), upper=baseFloor; else, upper=min([double(sinr(si)),double(sinr(gi)),max(finiteFree),double(S.maxFloor_dB)]); end
upper=max(baseFloor,upper); complete=false; stopReason="floorTolerance";

% Test the physical upper bound first; if feasible it is the exact optimum.
if upper-low<=tol
    complete=true;
else
    [candidate,cm,within]=evaluateFloor(upper,Lmax);
    if isResourceStop(candidate)
        stopReason=string(candidate.terminationReason);
    elseif candidate.success && within
        best=candidate; bestMetrics=cm; low=upper; complete=true;
    else
        high=upper;
        while high-low>tol
            if numel(history)>=maxEvals
                stopReason="maxEvaluations"; break;
            end
            if toc(totalTimer)>=totalLimit
                stopReason="overallTimeLimit"; break;
            end
            mid=0.5*(low+high);
            [candidate,cm,within]=evaluateFloor(mid,Lmax);
            if isResourceStop(candidate)
                stopReason=string(candidate.terminationReason); break;
            elseif candidate.success && within
                low=mid; best=candidate; bestMetrics=cm;
            else
                high=mid;
            end
        end
        if high-low<=tol, complete=true; stopReason="floorTolerance"; end
        upper=high;
    end
end
result=decorate(best,L0,Lmax,double(bestMetrics.Length_m)/L0,low,upper,complete,stopReason);

    function [r,m,within]=evaluateFloor(floor_dB,budget)
        remaining=totalLimit-toc(totalTimer);
        if remaining<=0
            r=emptyResult("overallTimeLimit"); m=kbsRouteMetrics(caseData,zeros(0,3),floor_dB,cfg.sinrComfort_dB); within=false;
        else
            local=cfg; local.currentThreshold_dB=double(floor_dB);
            local.maxRuntime_s=max(0.1,min(double(S.perSearchMaxRuntime_s),remaining));
            r=kbsPlanGrid3D(caseData,startXYZ,goalXYZ,local,"HardSINRAStar",[]);
            m=kbsRouteMetrics(caseData,r.pathXYZ,floor_dB,cfg.sinrComfort_dB);
            within=r.success && m.Length_m<=budget+double(S.lengthTolerance_m);
        end
        history(end+1)=struct('Threshold_dB',double(floor_dB),'Success',logical(r.success), ...
            'WithinBudget',logical(within),'Length_m',double(m.Length_m), ...
            'ExpandedNodes',double(r.expandedNodes),'GeneratedNodes',double(r.generatedNodes), ...
            'PeakOpenSet',double(r.peakOpenSet),'Precompute_s',double(r.precompute_s),'Search_s',double(r.search_s), ...
            'Runtime_s',double(r.runtime_s),'TerminationReason',string(r.terminationReason)); %#ok<AGROW>
    end

    function tf=isResourceStop(r)
        reason=string(r.terminationReason);
        tf=any(reason==["timeLimit","maxExpanded","overallTimeLimit"]);
    end

    function r=decorate(r,Lbase,Lbudget,Lratio,floorLow,floorHigh,isComplete,reason)
        r.runtime_s=toc(totalTimer);
        if isempty(history)
            r.precompute_s=NaN; r.search_s=NaN; r.expandedNodes=NaN; r.generatedNodes=NaN; r.peakOpenSet=NaN;
        else
            r.expandedNodes=sum([history.ExpandedNodes],'omitnan');
            r.generatedNodes=sum([history.GeneratedNodes],'omitnan');
            r.peakOpenSet=max([history.PeakOpenSet],[],'omitnan');
            r.precompute_s=sum([history.Precompute_s],'omitnan');
            r.search_s=sum([history.Search_s],'omitnan');
        end
        r.baselineLength_m=Lbase; r.lengthBudget_m=Lbudget; r.lengthRatioToBaseline=Lratio;
        r.bottleneckFloor_dB=double(floorLow); r.floorGain_dB=double(floorLow-baseFloor);
        r.floorBracketUpper_dB=double(floorHigh); r.floorBracketWidth_dB=double(max(0,floorHigh-floorLow));
        r.subsearchCount=numel(history); r.floorSearchComplete=logical(isComplete);
        r.floorSearchStopReason=string(reason); r.floorSearchHistory=history;
        if r.success && ~isComplete, r.terminationReason="successIncomplete:"+string(reason); end
    end
end

function r=emptyResult(reason)
r=struct('success',false,'pathXYZ',zeros(0,3),'cost',Inf,'expandedNodes',NaN, ...
    'generatedNodes',NaN,'peakOpenSet',NaN,'precompute_s',NaN,'search_s',NaN, ...
    'runtime_s',NaN,'terminationReason',string(reason),'hardSINR',true);
end
