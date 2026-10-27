function result = kbsPSOWaypointPlanner3D(caseData,startXYZ,goalXYZ,cfg)
%KBSPSOWAYPOINTPLANNER3D Literature-family PSO control, not exact paper reproduction.
t=tic; rng(cfg.randomSeed,'twister'); p=cfg.pso; dims=size(caseData.obstacleMask);
D=3*p.numWaypoints; lb=repmat([1 1 1],1,p.numWaypoints); ub=repmat([dims(2) dims(1) dims(3)],1,p.numWaypoints);
X=lb+rand(p.numParticles,D).*(ub-lb); V=zeros(size(X)); PB=X; PF=inf(p.numParticles,1); GB=X(1,:); GF=Inf;
for it=1:p.maxIterations
 for n=1:p.numParticles
  [f,~]=objective(X(n,:)); if f<PF(n), PF(n)=f; PB(n,:)=X(n,:); end
  if f<GF, GF=f; GB=X(n,:); end
 end
 V=p.inertia*V+p.cognitive*rand(size(V)).*(PB-X)+p.social*rand(size(V)).*(GB-X);
 X=min(ub,max(lb,X+V));
end
[~,path]=objective(GB); ok=~isempty(path) && GF<p.infeasiblePenalty;
result=struct('success',ok,'pathXYZ',path,'cost',GF,'expandedNodes',NaN,'runtime_s',toc(t), ...
 'terminationReason',string(ternary(ok,'success','infeasible')),'hardSINR',true);
 function [f,path]=objective(vec)
  W=reshape(vec,3,[])'; W=sortrows(W,1); pts=[startXYZ;W;goalXYZ]; path=zeros(0,3); f=0; bad=0;
  for s=1:size(pts,1)-1
   q=round([linspace(pts(s,1),pts(s+1,1),p.segmentSamples)',linspace(pts(s,2),pts(s+1,2),p.segmentSamples)',linspace(pts(s,3),pts(s+1,3),p.segmentSamples)']);
   q=max([1 1 1],min([dims(2) dims(1) dims(3)],q)); if s>1,q=q(2:end,:);end; path=[path;q]; %#ok<AGROW>
  end
  idx=sub2ind(dims,path(:,2),path(:,1),path(:,3)); sinr=caseData.sinrField(idx); bad=sum(caseData.obstacleMask(idx)|~isfinite(sinr)|sinr<cfg.currentThreshold_dB);
  delta=diff(double(path),1,1).*caseData.spacing_m; L=sum(vecnorm(delta,2,2));
  risk=sum(max(0,min(1,(cfg.sinrComfort_dB-sinr)./max(eps,cfg.sinrComfort_dB-cfg.currentThreshold_dB))),'omitnan');
  f=L+cfg.wSINR*risk+p.infeasiblePenalty*bad;
 end
end
function y=ternary(c,a,b), if c,y=a;else,y=b;end,end
