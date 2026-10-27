function cache = saveB2ChannelCache(outputFile, city, ueCount, recordKeys, Hdesired, Rint_W)
%SAVEB2CHANNELCACHE Validate and save one B2 channel cache (-v7.3).
%
% Call this after constructing the desired 2x16 complex channel matrix for
% every B0 record. Stack records in exactly the enriched CSV order:
% all UEs at 1.5 m, then all UEs at 5 m, ..., then all UEs at 100 m.
%
% Rint_W is optional. When supplied it is the 2x2 (or nRx x nRx)
% interference covariance matrix per record, in linear watts before Rx
% combining. It enables interference-aware receive-beam selection.

arguments
    outputFile (1,1) string
    city (1,1) string
    ueCount (1,1) double {mustBeInteger,mustBePositive}
    recordKeys table
    Hdesired {mustBeNumeric}
    Rint_W {mustBeNumeric} = []
end

expectedRows = ueCount*21;
if height(recordKeys)~=expectedRows
    error("recordKeys must contain %d rows.",expectedRows);
end
if ~all(ismember(["ue_id","height_m"],string(recordKeys.Properties.VariableNames)))
    error("recordKeys must contain ue_id and height_m.");
end
if ndims(Hdesired)~=3 || size(Hdesired,3)~=expectedRows
    error("Hdesired must be nRx x nTx x %d.",expectedRows);
end
if any(~isfinite(real(Hdesired(:)))) || any(~isfinite(imag(Hdesired(:))))
    error("Hdesired contains nonfinite entries.");
end
if ~isempty(Rint_W)
    nRx=size(Hdesired,1);
    if ~isequal(size(Rint_W),[nRx nRx expectedRows])
        error("Rint_W must be %d x %d x %d.",nRx,nRx,expectedRows);
    end
    for r=1:expectedRows
        R=(Rint_W(:,:,r)+Rint_W(:,:,r)')/2;
        if min(real(eig(R))) < -1e-10*max(1,norm(R,'fro'))
            error("Rint_W(:,:, %d) is not positive semidefinite.",r);
        end
    end
end

heights=unique(recordKeys.height_m,'stable')';
expectedHeights=[1.5 5:5:100];
if numel(heights)~=21 || any(abs(heights-expectedHeights)>1e-9)
    error("recordKeys do not follow the canonical 21-height ordering.");
end

outDir=fileparts(outputFile); if ~isfolder(outDir), mkdir(outDir); end
createdAt=datetime('now');
save(outputFile,'city','ueCount','recordKeys','Hdesired','Rint_W','createdAt','-v7.3');
cache=struct('outputFile',outputFile,'city',city,'ueCount',ueCount, ...
    'records',expectedRows,'nRx',size(Hdesired,1),'nTx',size(Hdesired,2), ...
    'hasInterferenceCovariance',~isempty(Rint_W));
fprintf("Saved B2 cache: %s\n",outputFile);
end
