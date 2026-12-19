#!/usr/bin/env python3
"""List the B1 and B2 per-record tables and their headers."""
import os

BASE = r"C:\Users\Heictor\.notion-job-runner\work\deposits"
B1 = os.path.join(BASE, "FR3_B1_PowerControl_v1.0.0")
B2 = os.path.join(BASE, "FR3_B2_BeamControl_v1.0.0")
rep = []


def walk(root, ext):
    hits = []
    for dp, dn, fn in os.walk(root):
        for f in fn:
            if f.lower().endswith(ext):
                hits.append(os.path.join(dp, f))
    return sorted(hits)


def head(path, n=1):
    try:
        with open(path, "r", errors="replace") as fh:
            for i, line in enumerate(fh):
                if i >= n:
                    break
                rep.append("      %s" % line.strip()[:230])
    except Exception as exc:  # noqa: BLE001
        rep.append("      read failed: %s" % exc)


for label, root in (("B1", B1), ("B2", B2)):
    csvs = walk(root, ".csv")
    rep.append("== %s csv: %d ==" % (label, len(csvs)))
    for p in csvs:
        rep.append("  %9d  %s" % (os.path.getsize(p), os.path.relpath(p, root)))
    rep.append("-- headers of the 4 largest --")
    for p in sorted(csvs, key=lambda x: -os.path.getsize(x))[:4]:
        rep.append("  %s" % os.path.basename(p))
        head(p)

print("\n".join(rep[:120]))
