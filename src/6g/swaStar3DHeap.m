function [path, stats] = swaStar3DHeap(costVolume, obstacleMask, startVox, goalVox, cfg)
%SWASTAR3DHEAP Efficient 26-connected signal-weighted A* on a 3-D grid.
%   Coordinates are [ix iy iz]. Arrays are indexed as (iy,ix,iz).
%   The binary heap permits duplicate entries; stale entries are discarded.
%
% Required inputs
%   costVolume  positive Ny-by-Nx-by-Nz traversal multiplier
%   obstacleMask logical Ny-by-Nx-by-Nz mask
%   startVox, goalVox [ix iy iz]
%
% Optional cfg fields
%   spacing_m = [dx dy dz]
%   heuristicWeight = 1.0 (1.0 is ordinary admissible A*)
%   maxExpanded = Inf
%   preventCornerCutting = true

% Keep cfg as the fifth positional struct. Using cfg.field entries in an
% arguments block would turn them into name-value arguments and MATLAB would
% then report that the function accepts only four positional inputs.
if nargin < 5 || isempty(cfg), cfg = struct; end
cfg = applyDefaults(cfg,struct( ...
    'spacing_m',[1 1 1], ...
    'heuristicWeight',1.0, ...
    'maxExpanded',Inf, ...
    'preventCornerCutting',true));
validateattributes(costVolume,{'numeric'},{'nonempty','real'});
assert(isnumeric(obstacleMask)||islogical(obstacleMask), ...
    'obstacleMask must be numeric or logical.');
validateattributes(startVox,{'numeric'},{'size',[1 3],'integer','positive'});
validateattributes(goalVox,{'numeric'},{'size',[1 3],'integer','positive'});
validateattributes(cfg.spacing_m,{'numeric'},{'size',[1 3],'positive','finite'});
validateattributes(cfg.heuristicWeight,{'numeric'},{'scalar','positive','finite'});
validateattributes(cfg.maxExpanded,{'numeric'},{'scalar','positive'});
cfg.preventCornerCutting = logical(cfg.preventCornerCutting);

tStart = tic;
sz = size(obstacleMask);
if numel(sz) < 3, sz(3) = 1; end
assert(isequal(size(costVolume), size(obstacleMask)), ...
    'costVolume and obstacleMask must have identical sizes.');
assert(all(startVox >= 1) && startVox(1) <= sz(2) && ...
       startVox(2) <= sz(1) && startVox(3) <= sz(3), 'Start is outside grid.');
assert(all(goalVox >= 1) && goalVox(1) <= sz(2) && ...
       goalVox(2) <= sz(1) && goalVox(3) <= sz(3), 'Goal is outside grid.');

obs = logical(obstacleMask);
startIdx = sub2ind(sz, startVox(2), startVox(1), startVox(3));
goalIdx = sub2ind(sz, goalVox(2), goalVox(1), goalVox(3));
if obs(startIdx) || obs(goalIdx)
    error('SWASTAR:BlockedEndpoint', 'Start or goal is blocked.');
end

finiteCost = isfinite(costVolume) & costVolume > 0;
obs = obs | ~finiteCost;
obs(startIdx) = false;
obs(goalIdx) = false;
minTraversal = double(min(costVolume(finiteCost), [], 'all'));
if isempty(minTraversal) || ~isfinite(minTraversal), minTraversal = 1; end

[dix,diy,diz] = ndgrid(-1:1,-1:1,-1:1);
off = [dix(:),diy(:),diz(:)];
off(all(off == 0,2),:) = [];
step_m = sqrt(sum((off .* cfg.spacing_m).^2,2));

nNodes = numel(obs);
gScore = inf(nNodes,1);
fScore = inf(nNodes,1);
cameFrom = zeros(nNodes,1,'uint32');
closed = false(nNodes,1);

gScore(startIdx) = 0;
f0 = cfg.heuristicWeight * heuristicMeters(startVox, goalVox, cfg.spacing_m) * minTraversal;
fScore(startIdx) = f0;

initialCapacity = min(max(4096, ceil(0.01*nNodes)), 1000000);
heapNode = zeros(initialCapacity,1,'uint32');
heapKey = inf(initialCapacity,1);
heapSize = 0;
heapPush(uint32(startIdx), f0);

expanded = 0;
generated = 1;
reached = false;

