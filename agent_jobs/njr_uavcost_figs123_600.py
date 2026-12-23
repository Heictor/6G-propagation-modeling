#!/usr/bin/env python3
"""Per-route table (raw beam-pair switches) plus Fig 1-3."""
import os, glob, math, zipfile
import h5py, numpy as np, pandas as pd
from scipy.spatial import cKDTree
from scipy.io import loadmat
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
B1ROOT = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly")
B2ROOT = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
OUT = os.path.join(WORK, "uavcost")
FIG = os.path.join(OUT, "fig_600")
os.makedirs(FIG, exist_ok=True)
LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}
CITYLAB = {"Chicago": "Chicago", "SaoPaulo": "S\u00e3o Paulo", "Tokyo": "Tokyo"}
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
                              "FeasibleWithinActionSet"])
    b1 = b1[b1["SINR_target_dB"] == 5].copy()
    b2 = pd.read_csv(os.path.join(B2ROOT, city, "2000", "B2_Hybrid_SelectedMode_%s_2000.csv" % city),
                     usecols=["ue_id", "height_m", "SelectedMode", "tx_beam_id", "rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    (la0, la1), (lo0, lo1) = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    df["x"] = (df["lon"].values - lonC) * 111320.0 * math.cos(math.radians(latC))
    df["y"] = (df["lat"].values - latC) * 111320.0
    feas = df["FeasibleWithinActionSet"].values == 1
    df["P"] = np.where(feas, 10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** 4.0)
    df["inf"] = (~feas).astype(np.int8)
    df["cb"] = df["SelectedMode"].astype(str).values == "DFT_Codebook"
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = dict(tree=cKDTree(np.c_[g["x"].values, g["y"].values]), P=g["P"].values,
                             inf=g["inf"].values, cb=g["cb"].values,
                             tx=g["tx_beam_id"].values.astype(float), rx=g["rx_beam_id"].values.astype(float))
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
    wx = xv[np.clip(idx[0], 1, xv.size) - 1]; wy = yv[np.clip(idx[1], 1, yv.size) - 1]
    wz = zv[np.clip(idx[2], 1, zv.size) - 1]
    n = wx.size
    P = np.empty(n); inf = np.empty(n, np.int8); cb = np.empty(n, bool)
    tx = np.empty(n); rx = np.empty(n)
    for k in range(n):
        h = layers[int(np.argmin(np.abs(layers - wz[k])))]
        d = per[float(h)]
        _, j = d["tree"].query((wx[k], wy[k]))
        P[k], inf[k], cb[k], tx[k], rx[k] = d["P"][j], d["inf"][j], d["cb"][j], d["tx"][j], d["rx"][j]
    seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
    L = float(seg.sum())
    rows.append(dict(case=cfield, city=city, pair=pair, method=method, n_wp=n, length=round(L, 3),
                     cost=float(np.sum(0.5 * (P[:-1] + P[1:]) * seg)),
                     switches=int(np.sum((tx[:-1] != tx[1:]) | (rx[:-1] != rx[1:]))),
                     codebook=float(cb.mean()), infeas=float(inf.mean()),
                     alt=float(wz.mean()), minSINR=float(np.nan)))

res = pd.DataFrame(rows)
res["per_km"] = res["cost"] / res["length"] * 1000.0
res["sw_per_km"] = res["switches"] / res["length"] * 1000.0
bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int)
bench["case"] = bench["CaseID"].astype(str)
res["pair"] = res["pair"].astype(str).str.extract(r"(\d+)")[0].astype(int)
res = res.merge(bench[["case", "pair", "Method", "Length_m", "MinSINR_dB"]],
                left_on=["case", "pair", "method"], right_on=["case", "pair", "Method"], how="left")
res.to_csv(os.path.join(OUT, "uavcost_routes_final.csv"), index=False)
res.to_csv(os.path.join(FIG, "uavcost_routes_final.csv"), index=False)
out.append("routes %d matched %d length ratio %.4f" % (len(res), res["Length_m"].notna().sum(),
                                                       (res["length"] / res["Length_m"]).mean()))
long = res[res["Length_m"] >= 100].copy()
out.append("long %d" % len(long))

NAME = [("Dijkstra", "Dijkstra"), ("SWASTAR", "SW-A*"), ("WeightedSWASTAR", "Weighted SW-A*"),
        ("PSOWaypoint", "PSO waypoint"), ("HardSINRAStar", "Hard-SINR A*"), ("GeometricAStar", "Geometric A*")]
COL = {"Chicago": "#1f77b4", "SaoPaulo": "#d62728", "Tokyo": "#2ca02c"}

plt.rcParams.update({"font.size": 8, "axes.spines.top": False, "axes.spines.right": False})
fig, axs = plt.subplots(1, 3, figsize=(7.2, 2.5), sharey=True)
for ax, city in zip(axs, ["Chicago", "SaoPaulo", "Tokyo"]):
    vals = []; errs = []
    for mt, lab in NAME:
        g = res[(res["city"] == city) & (res["method"] == mt)]["per_km"].values / 1e6
        vals.append(g.mean()); errs.append(g.std(ddof=1) / math.sqrt(len(g)))
    ax.bar(np.arange(len(NAME)), vals, yerr=errs, capsize=2.5, color="#4c72b0", edgecolor="none")
    ax.set_xticks(np.arange(len(NAME)))
    ax.set_xticklabels([l for _, l in NAME], rotation=35, ha="right")
    ax.set_title(CITYLAB[city], fontsize=9)
    ax.grid(axis="y", lw=0.3, alpha=0.5)
axs[0].set_ylabel("Power-distance cost (10$^6$ mW km$^{-1}$)")
fig.tight_layout()
fig.savefig(os.path.join(FIG, "Fig1_power_by_method.png"), dpi=600)
print("SAVED", os.path.join(FIG, "Fig1_power_by_method.png"), os.path.getsize(os.path.join(FIG, "Fig1_power_by_method.png")))
plt.close(fig)

fig, ax = plt.subplots(figsize=(4.2, 3.2))
for city in ["Chicago", "SaoPaulo", "Tokyo"]:
    g = long[long["city"] == city]
    ax.scatter(g["codebook"], g["sw_per_km"], s=6, alpha=0.55, color=COL[city], label=CITYLAB[city], lw=0)
ax.set_xlabel("DFT codebook share")
ax.set_ylabel("Beam switches per km")
ax.legend(fontsize=7, frameon=False, markerscale=2)
ax.grid(lw=0.3, alpha=0.5)
fig.tight_layout()
fig.savefig(os.path.join(FIG, "Fig2_switches_vs_dft.png"), dpi=600)
print("SAVED", os.path.join(FIG, "Fig2_switches_vs_dft.png"), os.path.getsize(os.path.join(FIG, "Fig2_switches_vs_dft.png")))
plt.close(fig)

bands = np.arange(10, 101, 10)
def bandmean(g, col):
    mids = []
    for lo in bands[:-1]:
        s = g[(g["alt"] >= lo) & (g["alt"] < lo + 10)]
        if len(s):
            mids.append((lo + 5, s[col].mean(), len(s)))
    return np.array(mids)
fig, axs = plt.subplots(1, 2, figsize=(7.2, 2.6))
for ax, col, ylab in [(axs[0], "codebook", "DFT codebook share"), (axs[1], "sw_per_km", "Beam switches per km")]:
    m = bandmean(long, col)
    ax.plot(m[:, 0], m[:, 1], "-o", ms=3.5, lw=1.2, color="#333333")
    ax.set_xlabel("Route mean altitude (m)")
    ax.set_ylabel(ylab)
    ax.grid(lw=0.3, alpha=0.5)
fig.tight_layout()
fig.savefig(os.path.join(FIG, "Fig3_altitude.png"), dpi=600)
print("SAVED", os.path.join(FIG, "Fig3_altitude.png"), os.path.getsize(os.path.join(FIG, "Fig3_altitude.png")))
plt.close(fig)

out.append("FILES " + ",".join(sorted(os.listdir(FIG))))
s = "sw/km (long) "
for mt, lab in NAME:
    s += " %s %.2f" % (lab.split()[0][:4], long[long["method"] == mt]["sw_per_km"].mean())
out.append(s)
s = "codebook   "
for mt, lab in NAME:
    s += " %s %.3f" % (lab.split()[0][:4], long[long["method"] == mt]["codebook"].mean())
out.append(s)
m = bandmean(long, "sw_per_km")
out.append("sw/km by band: " + " ".join("%d:%.1f(n%d)" % (int(a), b, c) for a, b, c in m))
m = bandmean(long, "codebook")
out.append("cb by band:    " + " ".join("%d:%.2f" % (int(a), b) for a, b, c in m))
out.append("corr sw~alt %.2f  cb~alt %.2f  sw~cb %.2f" % (
    np.corrcoef(long["sw_per_km"], long["alt"])[0, 1], np.corrcoef(long["codebook"], long["alt"])[0, 1],
    np.corrcoef(long["sw_per_km"], long["codebook"])[0, 1]))
out.append("corr log-sw~alt %.2f" % np.corrcoef(np.log(long["sw_per_km"]), long["alt"])[0, 1])
print("\n".join(out[-26:]))
