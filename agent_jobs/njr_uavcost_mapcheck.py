#!/usr/bin/env python3
"""Check the waypoint-to-user mapping quality on Tokyo B0 5 dB routes."""
import os
import glob
import math
import h5py
import numpy as np
import pandas as pd
from scipy.spatial import cKDTree

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
CASE = os.path.join(DEP, r"KBS_Cases_v1.0.0\Dataset\KBS\Cases\Tokyo_B0_Rooftop_05dB.mat")
B1 = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly\Tokyo\2000\B1_MinimumPower_Tokyo_2000.csv")
B2 = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT\Tokyo\2000\B2_Hybrid_SelectedMode_Tokyo_2000.csv")
out = []

with h5py.File(CASE, "r") as f:
    field = np.array(f["caseData"]["sinrField"], dtype=float)
out.append("case field shape %s  finite %d" % (field.shape, int(np.isfinite(field).sum())))

b1 = pd.read_csv(B1, usecols=["ue_id", "lat", "lon", "height_m", "SINR_target_dB", "SelectedDiscretePower_dBm",
                              "FeasibleWithinActionSet", "AchievedSINR_dB"])
b1 = b1[b1["SINR_target_dB"] == 5].copy()
out.append("b1 rows %d  feasible %.3f  mean power %.2f" % (
    len(b1), b1["FeasibleWithinActionSet"].mean(), b1["SelectedDiscretePower_dBm"].mean()))
out.append("b1 power values %s" % sorted(b1["SelectedDiscretePower_dBm"].dropna().unique().tolist())[:12])
b2 = pd.read_csv(B2, usecols=["ue_id", "height_m", "SelectedMode"])
df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
latC, lonC = 35.6887, 139.7412
kx = 111320.0 * math.cos(math.radians(latC))
df["x"] = (df["lon"].values - lonC) * kx
df["y"] = (df["lat"].values - latC) * 111320.0
layers = np.sort(df["height_m"].unique())
per = {}
for h, g in df.groupby("height_m"):
    per[float(h)] = (cKDTree(np.c_[g["x"].values, g["y"].values]), g["FeasibleWithinActionSet"].values,
                     g["AchievedSINR_dB"].values)

xb = np.arange(229) * 10.0 - 1142.0
yb = np.arange(132) * 10.0 - 656.0
zb = 1.5 + 2.0 * np.arange(50)

cks = [c for c in sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
       if "Tokyo_B0_Rooftop_05dB" in os.path.basename(c)]
out.append("tokyo B0 checkpoints %d" % len(cks))

fv_all, sinr_all, feas_all, dist_all, alt_all = [], [], [], [], []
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
        tree, feas, ach = per[float(h)]
        d, j = tree.query((xb[ix[k]], yb[iy[k]]))
        fv_all.append(field[iz[k], ix[k], iy[k]])
        sinr_all.append(ach[j])
        feas_all.append(feas[j])
        dist_all.append(math.hypot(d, alt - h))
        alt_all.append(alt)

fv = np.array(fv_all); sn = np.array(sinr_all); fe = np.array(feas_all); ds = np.array(dist_all); al = np.array(alt_all)
ok = np.isfinite(fv) & np.isfinite(sn)
out.append("waypoints %d  field finite %.3f  field min/med %.2f/%.2f" % (len(fv), np.isfinite(fv).mean(), np.nanmin(fv), np.nanmedian(fv)))
out.append("mapping dist mean %.1f p95 %.1f" % (ds.mean(), np.percentile(ds, 95)))
out.append("corr(field, achieved SINR) %.3f" % np.corrcoef(fv[ok], sn[ok])[0, 1])
out.append("feasible share of mapped users %.3f" % fe.mean())
out.append("altitude bands: %s" % np.round(np.percentile(al, [0, 25, 50, 75, 100]), 1).tolist())
for lo, hi in ((0, 30), (30, 60), (60, 101)):
    g = (al >= lo) & (al < hi)
    if g.sum() > 10:
        out.append("  alt %d-%d n=%d feas=%.3f r=%.3f" % (lo, hi, int(g.sum()), fe[g].mean(),
                                                        np.corrcoef(fv[g & ok], sn[g & ok])[0, 1]))

print("\n".join(out[-40:]))
