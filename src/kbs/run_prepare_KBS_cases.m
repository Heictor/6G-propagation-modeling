%% run_prepare_KBS_cases.m
% Complete replacement runner for the actual strengthened CPEEE cache format.
% Expected flat MAT variables:
%   b0Field, b2Field, metadata, obs, obsPenalty, pairs,
%   roofHeightGrid, xVec, yVec, zVec
%
% This runner prepares the nominal 5 dB rooftop cohort only. Use separate
% source caches and configurations for the 8 and 10 dB cohorts.

close all; clear; clc;
projectRoot=fileparts(mfilename('fullpath'));
if isempty(projectRoot), projectRoot=pwd; end
casesRoot=kbsRepositoryPath('cases');
if ~isfolder(casesRoot), mkdir(casesRoot); end
cities=["Tokyo","SaoPaulo","Chicago"];
endpointClass="rooftop"; threshold_dB=5;
manifest=table();
fprintf('KBS case preparation\nProject root: %s\nOutput folder: %s\n',projectRoot,casesRoot);

for cityIndex=1:numel(cities)
 city=cities(cityIndex);
 fprintf('\n========================================\nSelect the nominal 5 dB cache for %s\n========================================\n',city);
 [selectedFile,selectedFolder]=uigetfile({'*.mat','MATLAB MAT files (*.mat)'}, ...
     'Select the 5 dB CPEEE cache for '+city);
 if isequal(selectedFile,0), error('KBS:Cancelled','No cache selected for %s.',char(city)); end
 sourceFile=fullfile(selectedFolder,selectedFile);
 fprintf('Loading: %s\n',sourceFile);
 S=load(sourceFile);
 C=locateCityCache(S);

 b0Field=double(getRequiredField(C,["b0Field","B0Field","sinrB0","SINR_B0"],"B0 SINR field"));
 b2Field=double(getRequiredField(C,["b2Field","B2Field","b2HybridField","B2HybridField","sinrB2","SINR_B2Hybrid"],"Hybrid B2 SINR field"));
 obstacleMask=logical(getRequiredField(C,["obs","obstacleMask","ObstacleMask","obstacles","blockedMask","buildingMask"],"obstacle mask"));
 rawPairs=getRequiredField(C,["pairs","odPairs","ODPairs","missionPairs"],"OD-pair data");
 odPairs=canonicalizeKBSODPairs(rawPairs);
 obstaclePenalty=getOptionalField(C,["obsPenalty","obstaclePenalty","ObstaclePenalty","clearancePenalty","obstacleCost"]);
 if ~isempty(obstaclePenalty), obstaclePenalty=double(obstaclePenalty); end
 spacing_m=resolveSpacing(C,S);

 assert(isequal(size(b0Field),size(b2Field)),'KBS:Size','B0/B2 dimensions differ for %s.',char(city));
 assert(isequal(size(b0Field),size(obstacleMask)),'KBS:Size','Field/mask dimensions differ for %s.',char(city));
 if ~isempty(obstaclePenalty), assert(isequal(size(obstaclePenalty),size(obstacleMask)),'KBS:Size','Penalty/mask dimensions differ for %s.',char(city)); end
 validateODPairs(odPairs,size(obstacleMask));
 fprintf('Grid: %d x %d x %d | spacing [%.6g %.6g %.6g] m | OD pairs: %d\n', ...
     size(b0Field,1),size(b0Field,2),size(b0Field,3),spacing_m(1),spacing_m(2),spacing_m(3),height(odPairs));

 fields=["B0","B2Hybrid"];
 volumes={b0Field,b2Field};
 for fieldIndex=1:2
  radioField=fields(fieldIndex); sinrField=volumes{fieldIndex};
  caseId=sprintf('%s_%s_Rooftop_%02ddB',char(city),char(radioField),threshold_dB);
  outputFile=fullfile(casesRoot,string(caseId)+'.mat');
  if isempty(obstaclePenalty)
   prepareKBSCaseFromArrays(city,string(caseId),radioField,endpointClass,sinrField,obstacleMask,spacing_m,odPairs,outputFile);
  else
   prepareKBSCaseFromArrays(city,string(caseId),radioField,endpointClass,sinrField,obstacleMask,spacing_m,odPairs,outputFile,obstaclePenalty);
  end
  check=load(outputFile,'caseData'); assert(isfield(check,'caseData'),'KBS:Save','Saved file lacks caseData.');
  row=table(city,radioField,endpointClass,threshold_dB,string(caseId),string(sourceFile),string(outputFile),height(odPairs), ...
      size(sinrField,1),size(sinrField,2),size(sinrField,3),spacing_m(1),spacing_m(2),spacing_m(3), ...
      'VariableNames',{'City','RadioField','EndpointClass','CohortThreshold_dB','CaseID','SourceFile','OutputFile','ODPairs','Ny','Nx','Nz','dx_m','dy_m','dz_m'});
  manifest=[manifest;row]; %#ok<AGROW>
  fprintf('Created: %s\n',outputFile);
 end
end

manifestFile=fullfile(casesRoot,'KBS_Case_Preparation_Manifest.csv');
writetable(manifest,manifestFile);
fprintf('\nPASS: created %d cases.\nManifest: %s\n',height(manifest),manifestFile);
disp(manifest(:,{'City','RadioField','CohortThreshold_dB','CaseID','ODPairs'}));
fprintf('\nThe bundled kbsDefaultConfig.m is frozen to cfg.thresholds_dB = 5.\n');

