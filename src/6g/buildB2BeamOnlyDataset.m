function report = buildB2BeamOnlyDataset(b0Root, cacheRoot, outputRoot, opts)
%BUILDB2BEAMONLYDATASET Evaluate beam-only control at fixed 40 dBm power.
%
% B2 is evaluated from a complex desired-channel cache rather than from SINR
% alone. For each B0 record, the function exhaustively searches practical Tx
% and Rx DFT codebooks. Absolute received power is anchored to the audited B0
% Signal_dBm value; the channel is used only for physically meaningful gain
% ratios. If interference covariance is available, Rx-beam interference
% suppression is also evaluated and anchored to B0 Interference_dBm.
%
% Required B0 CSV columns:
% city, ue_count, ue_id, lat, lon, height_m, sinr_dB,
% Signal_dBm, Interference_dBm, isLoS, minPathLoss_dB
%
% Required cache fields (one file per city/density):
% Hdesired [nRx x nTx x nRecords], city, ueCount.
% Optional: Rint_W [nRx x nRx x nRecords], recordKeys.
%
% Important: the records in Hdesired must follow exactly the enriched CSV
% order. Use saveB2ChannelCache.m to validate and save each cache.

arguments
    b0Root (1,1) string
    cacheRoot (1,1) string
    outputRoot (1,1) string
    opts.BaselinePower_dBm (1,1) double = 40
    opts.Noise_dBm (1,1) double = -75.287242
    opts.SinrTargets_dB (1,:) double = [0 5 10]
    opts.PrimaryTarget_dB (1,1) double = 5
    opts.ChunkSize (1,1) double {mustBeInteger,mustBePositive} = 2000
    opts.WriteAllBeamActions (1,1) logical = false
    opts.MaxActionRowsPerScenario (1,1) double {mustBeInteger,mustBePositive} = 2e7
    opts.GainTolerance_dB (1,1) double = 1e-7
end

if ~isfolder(b0Root), error("B0 folder not found: %s", b0Root); end
if ~isfolder(cacheRoot), error("B2 cache folder not found: %s", cacheRoot); end
if ~isfolder(outputRoot), mkdir(outputRoot); end
figRoot = fullfile(outputRoot,"Figures");
if ~isfolder(figRoot), mkdir(figRoot); end

expectedCities = ["Tokyo","SaoPaulo","Chicago"];
expectedUECounts = [1000 2000 4000];
files = dir(fullfile(b0Root,"**","SINR_3D_*_enriched.csv"));
if isempty(files), error("No enriched B0 CSVs found under %s", b0Root); end

scenarioSummary = table();
heightSummary = table();
manifest = table();
allDecisions = table();

