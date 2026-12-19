#!/usr/bin/env python3
"""Diagnose the planner test: free-mask agreement with the deposited Hard-SINR routes."""
import os, glob, sys, math, zipfile
import h5py, numpy as np, pandas as pd
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
OUT = os.path.join(WORK, "uavcost")
out = []
df = pd.read_csv(os.path.join(OUT, "uavcost_plans.csv"))
out.append(df.to_string()[:1500])

axes = {}
with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in ("Chicago", "SaoPaulo", "Tokyo"):
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        if not os.path.exists(vp):
            with z.open(vn) as src, open(vp, "wb") as dst:
                dst.write(src.read())
        m = loadmat(vp, squeeze_me=True)
        axes[city] = (np.asarray(m["xVec"], float).ravel(), np.asarray(m["yVec"], float).ravel(),
                      np.asarray(m["zRefined"], float).ravel())

cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
hard = [c for c in cks if "__HardSINRAStar__" in c]
sel = hard[:2]
for c in sel:
    cf = os.path.basename(c).split("__")[0]
    with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
        keys = []
        f.visititems(lambda n, o: keys.append((n, o.shape, str(o.dtype))) if isinstance(o, h5py.Dataset) else None)
        sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
        ob = np.array(f["caseData"]["obstacleMask"])
    out.append("%s field %s  mask %s dtype %s  mask mean %.3f" % (cf, sf.shape, ob.shape, ob.dtype, float(ob.astype(float).mean())))
    out.append("   keys: " + "; ".join("%s%s" % (k[0], k[1]) for k in keys[:8]))
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    ix, iy, iz = idx[:, 0], idx[:, 1], idx[:, 2]
    out.append("   wp %d  ix %d-%d  iy %d-%d  iz %d-%d" % (len(idx), ix.min(), ix.max(), iy.min(), iy.max(), iz.min(), iz.max()))
    if ob.ndim == 2:
        obb = np.broadcast_to(ob, sf.shape)
    else:
        obb = ob.astype(bool)
    s = sf[iz, ix, iy]
    o = obb[iz, ix, iy].astype(bool)
    out.append("   deposited wp: field<5 %d/%d  obstacle %d/%d  min %.1f  max %.1f" % (
        int((s < 5).sum()), len(s), int(o.sum()), len(o), float(np.nanmin(s)), float(np.nanmax(s))))
    free = (sf >= 5) & (~obb.astype(bool))
    out.append("   free voxels %d / %d (%.3f)" % (int(free.sum()), free.size, free.mean()))
    seg = np.sqrt(np.diff(ix * 10.0) ** 2 + np.diff(iy * 10.0) ** 2 + np.diff(iz * 2.0) ** 2)
    out.append("   deposited path length %.1f m" % seg.sum())
    # what the sinrField looks like on the deposited path vs neighbours
    out.append("   field on path: mean %.2f  p10 %.2f" % (float(np.nanmean(s)), float(np.nanpercentile(s, 10))))
print("\n".join(out[-34:]))
