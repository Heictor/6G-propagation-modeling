function out = kbsStage2LCBPlan(obs,sinr_dB,startXYZ,goalXYZ,spacing,threshold_dB,cfg,base)
%KBSSTAGE2LCBPLAN Length-constrained bottleneck A* with tighter bounds.
% Optional BASE avoids recomputing the Hard-SINR route already produced by
% the runner. The baseline bottleneck is a valid lower bound; endpoint SINR
% is a valid upper bound. These bounds preserve the optimization problem.
tic;
if nargin<8||isempty(base),base=kbsStage2AStar(obs,sinr_dB,startXYZ,goalXYZ,spacing,threshold_dB,cfg.astarMaxExpanded);end
if ~base.success,out=base;out.method="LCB-A*";out.runtime_s=toc;out.searches=1;return,end
L0=base.length_m;Lmax=cfg.lengthBudgetRatio*L0;dims=[size(obs,1) size(obs,2) size(obs,3)];
ids=sub2ind(dims,base.pathXYZ(:,2),base.pathXYZ(:,1),base.pathXYZ(:,3));baseFloor=min(double(sinr_dB(ids)));
s=round(startXYZ(:)');g=round(goalXYZ(:)');sid=sub2ind(dims,s(2),s(1),s(3));gid=sub2ind(dims,g(2),g(1),g(3));
lo=max(threshold_dB,baseFloor);hi=min(double(sinr_dB([sid gid])));best=base;evals=0;totalExpanded=base.expanded;
if isfield(cfg,'lcbMaxSearches'),maxSearches=cfg.lcbMaxSearches;else,maxSearches=12;end
while hi-lo>cfg.floorTolerance_dB&&evals<maxSearches
    mid=(lo+hi)/2;q=kbsStage2AStar(obs,sinr_dB,startXYZ,goalXYZ,spacing,mid,cfg.astarMaxExpanded);evals=evals+1;totalExpanded=totalExpanded+q.expanded;
    if q.success&&q.length_m<=Lmax+1e-9,lo=mid;best=q;else,hi=mid;end
end
out=best;out.method="LCB-A*";out.L0_m=L0;out.Lmax_m=Lmax;out.floorFound_dB=lo;out.runtime_s=toc;out.searches=evals+1;
out.finalSearchExpanded=best.expanded;out.expanded=totalExpanded;out.metrics=kbsStage2PathMetrics(best.pathXYZ,sinr_dB,spacing,threshold_dB);
end
