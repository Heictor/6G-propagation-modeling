function D = kbsDiversityMetrics(primaryXYZ,secondaryXYZ,spacing_m,releaseRadius_vox,highOverlapThreshold)
%KBSDIVERSITYMETRICS Endpoint-excluded node/edge overlap and separation.
if nargin<4 || isempty(releaseRadius_vox), releaseRadius_vox=0; end
if nargin<5 || isempty(highOverlapThreshold), highOverlapThreshold=0.90; end
D=emptyMetrics();
if isempty(primaryXYZ) || isempty(secondaryXYZ), return; end
A=double(primaryXYZ); B=double(secondaryXYZ); spacing=double(spacing_m(:)');
D.RawNodeOverlap=rowOverlap(A,B);
startXYZ=A(1,:); goalXYZ=A(end,:);
keepA=outsideRelease(A,startXYZ,goalXYZ,releaseRadius_vox);
keepB=outsideRelease(B,startXYZ,goalXYZ,releaseRadius_vox);
Ai=A(keepA,:); Bi=B(keepB,:);
D.InteriorNodesPrimary=size(Ai,1); D.InteriorNodesSecondary=size(Bi,1);
if isempty(Ai) || isempty(Bi), return; end
D.NodeOverlap=rowOverlap(Ai,Bi);
EA=pathEdges(Ai); EB=pathEdges(Bi);
if isempty(EA) || isempty(EB), D.EdgeOverlap=NaN; else, D.EdgeOverlap=rowOverlap(EA,EB); end
Ap=Ai.*spacing; Bp=Bi.*spacing;
sepB=nearestDistances(Bp,Ap); sepA=nearestDistances(Ap,Bp); sep=[sepA;sepB];
D.MeanSeparation_m=mean(sep);
D.P05Separation_m=quantile(sep,0.05);
D.MinSeparation_m=min(sep);
D.HighOverlap=D.NodeOverlap>=highOverlapThreshold;
D.Valid=true;
end
function keep=outsideRelease(P,a,b,r)
if r<=0, keep=true(size(P,1),1); return; end
keep=sum((P-a).^2,2)>r^2 & sum((P-b).^2,2)>r^2;
end
function q=rowOverlap(A,B)
if isempty(A)||isempty(B), q=NaN; return; end
q=size(intersect(A,B,'rows'),1)/min(size(A,1),size(B,1));
end
function E=pathEdges(P)
if size(P,1)<2, E=zeros(0,6); else, E=[P(1:end-1,:) P(2:end,:)]; end
end
function sep=nearestDistances(P,Q)
sep=inf(size(P,1),1);
for i=1:size(P,1), sep(i)=min(vecnorm(Q-P(i,:),2,2)); end
end
function D=emptyMetrics()
D=struct('Valid',false,'RawNodeOverlap',NaN,'NodeOverlap',NaN,'EdgeOverlap',NaN, ...
    'MeanSeparation_m',NaN,'P05Separation_m',NaN,'MinSeparation_m',NaN, ...
    'InteriorNodesPrimary',0,'InteriorNodesSecondary',0,'HighOverlap',false);
end
