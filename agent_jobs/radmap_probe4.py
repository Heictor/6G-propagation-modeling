"""radmap_probe4.py — find KBS OD pair coordinates (30 per case) in deposits/work."""
import os, glob, json
import numpy as np
from radmap_common import work_root, deposits_roots, load_mat

W = work_root()
summary = []
extra = []
# directories with benchmark/primary/frozen
for r in deposits_roots()[:3]:
    for dp, dn, fn in os.walk(r):
        low = dp.lower()
        if any(k in low for k in ("multialgorithm", "stage2_frozen", "benchmark", "primary", "fig06")):
            rel = os.path.relpath(dp, r)
            if len(fn) > 0:
                extra.append("DIR %-95s files=%d sample=%s" % (rel[-95:], len(fn), sorted(fn)[:3]))
# work/njrb and work subdirs
if os.path.isdir(W):
    for d in sorted(os.listdir(W)):
        p = os.path.join(W, d)
        if os.path.isdir(p):
            n = sum(len(f) for _, _, f in os.walk(p))
            extra.append("WORK %s files=%d" % (d, n))
for p in glob.glob(os.path.join(W, "**", "*__T5__*__HardSINRAStar__*.mat"), recursive=True)[:5]:
    extra.append("T5MAT %s" % p.replace(W, "..."))
# inspect one benchmark-style mat for endpoints
cands = []
for r in deposits_roots()[:3]:
    cands += glob.glob(os.path.join(r, "**", "*B0*__P*__*.mat"), recursive=True)
    cands += glob.glob(os.path.join(r, "**", "*Primary*", "*.mat"), recursive=True)
    cands += glob.glob(os.path.join(r, "**", "KBS_MultiAlgorithm_Benchmark", "**", "*.mat"), recursive=True)
cands = sorted(set(cands))
summary.append("candidate route mats: %d sample=%s" % (len(cands), [os.path.basename(c) for c in cands[:6]]))
if cands:
    for p in cands[:2]:
        try:
            S = load_mat(p)
            ks = list(S.keys())
            info = []
            for k in ks[:6]:
                v = S[k]
                if isinstance(v, dict):
                    info.append((k, {kk: getattr(np.asarray(vv), "shape", type(vv).__name__) for kk, vv in list(v.items())[:6]}))
                else:
                    info.append((k, getattr(np.asarray(v), "shape", None)))
            extra.append("MAT %s %s" % (os.path.basename(p), str(info)[:400]))
            # try payload.result.pathXYZ
            payload = S.get("payload", S)
            if isinstance(payload, dict):
                res = payload.get("result", payload)
                if isinstance(res, dict) and "pathXYZ" in res:
                    pth = np.asarray(res["pathXYZ"], dtype=float)
                    summary.append("  pathXYZ shape=%s first=%s last=%s" % (pth.shape, pth[0].tolist(), pth[-1].tolist()))
        except Exception as e:
            extra.append("MAT err %s %r" % (os.path.basename(p), e))
# CSVs with start/goal columns
for p in glob.glob(os.path.join(W, "**", "*.csv"), recursive=True):
    b = os.path.basename(p).lower()
    if "pair" in b or "endpoint" in b or "case_validation" in b or "manifest" in b:
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                hdr = f.readline().strip()[:240]
                row = f.readline().strip()[:200]
            if any(k in hdr.lower() for k in ("start", "goal", "endpoint", "pair")):
                extra.append("CSV %s | %s | %s" % (os.path.basename(p), hdr, row))
        except Exception:
            pass
# look for start/goal fields inside KBS case dir or frozen
frozen = []
for r in deposits_roots()[:3]:
    frozen += glob.glob(os.path.join(r, "**", "KBS_Stage2_Frozen*", "**", "*.mat"), recursive=True)
    frozen += glob.glob(os.path.join(r, "**", "**", "KBS_Stage2_Frozen*.mat"), recursive=True)
summary.append("frozen mats: %d %s" % (len(set(frozen)), [os.path.basename(x) for x in sorted(set(frozen))[:6]]))
for p in sorted(set(frozen))[:3]:
    try:
        S = load_mat(p)
        info = []
        for k in list(S.keys())[:10]:
            v = S[k]
            info.append((k, list(v.keys())[:12] if isinstance(v, dict) else getattr(np.asarray(v), "shape", None)))
        extra.append("FROZEN %s %s" % (os.path.basename(p), str(info)[:300]))
    except Exception as e:
        extra.append("FROZEN err %r" % e)
for l in extra[:45]:
    print(l)
print("=== SUMMARY probe4 ===")
for l in summary:
    print(l)
