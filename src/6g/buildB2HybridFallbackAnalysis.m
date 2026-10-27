function report = buildB2HybridFallbackAnalysis(dftRoot,outputRoot,opts)
%BUILDB2HYBRIDFALLBACKANALYSIS Safe SVD/DFT selection from existing B2 results.
%
% This is a post-processing analysis. It does not load channel caches and does
% not run ray tracing, channel construction, SVD, or the DFT beam search.
%
% For every record, the policy retains the B0 SVD operating mode unless the
% already-evaluated best DFT beam pair improves SINR by more than TieTolerance_dB.
%
% Required input files:
%   <dftRoot>/<City>/<N>/B2_SelectedBeams_<City>_<N>.csv
%
% Main outputs:
%   B2_Hybrid_SelectedMode_<City>_<N>.csv
%   B2_Hybrid_Scenario_Summary.csv
%   B2_Hybrid_Height_Summary.csv
%   B2_Hybrid_Global_Summary.csv
%   B2_Hybrid_Manifest.csv
%   B2_Hybrid_Summary.txt
%   Figures/*.png

arguments
    dftRoot (1,1) string
    outputRoot (1,1) string
    opts.SinrTargets_dB (1,:) double = [0 5 10]
    opts.PrimaryTarget_dB (1,1) double = 5
    opts.TieTolerance_dB (1,1) double {mustBeNonnegative} = 1e-9
    opts.WriteRecordFiles (1,1) logical = true
end

if ~isfolder(dftRoot)
    error("Frozen DFT64 folder not found: %s",dftRoot);
end
if ~isfolder(outputRoot), mkdir(outputRoot); end
figRoot=fullfile(outputRoot,"Figures");
if ~isfolder(figRoot), mkdir(figRoot); end

expectedCities=["Tokyo","SaoPaulo","Chicago"];
expectedUECounts=[1000 2000 4000];
scenarioSummary=table();
heightSummary=table();
manifest=table();

for city=expectedCities
    for n=expectedUECounts
        inputFile=fullfile(dftRoot,city,string(n), ...
            sprintf("B2_SelectedBeams_%s_%d.csv",city,n));
        if ~isfile(inputFile)
            error("Missing frozen DFT64 decision file: %s",inputFile);
        end

        fprintf("Hybrid fallback: %s / %d UEs\n",city,n);
        T=readtable(inputFile,VariableNamingRule="preserve");
        T=canonicalizeInput(T);
        validateInput(T,city,n);

        b0=T.sinr_dB;
        dft=T.B2_SINR_dB;
        finiteDFT=isfinite(dft);
        useDFT=finiteDFT & dft>b0+opts.TieTolerance_dB;

        hybrid=b0;
        hybrid(useDFT)=dft(useDFT);
        mode=repmat("SVD_Fallback",height(T),1);
        mode(useDFT)="DFT_Codebook";

        D=T;
        D.DFT_candidate_SINR_dB=dft;
        D.Hybrid_SINR_dB=hybrid;
        D.Hybrid_minus_B0_dB=hybrid-b0;
        D.SelectedMode=mode;
        D.hybrid_tx_beam_id=zeros(height(T),1,"uint16");
        D.hybrid_rx_beam_id=zeros(height(T),1,"uint16");
        D.hybrid_tx_beam_id(useDFT)=uint16(D.tx_beam_id(useDFT));
        D.hybrid_rx_beam_id(useDFT)=uint16(D.rx_beam_id(useDFT));

        for target=opts.SinrTargets_dB
            tag=matlab.lang.makeValidName(sprintf("target_%gdB",target));
            b0ok=b0>=target;
            dftok=dft>=target;
            hybridok=hybrid>=target;
            D.("Hybrid_feasible_"+tag)=hybridok;
            D.("Hybrid_recovered_"+tag)=~b0ok & hybridok;
            D.("Hybrid_lost_"+tag)=b0ok & ~hybridok;
            D.("DFT_feasible_"+tag)=dftok;
        end

        % Safety invariants: the fallback policy cannot degrade B0.
        if any(hybrid<b0-opts.TieTolerance_dB)
            error("Hybrid safety violation for %s/%d.",city,n);
        end

        scenarioDir=fullfile(outputRoot,city,string(n));
        if ~isfolder(scenarioDir), mkdir(scenarioDir); end
        outputFile=fullfile(scenarioDir, ...
            sprintf("B2_Hybrid_SelectedMode_%s_%d.csv",city,n));
        if opts.WriteRecordFiles
            writetable(D,outputFile);
        else
            outputFile="";
        end

        for target=opts.SinrTargets_dB
            b0ok=b0>=target;
            dftok=dft>=target;
            hybridok=hybrid>=target;
            recovered=~b0ok & hybridok;
            dftLost=b0ok & ~dftok;
            hybridLost=b0ok & ~hybridok;
            if any(hybridLost)
                error("Hybrid lost %d B0-feasible records for %s/%d at %.1f dB.", ...
                    nnz(hybridLost),city,n,target);
            end
            selectedGain=hybrid(useDFT)-b0(useDFT);
            row=table(city,n,target,height(T),mean(b0ok),mean(dftok), ...
                mean(hybridok),mean(recovered),mean(dftLost),mean(hybridLost), ...
                mean(useDFT),mean(selectedGain,"omitnan"), ...
                median(selectedGain,"omitnan"), ...
                'VariableNames',{'City','UECount','SINRTarget_dB','Records', ...
                'B0Feasibility','DFTFeasibility','HybridFeasibility', ...
                'RecoveredFraction','DFTLostFraction','HybridLostFraction', ...
                'DFTSelectedFraction','MeanGainWhenDFTSelected_dB', ...
                'MedianGainWhenDFTSelected_dB'});
            scenarioSummary=[scenarioSummary;row]; %#ok<AGROW>
        end

        heights=unique(D.height_m,'stable')';
        for z=heights
            q=D.height_m==z;
            for target=opts.SinrTargets_dB
                b0ok=b0(q)>=target;
                dftok=dft(q)>=target;
                hybridok=hybrid(q)>=target;
                row=table(city,n,z,target,nnz(q),mean(b0ok),mean(dftok), ...
                    mean(hybridok),mean(~b0ok & hybridok),mean(useDFT(q)), ...
                    mean(hybrid(q)-b0(q),"omitnan"), ...
                    'VariableNames',{'City','UECount','Height_m','SINRTarget_dB', ...
                    'Records','B0Feasibility','DFTFeasibility','HybridFeasibility', ...
                    'RecoveredFraction','DFTSelectedFraction','MeanHybridGain_dB'});
                heightSummary=[heightSummary;row]; %#ok<AGROW>
            end
        end

        sw=countHybridSwitches(D);
        mrow=table(city,n,string(inputFile),string(outputFile),height(T), ...
            nnz(useDFT),mean(useDFT),sw.ModeSwitches,sw.DFTTxSwitches, ...
            sw.DFTRxSwitches,sw.AltitudeTransitions, ...
            'VariableNames',{'City','UECount','InputFile','OutputFile','Records', ...
            'DFTSelectedRecords','DFTSelectedFraction','ModeSwitches', ...
            'DFTTxSwitches','DFTRxSwitches','AltitudeTransitions'});
        manifest=[manifest;mrow]; %#ok<AGROW>
    end
end

% Weighted global summary by SINR target.
globalSummary=table();
for target=opts.SinrTargets_dB
    Q=scenarioSummary(scenarioSummary.SINRTarget_dB==target,:);
    w=Q.Records;
    weighted=@(x) sum(x.*w)/sum(w);
    row=table(target,sum(w),weighted(Q.B0Feasibility), ...
        weighted(Q.DFTFeasibility),weighted(Q.HybridFeasibility), ...
        weighted(Q.RecoveredFraction),weighted(Q.DFTLostFraction), ...
        weighted(Q.HybridLostFraction),weighted(Q.DFTSelectedFraction), ...
        'VariableNames',{'SINRTarget_dB','Records','B0Feasibility', ...
        'DFTFeasibility','HybridFeasibility','RecoveredFraction', ...
        'DFTLostFraction','HybridLostFraction','DFTSelectedFraction'});
    globalSummary=[globalSummary;row]; %#ok<AGROW>
end

if sum(manifest.Records)~=441000
    error("Expected 441000 records across nine scenarios; found %d.",sum(manifest.Records));
end
if height(manifest)~=9
    error("Expected nine scenarios; found %d.",height(manifest));
end
if any(globalSummary.HybridLostFraction~=0)
    error("Global hybrid safety invariant failed.");
end

writetable(scenarioSummary,fullfile(outputRoot,"B2_Hybrid_Scenario_Summary.csv"));
writetable(heightSummary,fullfile(outputRoot,"B2_Hybrid_Height_Summary.csv"));
writetable(globalSummary,fullfile(outputRoot,"B2_Hybrid_Global_Summary.csv"));
writetable(manifest,fullfile(outputRoot,"B2_Hybrid_Manifest.csv"));
makeFigures(scenarioSummary,heightSummary,opts.PrimaryTarget_dB,figRoot);
writeSummary(outputRoot,globalSummary,manifest,opts);

report=struct('scenarioSummary',scenarioSummary, ...
    'heightSummary',heightSummary,'globalSummary',globalSummary, ...
    'manifest',manifest,'outputRoot',outputRoot);
fprintf("Hybrid fallback analysis complete. Outputs: %s\n",outputRoot);
end

function T=canonicalizeInput(T)
required=["city","ue_count","ue_id","lat","lon","height_m", ...
    "sinr_dB","B2_SINR_dB","tx_beam_id","rx_beam_id"];
names=string(T.Properties.VariableNames);
for wanted=required
    hit=find(strcmpi(names,wanted),1);
    if isempty(hit), error("Input column missing: %s",wanted); end
    names(hit)=wanted;
end
T.Properties.VariableNames=cellstr(names);
T.city=string(T.city);
end

function validateInput(T,city,n)
if height(T)~=n*21
    error("Unexpected row count for %s/%d: %d.",city,n,height(T));
end
if any(T.city~=city), error("City mismatch for %s.",city); end
if any(T.ue_count~=n), error("UE-count mismatch for %s/%d.",city,n); end
if numel(unique(T.height_m))~=21, error("Expected 21 altitude layers."); end
if any(~isfinite(T.sinr_dB)), error("B0 SINR contains nonfinite values."); end
keys=T(:,["ue_id","height_m"]);
if height(unique(keys,"rows"))~=height(T)
    error("Duplicate (ue_id,height_m) keys for %s/%d.",city,n);
end
end

function S=countHybridSwitches(D)
D=sortrows(D,["ue_id","height_m"]);
newUE=[true;diff(D.ue_id)~=0];
valid=~newUE;
prevMode=[D.SelectedMode(1);D.SelectedMode(1:end-1)];
prevTx=[D.hybrid_tx_beam_id(1);D.hybrid_tx_beam_id(1:end-1)];
prevRx=[D.hybrid_rx_beam_id(1);D.hybrid_rx_beam_id(1:end-1)];
S.ModeSwitches=sum(valid & D.SelectedMode~=prevMode);
bothDFT=valid & D.SelectedMode=="DFT_Codebook" & prevMode=="DFT_Codebook";
S.DFTTxSwitches=sum(bothDFT & D.hybrid_tx_beam_id~=prevTx);
S.DFTRxSwitches=sum(bothDFT & D.hybrid_rx_beam_id~=prevRx);
S.AltitudeTransitions=sum(valid);
end

function makeFigures(S,H,target,figRoot)
Q=S(S.SINRTarget_dB==target,:);
f=figure('Color','w','Position',[100 100 1050 520]);
x=categorical(Q.City+"-"+string(Q.UECount));
bar(x,100*[Q.B0Feasibility Q.DFTFeasibility Q.HybridFeasibility]); grid on;
ylabel('Feasible records (%)');
legend('B0 SVD','DFT64 only','Hybrid SVD/DFT','Location','best');
title(sprintf('Safe hybrid feasibility at %.1f dB',target)); xtickangle(35);
exportgraphics(f,fullfile(figRoot,'B2_Hybrid_1_Feasibility.png'),'Resolution',300); close(f);

Q=H(H.SINRTarget_dB==target,:);
f=figure('Color','w','Position',[100 100 1100 450]); hold on;
for city=unique(Q.City,'stable')'
    R=Q(Q.City==city,:);
    [G,h]=findgroups(R.Height_m);
    y=splitapply(@(x,w)sum(x.*w)/sum(w),R.RecoveredFraction,R.Records,G);
    plot(h,100*y,'-o','LineWidth',1.6,'DisplayName',city);
end
grid on; xlabel('Height (m)'); ylabel('Recovered B0-infeasible records (%)');
title(sprintf('Safe hybrid recovery versus altitude at %.1f dB',target));
legend('Location','best');
exportgraphics(f,fullfile(figRoot,'B2_Hybrid_2_Recovery_vs_Height.png'),'Resolution',300); close(f);
end

function writeSummary(outputRoot,G,M,opts)
fid=fopen(fullfile(outputRoot,'B2_Hybrid_Summary.txt'),'w');
if fid<0, error("Could not create hybrid summary file."); end
cleanup=onCleanup(@()fclose(fid));
fprintf(fid,'DynaSlicer-Power B2 hybrid SVD/DFT fallback analysis\n');
fprintf(fid,'Generated: %s\n',string(datetime('now')));
fprintf(fid,'Source: frozen DFT64 selected-beam outputs\n');
fprintf(fid,'Scenarios: %d\n',height(M));
fprintf(fid,'Records: %d\n',sum(M.Records));
fprintf(fid,'Tie tolerance: %.3g dB\n\n',opts.TieTolerance_dB);
for k=1:height(G)
    fprintf(fid,'Target %.1f dB\n',G.SINRTarget_dB(k));
    fprintf(fid,'  B0 feasibility: %.3f%%\n',100*G.B0Feasibility(k));
    fprintf(fid,'  DFT64 feasibility: %.3f%%\n',100*G.DFTFeasibility(k));
    fprintf(fid,'  Hybrid feasibility: %.3f%%\n',100*G.HybridFeasibility(k));
    fprintf(fid,'  Recovered: %.3f%% of all records\n',100*G.RecoveredFraction(k));
    fprintf(fid,'  DFT64 lost: %.3f%% of all records\n',100*G.DFTLostFraction(k));
    fprintf(fid,'  Hybrid lost: %.3f%% of all records\n\n',100*G.HybridLostFraction(k));
end
fprintf(fid,'Interpretation: this is a safe supervisory policy. It retains the\n');
fprintf(fid,'existing B0 SVD operating mode unless the evaluated DFT64 action has\n');
fprintf(fid,'strictly higher SINR. It is not a DFT-only result and does not change\n');
fprintf(fid,'the fixed 40 dBm serving-power assumption.\n');
clear cleanup;
end
