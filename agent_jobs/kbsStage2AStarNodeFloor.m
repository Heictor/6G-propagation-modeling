function out = kbsStage2AStarNodeFloor(obs,sinr_dB,startXYZ,goalXYZ,spacing,floor_dB,maxExpanded,baseThreshold_dB)
%KBSSTAGE2ASTARNODEFLOOR Shortest path with node-only trial SINR floor.
% Diagonal transitions still require every intermediate voxel to be
% obstacle-free and to meet the base service threshold, but the trial
% floor_dB is applied only to route nodes.
if nargin<8 || isempty(baseThreshold_dB), baseThreshold_dB=floor_dB; end
tStart=tic;
dims=[size(obs,1) size(obs,2) size(obs,3)]; spacing=double(reshape(spacing,1,3));
startXYZ=round(double(startXYZ(:)')); goalXYZ=round(double(goalXYZ(:)'));
if any(startXYZ<1)||startXYZ(1)>dims(2)||startXYZ(2)>dims(1)||startXYZ(3)>dims(3)|| ...
   any(goalXYZ<1)||goalXYZ(1)>dims(2)||goalXYZ(2)>dims(1)||goalXYZ(3)>dims(3)
    out=fail("endpoint_out_of_bounds"); return
end
sid=sub2ind(dims,startXYZ(2),startXYZ(1),startXYZ(3)); gid=sub2ind(dims,goalXYZ(2),goalXYZ(1),goalXYZ(3));
obsMask=logical(obs);
blocked=obsMask|~isfinite(sinr_dB)|(sinr_dB<floor_dB);
hardBlocked=obsMask|~isfinite(sinr_dB)|(sinr_dB<baseThreshold_dB);
if blocked(sid)||blocked(gid),out=fail("endpoint_infeasible");return,end
N=prod(dims); g=inf(N,1); parent=zeros(N,1,'uint32'); closed=false(N,1); g(sid)=0;
cap=min(N,maxExpanded+10000); heapNode=zeros(cap,1,'uint32'); heapF=inf(cap,1); hs=1; heapNode(1)=uint32(sid);
d0=(startXYZ-goalXYZ).*spacing; heapF(1)=sqrt(sum(d0.^2)); expanded=0;
dirs=zeros(26,3); step=zeros(26,1); clearance=cell(26,1); q=0;
for dz=-1:1,for dy=-1:1,for dx=-1:1
    if dx==0&&dy==0&&dz==0,continue,end
    q=q+1; dirs(q,:)=[dx dy dz]; ds=[dx dy dz].*spacing; step(q)=sqrt(sum(ds.^2));
    axes=find(dirs(q,:)~=0); off=zeros(0,3);
    if numel(axes)>1
        for mask=1:(2^numel(axes)-2)
            o=[0 0 0];for a=1:numel(axes),if bitget(mask,a),o(axes(a))=dirs(q,axes(a));end,end
            off(end+1,:)=o; %#ok<AGROW>
        end
    end
    clearance{q}=off;
end,end,end
while hs>0
    u=heapNode(1); heapNode(1)=heapNode(hs); heapF(1)=heapF(hs); hs=hs-1;
    [heapNode,heapF]=heapDown(heapNode,heapF,hs,1);
    if closed(u),continue,end
    closed(u)=true; expanded=expanded+1;
    if u==gid,break,end
    if expanded>=maxExpanded,out=fail("max_expanded");out.expanded=expanded;return,end
    [uy,ux,uz]=ind2sub(dims,double(u)); gu=g(u);
    for k=1:26
        vx=ux+dirs(k,1); vy=uy+dirs(k,2); vz=uz+dirs(k,3);
        if vx<1||vx>dims(2)||vy<1||vy>dims(1)||vz<1||vz>dims(3),continue,end
        v=sub2ind(dims,vy,vx,vz); if blocked(v)||closed(v),continue,end
        off=clearance{k};clearMove=true;
        for ci=1:size(off,1)
            cx=ux+off(ci,1);cy=uy+off(ci,2);cz=uz+off(ci,3);
            if hardBlocked(sub2ind(dims,cy,cx,cz)),clearMove=false;break,end
        end
        if ~clearMove,continue,end
        ng=gu+step(k);
        if ng+1e-12<g(v)
            g(v)=ng; parent(v)=u; dd=([vx vy vz]-goalXYZ).*spacing; f=ng+sqrt(sum(dd.^2)); hs=hs+1;
            if hs>numel(heapNode),grow=min(100000,N-numel(heapNode));heapNode(end+grow)=0;heapF(end+grow)=inf;end
            heapNode(hs)=uint32(v);heapF(hs)=f;[heapNode,heapF]=heapUp(heapNode,heapF,hs);
        end
    end
end
if ~closed(gid),out=fail("no_path");out.expanded=expanded;return,end
rev=zeros(256,1,'uint32'); n=1; rev(1)=uint32(gid);
while rev(n)~=sid
    n=n+1;if n>numel(rev),rev(end+256)=0;end
    rev(n)=parent(rev(n-1)); if rev(n)==0,out=fail("broken_parent_chain");out.expanded=expanded;return,end
end
ids=double(flipud(rev(1:n)));[y,x,z]=ind2sub(dims,ids);
out=struct('success',true,'terminationReason',"success",'pathXYZ',[x y z],'length_m',g(gid),'expanded',expanded,'floor_dB',floor_dB,'runtime_s',toc(tStart));
    function o=fail(reason),o=struct('success',false,'terminationReason',string(reason),'pathXYZ',zeros(0,3),'length_m',inf,'expanded',0,'floor_dB',floor_dB,'runtime_s',toc(tStart));end
end
function [n,f]=heapUp(n,f,i)
while i>1,p=floor(i/2);if f(p)<=f(i),break,end;tf=f(p);f(p)=f(i);f(i)=tf;tn=n(p);n(p)=n(i);n(i)=tn;i=p;end
end
function [n,f]=heapDown(n,f,hs,i)
while true,l=2*i;r=l+1;if l>hs,break,end;j=l;if r<=hs&&f(r)<f(l),j=r;end;if f(i)<=f(j),break,end;tf=f(i);f(i)=f(j);f(j)=tf;tn=n(i);n(i)=n(j);n(j)=tn;i=j;end
end
