#!/usr/bin/env python3
"""Mapping variant test: nearest-layer 2D vs 3D nearest over all drops."""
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
OUT = os.path.join(WORK, "uavcost")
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
                     usecols=["ue_id", "height_m", "SelectedMode", "tx_beam_id", "rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    (la0, la1), (lo0, lo1) = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    df["x"] = (df["lon"].values - lonC) * 111320.0 * math.cos(math.radians(latC))
    df["y"] = (df["lat"].values - latC) * 111320.0
    feas = df["FeasibleWithinActionSet"].values == 1
    df["P"] = np.where(feas, 10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** (40.0 / 10.0))
    df["Pc"] = np.minimum(np.where(np.isfinite(df["ContinuousRequiredPower_dBm"].values),
                                   10.0 ** (df["ContinuousRequiredPower_dBm"].values / 10.0), 10.0 ** 4.0), 10.0 ** 4.0)
    df["inf"] = (~feas).astype(np.int8)
    df["cb"] = df["SelectedMode"].astype(str).values == "DFT_Codebook"
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = dict(tree=cKDTree(np.c_[g["x"].values, g["y"].values]),
                             P=g["P"].values, Pc=g["Pc"].values, inf=g["inf"].values, cb=g["cb"].values,
                             tx=g["tx_beam_id"].values.astype(float), rx=g["rx_beam_id"].values.astype(float))
    A = {k: df[k].values for k in ["P", "Pc", "inf", "cb"]}
    A["tx"] = df["tx_beam_id"].values.astype(float); A["rx"] = df["rx_beam_id"].values.astype(float)
    t3 = cKDTree(np.c_[df["x"].values, df["y"].values, df["height_m"].values])
    tables[city] = (layers, per, t3, A)

cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
rows = []
for fn in cks:
    parts = os.path.basename(fn).replace(".mat", "").split("__")
    cfield, method = parts[0], parts[3]
    city = "SaoPaulo" if cfield.startswith("SaoPaulo") else ("Chicago" if cfield.startswith("Chicago") else "Tokyo")
    xv, yv, zv = axes[city]
    layers, per, t3, A = tables[city]
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int)
    wx = xv[np.clip(idx[0], 1, xv.size) - 1]; wy = yv[np.clip(idx[1], 1, yv.size) - 1]
    wz = zv[np.clip(idx[2], 1, zv.size) - 1]
    n = wx.size
    seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
    L = float(seg.sum())
    r = dict(case=cfield, city=city, method=method, length=L)
    for tag in ["A", "B"]:
        P = np.empty(n); Pc = np.empty(n); inf = np.empty(n, np.int8); cb = np.empty(n, bool)
        tx = np.empty(n); rx = np.empty(n); md = np.empty(n)
        if tag == "A":
            for k in range(n):
                h = layers[int(np.argmin(np.abs(layers - wz[k])))]
                d = per[float(h)]
                dist, j = d["tree"].query((wx[k], wy[k]))
                md[k] = dist
                P[k], Pc[k], inf[k], cb[k], tx[k], rx[k] = d["P"][j], d["Pc"][j], d["inf"][j], d["cb"][j], d["tx"][j], d["rx"][j]
        else:
            dist, jj = t3.query(np.c_[wx, wy, wz])
            md[:] = dist
            P, Pc, inf, cb, tx, rx = A["P"][jj], A["Pc"][jj], A["inf"][jj], A["cb"][jj], A["tx"][jj], A["rx"][jj]
        both = (inf[:-1] == 0) & (inf[1:] == 0)
        r["md" + tag] = md.mean(); r["md95" + tag] = float(np.percentile(md, 95))
        r["trap" + tag] = float(np.sum(0.5 * (P[:-1] + P[1:]) * seg))
        r["feas" + tag] = float(np.sum(0.5 * (P[:-1] + P[1:]) * seg * both))
        r["cont" + tag] = float(np.sum(0.5 * (Pc[:-1] + Pc[1:]) * seg))
        r["inf" + tag] = float(inf.mean()); r["cb" + tag] = float(cb.mean())
        r["sw" + tag] = int(np.sum((tx[:-1] != tx[1:]) | (rx[:-1] != rx[1:])))
    r["perkmA"] = r["trapA"] / L * 1000.0; r["perkmB"] = r["trapB"] / L * 1000.0
    r["swkmA"] = r["swA"] / L * 1000.0; r["swkmB"] = r["swB"] / L * 1000.0
    rows.append(r)

res = pd.DataFrame(rows)
res.to_csv(os.path.join(OUT, "uavcost_map3d.csv"), index=False)
long = res[res["length"] >= 100]
NAME = [("Dijkstra", "Dijk"), ("SWASTAR", "SWA"), ("WeightedSWASTAR", "Wgt"), ("PSOWaypoint", "PSO"),
        ("HardSINRAStar", "Hard"), ("GeometricAStar", "Geo")]
for tag in ["A", "B"]:
    out.append("MAP %s  dist mean %.1f  p95 %.1f   (paper 11.3 / 27.2)" % (
        "layer2D" if tag == "A" else "3D-all", res["md" + tag].mean(), res["md95" + tag].mean()))
    for lab, key, sc in [("per_km", "perkm", 1e6), ("trap", "trap", 1e6), ("feas", "feas", 1e6),
                         ("cont", "cont", 1e6), ("infeas", "inf", 1.0), ("cb", "cb", 1.0), ("sw/km", "swkm", 1.0)]:
        s = "  %-7s" % lab
        for mt, nm in NAME:
            s += " %s %.3f" % (nm, res[res["method"] == mt][key + tag].mean() * sc)
        out.append(s)
    s = "  %-7s" % "bycase"
    for cs in ["ChicagoB0", "ChicagoB2", "SaoPauloB0", "SaoPauloB2", "TokyoB0", "TokyoB2"]:
        cl = long["case"].map(lambda c: c.split("_")[0] + ("B2" if "B2" in c.split("_")[1] else "B0"))
        s += " %s %.2f" % (cs[:6], long[cl == cs]["swkm" + tag].mean())
    out.append(s)
out.append("TARGET per_km 3.478/3.478/3.488/3.521/3.619/3.643  trap 1.900/1.900/1.909/3.942/1.576/1.331")
out.append("TARGET infeas .101/.101/.100/.045/.122/.147  cb .350/.350/.349/.367/.286/.266")
out.append("TARGET sw/km 21.14/21.14/20.51/16.74/19.58/20.57  bycase 23.45/23.64/17.92/18.58/17.74/17.13")
print("\n".join(out[-40:]))
