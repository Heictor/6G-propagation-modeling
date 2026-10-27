function p = sixgRepositoryPath(kind,varargin)
%SIXGREPOSITORYPATH Filesystem layout only. Does not create folders or run code.
codeRoot=fileparts(mfilename('fullpath'));
repoRoot=fileparts(fileparts(codeRoot));
switch lower(string(kind))
    case "root", p=repoRoot;
    case "code", p=codeRoot;
    case "results", p=fullfile(repoRoot,'Dataset','6G','Results');
    case "maps", p=fullfile(repoRoot,'Dataset','6G','OpenStreetMaps');
    otherwise, error('sixg:layout:Kind','Unknown path kind: %s',string(kind));
end
if ~isempty(varargin),p=fullfile(p,varargin{:});end
end
