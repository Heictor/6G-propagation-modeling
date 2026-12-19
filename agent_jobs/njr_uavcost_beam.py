#!/usr/bin/env python3
"""Compare beam-switch counting variants."""
import os
import glob
import math
import h5py
import numpy as np
import pandas as pd
from scipy.spatial import cKDTree

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
B2ROOT = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
out = []

LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279), 63, 72),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384), 229, 132)}
XB = {"Chicago": (63, 72), "Tokyo": (229, 132)}

for city in ("Chicago", "Tokyo"):
    b2 = pd.read_csv(os.path.join(B2ROOT, city, "2000", "B2_Hybrid_SelectedMode_%s_2000.csv" % city),
                     usecols=["ue_id", "lat", "lon", "height_m", "SelectedMode", "tx_beam_id", "rx_beam_id",
                              "hybrid_tx_beam_id", "hybrid_rx_beam_id", "B0_feasible_target_5dB"])
    out.append("%s rows %d  modes %s" % (city, len(b2), b2["SelectedMode"].value_counts().to_dict()))
    for c in ("tx_beam_id", "rx_beam_id", "hybrid_tx_beam_id", "hybrid_rx_beam_id"):
        out.append("   %-18s nan=%d distinct=%d sample=%s" % (c, int(b2[c].isna().sum()), b2[c].nunique(),
                                                              b2[c].dropna().unique()[:5].tolist()))
    (la0, la1), (lo0, lo1), nx, ny = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    b2["x"] = (b2["lon"].values - lonC) * 111320.0 * math.cos(math.radians(latC))
    b2["y"] = (b2["lat"].values - latC) * 111320.0
    layers = np.sort(b2["height_m"].unique())
    per = {}
    for h, g in b2.groupby("height_m"):
        per[float(h)] = (cKDTree(np.c_[g["x"].values, g["y"].values]), g["tx_beam_id"].values,
                         g["rx_beam_id"].values, g["hybrid_tx_beam_id"].values, g["hybrid_rx_beam_id"].values,
                         g["SelectedMode"].astype(str).values)
    xv = np.arange(nx) * 10.0
    yv = np.arange(ny) * 10.0
    zv = 1.5 + 2.0 * np.arange(50)
    cks = [c for c in sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
           if (city + "_B0_Rooftop_05dB") in os.path.basename(c) and "Dijkstra" in os.path.basename(c)]
    tot = {"a": 0, "b": 0, "c": 0}
    length = 0.0
    for fn in cks[:20]:
        with h5py.File(fn, "r") as f:
            p = np.array(f["payload"]["result"]["pathXYZ"], float)
        idx = np.round(p).astype(int)
        ix = np.clip(idx[0], 1, nx) - 1
        iy = np.clip(idx[1], 1, ny) - 1
        iz = np.clip(idx[2], 1, 50) - 1
        wx, wy, wz = xv[ix], yv[iy], zv[iz]
        tx = []; rx = []; htx = []; hrx = []; md = []
        for k in range(wx.size):
            h = layers[int(np.argmin(np.abs(layers - wz[k])))]
            tree, t_l, r_l, ht_l, hr_l, m_l = per[float(h)]
            d, j = tree.query((wx[k], wy[k]))
            tx.append(t_l[j]); rx.append(r_l[j]); htx.append(ht_l[j]); hrx.append(hr_l[j]); md.append(m_l[j])
        tx = np.array(tx); rx = np.array(rx); htx = np.array(htx); hrx = np.array(hrx); md = np.array(md)
        seg = np.sqrt(np.diff(wx) ** 2 + np.diff(wy) ** 2 + np.diff(wz) ** 2)
        length += seg.sum()
        tot["a"] += int(np.sum((htx[:-1] != htx[1:]) | (hrx[:-1] != hrx[1:])))
        tot["b"] += int(np.sum((tx[:-1] != tx[1:]) | (rx[:-1] != rx[1:])))
        tot["c"] += int(np.sum((md[:-1] != md[1:]) | (htx[:-1] != htx[1:]) | (hrx[:-1] != hrx[1:])))
    out.append("  %s sw/km  hybrid %.2f  b2pair %.2f  mode+beam %.2f  (routes %d, len %.0f m)" % (
        city, tot["a"] / length * 1000, tot["b"] / length * 1000, tot["c"] / length * 1000, min(20, len(cks)), length))

print("\n".join(out[-40:]))
