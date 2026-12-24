#!/usr/bin/env python3
"""Check whether deposited SW-A* and Dijkstra waypoint sequences are identical."""
import os, glob, json
import numpy as np, pandas as pd, h5py

W = r"C:\Users\Heictor\.notion-job-runner\work"
cks = glob.glob(os.path.join(W, "njrb", "**", "Primary", "*__T5__P*__R001.mat"), recursive=True)
idx = {}
for f in cks:
    parts = os.path.basename(f).replace(".mat", "").split("__")
    if len(parts) >= 4:
        idx[(parts[0], int(parts[2].lstrip("P")), parts[3])] = f
cases = sorted(set(k[0] for k in idx))
print("checkpoint files", len(cks), "cases", len(cases))
print("methods", sorted(set(k[2] for k in idx)))
rows = []
for c in cases:
    pairs = sorted(set(k[1] for k in idx if k[0] == c))
    for p in pairs:
        a = idx.get((c, p, "SWASTAR")); b = idx.get((c, p, "Dijkstra"))
        if not a or not b:
            rows.append(dict(case=c, pair=p, status="missing", sw=None, dj=None))
            continue
        with h5py.File(a, "r") as f:
            A = np.asarray(f["payload"]["result"]["pathXYZ"], float)
        with h5py.File(b, "r") as f:
            B = np.asarray(f["payload"]["result"]["pathXYZ"], float)
        same_shape = A.shape == B.shape
        same = bool(same_shape and np.array_equal(A, B))
        maxdiff = float(np.max(np.abs(A - B))) if same_shape else None
        rows.append(dict(case=c, pair=p, status="identical" if same else "different",
                         sw=list(A.shape), dj=list(B.shape), maxdiff=maxdiff))
R = pd.DataFrame(rows)
print("pairs", len(R))
print(R.status.value_counts().to_dict())
print("identical pairs:", int((R.status == "identical").sum()), "of", len(R))
print("cases:", R.groupby("case").status.value_counts().to_dict())
print("sample:", R.head(5).to_dict(orient="records"))
print("=== dup check done ===")
