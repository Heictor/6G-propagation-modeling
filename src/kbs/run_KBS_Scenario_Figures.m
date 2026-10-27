%% run_KBS_Scenario_Figures
% Generates clean 2-D and 3-D urban-scenario figures for the manuscript.
% No gained-signal square, cube, volume, route, or SINR overlay is plotted.
% Place this file in the KBS_SWASTAR_Benchmark project root and run it.

clearvars; clc; close all force;
projectRoot=fileparts(mfilename('fullpath'));
if strlength(string(projectRoot))==0, projectRoot=pwd; end
caseRoot=kbsRepositoryPath('cases');
figDir=kbsRepositoryPath('figures');
if ~isfolder(figDir), mkdir(figDir); end

spec=struct( ...
 'file',{'Chicago_B2Hybrid_Rooftop_08dB.mat', ...
         'SaoPaulo_B2Hybrid_Rooftop_10dB.mat', ...
         'Tokyo_B2Hybrid_Rooftop_05dB.mat'}, ...
 'city',{'Chicago','Sao Paulo','Tokyo'});

C=struct('city',{},'V',{},'spacing',{});
for i=1:numel(spec)
 f=fullfile(caseRoot,spec(i).file);
 assert(isfile(f),'Missing case file: %s',f);
 S=load(f,'caseData'); d=S.caseData;
 if isfield(d,'obs')
   obs=logical(d.obs); spacing=double(d.spacing(:).');
 else
   obs=logical(d.obstacleMask); spacing=double(d.spacing_m(:).');
 end
 spacing=spacing(1:3);
 % The case contract stores volumes as (y,x,z), while coordinates are XYZ.
 C(i).city=spec(i).city; C(i).V=obs; C(i).spacing=spacing;
end

% ---------- Figure: 2-D computational scenario maps ----------
fig=figure('Color','w','Position',[50 70 1750 520]);
tl=tiledlayout(fig,1,3,'TileSpacing','compact','Padding','compact');
for i=1:3
 ax=nexttile(tl,i); V=C(i).V; sp=C(i).spacing;
 footprint=any(V,3);
 imagesc(ax,(0:size(V,2)-1)*sp(1),(0:size(V,1)-1)*sp(2),~footprint);
 axis(ax,'xy','equal','tight'); colormap(ax,[0.20 0.20 0.20;0.94 0.94 0.94]);
 xlabel(ax,'x (m)'); ylabel(ax,'y (m)');
 title(ax,C(i).city,'FontWeight','bold'); grid(ax,'on');
end
title(tl,'Plan-view urban scenario maps','FontWeight','bold');
exportgraphics(fig,fullfile(figDir,'Fig00_Scenarios_2D.pdf'),'ContentType','vector');
exportgraphics(fig,fullfile(figDir,'Fig00_Scenarios_2D.png'),'Resolution',300);
close(fig);

% ---------- Figure: 3-D buildings over the same 2-D map surfaces ----------
fig=figure('Color','w','Position',[40 60 1750 600]);
tl=tiledlayout(fig,1,3,'TileSpacing','compact','Padding','compact');
for i=1:3
 ax=nexttile(tl,i); hold(ax,'on'); V=C(i).V; sp=C(i).spacing;
 [ny,nx,~]=size(V); footprint=any(V,3);
 [X2,Y2]=meshgrid((0:nx-1)*sp(1),(0:ny-1)*sp(2));
 ground=zeros(ny,nx,3);
 for q=1:3
   layer=0.94*ones(ny,nx); layer(footprint)=0.72; ground(:,:,q)=layer;
 end
 surf(ax,X2,Y2,-0.55*sp(3)*ones(size(X2)),ground, ...
   'EdgeColor','none','FaceColor','texturemap','HandleVisibility','off');
 plotBuildings(ax,V,sp);
 xlabel(ax,'x (m)'); ylabel(ax,'y (m)'); zlabel(ax,'z (m)');
 title(ax,C(i).city,'FontWeight','bold'); grid(ax,'on'); axis(ax,'tight');
 view(ax,42,28); set(ax,'Projection','perspective');
end
title(tl,'Three-dimensional building geometry over plan-view map surfaces', ...
 'FontWeight','bold');
exportgraphics(fig,fullfile(figDir,'Fig01_Scenarios_3D.pdf'),'ContentType','vector');
exportgraphics(fig,fullfile(figDir,'Fig01_Scenarios_3D.png'),'Resolution',300);
close(fig);
fprintf('Created clean scenario figures in %s\n',figDir);

function plotBuildings(ax,V,sp)
 [ny,nx,nz]=size(V);
 Vp=false(ny+2,nx+2,nz+2); Vp(2:end-1,2:end-1,2:end-1)=V;
 xv=(-1:nx)*sp(1); yv=(-1:ny)*sp(2); zv=(-1:nz)*sp(3);
 [X,Y,Z]=meshgrid(xv,yv,zv);
 fv=isosurface(X,Y,Z,double(Vp),0.5);
 if isempty(fv.vertices), return; end
 p=patch(ax,'Faces',fv.faces,'Vertices',fv.vertices, ...
   'FaceColor',[0.28 0.28 0.28],'FaceAlpha',0.72, ...
   'EdgeColor',[0.12 0.12 0.12],'LineWidth',0.15, ...
   'HandleVisibility','off');
 try, p.EdgeAlpha=0.10; catch, p.EdgeColor='none'; end
end
