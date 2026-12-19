#!/usr/bin/env python3
"""List B1 csv tables with full headers."""
import os

BASE = r"C:\Users\Heictor\.notion-job-runner\work\deposits"
B1 = os.path.join(BASE, "FR3_B1_PowerControl_v1.0.0")
B2 = os.path.join(BASE, "FR3_B2_BeamControl_v1.0.0")


def walk(root, ext):
    hits = []
    for dp, dn, fn in os.walk(root):
        for f in fn:
            if f.lower().endswith(ext):
                hits.append(os.path.join(dp, f))
    return sorted(hits)


csvs = walk(B1, ".csv")
out = ["== B1 csv: %d ==" % len(csvs)]
for p in csvs:
    out.append("%9d  %s" % (os.path.getsize(p), os.path.relpath(p, B1)))

big = sorted(csvs, key=lambda x: -os.path.getsize(x))[:2]
for p in big:
    out.append("-- %s --" % os.path.basename(p))
    with open(p, "r", errors="replace") as fh:
        out.append(fh.readline().strip()[:900])

# full B2 SelectedMode header
p2 = os.path.join(
    B2, r"Dataset\6G\Results\B2_Hybrid_SVD_DFT\Chicago\1000\B2_Hybrid_SelectedMode_Chicago_1000.csv"
)
with open(p2, "r", errors="replace") as fh:
    out.append("-- B2 SelectedMode header --")
    out.append(fh.readline().strip()[:900])

print("\n".join(out[-46:]))
