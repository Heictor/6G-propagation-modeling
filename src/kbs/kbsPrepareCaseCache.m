function caseData = kbsPrepareCaseCache(caseData)
%KBSPREPARECASECACHE Precompute case-level arrays reused by all route jobs.
t=tic;
obs=logical(caseData.obstacleMask);
sinr=double(caseData.sinrField);
assert(isequal(size(obs),size(sinr)),'KBS:Cache','Obstacle/SINR dimensions differ.');
if isfield(caseData,'obstaclePenalty')
    op=double(caseData.obstaclePenalty);
else
    op=zeros(size(obs));
end
dims=[size(obs,1) size(obs,2) size(obs,3)];
[dy,dx,dz]=ndgrid(-1:1,-1:1,-1:1);
offsets=[dx(:) dy(:) dz(:)];
offsets(all(offsets==0,2),:)=[];
spacing=double(caseData.spacing_m(:)');
stepLengths=sqrt(sum((double(offsets).*spacing).^2,2));
caseData.kbsCache=struct('obstacleMask',obs,'sinrField',sinr, ...
    'obstaclePenalty',op,'dims',dims,'spacing_m',spacing, ...
    'offsets',offsets,'stepLengths',stepLengths,'buildRuntime_s',toc(t));
end