while heapSize > 0
    [currentU32, poppedKey] = heapPop();
    current = double(currentU32);
    if closed(current) || poppedKey > fScore(current) + 1e-10
        continue;
    end
    if current == goalIdx
        reached = true;
        break;
    end

    closed(current) = true;
    expanded = expanded + 1;
    if expanded >= cfg.maxExpanded
        break;
    end

    [cy,cx,cz] = ind2sub(sz,current);
    curV = [cx cy cz];
    curCost = double(costVolume(current));

    for k = 1:26
        nv = curV + off(k,:);
        if nv(1) < 1 || nv(1) > sz(2) || nv(2) < 1 || nv(2) > sz(1) || ...
                nv(3) < 1 || nv(3) > sz(3)
            continue;
        end
        nIdx = sub2ind(sz,nv(2),nv(1),nv(3));
        if obs(nIdx) || closed(nIdx), continue; end
        if cfg.preventCornerCutting && nnz(off(k,:)) > 1 && ...
                diagonalTouchesObstacle(curV,off(k,:),obs,sz)
            continue;
        end

        localCost = 0.5*(curCost + double(costVolume(nIdx)));
        tentative = gScore(current) + step_m(k)*localCost;
        if tentative + 1e-12 < gScore(nIdx)
            cameFrom(nIdx) = uint32(current);
            gScore(nIdx) = tentative;
            h = heuristicMeters(nv,goalVox,cfg.spacing_m)*minTraversal;
            newF = tentative + cfg.heuristicWeight*h;
            fScore(nIdx) = newF;
            heapPush(uint32(nIdx),newF);
            generated = generated + 1;
        end
    end
end

if reached
    maxPathNodes = expanded + 2;
    rev = zeros(maxPathNodes,1,'uint32');
    n = 1; rev(n) = uint32(goalIdx);
    while double(rev(n)) ~= startIdx
        p = cameFrom(double(rev(n)));
        if p == 0
            reached = false;
            break;
        end
        n = n + 1;
        if n > numel(rev), rev = [rev; zeros(numel(rev),1,'uint32')]; end %#ok<AGROW>
        rev(n) = p;
    end
else
    rev = zeros(0,1,'uint32'); n = 0;
end

if reached
    lin = double(flipud(rev(1:n)));
    [iy,ix,iz] = ind2sub(sz,lin);
    path = [ix(:),iy(:),iz(:)];
else
    path = zeros(0,3);
end

stats = struct('reachedGoal',reached,'expandedNodes',expanded, ...
    'generatedEntries',generated,'pathCost',gScore(goalIdx), ...
    'runtime_s',toc(tStart),'termination',terminationLabel(reached,expanded,cfg.maxExpanded));

    function heapPush(node,key)
        if heapSize == numel(heapNode)
            grow = max(4096,numel(heapNode));
            heapNode = [heapNode; zeros(grow,1,'uint32')]; %#ok<AGROW>
            heapKey = [heapKey; inf(grow,1)]; %#ok<AGROW>
        end
        heapSize = heapSize + 1;
        i = heapSize;
        while i > 1
            parent = floor(i/2);
            if heapKey(parent) <= key, break; end
            heapNode(i) = heapNode(parent);
            heapKey(i) = heapKey(parent);
            i = parent;
        end
        heapNode(i) = node;
        heapKey(i) = key;
    end

    function [node,key] = heapPop()
        node = heapNode(1); key = heapKey(1);
        lastNode = heapNode(heapSize); lastKey = heapKey(heapSize);
        heapSize = heapSize - 1;
        if heapSize == 0, return; end
        i = 1;
        while true
            left = 2*i;
            if left > heapSize, break; end
            right = left + 1;
            child = left;
            if right <= heapSize && heapKey(right) < heapKey(left), child = right; end
            if heapKey(child) >= lastKey, break; end
            heapNode(i) = heapNode(child);
            heapKey(i) = heapKey(child);
            i = child;
        end
        heapNode(i) = lastNode;
        heapKey(i) = lastKey;
    end
end

function cfg = applyDefaults(cfg,defaults)
names=fieldnames(defaults);
for k=1:numel(names)
    if ~isfield(cfg,names{k}),cfg.(names{k})=defaults.(names{k});end
end
end

function h = heuristicMeters(v,goal,spacing)
h = sqrt(sum(((double(v)-double(goal)).*spacing).^2));
end

function blocked = diagonalTouchesObstacle(curV,delta,obs,sz)
% Conservative check: every axis-adjacent cell used by a diagonal must be free.
blocked = false;
for axisId = find(delta ~= 0)
    q = curV;
    q(axisId) = q(axisId) + delta(axisId);
    if q(1) < 1 || q(1) > sz(2) || q(2) < 1 || q(2) > sz(1) || q(3) < 1 || q(3) > sz(3)
        blocked = true; return;
    end
    if obs(q(2),q(1),q(3)), blocked = true; return; end
end
end

function s = terminationLabel(reached,expanded,maxExpanded)
if reached
    s = "goal";
elseif expanded >= maxExpanded
    s = "maxExpanded";
else
    s = "openSetEmpty";
end
end
