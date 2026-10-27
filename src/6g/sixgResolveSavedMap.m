function p = sixgResolveSavedMap(stored)
%SIXGRESOLVESAVEDMAP Explicit read-time translation; never rewrites a MAT file.
p=string(stored);
if ~isscalar(p),error('sixg:layout:MapPath','Expected one saved map path.');end
if isfile(p),return;end
% Saved Windows path can be read on a different platform.
portable=replace(p,"\","/");
[~,name,ext]=fileparts(portable);
if ~strcmpi(ext,'.osm'),error('sixg:layout:MapPath','Not an OSM map: %s',p);end
candidate=string(fullfile(sixgRepositoryPath('maps'),name+ext));
if ~isfile(candidate),error('sixg:layout:MapMissing','Saved map unavailable: %s; tried %s',p,candidate);end
warning('sixg:layout:SavedPathTranslated','Using relocated map %s for saved path %s. Saved data is unchanged.',candidate,p);
p=candidate;
end
