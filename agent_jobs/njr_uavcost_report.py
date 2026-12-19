#!/usr/bin/env python3
"""Report the per-route cost table against Tables 1-3 of the manuscript."""
import os
import glob
import numpy as np
import pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
OUT = os.path.join(WORK, "uavcost")
out = []

res = pd.read_csv(os.path.join(OUT, "uavcost_per_route.csv"))
bp = glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0]
bench = pd.read_csv(bp)
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int)
res["pair"] = res["pair"].astype(str).str.extract(r"(\d+)")[0].astype(int)
m = res.merge(bench[["City", "pair", "Method", "Length_m", "NodeCount", "MinSINR_dB", "MeanSINR_dB"]],
              left_on=["city", "pair", "method"], right_on=["City", "pair", "Method"], how="left")
m.to_csv(os.path.join(OUT, "uavcost_per_route_bench.csv"), index=False)
out.append("routes %d matched %d  length corr %.5f  ratio mean %.4f" % (
    len(m), m["Length_m"].notna().sum(), np.corrcoef(m["length"], m["Length_m"])[0, 1], (m["length"] / m["Length_m"]).mean()))
out.append("n_wp vs NodeCount mean %.1f / %.1f" % (m["n_wp"].mean(), m["NodeCount"].mean()))

NAME = {"Dijkstra": "Dijkstra", "SWASTAR": "SW-A*", "WeightedSWASTAR": "Weighted",
        "PSOWaypoint": "PSO", "HardSINRAStar": "HardSINR", "GeometricAStar": "Geometric"}
out.append("TABLE1  method      per_km  per_route  infeas   len   minSINR")
for mt in ["Dijkstra", "SWASTAR", "WeightedSWASTAR", "PSOWaypoint", "HardSINRAStar", "GeometricAStar"]:
    g = m[m["method"] == mt]
    out.append("  %-11s %7.3f %8.3f %8.3f %7.1f %6.2f" % (NAME[mt], g["per_km"].mean() / 1e6, g["cp"].mean() / 1e6,
                                                           g["infeas"].mean(), g["Length_m"].mean(), g["MinSINR_dB"].mean()))
out.append("  TARGET     3.478/1.900/.101/679.0/7.53  HardSINR 3.619/1.576/.122/622.0/7.86  Geometric 3.643/1.331/.147/603.9/5.79  PSO 3.521/3.942/.045/1408.9/5.47  Weighted 3.488/1.909/.100/677.7/7.55")

long = m[m["Length_m"] >= 100]
out.append("TABLE2 (>=100 m, n=%d) method    sw/km  sw/route  codebook  infeas" % len(long))
for mt in ["GeometricAStar", "HardSINRAStar", "Dijkstra", "WeightedSWASTAR", "PSOWaypoint", "SWASTAR"]:
    g = long[long["method"] == mt]
    out.append("  %-11s %7.2f %8.2f %8.3f %8.3f" % (NAME[mt], g["sw_per_km"].mean(), g["switches"].mean(), g["codebook"].mean(), g["infeas"].mean()))
out.append("  TARGET   Geometric 20.57/15.85/.266/.147  HardSINR 19.58/15.30/.286/.122  Dijkstra 21.14/18.07/.350/.101  Weighted 20.51/17.46/.349/.100  PSO 16.74/21.66/.367/.045")

out.append("TABLE3 (>=100 m) case field        per_km  sw/km  codebook minSINR   len    infeas")
for cs, g in long.groupby("case"):
    out.append("  %-22s %6.3f %6.2f %8.3f %7.2f %7.1f %7.3f" % (
        cs, g["per_km"].mean() / 1e6, g["sw_per_km"].mean(), g["codebook"].mean(), g["MinSINR_dB"].mean(),
        g["Length_m"].mean(), g["infeas"].mean()))
out.append("  TARGET Chicago_B0 3.174/23.45/.484/6.86/696.3/.068 | Chicago_B2 3.216/23.64/.477/7.27/691.3/.072 | SaoPaulo_B0 4.549/17.92/.317/4.29/1196.2/.134 | SaoPaulo_B2 4.674/18.58/.320/4.68/1130.8/.162 | Tokyo_B0 2.699/17.74/.194/6.35/1092.6/.080 | Tokyo_B2 2.724/17.13/.185/6.41/1134.3/.080")

print("\n".join(out[-40:]))
