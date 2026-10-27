function caseData = prepareKBSCaseFromArrays(city,caseId,radioField,endpointClass,sinrField,obstacleMask,spacing_m,odPairs,outputFile,obstaclePenalty)
%PREPAREKBSCASEFROMARRAYS Export an existing CPEEE cache to benchmark contract.
arguments
 city (1,1) string
 caseId (1,1) string
 radioField (1,1) string
 endpointClass (1,1) string
 sinrField double
 obstacleMask logical
 spacing_m (1,3) double
 odPairs table
 outputFile (1,1) string
 obstaclePenalty double = []
end
assert(isequal(size(sinrField),size(obstacleMask)),'Field/mask size mismatch.');
required={'PairID','StartX','StartY','StartZ','GoalX','GoalY','GoalZ'};
assert(all(ismember(required,odPairs.Properties.VariableNames)),'OD table schema mismatch.');
assert(all(isfinite(spacing_m)) && all(spacing_m>0),'spacing_m must contain positive finite [dx dy dz].');
caseData=struct('city',city,'caseId',caseId,'radioField',radioField, ...
 'endpointClass',endpointClass,'sinrField',sinrField,'obstacleMask',obstacleMask, ...
 'spacing_m',spacing_m,'odPairs',odPairs);
if ~isempty(obstaclePenalty)
 assert(isequal(size(obstaclePenalty),size(obstacleMask)),'Obstacle-penalty size mismatch.');
 caseData.obstaclePenalty=obstaclePenalty;
end
folder=fileparts(outputFile); if strlength(folder)>0 && ~isfolder(folder), mkdir(folder); end
save(outputFile,'caseData','-v7.3');
end
