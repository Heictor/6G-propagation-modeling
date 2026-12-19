#!/usr/bin/env python3
"""Price the 1,080 deposited routes against the B1 power and B2 beam tables. v2: per-city axes."""
import os
import glob
import math
import zipfile
import h5py
import numpy as np
import pandas as pd
from scipy.spatial import cKDTree
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
B1ROOT = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly")
B2ROOT = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
OUT = os.path.join(WORK, "uavcost")
os.makedirs(TMP, exist_ok=True)
os.makedirs(OUT, exist_ok=True)

LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}
LAYER_CAP = 40.0
log = []

# ------------------------------------------------------------- axes per city
axes = {}
with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in LIM:
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        with z.open(vn) as src, open(vp, "wb") as dst:
            dst.write(src.read())
        m = loadmat(vp, squeeze_me=True)
        axes[city] = (np.asarray(m["xVec"], float).ravel(), np.asarray(m["yVec"], float).ravel(),
                      np.asarray(m["zRefined"], float).ravel())
        log.append("%s axes x=%d y=%d z=%d x[%.1f,%.1f] y[%.1f,%.1f] z[%.1f,%.1f]" % (
            city, axes[city][0].size, axes[city][1].size, axes[city][2].size,
            axes[city][0][0], axes[city][0][-1], axes[city][1][0], axes[city][1][-1],
            axes[city][2][0], axes[city][2][-1]))

# ------------------------------------------------------------- tables
tables = {}
for city in LIM:
    b1p = os.path.join(B1ROOT, city, "2000", "B1_MinimumPower_%s_2000.csv" % city)
    b2p = os.path.join(B2ROOT, city, "2000", "B2_Hybrid_SelectedMode_%s_2000.csv" % city)
    b1 = pd.read_csv(b1p, usecols=["ue_id", "lat", "lon", "height_m", "SINR_target_dB",
                                   "SelectedDiscretePower_dBm", "FeasibleWithinActionSet"])
    b1 = b1[b1["SINR_target_dB"] == 5].copy()
    b2 = pd.read_csv(b2p, usecols=["ue_id", "height_m", "SelectedMode", "hybrid_tx_beam_id", "hybrid_rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    (la0, la1), (lo0, lo1) = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    kx = 111320.0 * math.cos(math.radians(latC))
    df["x"] = (df["lon"].values - lonC) * kx
    df["y"] = (df["lat"].values - latC) * 111320.0
    df["P"] = np.where(df["FeasibleWithinActionSet"].values == 1,
                       10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** (LAYER_CAP / 10.0))
    df["inf"] = (df["FeasibleWithinActionSet"].values != 1).astype(np.int8)
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = (cKDTree(np.c_[g["x"].values, g["y"].values]), g["P"].values, g["inf"].values,
                         (g["SelectedMode"].astype(str).values == "DFT_Codebook"),
                         g["hybrid_tx_beam_id"].values.astype(float), g["hybrid_rx_beam_id"].values.astype(float))
    tables[city] = (layers, per)
    log.append("%s rows=%d layers=%d feas=%.3f" % (city, len(df), len(layers), 1.0 - df["inf"].mean()))

# ------------------------------------------------------------- routes
cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int)


def read_path(fn):
    with h5py.File(fn, "r") as f:
        return np.array(f["payload"]["result"]["pathXYZ"], dtype=float)


rows, mdist = [], []
for fn in cks:
    base = os.path.basename(fn).replace(".mat", "")
    parts = base.split("__")
    cfield, pair, method = parts[0], parts[2], parts[3]
    city = "SaoPaulo" if cfield.startswith("SaoPaulo") else ("Chicago" if cfield.startswith("Chicago") else "Tokyo")
    xv, yv, zv = axes[city]
    layers, per = tables[city]
    try:
        p = read_path(fn)
    except Exception:
        continue
    idx = np.round(p).astype(int)
    iy = np.clip(idx[0], 1, yv.size) - 1
    ix = np.clip(idx[1], 1, xv.size) - 1
    iz = np.clip(idx[2], 1, zv.size) - 1
    wx, wy, wz = xv[ix], yv[iy], zv[iz]
    n = wx.size
    P = np.empty(n); inf = np.empty(n, np.int8); cb = np.empty(n, bool)
    txb = np.empty(n); rxb = np.empty(n)
    for k in range(n):
        h = layers[int(np.argmin(np.abs(layers - wz[k])))]
        tree, Pl, il, cbl, txl, rxl = per[float(h)]
        d, j = tree.query((wx[k], wy[k]))
        P[k], inf[k], cb[k] = Pl[j], il[j], cbl[j]
        txb[k], rxb[k] = txl[j], rxl[j]
        mdist.append(math.hypot(d, wz[k] - h))
    seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
    L = float(seg.sum())
    rows.append(dict(case=cfield, city=city, pair=pair, method=method, n_wp=n, length=round(L, 3),
                     cp=float(np.sum(0.5 * (P[:-1] + P[1:]) * seg)),
                     per_km=float(np.sum(0.5 * (P[:-1] + P[1:]) * seg)) / L * 1000.0 if L > 0 else np.nan,
                     mean_power_dBm=float(10 * np.log10(P.mean() / 1000.0)),
                     peak_power_dBm=float(10 * np.log10(P.max() / 1000.0)),
                     switches=int(np.sum((txb[:-1] != txb[1:]) | (rxb[:-1] != rxb[1:]))),
                     sw_per_km=int(np.sum((txb[:-1] != txb[1:]) | (rxb[:-1] != rxb[1:])))/L*1000.0 if L > 0 else np.nan,
                     codebook=float(cb.mean()), infeas=float(inf.mean())))

res = pd.DataFrame(rows)
res.to_csv(os.path.join(OUT, "uavcost_per_route.csv"), index=False)
m = res.merge(bench[["City", "pair", "Method", "Length_m", "NodeCount", "MinSINR_dB"]],
              left_on=["city", "pair", "method"], right_on=["City", "pair", "Method"], how="left")
m.to_csv(os.path.join(OUT, "uavcost_per_route_bench.csv"), index=False)
log.append("routes=%d  matched=%d  mapping mean=%.1f p95=%.1f  corr(L)=%.5f" % (
    len(res), m["Length_m"].notna().sum(), np.mean(mdist), np.percentile(mdist, 95),
    np.corrcoef(m["length"].fillna(0), m["Length_m"].fillna(0))[0, 1]))
log.append("method | per_km | per_route | infeas | len_calc | len_csv | minSINR")
NAME = {"Dijkstra": "Dijkstra", "SWASTAR": "SW-A*", "WeightedSWASTAR": "Weighted",
        "PSOWaypoint": "PSO", "HardSINRAStar": "HardSINR", "GeometricAStar": "Geometric"}
for mt, g in res.groupby("method"):
    b = bench[bench["Method"] == mt]
    log.append("%-11s %7.3f %7.3f %7.3f %8.1f %8.1f %6.2f" % (
        NAME.get(mt, mt), g["per_km"].mean() / 1e6, g["cp"].mean() / 1e6, g["infeas"].mean(),
        g["length"].mean(), b["Length_m"].mean(), b["MinSINR_dB"].mean()))
log.append("TARGET  Dijkstra 3.478 1.900 0.101 679.0 | HardSINR 3.619 1.576 0.122 622.0 | Geometric 3.643 1.331 0.147 603.9 | PSO 3.521 3.942 0.045 1408.9 | Weighted 3.488 1.909 0.100 677.7")

print("\n".join(log[-30:]))
