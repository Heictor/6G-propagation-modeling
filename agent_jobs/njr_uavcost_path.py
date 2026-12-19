#!/usr/bin/env python3
"""Diagnose the checkpoint path arrays against the deposited Length_m."""
import os
import glob
import numpy as np
import h5py
import pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
out = []

pick = [c for c in cks if "Chicago_B0_Rooftop_05dB__T5__P0001" in os.path.basename(c)]
bench = None
for p in glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True):
    bench = pd.read_csv(p)
    break
bench = bench[(bench["Threshold_dB"] == 5) & (bench["City"] == "Chicago") & (bench["PairID"] == "P0001")]
out.append("bench: %s" % bench[["Method", "Length_m", "NodeCount", "MinSINR_dB"]].to_dict("records"))


def seglen(p, sp=(10.0, 10.0, 2.0)):
    q = np.asarray(p, float)
    if q.shape[0] != 3 and q.shape[1] == 3:
        q = q.T
    d = np.diff(q, axis=1) * np.array(sp).reshape(3, 1)
    s = np.sqrt((d ** 2).sum(axis=0))
    return float(s.sum()), int((s < 1e-9).sum()), q.shape[1]


for fn in pick[:6]:
    out.append("== %s" % os.path.basename(fn))
    with h5py.File(fn, "r") as f:
        names = []
        f.visititems(lambda n, o: names.append((n, o.shape)) if isinstance(o, h5py.Dataset) else None)
        for n, sh in names:
            if "path" in n.lower() or "xyz" in n.lower():
                a = np.array(f[n])
                L, dup, npt = seglen(a)
                out.append("   %-34s %-12s L=%.1f dup=%d n=%d min=%s max=%s" % (
                    n, sh, L, dup, npt, np.round(a.min(axis=1), 1).tolist(), np.round(a.max(axis=1), 1).tolist()))

print("\n".join(out[-40:]))
