#!/usr/bin/env python3
"""Field-based power cost test: P(v) from the case SINR field at the waypoint voxel."""
import os, glob
import h5py, numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
OUT = os.path.join(WORK, "uavcost")
TGT = 5.0
out = []

fields = {}
for fn in sorted(glob.glob(os.path.join(CASES, "*_05dB.mat"))):
    nm = os.path.basename(fn).replace(".mat", "")
    if not nm.endswith("Rooftop_05dB"):
        continue
    with h5py.File(fn, "r") as f:
        fields[nm] = np.array(f["caseData"]["sinrField"], dtype=np.float32)
out.append("fields: " + ", ".join("%s%s" % (k.split("_")[0][:3] + k.split("_")[1][:2], str(v.shape)) for k, v in fields.items()))

cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
rows = []
for fn in cks:
    parts = os.path.basename(fn).replace(".mat", "").split("__")
    cfield, method = parts[0], parts[3]
    key = cfield.replace("B2Hybrid", "B2Hybrid")
    fld = fields.get(key)
    if fld is None:
        cand = [k for k in fields if k.split("_")[0] == cfield.split("_")[0] and (("B2" in k) == ("B2" in cfield))]
        fld = fields[cand[0]]
    with h5py.File(fn, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int)
    iz = idx[2] - 1; ix = idx[0] - 1; iy = idx[1] - 1
    s = fld[np.clip(iz, 0, fld.shape[0] - 1), np.clip(ix, 0, fld.shape[1] - 1), np.clip(iy, 0, fld.shape[2] - 1)].astype(float)
    req = 40.0 + TGT - s
    def mw(pdb):
        return 10.0 ** (np.clip(pdb, 30.0, 40.0) / 10.0)
    Pc = mw(req)
    Pceil = mw(np.ceil(req))
    Pfloor = mw(np.floor(req))
    Praw = 10.0 ** (np.minimum(req, 40.0) / 10.0)
    seg = np.sqrt(np.diff(idx[0] * 10.0) ** 2 + np.diff(idx[1] * 10.0) ** 2 + np.diff(idx[2] * 2.0) ** 2)
    L = float(seg.sum())
    r = dict(case=cfield, method=method, length=L, infeas=float((s < TGT).mean()),
             sat30=float((req < 30).mean()), sat40=float((req > 40).mean()))
    for nm, P in [("cont", Pc), ("ceil", Pceil), ("floor", Pfloor), ("raw", Praw)]:
        r[nm] = float(np.sum(0.5 * (P[:-1] + P[1:]) * seg))
        r[nm + "km"] = r[nm] / L * 1000.0
    rows.append(r)

res = pd.DataFrame(rows)
res.to_csv(os.path.join(OUT, "uavcost_field.csv"), index=False)
NAME = [("Dijkstra", "Dijk"), ("SWASTAR", "SWA"), ("WeightedSWASTAR", "Wgt"), ("PSOWaypoint", "PSO"),
        ("HardSINRAStar", "Hard"), ("GeometricAStar", "Geo")]
for nm in ["cont", "ceil", "floor", "raw"]:
    s = "%-6s per-route" % nm
    for mt, lab in NAME:
        s += " %s %.3f" % (lab, res[res["method"] == mt][nm].mean() / 1e6)
    out.append(s)
    s = "%-6s per-km   " % nm
    for mt, lab in NAME:
        s += " %s %.3f" % (lab, res[res["method"] == mt][nm + "km"].mean() / 1e6)
    out.append(s)
s = "infeas "
for mt, lab in NAME:
    g = res[res["method"] == mt]
    s += " %s %.3f" % (lab, g["infeas"].mean())
out.append(s)
s = "sat40  "
for mt, lab in NAME:
    s += " %s %.3f" % (lab, res[res["method"] == mt]["sat40"].mean())
out.append(s)
s = "sat30  "
for mt, lab in NAME:
    s += " %s %.3f" % (lab, res[res["method"] == mt]["sat30"].mean())
out.append(s)
out.append("TARGET per-route 1.900 1.900 1.909 3.942 1.576 1.331")
out.append("TARGET per-km    3.478 3.478 3.488 3.521 3.619 3.643")
out.append("TARGET infeas    .101 .101 .100 .045 .122 .147  (paper: 13.2% ceiling, 9.2% >40 dBm)")
print("\n".join(out[-30:]))
