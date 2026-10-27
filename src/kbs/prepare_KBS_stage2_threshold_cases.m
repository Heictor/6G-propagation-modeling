function manifest = prepare_KBS_stage2_threshold_cases(caseRoot,thresholds,nPairs,overwrite)
%PREPARE_KBS_STAGE2_THRESHOLD_CASES Build matched 8/10 dB B0-B2 cohorts.
% Endpoint candidates come from the validated 5 dB endpoint pool and a
% deterministic same-altitude neighborhood. Each selected endpoint is
% obstacle-free, finite, and at/above the target threshold in BOTH fields.
if nargin<1||isempty(caseRoot),caseRoot=kbsRepositoryPath('cases');end
if nargin<2||isempty(thresholds),thresholds=[8 10];end
if nargin<3||isempty(nPairs),nPairs=30;end
if nargin<4,overwrite=false;end
D=dir(fullfile(caseRoot,'*_B0_Rooftop_05dB.mat'));
if numel(D)~=3,error('kbs:stage2:SourceCases','Expected three B0 5 dB source cases, found %d.',numel(D));end
rows=cell(0,9);
for c=1:numel(D)
    f0=fullfile(D(c).folder,D(c).name);city=erase(string(D(c).name),"_B0_Rooftop_05dB.mat");
    f2=fullfile(caseRoot,city+"_B2Hybrid_Rooftop_05dB.mat");if ~isfile(f2),error('Missing matched B2 source: %s',f2);end
    C0=kbsStage2LoadCase(f0,5);C2=kbsStage2LoadCase(f2,5);
    assert(isequal(size3(C0.obs),size3(C2.obs))&&isequal(C0.obs,C2.obs),'B0/B2 geometry mismatch for %s.',city);
    assert(max(abs(C0.spacing-C2.spacing))<1e-12,'B0/B2 spacing mismatch for %s.',city);
    E=unique([collectEndpoints(C0.pairs);collectEndpoints(C2.pairs)],'rows','stable');
    dims=size3(C0.obs);spacing=C0.spacing;
    % Deterministic same-altitude neighborhood around validated rooftop endpoints.
    A=zeros(0,3);
    for e=1:size(E,1)
        x=max(1,E(e,1)-5):min(dims(2),E(e,1)+5);y=max(1,E(e,2)-5):min(dims(1),E(e,2)+5);z=E(e,3);
        [xx,yy]=meshgrid(x,y);A=[A;[xx(:) yy(:) repmat(z,numel(xx),1)]]; %#ok<AGROW>
    end
    E=unique([E;A],'rows','stable');
    for t=thresholds
        hard0=~C0.obs&isfinite(C0.sinr_dB)&C0.sinr_dB>=t;hard2=~C2.obs&isfinite(C2.sinr_dB)&C2.sinr_dB>=t;
        lin=sub2ind(dims,E(:,2),E(:,1),E(:,3));Eok=E(hard0(lin)&hard2(lin),:);
        if size(Eok,1)>250,idx=unique(round(linspace(1,size(Eok,1),250)));Eok=Eok(idx,:);end
        if size(Eok,1)<9,error('Only %d common valid endpoints for %s at %.0f dB.',size(Eok,1),city,t);end
        comb=nchoosek(1:size(Eok,1),2);d=(Eok(comb(:,1),:)-Eok(comb(:,2),:)).*spacing;dist=sqrt(sum(d.^2,2));
        keep=dist>=300;if nnz(keep)>=nPairs,comb=comb(keep,:);dist=dist(keep);end
        [dist,ord]=sort(dist);comb=comb(ord,:);pick=unique(round(linspace(1,size(comb,1),nPairs)),'stable');
        if numel(pick)<nPairs,extra=setdiff(1:size(comb,1),pick,'stable');pick=[pick extra(1:nPairs-numel(pick))];end
        comb=comb(pick(1:nPairs),:);dist=dist(pick(1:nPairs));S=Eok(comb(:,1),:);G=Eok(comb(:,2),:);
        q=quantile(dist,[1/3 2/3]);cls=repmat("medium",nPairs,1);cls(dist<=q(1))="short";cls(dist>q(2))="long";
        pair_id=compose("T%02d_%03d",t,(1:nPairs)');
        pairs=table(pair_id,S(:,1),S(:,2),S(:,3),G(:,1),G(:,2),G(:,3),dist,cls, ...
            'VariableNames',{'pair_id','start_ix','start_iy','start_iz','goal_ix','goal_iy','goal_iz','direct_distance_m','distance_class'});
        for field=["B0","B2Hybrid"]
            if field=="B0",C=C0;src=f0;else,C=C2;src=f2;end
            outName=sprintf('%s_%s_Rooftop_%02ddB.mat',city,field,round(t));outFile=fullfile(caseRoot,outName);
            if isfile(outFile)&&~overwrite,error('Output exists: %s. Pass overwrite=true to regenerate.',outFile);end
            caseData=struct('obs',C.obs,'sinr_dB',C.sinr_dB,'pairs',pairs,'spacing',C.spacing); %#ok<NASGU>
            caseData.metadata=struct('city',city,'field',field,'threshold_dB',t,'endpointClass',"Rooftop-neighborhood", ...
                'cohortRule',"common B0/B2 endpoint feasibility",'source5dB',string(src),'generatorVersion',"KBS_stage2_v10_1");
            save(outFile,'caseData','-v7.3');
            rows(end+1,:)={city,field,t,string(outFile),size(E,1),size(Eok,1),height(pairs),min(dist),max(dist)}; %#ok<AGROW>
            fprintf('[prepare] %s: %d pairs, %d common endpoints.\n',outName,height(pairs),size(Eok,1));
        end
    end
end
manifest=cell2table(rows,'VariableNames',{'City','Field','Threshold_dB','File','SourceEndpointPool','ValidEndpointPool','PairCount','MinDirectDistance_m','MaxDirectDistance_m'});
writetable(manifest,fullfile(caseRoot,'KBS_Stage2_Threshold_Case_Manifest.csv'));
fprintf('PASS: created %d threshold-specific case files.\n',height(manifest));
end
function E=collectEndpoints(T)
E=zeros(2*height(T),3);for i=1:height(T),[~,s,g]=kbsStage2GetPair(T,i);E(2*i-1,:)=s;E(2*i,:)=g;end
end
function d=size3(A),d=[size(A,1) size(A,2) size(A,3)];end
