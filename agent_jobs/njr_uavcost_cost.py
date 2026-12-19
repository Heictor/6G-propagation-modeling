#!/usr/bin/env python3
"""Price the 1,080 deposited routes against the B1 power and B2 beam tables."""
import os
import glob
import math
import h5py
import numpy as np
import pandas as pd
from scipy.spatial import cKDTree

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
B1ROOT = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly")
B2ROOT = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
OUT = os.path.join(WORK, "uavcost")
os.makedirs(OUT, exist_ok=True)

LIM = {
    "Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
    "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
    "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384)),
}
LAYER_CAP = 40.0

log = []


# ---------------------------------------------------------------- frame
xb = np.arange(63) * 10.0 - 310.803828
yb = np.arange(72) * 10.0 - 356.224
zb = 1.5 + 2.0 * np.arange(50)


def frame(city):
    (la0, la1), (lo0, lo1) = LIM[city]
    latC = 0.5 * (la0 + la1)
    lonC = 0.5 * (lo0 + lo1)
    kx = 111320.0 * math.cos(math.radians(latC))
    return latC, lonC, kx


# ---------------------------------------------------------------- routes
cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
if not cks:
    cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "*_05dB__*.mat"), recursive=True))
log.append("checkpoints: %d" % len(cks))

bench = None
for p in glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True):
    bench = pd.read_csv(p)
    break
if bench is None:
    raise SystemExit("benchmark csv not found")
bench = bench[bench["Threshold_dB"] == 5].copy()
log.append("benchmark rows @5dB: %d  methods=%s" % (len(bench), sorted(bench["Method"].unique().tolist())))

# ---------------------------------------------------------------- tables
tables = {}
for city in LIM:
    b1p = os.path.join(B1ROOT, city, "2000", "B1_MinimumPower_%s_2000.csv" % city)
    b2p = os.path.join(B2ROOT, city, "2000", "B2_Hybrid_SelectedMode_%s_2000.csv" % city)
    b1 = pd.read_csv(b1p, usecols=["ue_id", "lat", "lon", "height_m", "SINR_target_dB",
                                   "SelectedDiscretePower_dBm", "FeasibleWithinActionSet"])
    b1 = b1[b1["SINR_target_dB"] == 5].copy()
    b2 = pd.read_csv(b2p, usecols=["ue_id", "height_m", "SelectedMode", "hybrid_tx_beam_id", "hybrid_rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    latC, lonC, kx = frame(city)
    df["x"] = (df["lon"] - lonC) * kx
    df["y"] = (df["lat"] - latC) * 111320.0
    df["P"] = np.where(df["FeasibleWithinActionSet"].values == 1,
                       10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** (LAYER_CAP / 10.0))
    df["inf"] = (df["FeasibleWithinActionSet"].values != 1).astype(np.int8)
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = (cKDTree(np.c_[g["x"].values, g["y"].values]),
                         g["P"].values, g["inf"].values,
                         (g["SelectedMode"].astype(str).values == "DFT_Codebook"),
                         g["hybrid_tx_beam_id"].values, g["hybrid_rx_beam_id"].values)
    tables[city] = (layers, per)
    log.append("%s rows=%d layers=%d n=%s x[%.1f,%.1f] y[%.1f,%.1f] feas=%.3f" % (
        city, len(df), len(layers), list(np.round(layers, 1))[:5], df["x"].min(), df["x"].max(),
        df["y"].min(), df["y"].max(), 1.0 - df["inf"].mean()))

# ---------------------------------------------------------------- order check
def read_path(fn):
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], dtype=float)
    if p.shape[0] != 3 and p.shape[1] == 3:
        p = p.T
    return p

sample = cks[:12]
chk = []
for fn in sample:
    base = os.path.basename(fn).replace(".mat", "")
    parts = base.split("__")
    try:
        p = read_path(fn)
    except Exception as exc:  # noqa: BLE001
        log.append("read fail %s %s" % (base, exc))
        continue
    idx = np.round(p).astype(int)
    ok_yxz = (idx[0].min() >= 1 and idx[0].max() <= 72 and idx[1].min() >= 1 and idx[1].max() <= 63 and idx[2].min() >= 1 and idx[2].max() <= 50)
    ok_xyz = (idx[0].min() >= 1 and idx[0].max() <= 63 and idx[1].min() >= 1 and idx[1].max() <= 72 and idx[2].min() >= 1 and idx[2].max() <= 50)
    chk.append((base, ok_yxz, ok_xyz, p.shape, idx.min(axis=1).tolist(), idx.max(axis=1).tolist()))
