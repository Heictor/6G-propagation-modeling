function manifest = exportSWASTARSimulationMedia(allPaths,cfg)
%EXPORTSWASTARSIMULATIONMEDIA PNG/FIG dashboards and GIF/MP4 fleet animations.
% One simulation is one (city, OD pair, radio field) entry in allPaths.
root=fullfile(cfg.outputDir,'SimulationMedia');
if ~isfolder(root),mkdir(root);end
rows=cell(numel(allPaths),1);
lastCity="";D=[];
for k=1:numel(allPaths)
    A=allPaths(k);
    if string(A.city)~=lastCity
        cacheFile=fullfile(cfg.outputDir,'Cache',sprintf('SWASTAR_Cache_%s_%d.mat',A.city,A.numberUEs));
        D=load(cacheFile,'xVec','yVec','zVec','roofHeightGrid','b0Field','b2Field');
        lastCity=string(A.city);
    end
    outDir=fullfile(root,string(A.city),sprintf('Pair_%03d',A.pairId));
    if ~isfolder(outDir),mkdir(outDir);end
    base=fullfile(outDir,sprintf('SWASTAR_%s_Pair%03d_%s',A.city,A.pairId,A.field));
    png=base+".png";fig=base+".fig";gif=base+".gif";mp4=base+".mp4";
    status="ok";message="";
    try
        if ~cfg.resumeMedia || ~isfile(png) || ~isfile(fig)
            makeStatic(A,D,cfg,png,fig);
        end
        if cfg.exportAnimations && (~cfg.resumeMedia || ~isfile(gif) || ~isfile(mp4))
            makeAnimation(A,D,cfg,gif,mp4);
        end
    catch ME
        status="failed";message=string(ME.message);
        warning('Media export failed for %s pair %d %s: %s',A.city,A.pairId,A.field,ME.message);
    end
    rows{k}=table(string(A.city),A.numberUEs,A.pairId,string(A.field),status,message, ...
        string(png),string(fig),string(gif),string(mp4), ...
        'VariableNames',{'City','UECount','PairID','RadioField','Status','Message','PNG','FIG','GIF','MP4'});
end
manifest=vertcat(rows{:});
writetable(manifest,fullfile(root,'SWASTAR_Media_Manifest.csv'));
end

function makeStatic(A,D,cfg,pngFile,figFile)
vis=char(cfg.mediaVisible);f=figure('Visible',vis,'Color','w','Position',[60 60 1500 900], ...
    'Name',sprintf('%s Pair %d %s',A.city,A.pairId,A.field));
t=tiledlayout(f,2,2,'TileSpacing','compact','Padding','compact');
title(t,sprintf('%s · Pair %02d · %s · SW-A*',A.city,A.pairId,A.field), ...
    'FontName','Arial','FontWeight','bold');
blue=[0.153 0.514 0.871];orange=[0.835 0.502 0.231];green=[0.275 0.631 0.443];

ax=nexttile(t,1);hold(ax,'on');roof=double(D.roofHeightGrid);roof(roof<=0)=NaN;
surf(ax,D.xVec,D.yVec,roof,'EdgeColor','none','FaceColor',[0.75 0.75 0.75], ...
    'FaceAlpha',0.32,'HandleVisibility','off');
plotRoute3(ax,A.primary_m,blue,2.8,'Primary');plotRoute3(ax,A.secondary_m,orange,2.4,'Secondary');
plotEndpoints(ax,A);grid(ax,'on');view(ax,42,24);axis(ax,'tight');
xlabel(ax,'East (m)');ylabel(ax,'North (m)');zlabel(ax,'Altitude (m)');title(ax,'3-D corridors');
legend(ax,'Location','best','Box','off');styleAxes(ax);

ax=nexttile(t,2);hold(ax,'on');
field=D.b0Field;if string(A.field)=="B2Hybrid",field=D.b2Field;end
% Use one fixed altitude for every B0/B2 dashboard.
if isfield(cfg,'visualizationSliceAltitude_m')
    sliceAltitude_m = cfg.visualizationSliceAltitude_m;
else
    sliceAltitude_m = 75;
end

[~,zIdx] = min(abs(D.zVec-sliceAltitude_m));

b0Slice = double(D.b0Field(:,:,zIdx));
b2Slice = double(D.b2Field(:,:,zIdx));

% Derive common color limits from both fields at the same altitude.
combinedValues = [b0Slice(:); b2Slice(:)];
combinedValues = combinedValues(isfinite(combinedValues));

colorLimits = prctile(combinedValues,[2 98]);

if colorLimits(2) <= colorLimits(1)
    colorLimits = [min(combinedValues) max(combinedValues)];
