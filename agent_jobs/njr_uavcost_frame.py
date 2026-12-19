#!/usr/bin/env python3
"""Locate the FR3 B0 volume axes (lat/lon grid) for the case-frame mapping."""
import os
import zipfile
import h5py
import numpy as np

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
out = []
out.append("zip exists: %s size %.1f MB" % (os.path.exists(ZIP), os.path.getsize(ZIP) / 1e6))

with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    hits = [n for n in names if "SINR_3D" in n or "Volumetric" in n]
    out.append("members: %d, hits: %d" % (len(names), len(hits)))
    for n in hits[:8]:
        out.append("  " + n)
    tgt = [n for n in hits if n.lower().endswith(".mat")]
    if tgt:
        n0 = tgt[0]
        out.append("-- reading %s --" % n0)
        tmp = os.path.join(WORK, "out", "_frame_probe.mat")
        with z.open(n0) as src, open(tmp, "wb") as dst:
            dst.write(src.read())
        with h5py.File(tmp, "r") as f:
            def show(name, obj):
                if isinstance(obj, h5py.Dataset):
                    out.append("  %-28s %-18s %s" % (name, obj.shape, obj.dtype))
            f.visititems(show)
            for k in ("xVec", "yVec", "zRefined", "latVec", "lonVec", "xvec", "yvec"):
                if k in f:
                    a = np.array(f[k]).ravel()
                    out.append("%s n=%d first=%s last=%s" % (k, a.size, np.round(a[:2], 5).tolist(), np.round(a[-2:], 5).tolist()))

print("\n".join(out[-30:]))
