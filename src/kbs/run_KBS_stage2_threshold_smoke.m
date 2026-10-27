function T = run_KBS_stage2_threshold_smoke
%RUN_KBS_STAGE2_THRESHOLD_SMOKE Hard-SINR schema/topology smoke at 8/10 dB.
M=validate_KBS_stage2_cases;M=M(ismember(M.Threshold_dB,[8 10]),:);pairRows=[1 15 30];
jobs=struct('file',{},'threshold',{},'row',{});for i=1:height(M),for p=pairRows,jobs(end+1)=struct('file',char(M.File(i)),'threshold',M.Threshold_dB(i),'row',p);end,end %#ok<AGROW>
rows=cell(numel(jobs),1);workers=min(24,max(1,feature('numcores')));workers=max(1,4*floor(workers/4));usePar=workers>=4&&license('test','Distrib_Computing_Toolbox');
if usePar,pool=gcp('nocreate');if isempty(pool),parpool('local',workers);end;parfor j=1:numel(jobs),rows{j}=one(jobs(j));end
else,for j=1:numel(jobs),rows{j}=one(jobs(j));end,end
T=vertcat(rows{:});out=kbsRepositoryPath('results','KBS_Stage2_Threshold_Smoke_v10_1');if ~isfolder(out),mkdir(out);end
writetable(T,fullfile(out,'KBS_Stage2_Threshold_Smoke.csv'));assert(~any(T.TerminationReason=="error"),'Smoke contains execution errors.');
fprintf('PASS: threshold smoke wrote %d rows; %d paths found, %d topological/limit failures.\n',height(T),nnz(T.Success),nnz(~T.Success));
end
function R=one(J)
try
 C=kbsStage2LoadCase(J.file,J.threshold);[id,s,g]=kbsStage2GetPair(C.pairs,J.row);tic;q=kbsStage2AStar(C.obs,C.sinr_dB,s,g,C.spacing,J.threshold,2e6);rt=toc;
 R=table(string(C.caseName),string(id),J.threshold,q.success,string(q.terminationReason),q.length_m,q.expanded,rt,'VariableNames',{'Case','PairID','Threshold_dB','Success','TerminationReason','Length_m','Expanded','Runtime_s'});
catch ME
 [~,nm]=fileparts(J.file);R=table(string(nm),"",J.threshold,false,"error",inf,0,NaN,'VariableNames',{'Case','PairID','Threshold_dB','Success','TerminationReason','Length_m','Expanded','Runtime_s'});fprintf(2,'[smoke-error] %s\n',ME.message);
end
end