end

imagesc( ...
    ax, ...
    D.xVec, ...
    D.yVec, ...
    double(field(:,:,zIdx)));

axis(ax,'xy','equal','tight');
clim(ax,colorLimits);

colormap(ax,turbo);

cb = colorbar(ax);
cb.Label.String = 'SINR (dB)';

plotRoute2(ax,A.primary_m,blue,2.5);plotRoute2(ax,A.secondary_m,orange,2.2);plotEndpoints2(ax,A);
title(ax,sprintf('Top view · SINR slice at %.1f m',D.zVec(zIdx)));xlabel(ax,'East (m)');ylabel(ax,'North (m)');styleAxes(ax);

ax=nexttile(t,3);hold(ax,'on');
plotProfile(ax,A.primary_m(:,3),A.primary_m,blue,'Primary');
plotProfile(ax,A.secondary_m(:,3),A.secondary_m,orange,'Secondary');
xlabel(ax,'Cumulative distance (m)');ylabel(ax,'Altitude (m)');title(ax,'Altitude profile');grid(ax,'on');styleAxes(ax);

ax=nexttile(t,4);hold(ax,'on');
plotProfile(ax,A.primaryFieldSINR_dB,A.primary_m,blue,'Primary');
plotProfile(ax,A.secondaryFieldSINR_dB,A.secondary_m,orange,'Secondary');
yline( ...
    ax, ...
    cfg.sinrThreshold_dB, ...
    '--', ...
    'Color', [0.898 0.392 0.345], ...
    'LineWidth', 1.4, ...
    'DisplayName', '5 dB target');
xlabel(ax,'Cumulative distance (m)');ylabel(ax,'SINR (dB)');title(ax,'Communication quality along route');grid(ax,'on');styleAxes(ax);
if any([~isempty(A.primary_m),~isempty(A.secondary_m)]),legend(ax,'Location','best','Box','off');end

exportgraphics(f,pngFile,'Resolution',cfg.staticResolutionDPI);savefig(f,figFile);close(f);
end

function makeAnimation(A,D,cfg,gifFile,mp4File)
vis=char(cfg.mediaVisible);f=figure('Visible',vis,'Color','w','Position',[80 80 1280 720]);
ax=axes(f);hold(ax,'on');roof=double(D.roofHeightGrid);roof(roof<=0)=NaN;
surf(ax,D.xVec,D.yVec,roof,'EdgeColor','none','FaceColor',[0.78 0.78 0.78], ...
    'FaceAlpha',0.30,'HandleVisibility','off');
blue=[0.153 0.514 0.871];orange=[0.835 0.502 0.231];
plotRoute3(ax,A.primary_m,blue,2.6,'Primary');plotRoute3(ax,A.secondary_m,orange,2.3,'Secondary');plotEndpoints(ax,A);
grid(ax,'on');axis(ax,'tight');view(ax,42,25);xlabel(ax,'East (m)');ylabel(ax,'North (m)');zlabel(ax,'Altitude (m)');
styleAxes(ax);legend(ax,'Location','best','Box','off');
if isempty(A.primary_m)
    title(ax,sprintf('%s · Pair %02d · %s · no feasible primary route',A.city,A.pairId,A.field));
    exportSingleFrame(f,gifFile,mp4File,cfg);close(f);return;
end

