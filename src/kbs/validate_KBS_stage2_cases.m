function manifest = validate_KBS_stage2_cases(caseRoot)
%VALIDATE_KBS_STAGE2_CASES Validate all 5/8/10 dB case schemas and cohorts.
if nargin<1||isempty(caseRoot),caseRoot=kbsRepositoryPath('cases');end
rows=cell(0,9);thresholds=[5 8 10];
for t=thresholds
    D=dir(fullfile(caseRoot,sprintf('*_%02ddB.mat',t)));
    D=D(~contains(lower(string({D.name})),'manifest'));
    if numel(D)~=6,error('Expected 6 cases at %d dB, found %d.',t,numel(D));end
    for i=1:numel(D)
        file=fullfile(D(i).folder,D(i).name);C=kbsStage2LoadCase(file,t);dims=[size(C.obs,1) size(C.obs,2) size(C.obs,3)];
        if height(C.pairs)~=30,error('%s has %d pairs; expected 30.',D(i).name,height(C.pairs));end
        bad=0;coords=zeros(height(C.pairs),6);ids=strings(height(C.pairs),1);
        for p=1:height(C.pairs)
            [ids(p),s,g]=kbsStage2GetPair(C.pairs,p);coords(p,:)=[s g];
            if any(s<1)||s(1)>dims(2)||s(2)>dims(1)||s(3)>dims(3)||any(g<1)||g(1)>dims(2)||g(2)>dims(1)||g(3)>dims(3),bad=bad+1;continue,end
            si=sub2ind(dims,s(2),s(1),s(3));gi=sub2ind(dims,g(2),g(1),g(3));
            if C.obs(si)||C.obs(gi)||~isfinite(C.sinr_dB(si))||~isfinite(C.sinr_dB(gi))||C.sinr_dB(si)<t||C.sinr_dB(gi)<t,bad=bad+1;end
        end
        if bad>0,error('%s has %d invalid endpoints/pairs.',D(i).name,bad);end
        if numel(unique(ids))~=height(C.pairs),error('%s has duplicate pair IDs.',D(i).name);end
        [city,field]=parseName(D(i).name,t);rows(end+1,:)={city,field,t,string(file),height(C.pairs),dims(1),dims(2),dims(3),bad}; %#ok<AGROW>
    end
end
manifest=cell2table(rows,'VariableNames',{'City','Field','Threshold_dB','File','PairCount','Ny','Nx','Nz','InvalidPairCount'});
for t=thresholds,for city=unique(manifest.City(manifest.Threshold_dB==t))'
    Q=manifest(manifest.Threshold_dB==t&manifest.City==city,:);if height(Q)~=2,error('Missing B0/B2 match for %s at %d dB.',city,t);end
    A=kbsStage2LoadCase(Q.File(Q.Field=="B0"),t);B=kbsStage2LoadCase(Q.File(Q.Field=="B2Hybrid"),t);
    ca=pairCoords(A.pairs);cb=pairCoords(B.pairs);if ~isequal(ca,cb),error('B0/B2 pair mismatch for %s at %d dB.',city,t);end
end,end
writetable(manifest,fullfile(caseRoot,'KBS_Stage2_Case_Validation.csv'));
fprintf('PASS: validated %d cases across thresholds %s dB.\n',height(manifest),mat2str(thresholds));
end
function C=pairCoords(T),C=zeros(height(T),6);for i=1:height(T),[~,s,g]=kbsStage2GetPair(T,i);C(i,:)=[s g];end,end
function [city,field]=parseName(name,t)
s=string(name);s=erase(s,sprintf('_Rooftop_%02ddB.mat',t));if endsWith(s,"_B2Hybrid"),field="B2Hybrid";city=extractBefore(s,strlength(s)-strlength("_B2Hybrid")+1);elseif endsWith(s,"_B0"),field="B0";city=extractBefore(s,strlength(s)-strlength("_B0")+1);else,error('Cannot parse case name %s.',name);end
end
