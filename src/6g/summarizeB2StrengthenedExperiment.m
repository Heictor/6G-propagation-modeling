function summary=summarizeB2StrengthenedExperiment(rootDir,thresholds,cfg)
%SUMMARIZEB2STRENGTHENEDEXPERIMENT Cross-threshold B0/B2 evidence.
if ~isfield(cfg,'bootstrapSamples'),cfg.bootstrapSamples=10000;end
if ~isfield(cfg,'bootstrapSeed'),cfg.bootstrapSeed=20260910;end
outDir=fullfile(rootDir,'CrossThresholdFigures');if ~isfolder(outDir),mkdir(outDir);end
cities=string(cfg.cities);routes=["Primary","Secondary"];rows={};q=0;
for ti=1:numel(thresholds)
    p=fullfile(rootDir,sprintf('Threshold_%02ddB',thresholds(ti)), ...
        'SWASTAR_B0_B2_Paired_Comparison.csv');
    T=readtable(p,'TextType','string');
    for ci=1:numel(cities),for ri=1:2
        W=T(T.City==cities(ci)&T.RouteType==routes(ri),:);q=q+1;
        rows{q}=oneSummary(W,thresholds(ti),cities(ci),routes(ri),cfg.bootstrapSamples,cfg.bootstrapSeed+1000*ti+100*ci+ri);
    end,end
    for ri=1:2
        W=T(T.RouteType==routes(ri),:);q=q+1;
        rows{q}=oneSummary(W,thresholds(ti),"All",routes(ri),cfg.bootstrapSamples,cfg.bootstrapSeed+2000*ti+ri);
    end
end
summary=vertcat(rows{:});
writetable(summary,fullfile(rootDir,'B2_Strengthened_CrossThreshold_Summary.csv'));
blue=[0.153 0.514 0.871];orange=[0.835 0.502 0.231];green=[0.275 0.631 0.443];
red=[0.898 0.392 0.345];dark=[0.173 0.173 0.169];colors=[blue;orange;green];

% Figure 1: overall path existence versus threshold.
f=newFigure(cfg,[1450 690]);tl=tiledlayout(f,1,2,'TileSpacing','compact','Padding','compact');
for ri=1:2
    ax=nexttile(tl);hold(ax,'on');W=summary(summary.City=="All"&summary.RouteType==routes(ri),:);W=sortrows(W,'Threshold_dB');
    errorbar(ax,W.Threshold_dB,W.B0PathExistence_pct, ...
        W.B0PathExistence_pct-W.B0WilsonLow_pct,W.B0WilsonHigh_pct-W.B0PathExistence_pct, ...
        '-o','Color',blue,'MarkerFaceColor',blue,'LineWidth',1.8,'CapSize',7,'DisplayName','B0');
    errorbar(ax,W.Threshold_dB,W.B2PathExistence_pct, ...
        W.B2PathExistence_pct-W.B2WilsonLow_pct,W.B2WilsonHigh_pct-W.B2PathExistence_pct, ...
        '-s','Color',orange,'MarkerFaceColor',orange,'LineWidth',1.8,'CapSize',7,'DisplayName','B2 hybrid');
    xlabel(ax,'Hard SINR threshold (dB)');ylabel(ax,'Path existence (%)');ylim(ax,[0 105]);xticks(ax,thresholds);
    title(ax,routes(ri)+' routes');grid(ax,'on');styleAxes(ax);if ri==1,legend(ax,'Location','southwest','Box','off');end
end
title(tl,'B2 connectivity contribution under increasingly strict SINR constraints','FontWeight','bold');
saveBoth(f,outDir,'FigS1_Path_Existence_Threshold_Sweep',cfg);

