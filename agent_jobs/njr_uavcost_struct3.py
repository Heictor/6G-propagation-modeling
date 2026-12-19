#!/usr/bin/env python3
"""Probe the B1 per-user minimum-power table and the B2 selected-mode column."""
import os
import collections

BASE = r"C:\Users\Heictor\.notion-job-runner\work\deposits"
B1 = os.path.join(BASE, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly")
B2 = os.path.join(BASE, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
CASES = os.path.join(BASE, r"KBS_Cases_v1.0.0\Dataset\KBS\Cases")

out = []

p = os.path.join(B1, r"Chicago\1000\B1_MinimumPower_Chicago_1000.csv")
with open(p, "r", errors="replace") as fh:
    hdr = fh.readline().strip()
    r1 = fh.readline().strip()
    r2 = fh.readline().strip()
    n = 2 + sum(1 for _ in fh)

p2 = os.path.join(B2, r"Chicago\1000\B2_Hybrid_SelectedMode_Chicago_1000.csv")
cnt = collections.Counter()
with open(p2, "r", errors="replace") as fh:
    h2 = fh.readline().strip().split(",")
    im = h2.index("SelectedMode")
    for i, line in enumerate(fh):
        if i >= 30000:
            break
        parts = line.rstrip("\n").split(",")
        if len(parts) > im:
            cnt[parts[im]] += 1

out.append("KBS cases: " + ", ".join(sorted(os.listdir(CASES))[:20]))
out.append("B1 MinPower rows(Chicago 1000): %d" % n)
out.append("B2 SelectedMode counts(Chicago 1000): %s" % dict(cnt))
out.append("B1_MinimumPower header: " + hdr)
out.append("row1: " + r1)
out.append("row2: " + r2)

print("\n".join(out[-20:]))
