function result = kbsSSWOPlan3D(obs,sinr_dB,startXYZ,goalXYZ,spacing,threshold_dB,L0,basePathXYZ,cfg,seed)
%KBSSSWOPLAN3D SSWO-FR: SWO operators with feasibility-preserving repair.
% Spherical vectors are local offsets from anchors sampled on the known
% Hard-SINR route. Isolated offsets are accepted only when both adjacent
% straight segments remain obstacle-free and above threshold. Unchanged
% intervals retain the exact baseline subpath. This adaptation is explicit
% and must be reported as SSWO-FR, not an unmodified reproduction.
required={'lengthBudgetRatio','totalWaypoints','populationSize','maxIterations','minPopulation','TR','Cr','sampleStepFraction', ...
 'maxOffset_m','projectionRadius_vox','localDetourRatio','noMovePenalty','penaltyObstacle','penaltyBelowThreshold','penaltyLength','penaltyBoundary','tieLength','tieSmooth'};
missing=required(~isfield(cfg,required)); if ~isempty(missing),error('kbs:sswo:MissingConfig','Missing: %s',strjoin(missing,', '));end
if ~isfield(cfg,'allowWarmStartFallback'),cfg.allowWarmStartFallback=true;end

dims=[size(obs,1) size(obs,2) size(obs,3)]; spacing=double(reshape(spacing,1,3));
startXYZ=double(startXYZ(:)'); goalXYZ=double(goalXYZ(:)'); %#ok<NASGU>
hardMask=~logical(obs)&isfinite(sinr_dB)&sinr_dB>=threshold_dB;
Lmax=cfg.lengthBudgetRatio*L0;
basePathXYZ=double(basePathXYZ); K=min(round(cfg.totalWaypoints),size(basePathXYZ,1));
anchorIdx=round(linspace(1,size(basePathXYZ,1),K)); anchorIdx=unique(anchorIdx,'stable'); K=numel(anchorIdx);
if K<3,error('kbs:sswo:ShortBaseline','Baseline requires at least three nodes.');end
baseAnchors=basePathXYZ(anchorIdx,:); nInternal=K-2; D=3*nInternal;
lb=repmat([0 0 -pi],1,nInternal); ub=repmat([cfg.maxOffset_m pi pi],1,nInternal);

warm=payload(basePathXYZ,baseAnchors,false,0); warm.feasible=true;
warmJ=-warm.minSINR_dB+cfg.tieLength*warm.length_m/max(Lmax,eps)+cfg.tieSmooth*warm.smoothCost;
fobj=@evaluate; rng(seed,'twister');
P=lb+rand(cfg.populationSize,D).*(ub-lb); P(1,:)=zeros(1,D);
opt=struct('populationSize',cfg.populationSize,'maxIterations',cfg.maxIterations,'minPopulation',cfg.minPopulation, ...
 'TR',cfg.TR,'Cr',cfg.Cr,'seed',seed,'verbose',true,'initialPositions',P);
tic; raw=kbsSSWO(fobj,lb,ub,opt); runtime=toc;
modifiedFeasible=~isempty(raw.bestPayload)&&raw.bestPayload.feasible&&raw.bestPayload.modifiedRoute;
if modifiedFeasible && raw.bestFitness<warmJ-1e-9
    result=raw.bestPayload; result.warmStartOnly=false; result.sswoFoundFeasible=true; result.terminationReason="sswo_fr_success";
else
    result=warm; result.warmStartOnly=true; result.sswoFoundFeasible=modifiedFeasible;
    if modifiedFeasible,result.terminationReason="warm_start_better";else,result.terminationReason="warm_start_only";end
    fprintf('[SSWO-FR] No superior repaired candidate; retained audited Hard-SINR warm start.\n');