for c = expectedCities
    for n = expectedUECounts
        match = findScenario(files,c,n);
        if numel(match) ~= 1
            error("Expected one B0 file for %s/%d; found %d.",c,n,numel(match));
        end
        csvFile = string(fullfile(files(match).folder,files(match).name));
        cacheFile = fullfile(cacheRoot,sprintf("B2_ChannelCache_%s_%d.mat",c,n));
        if ~isfile(cacheFile)
            error("Missing channel cache: %s",cacheFile);
        end

        fprintf("B2: %s / %d UEs\n",c,n);
        T = readtable(csvFile,VariableNamingRule="preserve");
        T = canonicalizeB0(T);
        validateB0(T,c,n);

        C = load(cacheFile);
        validateCache(C,T,c,n);
        H = C.Hdesired;
        hasCovariance = isfield(C,"Rint_W") && ~isempty(C.Rint_W);
        if hasCovariance, Rint = C.Rint_W; else, Rint = []; end

        [nRx,nTx,nRecords] = size(H);
        Wtx = dftCodebook(nTx);
        Vrx = dftCodebook(nRx);
        nTxBeams = size(Wtx,2); nRxBeams = size(Vrx,2);
        nActions = nTxBeams*nRxBeams;

        selectedTx = zeros(nRecords,1,"uint16");
        selectedRx = zeros(nRecords,1,"uint16");
        selectedSinr = -inf(nRecords,1);
        selectedSignal = -inf(nRecords,1);
        selectedInterference = T.Interference_dBm;
        selectedGainRatio_dB = -inf(nRecords,1);
        svdGain = zeros(nRecords,1);
        codebookGain = zeros(nRecords,1);

        writeActions = opts.WriteAllBeamActions && nRecords*nActions <= opts.MaxActionRowsPerScenario;
        if opts.WriteAllBeamActions && ~writeActions
            warning("Skipping all-action CSV for %s/%d: %d rows exceeds limit.",c,n,nRecords*nActions);
        end
        actionParts = cell(ceil(nRecords/opts.ChunkSize),1);

        for first = 1:opts.ChunkSize:nRecords
            last = min(first+opts.ChunkSize-1,nRecords);
            ids = first:last;
            if writeActions
                A = table();
                A.record_id = repelem(ids(:),nActions);
                A.tx_beam_id = repmat(repelem((1:nTxBeams)',nRxBeams),numel(ids),1);
                A.rx_beam_id = repmat(repmat((1:nRxBeams)',nTxBeams,1),numel(ids),1);
                A.sinr_dB = zeros(height(A),1);
                actionOffset = 0;
            end

            for r = ids
                Hr = H(:,:,r);
                if any(~isfinite(real(Hr(:)))) || any(~isfinite(imag(Hr(:))))
                    continue;
                end
                [U,S,~] = svd(Hr,"econ");
                g0 = max(real(diag(S)).^2);
                if ~(isfinite(g0) && g0 > 0), continue; end
                svdGain(r) = g0;

                Y = Vrx' * Hr * Wtx;
                desiredGain = abs(Y).^2;
                signalGrid_dBm = T.Signal_dBm(r) + 10*log10(max(desiredGain,realmin)/g0);

                if hasCovariance
                    R = squeeze(Rint(:,:,r));
                    R = (R+R')/2;
                    v0 = U(:,1);
                    i0 = max(real(v0'*R*v0),realmin);
                    iRatio = zeros(nRxBeams,1);
                    for iv = 1:nRxBeams
                        v = Vrx(:,iv);
                        iRatio(iv) = max(real(v'*R*v),realmin)/i0;
                    end
                    interfByRx_dBm = T.Interference_dBm(r) + 10*log10(iRatio);
                else
                    interfByRx_dBm = repmat(T.Interference_dBm(r),nRxBeams,1);
                end

                denomW = dBm2W(interfByRx_dBm) + dBm2W(opts.Noise_dBm);
                sinrGrid = 10*log10(dBm2W(signalGrid_dBm)./denomW);
                [bestSinr,linearIndex] = max(sinrGrid(:));
                [bestRx,bestTx] = ind2sub(size(sinrGrid),linearIndex);

                selectedTx(r) = bestTx;
                selectedRx(r) = bestRx;
                selectedSinr(r) = bestSinr;
                selectedSignal(r) = signalGrid_dBm(bestRx,bestTx);
                selectedInterference(r) = interfByRx_dBm(bestRx);
                codebookGain(r) = desiredGain(bestRx,bestTx);
                selectedGainRatio_dB(r) = 10*log10(codebookGain(r)/g0);

                if writeActions
                    block = sinrGrid(:);
                    A.sinr_dB(actionOffset+(1:nActions)) = block;
                    actionOffset = actionOffset+nActions;
                end
            end
            if writeActions
                actionParts{ceil(first/opts.ChunkSize)} = A;
            end
            fprintf("  records %d-%d / %d\n",first,last,nRecords);
        end

        finiteRows = isfinite(selectedSinr);
        if any(selectedGainRatio_dB(finiteRows) > opts.GainTolerance_dB)
            error("Codebook desired gain exceeded the per-record SVD bound.");
        end

        D = T(:,["city","ue_count","ue_id","lat","lon","height_m","sinr_dB","Signal_dBm","Interference_dBm","isLoS","minPathLoss_dB"]);
        D.baseline_power_dBm = repmat(opts.BaselinePower_dBm,nRecords,1);
        D.tx_beam_id = selectedTx;
        D.rx_beam_id = selectedRx;
        D.B2_Signal_dBm = selectedSignal;
        D.B2_Interference_dBm = selectedInterference;
        D.B2_SINR_dB = selectedSinr;
        D.B2_minus_B0_dB = selectedSinr-D.sinr_dB;
        D.desired_gain_vs_SVD_dB = selectedGainRatio_dB;
        D.has_interference_covariance = repmat(hasCovariance,nRecords,1);
        for target = opts.SinrTargets_dB
            tag = matlab.lang.makeValidName(sprintf("target_%gdB",target));
            D.("B0_feasible_"+tag) = D.sinr_dB >= target;
            D.("B2_feasible_"+tag) = D.B2_SINR_dB >= target;
            D.("recovered_"+tag) = D.sinr_dB < target & D.B2_SINR_dB >= target;
            D.("lost_"+tag) = D.sinr_dB >= target & D.B2_SINR_dB < target;
        end

        scenarioDir = fullfile(outputRoot,c,string(n));
        if ~isfolder(scenarioDir), mkdir(scenarioDir); end
        decisionFile = fullfile(scenarioDir,sprintf("B2_SelectedBeams_%s_%d.csv",c,n));
        writetable(D,decisionFile);
        if writeActions
            allActions = vertcat(actionParts{:});
            writetable(allActions,fullfile(scenarioDir,sprintf("B2_AllBeamActions_%s_%d.csv",c,n)));
        end

        for target = opts.SinrTargets_dB
            b0ok = D.sinr_dB >= target;
            b2ok = D.B2_SINR_dB >= target;
            recovered = ~b0ok & b2ok;
            lost = b0ok & ~b2ok;
            row = table(c,n,target,nRecords,mean(b0ok),mean(b2ok),mean(recovered),mean(lost), ...
                mean(D.B2_minus_B0_dB(finiteRows),"omitnan"),median(D.B2_minus_B0_dB(finiteRows),"omitnan"), ...
                hasCovariance,nTxBeams,nRxBeams, ...
                'VariableNames',{'City','UECount','SINRTarget_dB','Records','B0Feasibility','B2Feasibility', ...
                'RecoveredFraction','LostFraction','MeanSINRChange_dB','MedianSINRChange_dB', ...
                'HasInterferenceCovariance','TxBeams','RxBeams'});
            scenarioSummary = [scenarioSummary; row]; %#ok<AGROW>
        end

        [G,cityKey,nKey,hKey] = findgroups(D.city,D.ue_count,D.height_m);
        for g = 1:max(G)
            q = G==g;
            for target = opts.SinrTargets_dB
                b0ok = D.sinr_dB(q)>=target; b2ok = D.B2_SINR_dB(q)>=target;
                row = table(cityKey(g),nKey(g),hKey(g),target,sum(q),mean(b0ok),mean(b2ok), ...
                    mean(~b0ok & b2ok),mean(D.B2_minus_B0_dB(q),"omitnan"), ...
                    'VariableNames',{'City','UECount','Height_m','SINRTarget_dB','Records', ...
                    'B0Feasibility','B2Feasibility','RecoveredFraction','MeanSINRChange_dB'});
                heightSummary = [heightSummary; row]; %#ok<AGROW>
            end
        end

        switches = countBeamSwitches(D);
        mrow = table(c,n,string(csvFile),string(cacheFile),string(decisionFile),nRecords,nActions, ...
            hasCovariance,switches.TxSwitches,switches.RxSwitches,switches.Transitions, ...
            'VariableNames',{'City','UECount','B0File','CacheFile','DecisionFile','Records','BeamActions', ...
            'HasInterferenceCovariance','TxSwitches','RxSwitches','AltitudeTransitions'});
        manifest = [manifest; mrow]; %#ok<AGROW>
        allDecisions = [allDecisions; D(:,["city","ue_count","height_m","sinr_dB","B2_SINR_dB","B2_minus_B0_dB"])]; %#ok<AGROW>
    end
end

writetable(scenarioSummary,fullfile(outputRoot,"B2_Scenario_Summary.csv"));
writetable(heightSummary,fullfile(outputRoot,"B2_Height_Summary.csv"));
writetable(manifest,fullfile(outputRoot,"B2_Manifest.csv"));
makeFigures(scenarioSummary,heightSummary,opts.PrimaryTarget_dB,figRoot);
writeSummary(outputRoot,scenarioSummary,manifest,opts);

report = struct('scenarioSummary',scenarioSummary,'heightSummary',heightSummary, ...
    'manifest',manifest,'outputRoot',outputRoot);
fprintf("B2 complete. Outputs: %s\n",outputRoot);
end

function idx = findScenario(files,city,n)
idx = [];
for k=1:numel(files)
    name = string(files(k).name);
    if contains(lower(name),lower(city)) && contains(name,"_"+n+"_enriched.csv")
        idx(end+1)=k; %#ok<AGROW>
    end
end
end

function T = canonicalizeB0(T)
required = ["city","ue_count","ue_id","lat","lon","height_m","sinr_dB", ...
    "Signal_dBm","Interference_dBm","isLoS","minPathLoss_dB"];
names = string(T.Properties.VariableNames);
for wanted = required
    hit = find(strcmpi(names,wanted),1);
    if isempty(hit), error("B0 column missing: %s",wanted); end
    names(hit)=wanted;
end
T.Properties.VariableNames = cellstr(names);
T.city=string(T.city);
end

function validateB0(T,city,n)
if height(T)~=n*21, error("Unexpected B0 row count for %s/%d.",city,n); end
if any(T.city~=city), error("B0 city mismatch for %s.",city); end
if any(T.ue_count~=n), error("B0 UE-count mismatch for %s/%d.",city,n); end
if numel(unique(T.height_m))~=21, error("Expected 21 altitude layers."); end
if any(~isfinite(T.Signal_dBm)) || any(~isfinite(T.Interference_dBm))
    error("B2 requires finite Signal_dBm and Interference_dBm.");
end
end

function validateCache(C,T,city,n)
needed=["Hdesired","city","ueCount"];
for f=needed, if ~isfield(C,f), error("Cache field missing: %s",f); end, end
if string(C.city)~=city || double(C.ueCount)~=n, error("Cache identity mismatch."); end
if ndims(C.Hdesired)~=3 || size(C.Hdesired,3)~=height(T)
    error("Hdesired must be nRx x nTx x %d.",height(T));
end
if isfield(C,"Rint_W") && ~isempty(C.Rint_W)
    if size(C.Rint_W,1)~=size(C.Hdesired,1) || size(C.Rint_W,2)~=size(C.Hdesired,1) || size(C.Rint_W,3)~=height(T)
        error("Rint_W dimensions do not match Hdesired records.");
    end
end
if isfield(C,"recordKeys") && ~isempty(C.recordKeys)
    K=C.recordKeys;
    if height(K)~=height(T) || any(K.ue_id~=T.ue_id) || any(abs(K.height_m-T.height_m)>1e-9)
        error("Cache recordKeys do not match enriched CSV order.");
    end
end
end

function W = dftCodebook(n)
k=(0:n-1)'; m=0:n-1;
W=exp(1i*2*pi*k*m/n)/sqrt(n);
end

function y=dBm2W(x), y=10.^((x-30)/10); end

function S=countBeamSwitches(D)
D=sortrows(D,["ue_id","height_m"]);
newUE=[true; diff(D.ue_id)~=0];
valid=~newUE;
S.TxSwitches=sum(valid & D.tx_beam_id~=[D.tx_beam_id(1);D.tx_beam_id(1:end-1)]);
S.RxSwitches=sum(valid & D.rx_beam_id~=[D.rx_beam_id(1);D.rx_beam_id(1:end-1)]);
S.Transitions=sum(valid);
end

function makeFigures(S,H,target,figRoot)
Q=S(S.SINRTarget_dB==target,:);
f=figure('Color','w','Position',[100 100 900 500]);
x=categorical(Q.City+"-"+string(Q.UECount));
bar(x,100*[Q.B0Feasibility Q.B2Feasibility]); grid on;
ylabel('Feasible records (%)'); legend('B0 SVD','B2 codebook','Location','best');
title(sprintf('B2 beam-only feasibility at %.1f dB',target)); xtickangle(35);
exportgraphics(f,fullfile(figRoot,'B2_1_Feasibility.png'),'Resolution',300); close(f);

Q=H(H.SINRTarget_dB==target,:);
f=figure('Color','w','Position',[100 100 1100 450]); hold on;
for city=unique(Q.City,'stable')'
    R=Q(Q.City==city,:);
    [G,h]=findgroups(R.Height_m);
    y=splitapply(@mean,R.RecoveredFraction,G);
    plot(h,100*y,'-o','LineWidth',1.6,'DisplayName',city);
end
grid on; xlabel('Height (m)'); ylabel('Recovered B0-infeasible records (%)');
title(sprintf('Beam recovery versus altitude at %.1f dB',target)); legend('Location','best');
exportgraphics(f,fullfile(figRoot,'B2_2_Recovery_vs_Height.png'),'Resolution',300); close(f);
end

function writeSummary(outputRoot,S,M,opts)
fid=fopen(fullfile(outputRoot,'B2_Summary.txt'),'w'); cleanup=onCleanup(@()fclose(fid));
fprintf(fid,'DynaSlicer-Power B2 beam-only study\n');
fprintf(fid,'Generated: %s\n',string(datetime('now')));
fprintf(fid,'Serving power: %.1f dBm (fixed)\n',opts.BaselinePower_dBm);
fprintf(fid,'Scenarios: %d\n',height(M));
fprintf(fid,'All caches include interference covariance: %s\n\n',string(all(M.HasInterferenceCovariance)));
Q=S(S.SINRTarget_dB==opts.PrimaryTarget_dB,:);
w=repelem(Q.Records,1);
fprintf(fid,'Primary target: %.1f dB\n',opts.PrimaryTarget_dB);
fprintf(fid,'B0 feasibility: %.3f%%\n',100*sum(Q.B0Feasibility.*w)/sum(w));
fprintf(fid,'B2 feasibility: %.3f%%\n',100*sum(Q.B2Feasibility.*w)/sum(w));
fprintf(fid,'Recovered fraction: %.3f%% of all records\n',100*sum(Q.RecoveredFraction.*w)/sum(w));
fprintf(fid,'Lost fraction: %.3f%% of all records\n\n',100*sum(Q.LostFraction.*w)/sum(w));
fprintf(fid,'Interpretation: without Rint_W, B2 only quantizes the B0 SVD beam and cannot\n');
fprintf(fid,'credibly claim interference suppression or recovery beyond the SVD upper bound.\n');
clear cleanup;
end
