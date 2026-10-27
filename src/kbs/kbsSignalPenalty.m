function risk = kbsSignalPenalty(sinr,threshold_dB,comfort_dB,mode,beta)
%KBSSIGNALPENALTY Nonnegative voxel penalty for signal-aware graph search.
if nargin<5 || isempty(beta), beta=3; end
mode=lower(string(mode));
sinr=double(sinr);
den=max(eps,comfort_dB-threshold_dB);
deficit=max(0,(comfort_dB-sinr)./den);
base=min(1,deficit);
switch mode
    case {"none","off"}
        risk=zeros(size(sinr));
    case {"linear","linearcomfort"}
        risk=base;
    case {"quadratic","squaredcomfort"}
        risk=base.^2;
    case {"exponential","exponentialcomfort"}
        risk=expm1(beta*base)./max(eps,expm1(beta));
    case {"reciprocalmargin","reciprocal"}
        margin=max(0,sinr-threshold_dB);
        risk=1./(1+margin);
    otherwise
        error('KBS:SignalPenalty','Unknown signal penalty mode: %s',mode);
end
risk(~isfinite(risk))=1;
risk=max(0,risk);
end