function C=locateCityCache(S)
flat={'b0Field','b2Field','obs','pairs','xVec','yVec','zVec'};
if all(isfield(S,flat)), C=S; return; end
if isfield(S,'cityCache') && isstruct(S.cityCache), C=S.cityCache; return; end
names=fieldnames(S);
for i=1:numel(names)
 q=S.(names{i});
 if isstruct(q)&&isscalar(q)&&isfield(q,'b0Field')&&isfield(q,'b2Field'), C=q; return; end
end
fprintf('Variables in selected MAT file:\n'); disp(names);
error('KBS:CacheFormat','Could not locate the flat or nested CPEEE cache.');
end

function value=getRequiredField(source,aliases,description)
for i=1:numel(aliases)
 name=char(aliases(i));
 if isfield(source,name), value=source.(name); return; end
end
fprintf('Available fields:\n'); disp(fieldnames(source));
error('KBS:MissingField','Could not locate %s. Accepted aliases: %s.',char(description),char(strjoin(aliases,', ')));
end

function value=getOptionalField(source,aliases)
value=[]; if ~isstruct(source), return; end
for i=1:numel(aliases)
 name=char(aliases(i));
 if isfield(source,name), value=source.(name); return; end
end
end

function spacing=resolveSpacing(C,S)
spacing=getOptionalField(C,["spacing_m","spacingM","gridSpacing_m","voxelSpacing_m"]);
if isempty(spacing)&&isfield(C,'metadata')&&isstruct(C.metadata)
 spacing=getOptionalField(C.metadata,["spacing_m","spacingM","gridSpacing_m","voxelSpacing_m"]);
end
if isempty(spacing)&&isfield(S,'metadata')&&isstruct(S.metadata)
 spacing=getOptionalField(S.metadata,["spacing_m","spacingM","gridSpacing_m","voxelSpacing_m"]);
end
if isempty(spacing)
 x=double(getRequiredField(C,"xVec","x coordinate vector"));
 y=double(getRequiredField(C,"yVec","y coordinate vector"));
 z=double(getRequiredField(C,"zVec","z coordinate vector"));
 spacing=[median(abs(diff(x(:))),'omitnan'),median(abs(diff(y(:))),'omitnan'),median(abs(diff(z(:))),'omitnan')];
 fprintf('Derived spacing from xVec/yVec/zVec.\n');
end
spacing=double(spacing(:)');
assert(numel(spacing)==3&&all(isfinite(spacing))&&all(spacing>0),'KBS:Spacing','Invalid [dx dy dz] spacing.');
end

function T=canonicalizeKBSODPairs(P)
required={'PairID','StartX','StartY','StartZ','GoalX','GoalY','GoalZ'};
if istable(P)&&all(ismember(required,P.Properties.VariableNames)), T=P(:,required); return; end
if isnumeric(P)
 P=double(P);
 if size(P,2)==6, P=[(1:size(P,1))' P]; end
 if size(P,2)==7, T=array2table(P,'VariableNames',required); return; end
end
if istable(P)
 names=string(P.Properties.VariableNames);
 [sName,gName]=findCoordinateNames(names);
 if strlength(sName)>0&&strlength(gName)>0
  A=double(P.(char(sName))); B=double(P.(char(gName)));
  assert(size(A,2)==3&&size(B,2)==3,'KBS:Pairs','Start/goal variables must be N-by-3.');
  if any(names=="PairID"), id=double(P.PairID); else, id=(1:height(P))'; end
  T=table(id,A(:,1),A(:,2),A(:,3),B(:,1),B(:,2),B(:,3),'VariableNames',required); return;
 end
 fprintf('Variables in pairs table:\n'); disp(P.Properties.VariableNames');
end
if isstruct(P)
 names=string(fieldnames(P)); [sName,gName]=findCoordinateNames(names);
 if strlength(sName)>0&&strlength(gName)>0
  A=double(vertcat(P.(char(sName)))); B=double(vertcat(P.(char(gName)))); id=(1:size(A,1))';
  T=table(id,A(:,1),A(:,2),A(:,3),B(:,1),B(:,2),B(:,3),'VariableNames',required); return;
 end
 fprintf('Fields in pairs structure:\n'); disp(fieldnames(P));
end
error('KBS:PairFormat','Could not convert pairs to PairID/StartX.../GoalZ schema.');
end

function [sName,gName]=findCoordinateNames(names)
sName=""; gName="";
for a=["StartXYZ","startXYZ","StartVox","startVox","StartVoxel","startVoxel","start","Start"]
 if any(names==a), sName=a; break; end
end
for a=["GoalXYZ","goalXYZ","GoalVox","goalVox","GoalVoxel","goalVoxel","goal","Goal"]
 if any(names==a), gName=a; break; end
end
end

function validateODPairs(T,dims)
required={'PairID','StartX','StartY','StartZ','GoalX','GoalY','GoalZ'};
assert(istable(T)&&all(ismember(required,T.Properties.VariableNames)),'KBS:Pairs','Invalid OD table.');
V=double(T{:,required(2:end)}); assert(all(isfinite(V),'all'),'KBS:Pairs','OD table has NaN/Inf.');
assert(all(V(:,[1 4])>=1 & V(:,[1 4])<=dims(2),'all'),'KBS:Pairs','X endpoint outside grid.');
assert(all(V(:,[2 5])>=1 & V(:,[2 5])<=dims(1),'all'),'KBS:Pairs','Y endpoint outside grid.');
assert(all(V(:,[3 6])>=1 & V(:,[3 6])<=dims(3),'all'),'KBS:Pairs','Z endpoint outside grid.');
end
