%% radmap_matlab_check.m
% Report MATLAB release, toolboxes, GPU, and the pre6GCarrierConfig SCS / noise floor.
thisFile = [mfilename('fullpath') '.m'];
repoRoot = fileparts(fileparts(thisFile));
addpath(genpath(fullfile(repoRoot, 'src')));
fprintf('MATLAB %s (%s)\n', version, computer);
for t = {'deep','phased','comm','5g','parallel','signal','stats'}
    v = ver(t{1});
    if isempty(v)
        fprintf('%-9s MISSING\n', t{1});
    else
        fprintf('%-9s %s %s\n', t{1}, v(1).Name, v(1).Version);
    end
end
try
    g = gpuDevice(1);
    fprintf('GPU: %s CC %.1f mem %.2f GB free %.2f GB\n', g.Name, g.ComputeCapability, g.TotalMemory/1e9, g.AvailableMemory/1e9);
catch ME
    fprintf('GPU check failed: %s\n', ME.message);
end
try
    carrier = pre6GCarrierConfig(NSizeGrid=52);
    scs = carrier.SubcarrierSpacing;
    fprintf('pre6GCarrierConfig: SubcarrierSpacing=%g kHz NSizeGrid=%d\n', scs/1e3, carrier.NSizeGrid);
    n0 = -145 + 10*log10(carrier.NSizeGrid*12*scs);
    fprintf('N0_dBm = %.4f\n', n0);
catch ME
    fprintf('pre6GCarrierConfig failed: %s\n', ME.message);
end
fprintf('=== radmap_matlab_check done ===\n');
