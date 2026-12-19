#!/usr/bin/env python3
"""Extract the B1/B2/KBS archives and report their structure."""
import os
import zipfile

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DL = os.path.join(WORK, "downloads")
DEST = os.path.join(WORK, "deposits")
ZIPS = ["FR3_B1_PowerControl_v1.0.0.zip",
        "FR3_B2_BeamControl_v1.0.0.zip",
        "KBS_Cases_v1.0.0.zip"]

os.makedirs(DEST, exist_ok=True)
rep = []

for z in ZIPS:
    p = os.path.join(DL, z)
    if not os.path.isfile(p):
        rep.append("MISSING %s" % z)
        continue
    try:
        with zipfile.ZipFile(p) as zf:
            names = zf.namelist()
            rep.append("%s: %d entries, %.0f MB" % (z, len(names), os.path.getsize(p) / 1e6))
            for n in names[:6]:
                rep.append("    %s" % n)
            target = os.path.join(DEST, os.path.splitext(z)[0])
            if not os.path.isdir(target):
                zf.extractall(target)
                rep.append("    extracted -> %s" % target)
            else:
                rep.append("    already extracted")
    except Exception as exc:  # noqa: BLE001
        rep.append("%s FAILED: %s" % (z, exc))

rep.append("== csv found under deposits ==")
n = 0
for dp, dn, fn in os.walk(DEST):
    for f in fn:
        if f.lower().endswith(".csv"):
            n += 1
            if n <= 12:
                rep.append("   %s" % os.path.join(dp, f))
rep.append("   total csv: %d" % n)

rep.append("== mat found under deposits ==")
n = 0
for dp, dn, fn in os.walk(DEST):
    for f in fn:
        if f.lower().endswith(".mat"):
            n += 1
            if n <= 6:
                rep.append("   %s" % os.path.join(dp, f))
rep.append("   total mat: %d" % n)

print("\n".join(rep[:60]))