% Figure 2: B2-only newly connected routes by city and threshold.
f=newFigure(cfg,[1450 690]);tl=tiledlayout(f,1,2,'TileSpacing','compact','Padding','compact');
for ri=1:2
    ax=nexttile(tl);hold(ax,'on');Y=zeros(numel(thresholds),numel(cities));
    for ti=1:numel(thresholds),for ci=1:numel(cities)
        W=summary(summary.Threshold_dB==thresholds(ti)&summary.City==cities(ci)&summary.RouteType==routes(ri),:);
        Y(ti,ci)=W.NewlyConnectedByB2;
    end,end
    b=bar(ax,categorical(string(thresholds),string(thresholds)),Y,'grouped');
    for ci=1:numel(cities),b(ci).FaceColor=colors(ci,:);end
    xlabel(ax,'Hard SINR threshold (dB)');ylabel(ax,'B2-only connected routes');title(ax,routes(ri)+' routes');grid(ax,'on');styleAxes(ax);
    if ri==1,legend(ax,cellstr(cities),'Location','northwest','Box','off');end
end
title(tl,'Routes infeasible under B0 but feasible under B2','FontWeight','bold');
saveBoth(f,outDir,'FigS2_Newly_Connected_By_B2',cfg);

% Figure 3: paired length changes by city and threshold.
f=newFigure(cfg,[1600 650]);tl=tiledlayout(f,1,3,'TileSpacing','compact','Padding','compact');
for ci=1:numel(cities)
    ax=nexttile(tl);hold(ax,'on');
    for ri=1:2
        W=summary(summary.City==cities(ci)&summary.RouteType==routes(ri),:);W=sortrows(W,'Threshold_dB');col=blue;if ri==2,col=orange;end
        errorbar(ax,W.Threshold_dB,W.MeanLengthChange_m, ...
            W.MeanLengthChange_m-W.LengthCILow_m,W.LengthCIHigh_m-W.MeanLengthChange_m, ...
            '-o','Color',col,'MarkerFaceColor',col,'LineWidth',1.7,'CapSize',7,'DisplayName',routes(ri));
    end
    yline(ax,0,'--','Color',dark,'HandleVisibility','off');xlabel(ax,'SINR threshold (dB)');
    if ci==1,ylabel(ax,'Paired length change, B2 - B0 (m)');end
    title(ax,cities(ci));xticks(ax,thresholds);grid(ax,'on');styleAxes(ax);if ci==1,legend(ax,'Location','best','Box','off');end
end
title(tl,'B2 route-length effect with bootstrap 95% confidence intervals','FontWeight','bold');
saveBoth(f,outDir,'FigS3_Route_Length_Threshold_Sweep',cfg);

% Figure 4: recovered-voxel use by city and threshold.
f=newFigure(cfg,[1600 650]);tl=tiledlayout(f,1,3,'TileSpacing','compact','Padding','compact');
for ci=1:numel(cities)
    ax=nexttile(tl);hold(ax,'on');
    for ri=1:2
        W=summary(summary.City==cities(ci)&summary.RouteType==routes(ri),:);W=sortrows(W,'Threshold_dB');col=blue;if ri==2,col=orange;end
        errorbar(ax,W.Threshold_dB,W.MeanRecoveredVoxel_pct, ...
            W.MeanRecoveredVoxel_pct-W.RecoveredCILow_pct,W.RecoveredCIHigh_pct-W.MeanRecoveredVoxel_pct, ...
            '-o','Color',col,'MarkerFaceColor',col,'LineWidth',1.7,'CapSize',7,'DisplayName',routes(ri));
    end
    xlabel(ax,'SINR threshold (dB)');if ci==1,ylabel(ax,'B2-recovered route voxels (%)');end
    title(ax,cities(ci));xticks(ax,thresholds);grid(ax,'on');styleAxes(ax);if ci==1,legend(ax,'Location','best','Box','off');end
end
title(tl,'Operational use of B2-recovered coverage','FontWeight','bold');
saveBoth(f,outDir,'FigS4_Recovered_Voxels_Threshold_Sweep',cfg);