for c in chk[:4]:
    log.append("ord %s shape=%s yxz=%s xyz=%s min=%s max=%s" % c)

# ---------------------------------------------------------------- cost
rows = []
mdist = []
for fn in cks:
    base = os.path.basename(fn).replace(".mat", "")
    parts = base.split("__")
    cfield = parts[0]
    method = parts[3] if len(parts) > 3 else "?"
    city = "SaoPaulo" if cfield.startswith("SaoPaulo") else ("Chicago" if cfield.startswith("Chicago") else "Tokyo")
    layers, per = tables[city]
    try:
        p = read_path(fn)
    except Exception:
        continue
    idx = np.round(p).astype(int)
    iy = np.clip(idx[0], 1, 72) - 1
    ix = np.clip(idx[1], 1, 63) - 1
    iz = np.clip(idx[2], 1, 50) - 1
    wx = xb[ix]
    wy = yb[iy]
    wz = zb[iz]
    n = len(wx)
    P = np.empty(n)
    inf = np.empty(n, dtype=np.int8)
    cb = np.empty(n, dtype=bool)
    txb = np.empty(n, dtype=float)
    rxb = np.empty(n, dtype=float)
    for k in range(n):
        h = layers[int(np.argmin(np.abs(layers - wz[k])))]
        tree, Pl, il, cbl, txl, rxl = per[float(h)]
        d, j = tree.query((wx[k], wy[k]))
        P[k] = Pl[j]
        inf[k] = il[j]
        cb[k] = cbl[j]
        txb[k] = txl[j]
        rxb[k] = rxl[j]
        mdist.append(math.hypot(math.hypot(d, 0.0), wz[k] - h))
    seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
    L = float(seg.sum())
    cp_trap = float(np.sum(0.5 * (P[:-1] + P[1:]) * seg))
    cp_left = float(np.sum(P[:-1] * seg))
    cp_right = float(np.sum(P[1:] * seg))
    sw = int(np.sum((txb[:-1] != txb[1:]) | (rxb[:-1] != rxb[1:])))
    rows.append(dict(case=cfield, city=city, method=method, pair=parts[2] if len(parts) > 2 else "",
                     n_wp=n, length=round(L, 3), cp_trap=cp_trap, cp_left=cp_left, cp_right=cp_right,
                     per_km=cp_trap / L * 1000.0 if L > 0 else np.nan,
                     mean_power_dBm=10 * np.log10(P.mean() / 1000.0) if P.mean() > 0 else np.nan,
                     peak_power_dBm=float(10 * np.log10(P.max() / 1000.0)),
                     switches=sw, sw_per_km=sw / L * 1000.0 if L > 0 else np.nan,
                     codebook=float(cb.mean()), infeas=float(inf.mean())))

res = pd.DataFrame(rows)
res.to_csv(os.path.join(OUT, "uavcost_per_route.csv"), index=False)
log.append("routes costed: %d  mapping dist mean=%.1f p95=%.1f" % (len(res), np.mean(mdist), np.percentile(mdist, 95)))

NAME = {"Dijkstra": "Dijkstra", "SWASTAR": "SW-A*", "WeightedSWASTAR": "Weighted",
        "PSOWaypoint": "PSO", "HardSINRAStar": "HardSINR", "GeometricAStar": "Geometric"}
log.append("method | per_km | per_route | infeas | n_wp | len_calc | len_csv | minSINR_csv")
for m, g in res.groupby("method"):
    b = bench[bench["Method"] == m]
    log.append("%-12s %8.3f %8.3f %7.3f %6.1f %8.1f %8.1f %6.2f  (n=%d)" % (
        NAME.get(m, m), g["per_km"].mean() / 1e6, g["cp_trap"].mean() / 1e6, g["infeas"].mean(),
        g["n_wp"].mean(), g["length"].mean(), b["Length_m"].mean() if len(b) else float("nan"),
        b["MinSINR_dB"].mean() if len(b) else float("nan"), len(g)))
log.append("left-sum per_km %.3f  right-sum per_km %.3f (Dijkstra)" % (
    res[res.method == "Dijkstra"]["cp_left"].mean() / res[res.method == "Dijkstra"]["length"].mean() * 1000 / 1e6,
    res[res.method == "Dijkstra"]["cp_right"].mean() / res[res.method == "Dijkstra"]["length"].mean() * 1000 / 1e6))

print("\n".join(log[-40:]))
