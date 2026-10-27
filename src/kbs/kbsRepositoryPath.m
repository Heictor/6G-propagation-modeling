function p = kbsRepositoryPath(kind,varargin)
%KBSREPOSITORYPATH Generated layout adapter; no planning parameters changed.
codeRoot=fileparts(mfilename('fullpath'));
repoRoot=fileparts(fileparts(codeRoot));
switch lower(string(kind))
    case "root", p=repoRoot;
    case "code", p=codeRoot;
    case "cases", p=fullfile(repoRoot,'Dataset','KBS','Cases');
    case "results", p=fullfile(repoRoot,'Dataset','KBS','Results');
    case "figures", p=fullfile(repoRoot,'Dataset','KBS','figures');
    otherwise, error('kbs:layout:PathKind','Unknown path kind: %s',string(kind));
end
if ~isempty(varargin), p=fullfile(p,varargin{:}); end
end
