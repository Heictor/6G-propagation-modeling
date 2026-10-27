function raw = sswoCoreTemplate(caseData,startXYZ,goalXYZ,cfg) %#ok<INUSD>
%SSWOCORETEMPLATE Contract for a faithful SSWO implementation.
% Replace this file only after the complete paper equations or authors' code
% have been supplied and verified. Do not rename a generic optimizer as SSWO.
error('KBS:SSWOSourceRequired', ...
    ['SSWO operators are not included because the source/equations have not ' ...
     'been supplied. Upload the full paper, supplement, or authors'' code.']);
% Required raw fields after implementation:
% raw.pathXYZ             N-by-3 [x y z] voxel coordinates
% raw.success             logical scalar
% raw.cost                scalar objective value
% raw.runtime_s           scalar seconds
% raw.objectiveEvaluations scalar evaluation count
end
