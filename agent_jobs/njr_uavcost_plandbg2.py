#!/usr/bin/env python3
"""Which deposited method gives dense, feasible reference routes for the planner?"""
import os, glob
import h5py, numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
out = []
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
out.append("bench cols: " + ",".join(bench.columns))
g = bench.groupby("Method").agg(n=("Success", "size"), succ=("Success", "sum"), L=("Length_m", "mean"),
                                nodes=("NodeCount", "mean"))
out.append(g.to_string())

fields = {}
for fn in glob.glob(os.path.join(CASES, "*_05dB.mat")):
    nm = os.path.basename(fn).replace(".mat", "")
    with h5py.File(fn, "r") as f:
        fields[nm] = (np.array(f["caseData"]["sinrField"], dtype=np.float32),
                      np.array(f["caseData"]["obstacleMask"]).astype(bool))

cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
stats = {}
for c in cks:
    parts = os.path.basename(c).replace(".mat", "").split("__")
    cf, method = parts[0], parts[3]
    sf, ob = fields[cf]
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    nz, nx, ny = sf.shape
    oor = int((idx[:, 0] >= nx).sum() + (idx[:, 1] >= ny).sum() + (idx[:, 2] >= nz).sum() +
              int((idx < 0).sum()))
    ix = np.clip(idx[:, 0], 0, nx - 1); iy = np.clip(idx[:, 1], 0, ny - 1); iz = np.clip(idx[:, 2], 0, nz - 1)
    s = sf[iz, ix, iy]; o = ob[iz, ix, iy]
    stats.setdefault("oor", {})[method] = stats.get("oor", {}).get(method, 0) + oor
    d = stats.setdefault(method, dict(n=0, wp=0, freefrac=0.0, allfree=0, endsfree=0))
    d["n"] += 1; d["wp"] += len(idx)
    fr = float(((s >= 5) & (~o)).mean())
    d["freefrac"] += fr
    d["allfree"] += int(fr > 0.999)
    d["endsfree"] += int(bool((s[0] >= 5) and (s[-1] >= 5) and not o[0] and not o[-1]))
for m, d in stats.items():
    if m == "oor":
        continue
    out.append("%-16s n=%3d  wp mean %.1f  path-free %.3f  all-free %d  endpoints-free %d" % (
        m, d["n"], d["wp"] / d["n"], d["freefrac"] / d["n"], d["allfree"], d["endsfree"]))
hb = bench[bench["Method"] == "HardSINRAStar"]
out.append("out-of-range waypoint coords by method: " + ", ".join("%s=%d" % (k, v) for k, v in stats.get("oor", {}).items()))
out.append("HardSINR bench: success %d/%d, Length>=100 & success %d" % (
    int(hb["Success"].sum()), len(hb), int(((hb["Length_m"] >= 100) & (hb["Success"] == 1)).sum())))
print("\n".join(out[-24:]))
