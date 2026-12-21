#!/usr/bin/env python3
"""Block 1: is the deposited route itself consistent with the free voxel set?"""
import os, glob
import h5py, numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int); bench["case"] = bench["CaseID"].astype(str)
B = {}
for r in bench.itertuples():
    B[(r.case, r.pair, r.Method)] = r

out = []
for cf in sorted(set(bench["case"])):
    with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
        sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
        ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
    cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary",
                                        cf + "__T5__P*__Dijkstra__*.mat"), recursive=True))
    for c in cks[:2]:
        pr = int(os.path.basename(c).split("__")[2][1:])
        with h5py.File(c, "r") as f:
            p = np.array(f["payload"]["result"]["pathXYZ"], float)
        idx = np.round(p).astype(int) - 1
        if idx.shape[0] != 3:
            idx = idx.T
        d = np.diff(idx.astype(float), axis=1)
        seg = np.sqrt((d[0] * 10.0) ** 2 + (d[1] * 10.0) ** 2 + (d[2] * 2.0) ** 2)
        r = B[(cf, pr, "Dijkstra")]
        v = sf[idx[2], idx[0], idx[1]]
        o = ob[idx[2], idx[0], idx[1]]
        jump = np.abs(d).max(0)
        out.append("%s P%02d n=%4d benchLen=%7.1f segsum=%7.1f ratio=%.4f nodecnt=%4d freefrac=%.3f obfrac=%.3f minsinr=%6.2f maxjump=%3.0f"
                   % (cf.split("_")[0][:4] + cf.split("_")[1][:2], pr, idx.shape[1], r.Length_m, seg.sum(),
                      seg.sum() / r.Length_m, r.NodeCount, (v >= 5.0).mean(), o.mean(), v.min(), jump.max()))
print("\n".join(out[-14:]))
