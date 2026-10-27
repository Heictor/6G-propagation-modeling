function check_6g_layout()
%CHECK_6G_LAYOUT Read-only path/file metadata and static syntax diagnostics.
P=start_6g;
assert(isfolder(P.resultsRoot),'Relocated 6G Results folder missing.');
assert(isfolder(P.mapRoot),'Relocated map folder missing.');
for name=["Tokyo.osm","SaoPaulo.osm","Chicago.osm"]
    assert(isfile(fullfile(P.mapRoot,name)),'Required map missing: %s',name);
end
assert(~isfolder(fullfile(P.root,'Results')),'Old Results folder still present; inspect migration log.');
assert(~isfolder(fullfile(P.root,'Resources','OpenStreetMaps')),'Old maps folder still present.');
assert(~isfile(fullfile(P.root,'runSINR3D.m')),'Old root source can shadow organized code.');
assert(isfolder(fullfile(P.root,'Dataset','KBS','Results')),'Existing KBS results missing.');
% checkcode is static only: no source scripts, case data or MAT files are executed/loaded.
D=[dir(fullfile(P.codeRoot,'*.m'));dir(fullfile(P.root,'start_6g.m'));dir(fullfile(P.root,'check_6g_layout.m'))];
for i=1:numel(D)
    f=fullfile(D(i).folder,D(i).name);
    issues=checkcode(f,'-id');
    if ~isempty(issues)
        ids=string({issues.id});
        if any(ids=="PARSE" | ids=="SYNER")
            error('sixg:layout:Parse','MATLAB reports a syntax error in %s; send checkcode output.',f);
        end
    end
end
fprintf('PASS: 6G path/file metadata checks and no PARSE/SYNER diagnostics.\n');
fprintf('Numerical correctness, radio/toolbox execution, saved-object compatibility and scientific results were NOT revalidated.\n');
fprintf('Do not run a full campaign merely to test folder organization.\n');
end
