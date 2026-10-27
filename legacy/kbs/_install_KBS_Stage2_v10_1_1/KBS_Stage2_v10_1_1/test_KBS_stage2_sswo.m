function test_KBS_stage2_sswo
% Deterministic smoke test independent of project case files.
root=fileparts(mfilename('fullpath')); addpath(root); Ny=16; Nx=20; Nz=4;
obs=false(Ny,Nx,Nz); obs(5:12,10,1:3)=true; sinr=8*ones(Ny,Nx,Nz); sinr(:,8:12,:)=5.5; sinr(5:12,10,1:3)=4;
s=[2 2 2]; g=[19 15 2]; spacing=[10 10 2]; cfg=kbsStage2Config("preflight");
base=kbsStage2AStar(obs,sinr,s,g,spacing,5,cfg.astarMaxExpanded); assert(base.success);
lcb=kbsStage2LCBPlan(obs,sinr,s,g,spacing,5,cfg); assert(lcb.success); assert(lcb.length_m<=1.10*base.length_m+1e-9);
ss=cfg.sswo; ss.populationSize=12; ss.minPopulation=12; ss.maxIterations=5; ss.totalWaypoints=6;
q=kbsSSWOPlan3D(obs,sinr,s,g,spacing,5,base.length_m,base.pathXYZ,ss,123); assert(isfield(q,'pathXYZ')); assert(q.objectiveEvaluations>0);
f=@(x) sphereObj(x); o=kbsSSWO(f,-5*ones(1,4),5*ones(1,4),struct('populationSize',10,'maxIterations',5,'minPopulation',10,'TR',.7,'Cr',.02,'seed',9));
assert(isfinite(o.bestFitness)); fprintf('PASS: SSWO core, spherical adapter, A*, and LCB smoke tests.\n');
end
function [f,p]=sphereObj(x), f=sum(x.^2); p=struct('feasible',true); end
