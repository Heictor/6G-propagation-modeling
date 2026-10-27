function m = kbsStage2PathMetrics(pathXYZ,sinr_dB,spacing,threshold_dB)
%KBSSTAGE2PATHMETRICS Metrics with explicit 3-D indexing.
dims=[size(sinr_dB,1) size(sinr_dB,2) size(sinr_dB,3)]; spacing=reshape(double(spacing),1,3);
if isempty(pathXYZ)
    m=struct('length_m',inf,'minSINR_dB',-inf,'p05SINR_dB',-inf,'p10SINR_dB',-inf, ...
        'meanSINR_dB',-inf,'fractionBelowThreshold',1,'nodeCount',0); return
end
lin=sub2ind(dims,pathXYZ(:,2),pathXYZ(:,1),pathXYZ(:,3)); v=double(sinr_dB(lin)); q=sort(v(isfinite(v)));
if isempty(q), mn=-inf; p05=-inf; p10=-inf; av=-inf; else
    mn=min(q); p05=q(max(1,ceil(.05*numel(q)))); p10=q(max(1,ceil(.10*numel(q)))); av=mean(q); end
d=diff(double(pathXYZ),1,1).*spacing; L=sum(sqrt(sum(d.^2,2)));
m=struct('length_m',L,'minSINR_dB',mn,'p05SINR_dB',p05,'p10SINR_dB',p10,'meanSINR_dB',av, ...
    'fractionBelowThreshold',mean(~isfinite(v)|v<threshold_dB),'nodeCount',size(pathXYZ,1));
end
