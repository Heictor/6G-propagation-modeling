% Read-only comparison of the three public source caches to six 5-dB cases.
% Requires successful njr_kbs_fetch_caches.py job with its verification marker.
outDir = getenv('NJR_OUT_DIR'); assert(~isempty(outDir),'NJR_OUT_DIR required');
work = fullfile(getenv('USERPROFILE'),'.notion-job-runner','work');
marks = dir(fullfile(work,'out','*','kbs_source_cache_verified.txt'));
assert(~isempty(marks),'No checksum-verified cache download found. Run njr_kbs_fetch_caches.py first.');
[~,latest] = max([marks.datenum]); cacheDir = marks(latest).folder;
caseDir = fullfile(work,'deposits','KBS_Cases_v1.0.0','Dataset','KBS','Cases');
coords = {'start_ix','start_iy','start_iz','goal_ix','goal_iy','goal_iz', ...
 'start_x_m','start_y_m','start_z_m','goal_x_m','goal_y_m','goal_z_m','direct_distance_m'};
rows = table();
for city = ["Chicago","SaoPaulo","Tokyo"]
    F=load(fullfile(cacheDir,'SWASTAR_Cache_'+city+'_2000.mat'),'pairs');
    P=F.pairs; assert(istable(P)&&height(P)==30,'Bad cache pair table');
    for field = ["B0","B2Hybrid"]
        name=city+'_'+field+'_Rooftop_05dB';
        C=load(fullfile(caseDir,name+'.mat'),'caseData'); Q=C.caseData.odPairs;
        assert(istable(Q)&&height(Q)==30,'Bad case pair table');
        [ok,idx]=ismember(string(Q.pair_id),string(P.pair_id));
        assert(all(ok)&&numel(unique(idx))==30,'Pair identifier mismatch');
        delta=abs(double(Q{:,coords})-double(P{idx,coords}));
        assert(all(isfinite(delta),'all'),'Non-finite endpoint data');
        maxErr=max(delta,[],'all');
        assert(maxErr<1e-9,'Case/cache endpoint mismatch: %s',name);
        fprintf('%s: %d pairs, max endpoint/distance difference %.12g\n',name,height(Q),maxErr);
        rows=[rows; table(name,height(Q),maxErr,'VariableNames',{'Case','Pairs','MaxDifference'})]; %#ok<AGROW>
    end
end
writetable(rows,fullfile(outDir,'kbs_cache_endpoint_match.csv'));
fprintf('PASS: all six deposited 5-dB case tables match the three named source cache tables.\n');
fprintf('This validates endpoint agreement, not the historical Stage 2 execution input hashes.\n');
