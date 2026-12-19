#!/usr/bin/env python3
"""Test axis orientation and offset for the user-to-grid frame."""
import os
import zipfile
import numpy as np
import pandas as pd
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
os.makedirs(TMP, exist_ok=True)
out = []

LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}

with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in LIM:
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        cn = [n for n in names if ("%s_2000" % city) in n and n.endswith("2000.csv")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        if not os.path.exists(vp):
            with z.open(vn) as src, open(vp, "wb") as dst:
                dst.write(src.read())
        with z.open(cn) as fh:
            us = pd.read_csv(fh)
        m = loadmat(vp, squeeze_me=True)
        vol = np.asarray(m["volField"], float)
        xv = np.asarray(m["xVec"], float).ravel()
        yv = np.asarray(m["yVec"], float).ravel()
        ny, nx, nz = vol.shape
        (la0, la1), (lo0, lo1) = LIM[city]
        latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
        kx = 111320.0 * np.cos(np.radians(latC))
        u = us[np.isclose(us["height_m"], 1.5)]
        x0 = (u["lon"].values - lonC) * kx
        y0 = (u["lat"].values - latC) * 111320.0
        s = u["sinr_dB"].values
        res = []
        for sx in (1, -1):
            for sy in (1, -1):
                for dx in (0.0, 5.0, -5.0, 10.0, -10.0):
                    for dy in (0.0, 5.0, -5.0, 10.0, -10.0):
                        ix = np.round((sx * x0 + dx - xv[0]) / 10.0).astype(int)
                        iy = np.round((sy * y0 + dy - yv[0]) / 10.0).astype(int)
                        ok = (ix >= 0) & (ix < nx) & (iy >= 0) & (iy < ny)
                        fv = vol[iy[ok], ix[ok], 0]
                        g = np.isfinite(fv) & np.isfinite(s[ok])
                        if g.sum() < 200 or fv[g].std() == 0:
                            continue
                        r = float(np.corrcoef(fv[g], s[ok][g])[0, 1])
                        res.append((r, sx, sy, dx, dy, int(g.sum())))
        res.sort(reverse=True)
        out.append("%s shape=%s n=%d" % (city, vol.shape, len(u)))
        for r, sx, sy, dx, dy, n in res[:3]:
            out.append("   r=%.4f sx=%+d sy=%+d dx=%+.0f dy=%+.0f n=%d" % (r, sx, sy, dx, dy, n))
        r0 = [x for x in res if x[1] == 1 and x[2] == 1 and x[3] == 0 and x[4] == 0]
        out.append("   baseline(+,+,0,0) r=%s" % ("%.4f" % r0[0][0] if r0 else "n/a"))

print("\n".join(out[-40:]))
