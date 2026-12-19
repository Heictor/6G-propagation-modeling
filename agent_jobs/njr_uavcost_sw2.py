#!/usr/bin/env python3
"""Switch-rate definition test on all 1080 routes, pooled by method and case."""
import os, glob, math, zipfile
import h5py, numpy as np, pandas as pd
from scipy.spatial import cKDTree
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
B1ROOT = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly")
B2ROOT = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}
out = []

axes = {}
with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in LIM:
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        if not os.path.exists(vp):
            with z.open(vn) as src, open(vp, "wb") as dst:
                dst.write(src.read())
        m = loadmat(vp, squeeze_me=True)
        axes[city] = (np.asarray(m["xVec"], float).ravel(), np.asarray(m["yVec"], float).ravel(),
                      np.asarray(m["zRefined"], float).ravel())

tables = {}
for city in LIM:
    b1 = pd.read_csv(os.path.join(B1ROOT, city, "2000", "B1_MinimumPower_%s_2000.csv" % city),
                     usecols=["ue_id", "lat", "lon", "height_m", "SINR_target_dB", "SelectedDiscretePower_dBm",
                              "ContinuousRequiredPower_dBm", "FeasibleWithinActionSet"])
    b1 = b1[b1["SINR_target_dB"] == 5].copy()
    b2 = pd.read_csv(os.path.join(B2ROOT, city, "2000", "B2_Hybrid_SelectedMode_%s_2000.csv" % city),
                     usecols=["ue_id", "height_m", "SelectedMode", "hybrid_tx_beam_id", "hybrid_rx_beam_id",
                              "tx_beam_id", "rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    (la0, la1), (lo0, lo1) = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    df["x"] = (df["lon"].values - lonC) * 111320.0 * math.cos(math.radians(latC))
    df["y"] = (df["lat"].values - latC) * 111320.0
    feas = df["FeasibleWithinActionSet"].values == 1
    df["P"] = np.where(feas, 10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** (40.0 / 10.0))
    df["inf"] = (~feas).astype(np.int8)
    df["cb"] = df["SelectedMode"].astype(str).values == "DFT_Codebook"
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = dict(tree=cKDTree(np.c_[g["x"].values, g["y"].values]),
                             htx=g["hybrid_tx_beam_id"].values.astype(float),
                             hrx=g["hybrid_rx_beam_id"].values.astype(float),
                             tx=g["tx_beam_id"].values.astype(float),
                             rx=g["rx_beam_id"].values.astype(float),
                             cb=g["cb"].values, inf=g["inf"].values)
    tables[city] = (layers, per)

cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
rows = []
for fn in cks:
    parts = os.path.basename(fn).replace(".mat", "").split("__")
    cfield, pair, method = parts[0], parts[2], parts[3]
    city = "SaoPaulo" if cfield.startswith("SaoPaulo") else ("Chicago" if cfield.startswith("Chicago") else "Tokyo")
    xv, yv, zv = axes[city]
    layers, per = tables[city]
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int)
    ix = np.clip(idx[0], 1, xv.size) - 1
    iy = np.clip(idx[1], 1, yv.size) - 1
    iz = np.clip(idx[2], 1, zv.size) - 1
    wx, wy, wz = xv[ix], yv[iy], zv[iz]
    n = wx.size
    htx = np.empty(n); hrx = np.empty(n); tx = np.empty(n); rx = np.empty(n)
    cb = np.empty(n, bool); inf = np.empty(n, np.int8); md = np.empty(n)
    for k in range(n):
        h = layers[int(np.argmin(np.abs(layers - wz[k])))]
        d = per[float(h)]
        dist, j = d["tree"].query((wx[k], wy[k]))
        md[k] = dist
        htx[k], hrx[k], tx[k], rx[k] = d["htx"][j], d["hrx"][j], d["tx"][j], d["rx"][j]
        cb[k], inf[k] = d["cb"][j], d["inf"][j]
    seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
    L = float(seg.sum())
    defs = {
        "hybrid": (htx[:-1] != htx[1:]) | (hrx[:-1] != hrx[1:]),
        "rawpair": (tx[:-1] != tx[1:]) | (rx[:-1] != rx[1:]),
        "hyb+mode": (htx[:-1] != htx[1:]) | (hrx[:-1] != hrx[1:]) | (cb[:-1] != cb[1:]),
        "raw+mode": (tx[:-1] != tx[1:]) | (rx[:-1] != rx[1:]) | (cb[:-1] != cb[1:]),
    }
    r = dict(case=cfield, city=city, method=method, length=L, mapd=float(md.mean()))
    for kname, v in defs.items():
        r["sw_" + kname] = int(v.sum())
    rows.append(r)

res = pd.DataFrame(rows)
long = res[res["length"] >= 100].copy()
out.append("routes %d  long %d  mapdist mean %.1f m" % (len(res), len(long), res["mapd"].mean()))
NAME = [("Dijkstra", "Dijk"), ("SWASTAR", "SWA"), ("WeightedSWASTAR", "Wgt"), ("PSOWaypoint", "PSO"),
        ("HardSINRAStar", "Hard"), ("GeometricAStar", "Geo")]
TGT = {"Dijkstra": 21.14, "SWASTAR": 21.14, "WeightedSWASTAR": 20.51, "PSOWaypoint": 16.74,
       "HardSINRAStar": 19.58, "GeometricAStar": 20.57}
CASE_TGT = {"ChicagoB0": 23.45, "ChicagoB2": 23.64, "SaoPauloB0": 17.92,
            "SaoPauloB2": 18.58, "TokyoB0": 17.74, "TokyoB2": 17.13}
def clab(cs):
    return cs.split("_")[0] + ("B2" if "B2" in cs.split("_")[1] else "B0")
long["clab"] = long["case"].map(clab)
out.append("cases found: " + ",".join(sorted(long["clab"].unique())))
for kname in ["hybrid", "rawpair", "hyb+mode", "raw+mode"]:
    long["km"] = long["sw_" + kname] / long["length"] * 1000.0
    s = "%-9s" % kname
    for mt, lab in NAME:
        s += " %s %.2f" % (lab, long[long["method"] == mt]["km"].mean())
    out.append(s)
    s = "%-9s" % ""
    for cs in CASE_TGT:
        s += " %s %.2f" % (cs[:6], long[long["clab"] == cs]["km"].mean())
    out.append(s)
s = "%-9s" % "TARGET"
for mt, lab in NAME:
    s += " %s %.2f" % (lab, TGT[mt])
out.append(s)
s = "%-9s" % ""
for cs, v in CASE_TGT.items():
    s += " %s %.2f" % (cs[:6], v)
out.append(s)
out.append("TARGET sw/route Dijk 18.07 Hard 15.30 Geo 15.85 PSO 21.66")
for kname in ["hybrid", "rawpair", "hyb+mode", "raw+mode"]:
    s = "%-9s" % kname
    for mt, lab in [("Dijkstra", "Dijk"), ("HardSINRAStar", "Hard"), ("GeometricAStar", "Geo"), ("PSOWaypoint", "PSO")]:
        s += " %s %.2f" % (lab, long[long["method"] == mt]["sw_" + kname].mean())
    out.append(s)
print("\n".join(out[-38:]))
