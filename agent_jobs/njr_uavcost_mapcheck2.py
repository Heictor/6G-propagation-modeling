#!/usr/bin/env python3
"""Compare mapping variants using the baseline user SINR table."""
import os
import glob
import math
import zipfile
import h5py
import numpy as np
import pandas as pd
from scipy.spatial import cKDTree

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
CASE = os.path.join(DEP, r"KBS_Cases_v1.0.0\Dataset\KBS\Cases\Tokyo_B0_Rooftop_05dB.mat")
B1 = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly\Tokyo\2000\B1_MinimumPower_Tokyo_2000.csv")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
out = []

with h5py.File(CASE, "r") as f:
    field = np.array(f["caseData"]["sinrField"], dtype=float)
with zipfile.ZipFile(ZIP) as z:
    cn = [n for n in z.namelist() if "Tokyo_2000" in n and n.endswith("2000.csv")][0]
    with z.open(cn) as fh:
        us = pd.read_csv(fh)
out.append("users cols %s rows %d" % (list(us.columns), len(us)))
g1 = us[us["ue_id"] == 1]
out.append("ue1 layers %d heights %s" % (len(g1), np.round(g1["height_m"].values, 1).tolist()[:6]))
out.append("ue1 distinct latlon %d" % len(g1[["lat", "lon"]].drop_duplicates()))

b1 = pd.read_csv(B1, usecols=["ue_id", "height_m", "SINR_target_dB", "FeasibleWithinActionSet", "SelectedDiscretePower_dBm"])
b1 = b1[b1["SINR_target_dB"] == 5].copy()
us["x"] = (us["lon"].values - 139.7412) * 111320.0 * math.cos(math.radians(35.6887))
us["y"] = (us["lat"].values - 35.6887) * 111320.0
us = us.merge(b1[["ue_id", "height_m", "FeasibleWithinActionSet", "SelectedDiscretePower_dBm"]], on=["ue_id", "height_m"], how="left")
layers = np.sort(us["height_m"].unique())
per = {}
for h, g in us.groupby("height_m"):
    per[float(h)] = (cKDTree(np.c_[g["x"].values, g["y"].values]), g["sinr_dB"].values,
                     g["FeasibleWithinActionSet"].values, g["x"].values, g["y"].values)

xb = np.arange(229) * 10.0 - 1142.0
yb = np.arange(132) * 10.0 - 656.0
zb = 1.5 + 2.0 * np.arange(50)
cks = [c for c in sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
       if "Tokyo_B0_Rooftop_05dB" in os.path.basename(c)]

fv, sn, fe, al, dd = [], [], [], [], []
for fn in cks[:40]:
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int)
    iy = np.clip(idx[0], 1, 132) - 1
    ix = np.clip(idx[1], 1, 229) - 1
    iz = np.clip(idx[2], 1, 50) - 1
    for k in range(iy.size):
        alt = zb[iz[k]]
        h = layers[int(np.argmin(np.abs(layers - alt)))]
        tree, s_l, f_l, _, _ = per[float(h)]
        d, j = tree.query((xb[ix[k]], yb[iy[k]]))
        fv.append(field[iz[k], ix[k], iy[k]])
        sn.append(s_l[j]); fe.append(f_l[j]); al.append(alt); dd.append(d)
fv = np.array(fv); sn = np.array(sn); fe = np.array(fe); al = np.array(al); dd = np.array(dd)
ok = np.isfinite(fv) & np.isfinite(sn)
out.append("n=%d corr(field, baseline SINR) %.3f  infeasible %.3f  dist mean %.1f" % (
    ok.sum(), np.corrcoef(fv[ok], sn[ok])[0, 1], 1 - fe.mean(), dd.mean()))
out.append("baseline SINR<5 share %.3f  b1-infeasible %.3f" % ((sn[ok] < 5).mean(), 1 - fe.mean()))
for lo, hi in ((0, 30), (30, 60), (60, 101)):
    g = (al >= lo) & (al < hi) & ok
    out.append("  alt %d-%d n=%d r=%.3f sinr_med=%.2f field_med=%.2f feas=%.3f" % (
        lo, hi, int(g.sum()), np.corrcoef(fv[g], sn[g])[0, 1], np.median(sn[g]), np.median(fv[g]), fe[g].mean()))
# does the achieved-by-discrete-power flag match baseline SINR >= target?
g = ok & np.isfinite(fe)
out.append("agreement feasible <-> baseline>=5: %.3f" % (np.mean((sn[g] >= 5) == (fe[g] == 1))))
for hh in (1.5, 30.0, 60.0, 90.0):
    m = ok & (np.abs(al - hh) < 1.2)
    if m.sum() > 20:
        out.append("  layer %.1f n=%d r=%.3f" % (hh, int(m.sum()), np.corrcoef(fv[m], sn[m])[0, 1]))

print("\n".join(out[-40:]))
