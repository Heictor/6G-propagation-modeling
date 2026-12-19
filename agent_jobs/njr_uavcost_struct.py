#!/usr/bin/env python3
"""Report the structure of the extracted case, B1 and B2 files."""
import os
import h5py

BASE = r"C:\Users\Heictor\.notion-job-runner\work\deposits"
CASES = os.path.join(BASE, "KBS_Cases_v1.0.0", "Dataset", "KBS", "Cases")
B1 = os.path.join(BASE, "FR3_B1_PowerControl_v1.0.0")
B2 = os.path.join(BASE, "FR3_B2_BeamControl_v1.0.0")

rep = []


def walk(root, ext, cap=2000):
    hits = []
    for dp, dn, fn in os.walk(root):
        for f in fn:
            if f.lower().endswith(ext):
                hits.append(os.path.join(dp, f))
                if len(hits) >= cap:
                    return sorted(hits)
    return sorted(hits)


def dump_h5(path, maxn=26):
    rep.append("  %s" % os.path.basename(path))
    try:
        with h5py.File(path, "r") as f:
            n = 0

            def visit(name, obj):
                nonlocal n
                if isinstance(obj, h5py.Dataset) and not name.startswith("#"):
                    if n < maxn:
                        rep.append("     %-34s %-16s %s" % (name, str(obj.shape), obj.dtype))
                    n += 1

            f.visititems(visit)
            rep.append("     (%d datasets)" % n)
    except Exception as exc:  # noqa: BLE001
        rep.append("     h5 open failed: %s" % exc)


rep.append("== cases: %d mat ==" % len(walk(CASES, ".mat")))
for p in walk(CASES, ".mat")[:2]:
    dump_h5(p)

for label, root in (("B1", B1), ("B2", B2)):
    mats = walk(root, ".mat")
    csvs = walk(root, ".csv")
    rep.append("== %s: %d mat, %d csv ==" % (label, len(mats), len(csvs)))
    for p in mats[:2]:
        rep.append("  dir: %s" % os.path.dirname(p))
        dump_h5(p)
    for p in csvs[:2]:
        rep.append("  csv: %s" % p)
        try:
            with open(p, "r", errors="replace") as fh:
                for i, line in enumerate(fh):
                    if i > 1:
                        break
                    rep.append("     %s" % line.strip()[:200])
        except Exception as exc:  # noqa: BLE001
            rep.append("     read failed: %s" % exc)

print("\n".join(rep[:55]))
