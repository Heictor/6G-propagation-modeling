fc = 7e9;
c  = physconst("LightSpeed");
lambda = c/fc;

txArray = phased.URA("Size",[4 4], "ElementSpacing",[0.5*lambda 0.5*lambda]);
rxArray = phased.URA("Size",[2 2], "ElementSpacing",[0.5*lambda 0.5*lambda]);

% 3D beam (array factor / directivity)
figure; pattern(txArray, fc, "Type","directivity"); title("Tx 4x4 gNBs");
figure; pattern(rxArray, fc, "Type","directivity"); title("Rx 2x2 UEs");

% 2D cuts (azimuth cut at elevation = 0)
az = -180:180;
figure; pattern(txArray, fc, az, 0, "Type","directivity"); grid on; title("Tx 4x4, El=0 cut");
figure; pattern(rxArray, fc, az, 0, "Type","directivity"); grid on; title("Rx 2x2, El=0 cut");