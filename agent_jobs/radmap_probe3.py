"""radmap_probe3.py — locate KBS start/goal pair definitions and list KBS-related deposit files."""
import os, glob, json
import numpy as np
from radmap_common import work_root, deposits_roots, load_mat

W = work_root()
print("work top:", sorted(os.listdir(W))[:30])
roots = deposits_roots()
seen = set()
files = []
for r in roots:
    for dp, dn, fn in os.walk(r):
        for f in fn:
            if "kbs" in dp.lower() or "kbs" in f.lower():
                rel = os.path.relpath(os.path.join(dp, f), r)
                if rel not in seen:
                    seen.add(rel)
                    files.append(os.path.join(dp, f))
print("KBS files:", len(files))
for p in sorted(files)[:80]:
    print("  ", p.replace(W, "..."), os.path.getsize(p))

# CSVs under KBS
csvs = [p for p in files if p.lower().endswith(".csv")]
print("KBS csvs:", len(csvs))
for p in sorted(csvs)[:6]:
    print("CSV", p.replace(W, "..."))
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            for i in range(4):
                line = f.readline()
                if not line:
                    break
                print("   ", line.strip()[:300])
    except Exception as e:
        print("   err", e)

# decode caseData char fields
cases = sorted(glob.glob(os.path.join(W, "deposits", "KBS_Cases_v1.0.0", "Dataset", "KBS", "Cases", "Chicago_B0_Rooftop_05dB.mat")))
if not cases:
    cases = [p for p in files if p.endswith("Chicago_B0_Rooftop_05dB.mat")][:1]
if cases:
    S = load_mat(cases[0])
    cd = S.get("caseData", S)
    print("case keys:", list(cd.keys()))
    for k in ("caseId", "city", "endpointClass", "odPairs", "radioField"):
        v = cd.get(k)
        print("  ", k, "=", repr(v)[:200])
    for k in ("obstacleMask", "sinrField", "spacing_m"):
        a = np.asarray(cd.get(k))
        print("  ", k, a.shape, a.dtype)

# mat files in KBS other than Cases
others = [p for p in files if p.lower().endswith(".mat") and "Cases" not in p]
print("other KBS mats:", len(others))
for p in sorted(others)[:8]:
    print("MAT", p.replace(W, "..."))
    try:
        S = load_mat(p)
        print("   keys:", list(S.keys())[:20])
        for k in list(S.keys())[:8]:
            v = S[k]
            if isinstance(v, dict):
                print("    ", k, "dict keys", list(v.keys())[:12])
            else:
                a = np.asarray(v)
                print("    ", k, getattr(a, "shape", None), getattr(a, "dtype", type(v)))
    except Exception as e:
        print("   err", repr(e)[:200])

# search for any file with pair/od in name
hits = []
for r in roots:
    for dp, dn, fn in os.walk(r):
        for f in fn:
            fl = f.lower()
            if ("pair" in fl or "od" in fl) and (fl.endswith(".mat") or fl.endswith(".csv")):
                hits.append(os.path.join(dp, f))
print("pair/od files:", len(hits))
for p in sorted(hits)[:30]:
    print("  ", p.replace(W, "..."), os.path.getsize(p))
print("=== radmap_probe3 done ===")
