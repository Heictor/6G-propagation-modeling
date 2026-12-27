function kbs_v22_parsave(filepath, rec)
%KBS_V22_PARSAVE Save one checkpoint from inside a parfor body.
save(filepath, 'rec', '-v7.3');
end