end
result.runtime_s=runtime; result.objectiveEvaluations=raw.evaluations; result.seed=seed;
result.bestFitness=min(raw.bestFitness,warmJ); result.optimizerBestFitness=raw.bestFitness;
result.method="SSWO-FR"; result.representation=string(cfg.representation); result.L0_m=L0; result.Lmax_m=Lmax;
result.convergence=raw.history;

    function [J,p]=evaluate(q)
        anchors=baseAnchors; moved=false(K,1); accepted=0;
        rho=q(1:3:end); [~,order]=sort(rho,'descend'); order=order+1;
        for oi=1:numel(order)
            i=order(oi); if moved(i-1)||moved(i+1),continue;end
            j=3*(i-2)+1; r=q(j); psi=q(j+1); phi=q(j+2);
            deltaM=r.*[sin(psi)*cos(phi),sin(psi)*sin(phi),cos(psi)];
            targetM=(baseAnchors(i,:)-1).*spacing+deltaM; target=round(targetM./spacing)+1;
            target=projectFeasible(target,cfg.projectionRadius_vox);
            if isempty(target)||isequal(target,baseAnchors(i,:)),continue;end
            [s1,ok1]=segment(anchors(i-1,:),target); [s2,ok2]=segment(target,anchors(i+1,:));
            localBase=basePathXYZ(anchorIdx(i-1):anchorIdx(i+1),:); baseLen=pathLength(localBase);
            if ok1&&ok2&&(pathLength(s1)+pathLength(s2)<=cfg.localDetourRatio*baseLen+1e-9)
                anchors(i,:)=target; moved(i)=true; accepted=accepted+1;
            end
        end
        route=zeros(0,3);
        for i=1:K-1
            if moved(i)||moved(i+1), [seg,ok]=segment(anchors(i,:),anchors(i+1,:)); if ~ok,seg=basePathXYZ(anchorIdx(i):anchorIdx(i+1),:);end
            else, seg=basePathXYZ(anchorIdx(i):anchorIdx(i+1),:); end
            if ~isempty(route)&&isequal(route(end,:),seg(1,:)),seg(1,:)=[];end; route=[route;seg]; %#ok<AGROW>
        end
        p=payload(route,anchors,accepted>0,accepted); p.feasible=p.obstacleSamples==0&&p.belowThresholdSamples==0&&p.boundaryViolations==0&&p.length_m<=Lmax+1e-9;
        J=score(p);
    end

    function J=score(p)
        if p.feasible
            J=-p.minSINR_dB+cfg.tieLength*p.length_m/max(Lmax,eps)+cfg.tieSmooth*p.smoothCost;
            if ~p.modifiedRoute,J=J+cfg.noMovePenalty;end
        else
            J=cfg.penaltyBoundary*p.boundaryViolations+cfg.penaltyObstacle*p.obstacleSamples+cfg.penaltyBelowThreshold*p.belowThresholdSamples+ ...
              cfg.penaltyLength*max(0,p.length_m-Lmax)/max(spacing)+1e3;
        end
    end

    function p=payload(pathXYZ,controlXYZ,modified,nMoves)
        x=pathXYZ(:,1);y=pathXYZ(:,2);z=pathXYZ(:,3); inside=x>=1&x<=dims(2)&y>=1&y<=dims(1)&z>=1&z<=dims(3);
        boundary=nnz(~inside); x=x(inside);y=y(inside);z=z(inside);
        if isempty(x),vals=-inf;nObs=1;nBelow=1;else,lin=sub2ind(dims,y,x,z);vals=double(sinr_dB(lin));nObs=nnz(obs(lin));nBelow=nnz(~isfinite(vals)|vals<threshold_dB);end
        v=sort(vals(isfinite(vals))); if isempty(v),mn=-inf;p05=-inf;av=-inf;else,mn=min(v);p05=v(max(1,ceil(.05*numel(v))));av=mean(v);end
        seg=diff((controlXYZ-1).*spacing,1,1); if size(seg,1)<2,sm=0;else,a=seg(1:end-1,:);b=seg(2:end,:);cs=sum(a.*b,2)./(sqrt(sum(a.^2,2)).*sqrt(sum(b.^2,2))+eps);sm=sum(acos(max(-1,min(1,cs))));end
        p=struct('pathXYZ',pathXYZ,'controlPointsXYZ',controlXYZ,'length_m',pathLength(pathXYZ),'minSINR_dB',mn,'p05SINR_dB',p05,'meanSINR_dB',av, ...
          'smoothCost',sm,'nodeCount',size(pathXYZ,1),'boundaryViolations',boundary,'obstacleSamples',nObs,'belowThresholdSamples',nBelow, ...
          'modifiedRoute',logical(modified),'acceptedMoves',nMoves,'feasible',false,'terminationReason',"unscored");
    end

    function p=projectFeasible(p0,radius)
        lo=max([1 1 1],p0-radius); hi=min([dims(2) dims(1) dims(3)],p0+radius); best=[];bestD=inf;
        for zz=lo(3):hi(3),for yy=lo(2):hi(2),for xx=lo(1):hi(1)
            if hardMask(yy,xx,zz),d=norm(([xx yy zz]-p0).*spacing);if d<bestD,best=[xx yy zz];bestD=d;end,end
        end,end,end; p=best;
    end

    function [P,ok]=segment(a,b)
        am=(a-1).*spacing;bm=(b-1).*spacing;n=max(1,ceil(norm((bm-am)./spacing)/cfg.sampleStepFraction));M=am+(0:n)'/n.*(bm-am);P=round(M./spacing)+1;
        P(:,1)=min(max(P(:,1),1),dims(2));P(:,2)=min(max(P(:,2),1),dims(1));P(:,3)=min(max(P(:,3),1),dims(3));P=P([true;any(diff(P,1,1)~=0,2)],:);
        lin=sub2ind(dims,P(:,2),P(:,1),P(:,3));ok=all(hardMask(lin));
    end

    function L=pathLength(P),if size(P,1)<2,L=0;else,d=diff(double(P),1,1).*spacing;L=sum(sqrt(sum(d.^2,2)));end,end
end
