function out = kbsSSWO(fobj,lb,ub,opt)
%KBSSSWO Spherical-vector Spider Wasp Optimizer core.
% Implements Eqs. (11)-(32) and Algorithm 2 of Abdel-Basset et al.,
% Knowledge-Based Systems 316 (2025) 113344. Function evaluations are
% counted explicitly; one iteration is one population sweep.
if nargin<4, opt=struct; end
opt=defaults(opt,struct('populationSize',50,'maxIterations',500,'minPopulation',50, ...
    'TR',0.7,'Cr',0.02,'seed',1,'verbose',false,'initialPositions',[]));
assert(isa(fobj,'function_handle')&&isrow(lb)&&isrow(ub));
assert(numel(lb)==numel(ub) && all(ub>lb));
rng(opt.seed,'twister');
N0 = round(opt.populationSize); Nmin = min(round(opt.minPopulation),N0);
D = numel(lb); X = lb + rand(N0,D).*(ub-lb);
if ~isempty(opt.initialPositions)
    P=opt.initialPositions; assert(size(P,2)==D,'initialPositions has wrong width.');
    n=min(N0,size(P,1)); X(1:n,:)=P(1:n,:); X(1:n,:)=min(max(X(1:n,:),lb),ub);
end
fit = inf(N0,1); payload = cell(N0,1); evals = 0;
bestF = inf; bestX = X(1,:); bestPayload = [];
for i=1:N0
    [fit(i),payload{i}] = fobj(X(i,:)); evals=evals+1;
    if fit(i)<bestF, bestF=fit(i); bestX=X(i,:); bestPayload=payload{i}; end
end
maxEvals = N0 + opt.maxIterations*N0;
history = nan(opt.maxIterations+1,4); history(1,:)=[0 evals bestF N0];
iter=0;
while iter<opt.maxIterations && evals<maxEvals
    iter=iter+1; N=size(X,1); k=max(0,1-evals/maxEvals);
    if rand < opt.TR
        % Hunting/nesting behavior, Eqs. (11)-(27).
        for i=1:N
            old=X(i,:); oldF=fit(i); oldP=payload{i}; idx=randperm(N,min(3,N));
            while numel(idx)<3, idx(end+1)=randi(N); end
            a=idx(1); b=idx(2); c=idx(3);
            if i < N*k
                if rand < k
                    r3=rand; r4=rand;
                    if r3<r4                         % Eq. (11)/(12)
                        mu1=abs(randn)*rand;
                        cand=old+mu1*(X(a,:)-X(b,:));
                    else                             % Eq. (13)-(15)
                        ell=-2+rand; B=1/(1+exp(ell)); mu2=B*cos(2*pi*ell);
                        cand=X(c,:)+mu2*(lb+rand(1,D).*(ub-lb));
                    end
                else
                    if rand<0.5                      % Eq. (17)/(18)
                        C=(2-2*evals/maxEvals)*rand;
                        cand=old+C*abs(2*rand(1,D).*X(a,:)-old);
                    else                             % Eq. (19)/(20)
                        vc=-k+2*k*rand(1,D); cand=old.*vc;
                    end
                end
            else
                ell=-2+rand; r3=rand; r4=rand;
                if r3<r4                             % Eq. (23)
                    cand=bestX+cos(2*pi*ell).*(bestX-old);
                else                                 % Eq. (24)/(25)
                    gamma=kbsLevy(D); U=double(rand(1,D)>rand(1,D));
                    cand=X(a,:)+r3*abs(gamma).*(X(a,:)-old)+(1-r3).*U.*(X(b,:)-X(c,:));
                end
            end
            cand=kbsRandomReset(cand,lb,ub);
            [fnew,pnew]=fobj(cand); evals=evals+1;
            if fnew<oldF, X(i,:)=cand; fit(i)=fnew; payload{i}=pnew;
            else, X(i,:)=old; fit(i)=oldF; payload{i}=oldP; end
            if fit(i)<bestF, bestF=fit(i); bestX=X(i,:); bestPayload=payload{i}; end
            if evals>=maxEvals, break; end
        end
    else
        % Mating behavior, Eqs. (28)-(31).
        for i=1:N
            old=X(i,:); oldF=fit(i); oldP=payload{i}; idx=randperm(N,min(3,N));
            while numel(idx)<3, idx(end+1)=randi(N); end
            a=idx(1); b=idx(2); c=idx(3); ell=-2+rand;
            if fit(a)<fit(i), v1=X(a,:)-old; else, v1=old-X(a,:); end
            if fit(b)<fit(c), v2=X(b,:)-X(c,:); else, v2=X(c,:)-X(b,:); end
            male=old+exp(ell)*abs(randn).*v1+(1-exp(ell))*abs(randn).*v2;
            mask=rand(1,D)<opt.Cr; cand=old; cand(mask)=male(mask);
            cand=kbsRandomReset(cand,lb,ub);
            [fnew,pnew]=fobj(cand); evals=evals+1;
            if fnew<oldF, X(i,:)=cand; fit(i)=fnew; payload{i}=pnew;
            else, X(i,:)=old; fit(i)=oldF; payload{i}=oldP; end
            if fit(i)<bestF, bestF=fit(i); bestX=X(i,:); bestPayload=payload{i}; end
            if evals>=maxEvals, break; end
        end
    end
    % Eq. (32): reduce only the tail; paper settings Nmin=N0 keep N fixed.
    target=max(Nmin,fix(Nmin+(N0-Nmin)*max(0,1-evals/maxEvals)));
    if size(X,1)>target
        [~,ord]=sort(fit,'ascend'); ord=ord(1:target);
        X=X(ord,:); fit=fit(ord); payload=payload(ord);
    end
    history(iter+1,:)=[iter evals bestF size(X,1)];
    if opt.verbose && (iter==1 || mod(iter,10)==0)
        fprintf('[SSWO] iter %d/%d evals=%d best=%.8g feasible=%d\n',iter,opt.maxIterations,evals,bestF,kbsPayloadFeasible(bestPayload));
    end
end
out=struct('bestFitness',bestF,'bestPosition',bestX,'bestPayload',bestPayload, ...
    'evaluations',evals,'iterations',iter,'history',history(1:iter+1,:), ...
    'seed',opt.seed,'paperParameters',struct('TR',opt.TR,'Cr',opt.Cr,'Nmin',Nmin));
end
function x=kbsRandomReset(x,lb,ub)
bad=(x<lb)|(x>ub)|~isfinite(x); x(bad)=lb(bad)+rand(1,nnz(bad)).*(ub(bad)-lb(bad));
end
function L=kbsLevy(d)
beta=1.5; sig=(gamma(1+beta)*sin(pi*beta/2)/(gamma((1+beta)/2)*beta*2^((beta-1)/2)))^(1/beta);
L=0.05*(randn(1,d)*sig)./(abs(randn(1,d)).^(1/beta)+eps);
end
function tf=kbsPayloadFeasible(p)
tf=~isempty(p)&&isstruct(p)&&isfield(p,'feasible')&&p.feasible;
end
function s=defaults(s,d)
n=fieldnames(d); for i=1:numel(n), if ~isfield(s,n{i}), s.(n{i})=d.(n{i}); end, end
end
