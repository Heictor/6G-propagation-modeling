#!/usr/bin/env python3
"""Cost v4: integral variants plus Tables 1-3."""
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

LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}
CAP = 40.0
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
                     usecols=["ue_id", "height_m", "SelectedMode", "hybrid_tx_beam_id", "hybrid_rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    (la0, la1), (lo0, lo1) = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    df["x"] = (df["lon"].values - lonC) * 111320.0 * math.cos(math.radians(latC))
    df["y"] = (df["lat"].values - latC) * 111320.0
    feas = df["FeasibleWithinActionSet"].values == 1
    df["P"] = np.where(feas, 10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** (CAP / 10.0))
    df["Pc"] = np.minimum(np.where(np.isfinite(df["ContinuousRequiredPower_dBm"].values),
                                   10.0 ** (df["ContinuousRequiredPower_dBm"].values / 10.0), 10.0 ** (CAP / 10.0)),
                          10.0 ** (CAP / 10.0))
    df["inf"] = (~feas).astype(np.int8)
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = (cKDTree(np.c_[g["x"].values, g["y"].values]), g["P"].values, g["Pc"].values,
                         g["inf"].values, (g["SelectedMode"].astype(str).values == "DFT_Codebook"),
                         g["hybrid_tx_beam_id"].values.astype(float), g["hybrid_rx_beam_id"].values.astype(float))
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
    P = np.empty(n); Pc = np.empty(n); inf = np.empty(n, np.int8); cb = np.empty(n, bool)
    txb = np.empty(n); rxb = np.empty(n)
    for k in range(n):
        h = layers[int(np.argmin(np.abs(layers - wz[k])))]
        tree, Pl, Pcl, il, cbl, txl, rxl = per[float(h)]
        d, j = tree.query((wx[k], wy[k]))
        P[k], Pc[k], inf[k], cb[k] = Pl[j], Pcl[j], il[j], cbl[j]
        txb[k], rxb[k] = txl[j], rxl[j]
    seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
    L = float(seg.sum())
    both = (inf[:-1] == 0) & (inf[1:] == 0)
    rows.append(dict(case=cfield, city=city, pair=pair, method=method, n_wp=n, length=round(L, 3),
                     cp_trap=float(np.sum(0.5 * (P[:-1] + P[1:]) * seg)),
                     cp_left=float(np.sum(P[:-1] * seg)),
                     cp_right=float(np.sum(P[1:] * seg)),
                     cp_feas=float(np.sum(0.5 * (P[:-1] + P[1:]) * seg * both)),
                     cp_cont=float(np.sum(0.5 * (Pc[:-1] + Pc[1:]) * seg)),
                     len_feas=float(seg[both].sum()),
                     switches=int(np.sum((txb[:-1] != txb[1:]) | (rxb[:-1] != rxb[1:]))),
                     codebook=float(cb.mean()), infeas=float(inf.mean()),
                     mean_power_dBm=float(10 * np.log10(P.mean() / 1000.0))))

res = pd.DataFrame(rows)
res["per_km"] = res["cp_trap"] / res["length"] * 1000.0
res["sw_per_km"] = res["switches"] / res["length"] * 1000.0
res.to_csv(os.path.join(OUT, "uavcost_per_route.csv"), index=False)

bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int)
bench["case"] = bench["CaseID"].astype(str)
res["pair"] = res["pair"].astype(str).str.extract(r"(\d+)")[0].astype(int)
m = res.merge(bench[["case", "pair", "Method", "Length_m", "MinSINR_dB"]],
              left_on=["case", "pair", "method"], right_on=["case", "pair", "Method"], how="left")
m.to_csv(os.path.join(OUT, "uavcost_per_route_bench.csv"), index=False)

NAME = {"Dijkstra": "Dijkstra", "SWASTAR": "SW-A*", "WeightedSWASTAR": "Weighted",
        "PSOWaypoint": "PSO", "HardSINRAStar": "HardSINR", "GeometricAStar": "Geometric"}
out.append("matched %d/%d  length ratio %.4f" % (m["Length_m"].notna().sum(), len(m), (m["length"] / m["Length_m"]).mean()))
out.append("VARIANT means (x1e6)  method      trap    left   right   feas   cont   per_km  infeas")
for mt in ["Dijkstra", "SWASTAR", "WeightedSWASTAR", "PSOWaypoint", "HardSINRAStar", "GeometricAStar"]:
    g = m[m["method"] == mt]
    out.append("  %-11s %7.3f %7.3f %7.3f %7.3f %7.3f %7.3f %7.3f" % (
        NAME[mt], g["cp_trap"].mean() / 1e6, g["cp_left"].mean() / 1e6, g["cp_right"].mean() / 1e6,
        g["cp_feas"].mean() / 1e6, g["cp_cont"].mean() / 1e6, g["per_km"].mean() / 1e6, g["infeas"].mean()))
out.append("  TARGET trap 1.900/1.576/1.331/3.942/1.909  per_km 3.478/3.619/3.643/3.521/3.488  infeas .101/.122/.147/.045/.100")
long = m[m["Length_m"] >= 100]
out.append("TABLE2 (n=%d) method    sw/km  sw/route  codebook  infeas" % len(long))
for mt in ["GeometricAStar", "HardSINRAStar", "Dijkstra", "WeightedSWASTAR", "PSOWaypoint", "SWASTAR"]:
    g = long[long["method"] == mt]
    out.append("  %-11s %7.2f %8.2f %8.3f %8.3f" % (NAME[mt], g["sw_per_km"].mean(), g["switches"].mean(),
                                                 g["codebook"].mean(), g["infeas"].mean()))
out.append("  TARGET Geometric 20.57/15.85/.266 | HardSINR 19.58/15.30/.286 | Dijkstra 21.14/18.07/.350 | Weighted 20.51/17.46/.349 | PSO 16.74/21.66/.367")
out.append("TABLE3 (>=100 m)")
for cs, g in long.groupby("case"):
    out.append("  %-26s %6.3f %6.2f %8.3f %7.2f %7.1f %7.3f" % (cs, g["per_km"].mean() / 1e6, g["sw_per_km"].mean(),
                                                             g["codebook"].mean(), g["MinSINR_dB"].mean(),
                                                             g["Length_m"].mean(), g["infeas"].mean()))
out.append("  TARGET Chicago_B0 3.174/23.45/.484 | Chicago_B2 3.216/23.64/.477 | SaoPaulo_B0 4.549/17.92/.317 | SaoPaulo_B2 4.674/18.58/.320 | Tokyo_B0 2.699/17.74/.194 | Tokyo_B2 2.724/17.13/.185")
print("\n".join(out[-40:]))