% Figure 5: paired P05 SINR changes by city and threshold.
f=newFigure(cfg,[1600 650]);tl=tiledlayout(f,1,3,'TileSpacing','compact','Padding','compact');
for ci=1:numel(cities)
    ax=nexttile(tl);hold(ax,'on');
    for ri=1:2
        W=summary(summary.City==cities(ci)&summary.RouteType==routes(ri),:);W=sortrows(W,'Threshold_dB');col=blue;if ri==2,col=orange;end
        errorbar(ax,W.Threshold_dB,W.MeanP05Change_dB, ...
            W.P05CILow_dB-W.MeanP05Change_dB,W.P05CIHigh_dB-W.MeanP05Change_dB, ...
            '-o','Color',col,'MarkerFaceColor',col,'LineWidth',1.7,'CapSize',7,'DisplayName',routes(ri));
    end
    yline(ax,0,'--','Color',dark,'HandleVisibility','off');xlabel(ax,'SINR threshold (dB)');
    if ci==1,ylabel(ax,'Paired P05 SINR change, B2 - B0 (dB)');end
    title(ax,cities(ci));xticks(ax,thresholds);grid(ax,'on');styleAxes(ax);if ci==1,legend(ax,'Location','best','Box','off');end
end
title(tl,'Route-tail SINR improvement under B2','FontWeight','bold');
saveBoth(f,outDir,'FigS5_P05_SINR_Threshold_Sweep',cfg);
end

function row=oneSummary(W,thr,city,route,B,seed)
n=height(W);b0=sum(W.B0Found);b2=sum(W.B2Found);both=W.B0Found==1&W.B2Found==1;
ci0=wilsonCI(b0,n);ci2=wilsonCI(b2,n);
[lenMean,lenCI]=bootMean(W.LengthChange_m(both),B,seed+1);
p05=W.B2P05SINR_dB(both)-W.B0P05SINR_dB(both);[p05Mean,p05CI]=bootMean(p05,B,seed+2);
[recMean,recCI]=bootMean(100*W.B2RecoveredVoxelFraction(W.B2Found==1),B,seed+3);
row=table(thr,string(city),string(route),n,b0,b2,sum(W.NewlyConnectedByB2),sum(W.B0Found==1&W.B2Found==0),sum(both), ...
    100*b0/n,100*ci0(1),100*ci0(2),100*b2/n,100*ci2(1),100*ci2(2), ...
    lenMean,lenCI(1),lenCI(2),p05Mean,p05CI(1),p05CI(2),recMean,recCI(1),recCI(2), ...
    'VariableNames',{'Threshold_dB','City','RouteType','Missions','B0Found','B2Found','NewlyConnectedByB2', ...
    'LostByB2','BothFound','B0PathExistence_pct','B0WilsonLow_pct','B0WilsonHigh_pct', ...
    'B2PathExistence_pct','B2WilsonLow_pct','B2WilsonHigh_pct','MeanLengthChange_m','LengthCILow_m', ...
    'LengthCIHigh_m','MeanP05Change_dB','P05CILow_dB','P05CIHigh_dB','MeanRecoveredVoxel_pct', ...
    'RecoveredCILow_pct','RecoveredCIHigh_pct'});
end

function ci=wilsonCI(k,n)
if n==0,ci=[NaN NaN];return;end
z=1.95996398454005;p=k/n;den=1+z^2/n;center=(p+z^2/(2*n))/den;
half=z*sqrt(p*(1-p)/n+z^2/(4*n^2))/den;ci=[max(0,center-half) min(1,center+half)];
end

function [mu,ci]=bootMean(x,B,seed)
x=x(:);x=x(isfinite(x));if isempty(x),mu=NaN;ci=[NaN NaN];return;end
mu=mean(x);old=rng;cleanup=onCleanup(@()rng(old));rng(seed,'twister');n=numel(x);idx=randi(n,n,B);
vals=mean(x(idx),1);ci=prctile(vals,[2.5 97.5]);clear cleanup
end

function f=newFigure(cfg,sz)
f=figure('Visible',char(cfg.mediaVisible),'Color','w','Position',[70 70 sz(1) sz(2)]);
end

function saveBoth(f,outDir,name,cfg)
name=char(string(name));png=fullfile(outDir,[name '.png']);fig=fullfile(outDir,[name '.fig']);
exportgraphics(f,png,'Resolution',cfg.staticResolutionDPI);savefig(f,fig);close(f);
end

function styleAxes(ax)
set(ax,'FontName','Arial','FontSize',11,'Color','w','Box','off','LineWidth',0.8,'GridAlpha',0.12);ax.Title.FontWeight='bold';
end
