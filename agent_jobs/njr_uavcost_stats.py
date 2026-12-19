#!/usr/bin/env python3
"""Mean vs median diagnostics on the per-route cost table."""
import os
import numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
df = pd.read_csv(os.path.join(WORK, "uavcost", "uavcost_per_route_bench.csv"))
out = ["n=%d" % len(df)]
NAME = [("Dijkstra", "Dijk"), ("SWASTAR", "SWA"), ("WeightedSWASTAR", "Wgt"), ("PSOWaypoint", "PSO"),
        ("HardSINRAStar", "Hard"), ("GeometricAStar", "Geo")]
TGT = {"Dijkstra": 1.900, "SWASTAR": 1.900, "WeightedSWASTAR": 1.909, "PSOWaypoint": 3.942,
       "HardSINRAStar": 1.576, "GeometricAStar": 1.331}
for col in ["cp_trap", "cp_feas", "cp_cont", "cp_left", "cp_right"]:
    s = "%-8s mean " % col
    for mt, lab in NAME:
        s += " %s %.3f" % (lab, df[df["method"] == mt][col].mean() / 1e6)
    out.append(s)
    s = "%-8s med  " % col
    for mt, lab in NAME:
        s += " %s %.3f" % (lab, df[df["method"] == mt][col].median() / 1e6)
    out.append(s)
s = "%-8s      " % "TARGET"
for mt, lab in NAME:
    s += " %s %.3f" % (lab, TGT[mt])
out.append(s)
s = "per_km   mean "
for mt, lab in NAME:
    s += " %s %.3f" % (lab, df[df["method"] == mt]["per_km"].mean() / 1e6)
out.append(s)
s = "per_km   med  "
for mt, lab in NAME:
    s += " %s %.3f" % (lab, df[df["method"] == mt]["per_km"].median() / 1e6)
out.append(s)
s = "cp/meanL x1e3 "
for mt, lab in NAME:
    g = df[df["method"] == mt]
    s += " %s %.3f" % (lab, g["cp_trap"].mean() / g["Length_m"].mean() * 1000 / 1e6)
out.append(s)
s = "corr(cp/L, L) "
for mt, lab in NAME:
    g = df[df["method"] == mt]
    s += " %s %.2f" % (lab, np.corrcoef(g["per_km"], g["Length_m"])[0, 1])
out.append(s)
# distribution of cost vs length buckets for Dijkstra
g = df[df["method"] == "Dijkstra"]
g = g.assign(b=pd.cut(g["Length_m"], [0, 300, 600, 900, 1200, 5000]))
out.append("Dijkstra by length bucket: n, mean per_km, mean cp")
for b, gg in g.groupby("b", observed=True):
    out.append("  %-12s n=%3d  per_km %.3f  cp %.3f  L %.0f" % (str(b), len(gg), gg["per_km"].mean() / 1e6,
                                                                gg["cp_trap"].mean() / 1e6, gg["Length_m"].mean()))
print("\n".join(out[-34:]))
