#!/usr/bin/env python3
"""Find the index order that reproduces the deposited MinSINR_dB."""
import os
import glob
import itertools
import h5py
import numpy as np
import pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
CASES = os.path.join(DEP, r"KBS_Cases_v1.0.0\Dataset\KBS\Cases")
out = []

case = os.path.join(CASES, "Tokyo_B0_Rooftop_05dB.mat")
with h5py.File(case, "r") as f:
    field = np.array(f["caseData"]["sinrField"], float)
out.append("case field %s" % (field.shape,))

cks = [c for c in sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
       if "Tokyo_B0_Rooftop_05dB" in os.path.basename(c)]
bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[(bench["Threshold_dB"] == 5) & (bench["City"] == "Tokyo")]
bench["pair"] = bench["PairID"].astype(int)

sel = cks[:12]
rows = []
for fn in sel:
    base = os.path.basename(fn).replace(".mat", "")
    parts = base.split("__")
    pair = int(parts[2][1:])
    meth = parts[3]
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int)
    ref = bench[(bench["pair"] == pair) & (bench["Method"] == meth)]
    refmin = float(ref["MinSINR_dB"].iloc[0]) if len(ref) else np.nan
    rng = [(int(idx[i].min()), int(idx[i].max())) for i in range(3)]
    rows.append((base, rng, refmin, idx))
out.append("first route ranges %s" % rows[0][1])
out.append("bench MinSINR mean over Tokyo %.2f" % bench["MinSINR_dB"].mean())

best = {}
for perm in itertools.permutations(range(3)):
    errs = []
    for base, rng, refmin, idx in rows:
        a, b, c = idx[perm[0]] - 1, idx[perm[1]] - 1, idx[perm[2]] - 1
        if a.min() < 0 or a.max() >= field.shape[0] or b.max() >= field.shape[1] or c.max() >= field.shape[2]:
            errs.append(np.nan)
            continue
        v = field[a, b, c]
        errs.append(np.nanmin(v) - refmin)
    e = np.array(errs, float)
    best[perm] = (np.nanmean(np.abs(e)), np.isfinite(e).sum())
for perm, (err, n) in sorted(best.items(), key=lambda kv: kv[1][0]):
    out.append("perm %s  mean|min-ref| %.3f  valid %d/12" % (perm, err, n))

perm = min(best, key=lambda k: best[k][0])
out.append("BEST perm %s" % (perm,))
for base, rng, refmin, idx in rows[:6]:
    a, b, c = idx[perm[0]] - 1, idx[perm[1]] - 1, idx[perm[2]] - 1
    v = field[a, b, c]
    out.append("  %-40s min_field %7.2f  bench_min %6.2f  n=%d" % (base[:40], float(np.nanmin(v)), refmin, v.size))

print("\n".join(out[-40:]))
