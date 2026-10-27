function C = kbsStage2LoadCase(file,threshold_dB)
%KBSSTAGE2LOADCASE Normalize prepared KBS cases and flat cache schemas.
raw=load(file); S=unwrapCase(raw,file); C=struct; C.file=string(file);
C.obs=pickGrid(S,{"obs","obstacleMask","occupancy","occupancyGrid","obstacles","occupied"},file,"obstacle");

% Prefer an explicit common SINR field. Otherwise select B0/B2 from path.
C.sinr_dB=[];
for n={"sinr_dB","sinrField_dB","signalField_dB","signalField","sinrField","sinrGrid","SINR"}
    if isfield(S,n{1}), C.sinr_dB=S.(n{1}); break; end
end
lf=lower(string(file));
if isempty(C.sinr_dB) && contains(lf,"b2") && isfield(S,'b2Field'), C.sinr_dB=S.b2Field; end
if isempty(C.sinr_dB) && contains(lf,"b0") && isfield(S,'b0Field'), C.sinr_dB=S.b0Field; end
if isempty(C.sinr_dB) && isfield(S,'b0Field') && ~isfield(S,'b2Field'), C.sinr_dB=S.b0Field; end
if isempty(C.sinr_dB) && isfield(S,'b2Field') && ~isfield(S,'b0Field'), C.sinr_dB=S.b2Field; end
if isempty(C.sinr_dB)
    error('kbs:stage2:SignalField','Cannot identify one SINR field in %s. Variables/fields: %s',file,strjoin(string(fieldnames(S)),', '));
end

C.pairs=[];
for n={"pairs","Pairs","odPairs","ODPairs","pairTable","ODTable"}
    if isfield(S,n{1}), C.pairs=S.(n{1}); break; end
end
if isempty(C.pairs), error('kbs:stage2:Pairs','Missing pairs table in %s. Variables/fields: %s',file,strjoin(string(fieldnames(S)),', ')); end
if ~istable(C.pairs), error('kbs:stage2:PairsType','Pair data must be a table in %s.',file); end

C.spacing=[];
for n={"spacing","spacing_m","voxelSpacing","voxelSpacing_m","gridSpacing"}
    if isfield(S,n{1}), C.spacing=double(S.(n{1})(:))'; break; end
end
if isempty(C.spacing) && isfield(S,'metadata') && isstruct(S.metadata)
    M=S.metadata;
    for n={"spacing","spacing_m","voxelSpacing","voxelSpacing_m","gridSpacing"}
        if isfield(M,n{1}), C.spacing=double(M.(n{1})(:))'; break; end
    end
end
if isempty(C.spacing) && all(isfield(S,{"xVec","yVec","zVec"}))
    C.spacing=[median(diff(S.xVec)) median(diff(S.yVec)) median(diff(S.zVec))];
end
if isempty(C.spacing), error('kbs:stage2:Spacing','Missing spacing or xVec/yVec/zVec in %s.',file); end
if numel(C.spacing)~=3, error('kbs:stage2:SpacingSize','Spacing must contain three values in %s.',file); end

C.obs=logical(C.obs); C.sinr_dB=double(C.sinr_dB);
d1=[size(C.obs,1) size(C.obs,2) size(C.obs,3)]; d2=[size(C.sinr_dB,1) size(C.sinr_dB,2) size(C.sinr_dB,3)];
if ~isequal(d1,d2), error('kbs:stage2:GridMismatch','Obstacle grid %s and SINR grid %s differ in %s.',mat2str(d1),mat2str(d2),file); end
C.threshold_dB=threshold_dB; [~,nm]=fileparts(file); C.caseName=string(nm);
end

function S=unwrapCase(raw,file)
% Prepared cases may be saved as a scalar caseData/case struct.
for n={"caseData","case","CaseData","kbsCase"}
    if isfield(raw,n{1}) && isstruct(raw.(n{1})) && isscalar(raw.(n{1}))
        S=raw.(n{1}); return
    end
end
S=raw;
if isempty(fieldnames(S)), error('kbs:stage2:EmptyCase','Empty MAT file: %s',file); end
end

function A=pickGrid(S,names,file,label)
for i=1:numel(names)
    if isfield(S,names{i}), A=S.(names{i}); return; end
end
% Last-resort, name-based detection; never select an arbitrary array.
f=string(fieldnames(S)); hit=find(contains(lower(f),"obs")|contains(lower(f),"occup"),1);
if ~isempty(hit), A=S.(f(hit)); return; end
error('kbs:stage2:MissingGrid','Missing %s array in %s. Variables/fields: %s',label,file,strjoin(f,', '));
end
