#!/usr/bin/env python3
"""Probe the KBS case grid geometry and locate the frozen benchmark results table."""
import os
import h5py
import numpy as np

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASE = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases\Chicago_B0_Rooftop_05dB.mat")
out = []

with h5py.File(CASE, "r") as f:
    def show(name, obj):
        if isinstance(obj, h5py.Dataset):
            out.append("  %-40s %-14s %s" % (name, obj.shape, obj.dtype))
    f.visititems(show)
    for k in ("caseData/spacing_m", "caseData/spacing"):
        if k in f:
            out.append("%s = %s" % (k, np.array(f[k]).ravel()[:6]))
    if "caseData/odPairs" in f:
        d = np.array(f["caseData/odPairs"])
        out.append("odPairs shape %s" % (d.shape,))
        out.append("odPairs head %s" % np.round(d[:3], 4).tolist())

out.append("-- searching for frozen results tables --")
hits = []
for root in (os.path.join(WORK, "njrb"), os.path.join(WORK, "downloads")):
    for dp, dn, fn in os.walk(root):
        for f in fn:
            if f.lower().endswith(".csv"):
                p = os.path.join(dp, f)
                try:
                    with open(p, "r", errors="replace") as fh:
                        h = fh.readline()
                except Exception:
                    continue
                if "Length_m" in h or "MinSINR" in h:
                    hits.append((os.path.getsize(p), p, h.strip()[:200]))
for sz, p, h in sorted(hits)[:12]:
    out.append("%9d %s" % (sz, os.path.relpath(p, WORK)))
    out.append("    %s" % h)

print("\n".join(out[-40:]))
