function report = runKBSBenchmark(cfg)
%RUNKBSBENCHMARK Execute matched planner, ablation and diversity campaign.
if ~isfolder(cfg.outputRoot), mkdir(cfg.outputRoot); end
files=dir(fullfile(cfg.caseRoot,'*.mat')); if isempty(files), error('No MAT cases in %s',cfg.caseRoot); end
routeRows=table(); divRows=table(); pathStore=struct(); pathCounter=0;
for f=1:numel(files)
 S=load(fullfile(files(f).folder,files(f).name),'caseData'); C=S.caseData; validateCase(C);
 thresholds=intersect(cfg.thresholds_dB,unique(cfg.thresholds_dB));
 for th=thresholds
  cfg.currentThreshold_dB=th;
  for pidx=1:height(C.odPairs)
   P=C.odPairs(pidx,:); start=[P.StartX P.StartY P.StartZ]; goal=[P.GoalX P.GoalY P.GoalZ];
   for midx=1:numel(cfg.methods)
    method=cfg.methods(midx);
    if method=="PSOWaypoint"
     if ~cfg.runPSO, continue; end
     r=kbsPSOWaypointPlanner3D(C,start,goal,cfg);
    else
     r=kbsPlanGrid3D(C,start,goal,cfg,method,[]);
    end
    m=kbsRouteMetrics(C,r.pathXYZ,th);
    hard=r.hardSINR;
    row=table(string(C.city),string(C.caseId),getField(C,'radioField','unknown'),getField(C,'endpointClass','unknown'), ...
     double(P.PairID),th,method,r.success,hard,m.Length_m,m.NodeCount,m.MinSINR_dB,m.P05SINR_dB,m.MeanSINR_dB,m.BelowTargetFraction, ...
     r.cost,r.expandedNodes,r.runtime_s,string(r.terminationReason), ...
     'VariableNames',{'City','CaseID','RadioField','EndpointClass','PairID','Threshold_dB','Method','Success','HardSINR','Length_m','NodeCount','MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction','PlannerCost','ExpandedNodes','Runtime_s','TerminationReason'});
    routeRows=[routeRows;row]; %#ok<AGROW>
    if cfg.savePaths, pathCounter=pathCounter+1; pathStore(pathCounter).key=table2struct(row(:,1:7)); pathStore(pathCounter).pathXYZ=r.pathXYZ; end %#ok<AGROW>
    if method=="SWASTAR" && r.success
     dr=kbsDiverseCorridors(C,start,goal,cfg,r);
     for j=1:numel(dr)
      mm=kbsRouteMetrics(C,dr(j).PathXYZ,th);
      drow=table(string(C.city),string(C.caseId),getField(C,'radioField','unknown'),double(P.PairID),th,string(dr(j).Mode),dr(j).Success, ...
       mm.Length_m,mm.MinSINR_dB,mm.P05SINR_dB,mm.MeanSINR_dB,mm.BelowTargetFraction,dr(j).NodeOverlap,dr(j).MeanSeparation_m,dr(j).MinSeparation_m,dr(j).Runtime_s,string(dr(j).TerminationReason), ...
       'VariableNames',{'City','CaseID','RadioField','PairID','Threshold_dB','DiversityMode','Success','Length_m','MinSINR_dB','P05SINR_dB','MeanSINR_dB','BelowTargetFraction','NodeOverlap','MeanSeparation_m','MinSeparation_m','Runtime_s','TerminationReason'});
      divRows=[divRows;drow]; %#ok<AGROW>
     end
    end
   end
  end
 end
end
writetable(routeRows,fullfile(cfg.outputRoot,'KBS_Route_Benchmark.csv'));
writetable(divRows,fullfile(cfg.outputRoot,'KBS_Diversity_Benchmark.csv'));
methodSummary=groupsummary(routeRows,{'Method','Threshold_dB'},{'mean','median'},{'Success','Length_m','P05SINR_dB','Runtime_s','ExpandedNodes'});
diversitySummary=groupsummary(divRows,{'DiversityMode','Threshold_dB'},{'mean','median'},{'Success','Length_m','NodeOverlap','MeanSeparation_m','Runtime_s'});
writetable(methodSummary,fullfile(cfg.outputRoot,'KBS_Method_Summary.csv'));
writetable(diversitySummary,fullfile(cfg.outputRoot,'KBS_Diversity_Summary.csv'));
manifest=buildManifest(cfg.outputRoot); writetable(manifest,fullfile(cfg.outputRoot,'KBS_Upload_Manifest.csv'));
save(fullfile(cfg.outputRoot,'KBS_Benchmark_Report.mat'),'routeRows','divRows','methodSummary','diversitySummary','pathStore','cfg','-v7.3');
report=struct('routes',routeRows,'diversity',divRows,'methodSummary',methodSummary,'diversitySummary',diversitySummary,'manifest',manifest);
end
function validateCase(C)
req={'city','caseId','sinrField','obstacleMask','spacing_m','odPairs'}; for i=1:numel(req), assert(isfield(C,req{i}),'Missing caseData.%s',req{i}); end
assert(isequal(size(C.sinrField),size(C.obstacleMask))); assert(numel(C.spacing_m)==3);
end
function s=getField(C,n,d), if isfield(C,n),s=string(C.(n));else,s=string(d);end,end
function T=buildManifest(root)
D=dir(fullfile(root,'*')); D=D(~[D.isdir]); T=table(string({D.name})',double([D.bytes])','VariableNames',{'File','Bytes'});
end
