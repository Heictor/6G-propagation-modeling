function [pairID,s,g] = kbsStage2GetPair(T,row)
%KBSSTAGE2GETPAIR Accept prepared lower-case or legacy title-case schemas.
pairID=value(T,row,{"pair_id","PairID","id","ID"},row);
s=[value(T,row,{"start_ix","StartX","start_x_idx"},nan),value(T,row,{"start_iy","StartY","start_y_idx"},nan),value(T,row,{"start_iz","StartZ","start_z_idx"},nan)];
g=[value(T,row,{"goal_ix","GoalX","goal_x_idx"},nan),value(T,row,{"goal_iy","GoalY","goal_y_idx"},nan),value(T,row,{"goal_iz","GoalZ","goal_z_idx"},nan)];
if any(~isfinite([s g])), error('kbs:stage2:PairSchema','Pair table lacks start_ix/start_iy/start_iz and goal_ix/goal_iy/goal_iz.'); end
s=round(s); g=round(g); pairID=string(pairID);
end
function x=value(T,r,names,default)
x=default; for i=1:numel(names), if ismember(names{i},T.Properties.VariableNames), x=T{r,names{i}}; if iscell(x),x=x{1};end; return; end, end
end
