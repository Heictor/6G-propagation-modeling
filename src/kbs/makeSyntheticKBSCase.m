function caseData = makeSyntheticKBSCase()
%MAKESYNTHETICKBSCASE Small deterministic case for smoke testing.
rng(20260917);
Ny=35; Nx=45; Nz=9;
[Y,X,Z]=ndgrid(1:Ny,1:Nx,1:Nz);
obstacleMask=false(Ny,Nx,Nz);
obstacleMask(12:24,20:23,1:7)=true;
obstacleMask(5:15,32:35,1:5)=true;
sinrField=14 - 0.12*sqrt((X-8).^2+(Y-28).^2) + 2*sin(Z/2);
sinrField(:,25:29,:)=sinrField(:,25:29,:)-7;
sinrField(obstacleMask)=NaN;
caseData.city="Synthetic";
caseData.caseId="Synthetic_demo";
caseData.radioField="B0";
caseData.endpointClass="rooftop";
caseData.sinrField=sinrField;
caseData.obstacleMask=obstacleMask;
caseData.obstaclePenalty=zeros(size(obstacleMask));
caseData.spacing_m=[5 5 5];
caseData.odPairs=table((1:3)',[3;4;6],[4;30;18],[8;8;8], ...
    [42;40;39],[31;5;27],[8;8;8], ...
    'VariableNames',{'PairID','StartX','StartY','StartZ','GoalX','GoalY','GoalZ'});
end
