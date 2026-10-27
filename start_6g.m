function P = start_6g()
%START_6G Select explicit 6G source and map paths. No simulation or data writes.
root=fileparts(mfilename('fullpath'));
if isfile(fullfile(root,'STAGING_INCOMPLETE.txt'))
    error('sixg:layout:Incomplete','Migration incomplete. Inspect the Python recovery log.');
end
cd(root);
codeRoot=fullfile(root,'src','6g');
addpath(codeRoot,'-begin');
mapRoot=fullfile(root,'Dataset','6G','OpenStreetMaps');
if isfolder(mapRoot),addpath(mapRoot,'-end');end
rehash;
D=dir(fullfile(codeRoot,'*.m'));
for i=1:numel(D)
    [~,name]=fileparts(D(i).name);
    expected=fullfile(codeRoot,D(i).name);actual=which(name);
    if ~strcmpi(actual,expected)
        error('sixg:layout:Shadowing','%s resolves to %s, not %s. Use a fresh MATLAB session.',name,actual,expected);
    end
end
P=struct('root',root,'codeRoot',codeRoot,'resultsRoot',sixgRepositoryPath('results'),'mapRoot',sixgRepositoryPath('maps'));
fprintf('6G source: %s\nResults: %s\nMaps: %s\n',P.codeRoot,P.resultsRoot,P.mapRoot);
fprintf('No simulation, ray tracing, planner or export was started.\n');
end
