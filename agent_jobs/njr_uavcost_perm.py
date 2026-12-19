#!/usr/bin/env python3
"""Find the index order that reproduces the deposited MinSINR_dB. v3."""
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

allcks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
cks = []
for c in allcks:
    if "Tokyo_B0_Rooftop_05dB" in os.path.basename(c):
        cks.append(c)

bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[(bench["Threshold_dB"] == 5) & (bench["City"] == "Tokyo")].copy()
bench["pair"] = bench["PairID"].astype(int)
out.append("bench Tokyo rows %d mean MinSINR %.2f" % (len(bench), bench["MinSINR_dB"].mean()))

rows = []
for fn in cks[:12]:
    parts = os.path.basename(fn).replace(".mat", "").split("__")
    pair, meth = int(parts[2][1:]), parts[3]
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int)
    ref = bench[(bench["pair"] == pair) & (bench["Method"] == meth)]
    refmin = float(ref["MinSINR_dB"].iloc[0]) if len(ref) else float("nan")
    rows.append((os.path.basename(fn), idx, refmin))
idx0 = rows[0][1]
out.append("row ranges: r0 %d-%d  r1 %d-%d  r2 %d-%d" % (
    idx0[0].min(), idx0[0].max(), idx0[1].min(), idx0[1].max(), idx0[2].min(), idx0[2].max()))

scores = []
for perm in itertools.permutations(range(3)):
    errs = []
    nvalid = 0
    for name, idx, refmin in rows:
        a, b, c = idx[perm[0]] - 1, idx[perm[1]] - 1, idx[perm[2]] - 1
        bad = (a.min() < 0 or a.max() >= field.shape[0] or b.min() < 0 or b.max() >= field.shape[1]
               or c.min() < 0 or c.max() >= field.shape[2])
        if bad:
            continue
        v = field[a, b, c]
        if not np.isfinite(v).any():
            continue
        nvalid += 1
        errs.append(abs(float(np.nanmin(v)) - refmin))
    scores.append((perm, float(np.mean(errs)) if errs else 9e9, nvalid))
scores.sort(key=lambda s: s[1])
for perm, err, nv in scores:
    out.append("perm %s  mean|min-ref| %8.3f  valid %d/12" % (perm, err, nv))

perm = scores[0][0]
out.append("BEST perm %s" % (perm,))
for name, idx, refmin in rows[:5]:
    a, b, c = idx[perm[0]] - 1, idx[perm[1]] - 1, idx[perm[2]] - 1
    v = field[a, b, c]
    out.append("  %-40s min_field %7.2f bench_min %6.2f" % (name[:40], float(np.nanmin(v)), refmin))

print("\n".join(out[-30:]))
