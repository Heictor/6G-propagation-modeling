function result = kbsSSWOPlanner3D(caseData,startXYZ,goalXYZ,cfg)
%KBSSWOPLANNER3D Validated adapter for an authors' SSWO implementation.
% This file intentionally does not invent SSWO operators. Configure an exact
% reproduction through cfg.sswo.coreFunction after supplying the paper/code.
t=tic;
if ~isfield(cfg,'sswo') || ~isfield(cfg.sswo,'enabled') || ~cfg.sswo.enabled
    result=failed('sswoDisabled',toc(t)); return;
end
if ~isfield(cfg.sswo,'sourceConfirmed') || ~cfg.sswo.sourceConfirmed
    result=failed('sswoSourceNotConfirmed',toc(t)); return;
end
name=string(cfg.sswo.coreFunction);
if strlength(name)==0 || exist(char(name),'file')~=2
    result=failed('sswoCoreMissing',toc(t)); return;
end
raw=feval(char(name),caseData,startXYZ,goalXYZ,cfg);
result=externalPlannerAdapter(caseData,startXYZ,goalXYZ,cfg,@(~,~,~,~)raw);
result.hardSINR=true;
if result.success
    P=round(double(result.pathXYZ)); dims=size(caseData.obstacleMask);
    in=P(:,1)>=1&P(:,1)<=dims(2)&P(:,2)>=1&P(:,2)<=dims(1)&P(:,3)>=1&P(:,3)<=dims(3);
    if ~all(in), result=failed('sswoOutOfBounds',toc(t)); return; end
    idx=sub2ind(dims,P(:,2),P(:,1),P(:,3)); s=caseData.sinrField(idx);
    if any(caseData.obstacleMask(idx)|~isfinite(s)|s<cfg.currentThreshold_dB)
        result=failed('sswoConstraintViolation',toc(t)); return;
    end
end
result.runtime_s=toc(t);
end
function r=failed(reason,runtime)
r=struct('success',false,'pathXYZ',zeros(0,3),'cost',Inf,'expandedNodes',NaN, ...
    'runtime_s',runtime,'terminationReason',string(reason),'hardSINR',true, ...
    'objectiveEvaluations',0);
end
