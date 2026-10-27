%% test_swaStar3DHeap.m
% Deterministic synthetic smoke test for the heap-based SW-A* solver.
clear; clc;
Ny=35;Nx=45;Nz=8;
obs=false(Ny,Nx,Nz);
obs(:,23,:)=true; obs(16:20,23,3:6)=false; % one 3-D passage
cost=ones(Ny,Nx,Nz,'single');
cost(1:15,:,:)=3;                         % synthetic poor-signal region
start=[3 18 4];goal=[43 18 4];
cfg=struct('spacing_m',[2 2 5],'heuristicWeight',1, ...
    'maxExpanded',2e6,'preventCornerCutting',true);
[path,stats]=swaStar3DHeap(cost,obs,start,goal,cfg);
assert(stats.reachedGoal,'Synthetic path was not found.');
assert(isequal(path(1,:),start)&&isequal(path(end,:),goal),'Wrong endpoints.');
idx=sub2ind(size(obs),path(:,2),path(:,1),path(:,3));
assert(~any(obs(idx)),'Path intersects obstacle.');
fprintf('PASS: %d nodes, %.3f cost, %.3f s, %d expanded.\n', ...
    size(path,1),stats.pathCost,stats.runtime_s,stats.expandedNodes);
