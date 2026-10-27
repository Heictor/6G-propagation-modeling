function result = externalPlannerAdapter(caseData,startXYZ,goalXYZ,cfg,plannerFunction)
%EXTERNALPLANNERADAPTER Standardize authors' code for a recent comparator.
% plannerFunction signature:
%   raw = plannerFunction(caseData,startXYZ,goalXYZ,cfg)
% raw must contain pathXYZ (N x 3), success, runtime_s, and optionally cost.
t=tic;
raw=plannerFunction(caseData,startXYZ,goalXYZ,cfg);
result=raw;
if ~isfield(result,"runtime_s"), result.runtime_s=toc(t); end
if ~isfield(result,"success"), result.success=~isempty(result.pathXYZ); end
if ~isfield(result,"terminationReason")
    if result.success, result.terminationReason="success"; else, result.terminationReason="failed"; end
end
if ~isfield(result,"expandedNodes"), result.expandedNodes=NaN; end
end
