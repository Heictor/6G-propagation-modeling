#!/usr/bin/env python3
"""Calibrate the lat/lon to grid offset and test the deposited length metric."""
import os
import glob
import zipfile
import numpy as np
import pandas as pd
import h5py
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_cal")
os.makedirs(TMP, exist_ok=True)
out = []

LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}

# ---------- Part A: length metric ----------
cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[(bench["Threshold_dB"] == 5) & (bench["City"] == "Chicago") & (bench["PairID"] == 1)]
ref = dict(zip(bench["Method"], zip(bench["Length_m"], bench["NodeCount"])))
out.append("bench Chicago P1: %s" % {k: (round(v[0], 1), int(v[1])) for k, v in ref.items()})

for fn in [c for c in cks if "Chicago_B0_Rooftop_05dB__T5__P0001" in os.path.basename(c)][:6]:
    meth = os.path.basename(fn).split("__")[3]
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    d = np.abs(np.diff(p, axis=1))
    vstep = int(((d[0] == 0) & (d[1] == 0) & (d[2] > 0)).sum())
    hstep = int(((d[2] == 0) & ((d[0] > 0) | (d[1] > 0))).sum())
    diag = int(((d[0] > 0) & (d[1] > 0)).sum())
    L2 = float(np.sqrt((d[0] * 10) ** 2 + (d[1] * 10) ** 2 + (d[2] * 2) ** 2).sum())
    L10 = float(np.sqrt((d[0] * 10) ** 2 + (d[1] * 10) ** 2 + (d[2] * 10) ** 2).sum())
    Lflat = float(np.sqrt((d[0] * 10) ** 2 + (d[1] * 10) ** 2).sum())
    out.append("  %-22s n=%3d benchL=%7.1f L(10,10,2)=%7.1f L(10,10,10)=%7.1f Lflat=%7.1f v=%d h=%d diag=%d" % (
        meth, p.shape[1], ref.get(meth, (np.nan,))[0], L2, L10, Lflat, vstep, hstep, diag))

# ---------- Part B: frame calibration ----------
with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in LIM:
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        cn = [n for n in names if ("%s_2000" % city) in n and n.endswith("2000.csv")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        with z.open(vn) as src, open(vp, "wb") as dst:
            dst.write(src.read())
        with z.open(cn) as fh:
            us = pd.read_csv(fh)
        m = loadmat(vp, squeeze_me=True)
        vol = m["volField"]
        xv = m["xVec"]
        yv = m["yVec"]
        (la0, la1), (lo0, lo1) = LIM[city]
        latC = 0.5 * (la0 + la1)
        lonC = 0.5 * (lo0 + lo1)
        kx = 111320.0 * np.cos(np.radians(latC))
        u = us[np.isclose(us["height_m"], 1.5)]
        x0 = (u["lon"].values - lonC) * kx
        y0 = (u["lat"].values - latC) * 111320.0
        s = u["sinr_dB"].values
        best = (-9, 0, 0)
        r0 = np.nan
        for dx in np.arange(-24, 24.1, 2.0):
            for dy in np.arange(-24, 24.1, 2.0):
                ix = np.round((x0 + dx - xv[0]) / 10.0).astype(int)
                iy = np.round((y0 + dy - yv[0]) / 10.0).astype(int)
                ok = (ix >= 0) & (ix < 63) & (iy >= 0) & (iy < 72)
                fv = vol[iy[ok], ix[ok], 0]
                if fv.std() == 0:
                    continue
                r = float(np.corrcoef(fv, s[ok])[0, 1])
                if dx == 0 and dy == 0:
                    r0 = r
                if r > best[0]:
                    best = (r, dx, dy)
        out.append("%s n=%d vol=%s r@0,0=%.3f  best r=%.3f at dx=%.0f dy=%.0f" % (city, len(u), vol.shape, r0, best[0], best[1], best[2]))

print("\n".join(out[-40:]))
