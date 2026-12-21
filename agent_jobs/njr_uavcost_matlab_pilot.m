% Pilot only: three cities, three bisection iterations; never mix with production.
setenv('UAVCOST_MODE','pilot');
run(fullfile(fileparts(mfilename('fullpath')),'njr_uavcost_matlab_run.m'));
