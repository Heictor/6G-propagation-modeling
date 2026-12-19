#!/usr/bin/env python3
"""Reconcile my per-route lengths with the deposited Length_m."""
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
out.append("bench cols: %s" % list(bench.columns))
out.append("bench PairID sample: %s | City: %s" % (bench["PairID"].head(3).tolist(), bench["City"].unique().tolist()))
bench = bench[bench["Threshold_dB"] == 5].copy()
out.append("bench rows %d  mean Length_m %.1f  mean NodeCount %.1f" % (len(bench), bench["Length_m"].mean(), bench["NodeCount"].mean()))
out.append("res rows %d  mean length %.1f  mean n_wp %.1f" % (len(res), res["length"].mean(), res["n_wp"].mean()))
out.append("res length quantiles %s" % np.round(res["length"].quantile([0.1, 0.25, 0.5, 0.75, 0.9]).values, 1).tolist())
out.append("bench length quantiles %s" % np.round(bench["Length_m"].quantile([0.1, 0.25, 0.5, 0.75, 0.9]).values, 1).tolist())

bench["pairkey"] = bench["PairID"].astype(str).str.extract(r"(\d+)")[0].str.zfill(4)
m = res.merge(bench[["City", "pairkey", "Method", "Length_m", "NodeCount", "MinSINR_dB", "Success"]],
               left_on=["city", "pair", "method"], right_on=["City", "pairkey", "Method"], how="left")
out.append("matched %d / %d" % (m["Length_m"].notna().sum(), len(m)))
if m["Length_m"].notna().any():
    mm = m[m["Length_m"].notna()]
    out.append("ratio my/bench: mean %.4f median %.4f" % ((mm["length"] / mm["Length_m"]).mean(), (mm["length"] / mm["Length_m"]).median()))
    out.append("corr %.5f" % np.corrcoef(mm["length"], mm["Length_m"])[0, 1])
    out.append("n_wp vs NodeCount corr %.4f  means %.1f / %.1f" % (
        np.corrcoef(mm["n_wp"], mm["NodeCount"])[0, 1], mm["n_wp"].mean(), mm["NodeCount"].mean()))
    out.append(mm[["case", "pair", "method", "length", "Length_m", "n_wp", "NodeCount"]].head(6).to_string())

print("\n".join(out[-40:]))