n=cfg.animationFleetSize;hasSecondary=~isempty(A.secondary_m);
routeId=ones(n,1);if hasSecondary,routeId(2:2:end)=2;end
departures=linspace(0,cfg.animationDepartureSpan_s,n)';
R1=parameterize(A.primary_m);R2=parameterize(A.secondary_m);
maxLen=max(R1.length_m,R2.length_m);tEnd=max(departures)+maxLen/cfg.droneSpeed_mps;
times=linspace(0,tEnd,cfg.animationFrames);
h1=scatter3(ax,nan,nan,nan,58,blue,'filled','MarkerEdgeColor','w','LineWidth',0.7,'DisplayName','Primary-route drones');
h2=scatter3(ax,nan,nan,nan,58,orange,'filled','MarkerEdgeColor','w','LineWidth',0.7,'DisplayName','Secondary-route drones');
trail1=animatedline(ax,'Color',0.72+0.28*blue,'LineWidth',1,'HandleVisibility','off');
trail2=animatedline(ax,'Color',0.72+0.28*orange,'LineWidth',1,'HandleVisibility','off');
writer=VideoWriter(mp4File,'MPEG-4');writer.FrameRate=cfg.animationFPS;writer.Quality=92;open(writer);
cleanup=onCleanup(@()safeClose(writer));
for frameId=1:numel(times)
    now=times(frameId);P=nan(n,3);active=false(n,1);
    for d=1:n
        elapsed=now-departures(d);if elapsed<0,continue;end
        R=R1;if routeId(d)==2,R=R2;end
        if R.length_m<=0||elapsed>R.length_m/cfg.droneSpeed_mps,continue;end
        P(d,:)=interpRoute(R,min(R.length_m,elapsed*cfg.droneSpeed_mps));active(d)=true;
    end
    set(h1,'XData',P(active&routeId==1,1),'YData',P(active&routeId==1,2),'ZData',P(active&routeId==1,3));
    set(h2,'XData',P(active&routeId==2,1),'YData',P(active&routeId==2,2),'ZData',P(active&routeId==2,3));
    q1=find(active&routeId==1,1);q2=find(active&routeId==2,1);
    if ~isempty(q1),addpoints(trail1,P(q1,1),P(q1,2),P(q1,3));end
    if ~isempty(q2),addpoints(trail2,P(q2,1),P(q2,2),P(q2,3));end
    title(ax,sprintf('%s · Pair %02d · %s · t = %.1f s · active drones = %d', ...
        A.city,A.pairId,A.field,now,nnz(active)),'FontName','Arial','FontWeight','bold');
    drawnow;fr=getframe(f);writeVideo(writer,fr);
    [im,map]=rgb2ind(frame2im(fr),256);
    if frameId==1
        imwrite(im,map,gifFile,'gif','LoopCount',Inf,'DelayTime',1/cfg.animationFPS);
    else
        imwrite(im,map,gifFile,'gif','WriteMode','append','DelayTime',1/cfg.animationFPS);
    end
end
close(writer);clear cleanup;close(f);
end

function exportSingleFrame(f,gifFile,mp4File,cfg)
drawnow;fr=getframe(f);[im,map]=rgb2ind(frame2im(fr),256);imwrite(im,map,gifFile,'gif','LoopCount',Inf,'DelayTime',1);
w=VideoWriter(mp4File,'MPEG-4');w.FrameRate=cfg.animationFPS;open(w);writeVideo(w,fr);close(w);
end
function safeClose(w),try,close(w);catch,end,end
function plotRoute3(ax,P,color,width,label)
if ~isempty(P),plot3(ax,P(:,1),P(:,2),P(:,3),'-','Color',color,'LineWidth',width,'DisplayName',label);end
end
function plotRoute2(ax,P,color,width)
if ~isempty(P),plot(ax,P(:,1),P(:,2),'-','Color',color,'LineWidth',width);end
end
function plotEndpoints(ax,A)
if ~isempty(A.primary_m),plot3(ax,A.primary_m(1,1),A.primary_m(1,2),A.primary_m(1,3),'o','Color',[0.275 0.631 0.443],'MarkerFaceColor',[0.275 0.631 0.443],'MarkerSize',8,'DisplayName','Start');plot3(ax,A.primary_m(end,1),A.primary_m(end,2),A.primary_m(end,3),'s','Color',[0.898 0.392 0.345],'MarkerFaceColor',[0.898 0.392 0.345],'MarkerSize',8,'DisplayName','Goal');end
end
function plotEndpoints2(ax,A)
if ~isempty(A.primary_m),plot(ax,A.primary_m(1,1),A.primary_m(1,2),'o','Color',[0.275 0.631 0.443],'MarkerFaceColor',[0.275 0.631 0.443]);plot(ax,A.primary_m(end,1),A.primary_m(end,2),'s','Color',[0.898 0.392 0.345],'MarkerFaceColor',[0.898 0.392 0.345]);end
end
function plotProfile(ax,v,P,color,label)
if isempty(P)||isempty(v),return;end
d=[0;cumsum(vecnorm(diff(P),2,2))];plot(ax,d,v,'-','Color',color,'LineWidth',2.2,'DisplayName',label);
end
function styleAxes(ax)
set(ax,'FontName','Arial','FontSize',11,'Color','w','Box','off','LineWidth',0.8,'GridAlpha',0.12);ax.Title.FontWeight='bold';
end
function R=parameterize(P)
if isempty(P),R=struct('P',zeros(0,3),'s',0,'length_m',0);return;end
s=[0;cumsum(vecnorm(diff(P),2,2))];[s,ia]=unique(s,'stable');R=struct('P',P(ia,:),'s',s,'length_m',s(end));
end
function p=interpRoute(R,s)
if size(R.P,1)==1,p=R.P(1,:);else,p=[interp1(R.s,R.P(:,1),s),interp1(R.s,R.P(:,2),s),interp1(R.s,R.P(:,3),s)];end
end
