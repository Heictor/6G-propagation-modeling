function pairIds = selectKBSValidationPairs(odPairs,n)
%SELECTKBSVALIDATIONPAIRS Deterministic distance-stratified mission subset.
assert(istable(odPairs) && ismember('PairID',odPairs.Properties.VariableNames));
n=min(n,height(odPairs));
vars=string(odPairs.Properties.VariableNames);
classIdx=find(strcmpi(vars,'distance_class'),1);
distIdx=find(strcmpi(vars,'direct_distance_m'),1);
if ~isempty(classIdx)
    classes=string(odPairs{:,classIdx});
    u=unique(classes,'stable'); selected=[];
    base=floor(n/numel(u)); remn=mod(n,numel(u));
    for i=1:numel(u)
        take=base+(i<=remn); ids=double(odPairs.PairID(classes==u(i)));
        ids=sort(ids); if take>0
            pos=unique(round(linspace(1,numel(ids),min(take,numel(ids)))));
            selected=[selected;ids(pos(:))]; %#ok<AGROW>
        end
    end
    remaining=setdiff(sort(double(odPairs.PairID)),selected,'stable');
    selected=[selected;remaining(1:min(n-numel(selected),numel(remaining)))];
elseif ~isempty(distIdx)
    [~,ord]=sort(double(odPairs{:,distIdx})); ids=double(odPairs.PairID(ord));
    pos=unique(round(linspace(1,numel(ids),n))); selected=ids(pos(:));
else
    ids=sort(double(odPairs.PairID)); pos=unique(round(linspace(1,numel(ids),n))); selected=ids(pos(:));
end
pairIds=sort(selected(1:min(n,numel(selected))))';
end
