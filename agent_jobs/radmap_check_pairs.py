"""radmap_check_pairs.py — verify KBS OD-pair index convention and look for T8/T10 pairs in Stage2 frozen zip."""
import os, glob, json, zipfile, urllib.request
import numpy as np
from radmap_common import radmap_dir, load_mat, struct_to_dict, kbs_case_paths

BENCH = radmap_dir("kbs_bench")
FROZEN_URL = "https://zenodo.org/api/records/24851752/files/KBS_Stage2_Frozen_v10_1_2_v1.0.0.zip/content"
out = []
log = print

# 1) index convention check using case sinrField
pairs = json.load(open(os.path.join(radmap_dir(), "kbs_pairs.json"), encoding="utf-8"))
for case in ("Chicago_B0_Rooftop_05dB", "SaoPaulo_B0_Rooftop_05dB", "Tokyo_B0_Rooftop_05dB"):
    cpath = sorted([c for c in kbs_case_paths() if os.path.basename(c) == case + ".mat"])
    if not cpath:
        out.append("no case file for " + case)
        continue
    S = load_mat(cpath[0])
    cd = struct_to_dict(S.get("caseData", S))
    sinr = np.asarray(cd["sinrField"], dtype=np.float32)
    obs = np.asarray(cd["obstacleMask"]).astype(bool)
    ny, nx, nz = sinr.shape
    tau = 5.0
    lst = pairs.get(case, [])
    for name, off in (("stored_0based", 0), ("shift_plus1", 1), ("shift_minus1", -1)):
        ok = 0; tot = 0
        for (sy, sx, sz, gy, gx, gz) in lst:
            for (iy, ix, iz) in ((sy + off, sx + off, sz + off), (gy + off, gx + off, gz + off)):
                tot += 1
                if 0 <= iy < ny and 0 <= ix < nx and 0 <= iz < nz:
                    if (not obs[iy, ix, iz]) and np.isfinite(sinr[iy, ix, iz]) and sinr[iy, ix, iz] >= tau:
                        ok += 1
        out.append("%s %s: feasible endpoints %d/%d" % (case, name, ok, tot))

# 2) Stage2 frozen zip
zp = os.path.join(BENCH, "KBS_Stage2_Frozen_v10_1_2_v1.0.0.zip")
ext = os.path.join(BENCH, "frozen_extracted")
if not os.path.isfile(zp):
    try:
        req = urllib.request.Request(FROZEN_URL, headers={"User-Agent": "radmap-exp/1.0"})
        with urllib.request.urlopen(req, timeout=180) as r, open(zp, "wb") as f:
            f.write(r.read())
    except Exception as e:
        out.append("frozen download failed: %r" % (e,))
if os.path.isfile(zp):
    if not os.path.isdir(ext):
        with zipfile.ZipFile(zp) as z:
            z.extractall(ext)
    files = []
    for dp, dn, fn in os.walk(ext):
        for f in fn:
            files.append(os.path.join(dp, f))
    out.append("frozen files: %d %s" % (len(files), [os.path.basename(f) for f in files[:12]]))
    for p in sorted(files)[:8]:
        if p.lower().endswith(".mat"):
            try:
                S = load_mat(p)
                info = []
                for k in list(S.keys())[:10]:
                    v = S[k]
                    info.append((k, list(v.keys())[:10] if isinstance(v, dict) else getattr(np.asarray(v), "shape", None)))
                out.append("FROZEN %s: %s" % (os.path.basename(p), str(info)[:260]))
            except Exception as e:
                out.append("FROZEN err %s %r" % (os.path.basename(p), e))
        elif p.lower().endswith(".csv"):
            try:
                with open(p, "r", encoding="utf-8", errors="replace") as f:
                    hdr = f.readline().strip()[:220]
                    row = f.readline().strip()[:180]
                out.append("FROZEN CSV %s | %s | %s" % (os.path.basename(p), hdr, row))
            except Exception:
                pass
# 3) search any T8/T10 pair-like files in downloaded benchmark/frozen
hits = []
for base in (ext, os.path.join(BENCH, "extracted")):
    if not os.path.isdir(base):
        continue
    for dp, dn, fn in os.walk(base):
        for f in fn:
            fl = f.lower()
            if ("_t8_" in fl or "_t10_" in fl or "08db" in fl or "10db" in fl) and ("__p" in fl or "pair" in fl):
                hits.append(os.path.join(dp, f))
out.append("T8/T10 pair-like files found: %d sample=%s" % (len(hits), [os.path.basename(x) for x in hits[:6]]))
for l in out:
    log(l)
log("=== SUMMARY check_pairs ===")
for l in out:
    log(l)
