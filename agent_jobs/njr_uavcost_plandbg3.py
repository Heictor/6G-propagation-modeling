#!/usr/bin/env python3
"""Compare bench lengths with checkpoint path lengths and endpoint feasibility."""
import os, glob
import h5py, numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
out = []
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int)
b = bench[(bench["CaseID"] == "Chicago_B0_Rooftop_05dB") & (bench["pair"] <= 3)]
out.append("BENCH Chicago_B0 pairs 1-3")
out.append(b[["pair", "Method", "Success", "Length_m", "NodeCount", "MinSINR_dB", "TerminationReason"]].to_string(index=False)[:1800])

sf = None
with h5py.File(os.path.join(CASES, "Chicago_B0_Rooftop_05dB.mat"), "r") as f:
    sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
    ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
nz, nx, ny = sf.shape
out.append("field %s  mask %s  mask frac %.3f" % (sf.shape, ob.shape, ob.mean()))

cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*Chicago_B0_Rooftop_05dB__*.mat"), recursive=True))
for c in cks[:8]:
    parts = os.path.basename(c).replace(".mat", "").split("__")
    pr, method = parts[2], parts[3]
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    sh = p.shape
    if p.ndim == 2 and p.shape[1] >= 3:
        idx = np.round(p[:, :3]).astype(int) - 1
        ix = np.clip(idx[:, 0], 0, nx - 1); iy = np.clip(idx[:, 1], 0, ny - 1); iz = np.clip(idx[:, 2], 0, nz - 1)
        s = sf[iz, ix, iy]; o = ob[iz, ix, iy]
        L = float(np.sqrt(np.diff(ix * 10.0) ** 2 + np.diff(iy * 10.0) ** 2 + np.diff(iz * 2.0) ** 2).sum())
        out.append("%s %-16s shape %s n=%3d L=%7.1f  fld[min %.1f end %.1f/%.1f]  ob %d  frac<5 %.2f" % (
            pr, method, sh, len(idx), L, float(s.min()), float(s[0]), float(s[-1]), int(o.sum()),
            float((s < 5).mean())))
    else:
        out.append("%s %-16s shape %s" % (pr, method, sh))
print("\n".join(out[-34:]))
