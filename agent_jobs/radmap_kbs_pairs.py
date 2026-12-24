"""radmap_kbs_pairs.py — extract the 30 KBS start/goal OD pairs per B0 case from the deposited benchmark routes.

Looks first in the workstation work dir (work/njrb, any extracted benchmark archive), then
downloads KBS_MultiAlgorithm_Benchmark_v1.0.0.zip from Zenodo record 24851752 if needed.
Saves work/radmap/kbs_pairs.json: {case_name: [[sy,sx,sz,gy,gx,gz], ...]} in 0-based voxel indices (y,x,z).
"""
import os, glob, json, re, zipfile, urllib.request, time
import numpy as np
from radmap_common import work_root, radmap_dir, load_mat, deposits_roots

W = work_root()
BENCH_DIR = radmap_dir("kbs_bench")
ZIP_URL = "https://zenodo.org/api/records/24851752/files/KBS_MultiAlgorithm_Benchmark_v1.0.0.zip/content"
summary = []

def log(*a):
    print(*a, flush=True)

# 1) local search
cands = []
for pat in ["**/*Pair*.csv", "**/*__P*.csv", "**/*__T*.csv", "**/*.mat"]:
    for p in glob.glob(os.path.join(W, pat), recursive=True):
        low = p.lower()
        if "kbs" in low or "pair" in low:
            cands.append(p)
summary.append("local candidate files: %d" % len(cands))
# list dirs under work/njrb
njrb = os.path.join(W, "njrb")
if os.path.isdir(njrb):
    for dp, dn, fn in os.walk(njrb):
        if fn:
            summary.append("njrb dir %s files=%d sample=%s" % (os.path.relpath(dp, njrb)[-60:], len(fn), sorted(fn)[:2]))
# 2) download benchmark zip if needed
csv_like = [p for p in cands if p.lower().endswith(".csv")]
if len(csv_like) < 30:
    zp = os.path.join(BENCH_DIR, "KBS_MultiAlgorithm_Benchmark_v1.0.0.zip")
    if not os.path.isfile(zp):
        os.makedirs(BENCH_DIR, exist_ok=True)
        log("downloading", ZIP_URL)
        req = urllib.request.Request(ZIP_URL, headers={"User-Agent": "radmap-exp/1.0"})
        with urllib.request.urlopen(req, timeout=300) as r, open(zp, "wb") as f:
            f.write(r.read())
        log("downloaded", os.path.getsize(zp))
    ext = os.path.join(BENCH_DIR, "extracted")
    if not os.path.isdir(ext):
        with zipfile.ZipFile(zp) as z:
            z.extractall(ext)
    for dp, dn, fn in os.walk(ext):
        for f in fn:
            if f.lower().endswith(".csv"):
                cands.append(os.path.join(dp, f))
summary.append("candidate files after download: %d" % len(cands))

# 3) parse route CSVs -> pairs
pairs = {}
files_used = {}
csvs = sorted(set(p for p in cands if p.lower().endswith(".csv")))
for p in csvs:
    b = os.path.basename(p)
    if "B0" not in b and "B0" not in p:
        pass
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            hdr = f.readline().strip()
    except Exception:
        continue
    cols = [c.strip() for c in hdr.split(",")]
    if not all(k in cols for k in ("ix", "iy", "iz")):
        continue
    if "PairID" not in cols and "pair" not in b.lower():
        continue
    try:
        arr = np.genfromtxt(p, delimiter=",", names=True, dtype=None, encoding="utf-8", invalid_raise=False)
        if arr.size == 0:
            continue
    except Exception:
        continue
    names = arr.dtype.names or []
    def col(name):
        return np.atleast_1d(arr[name])
    if "Case" in names:
        case = str(col("Case")[0])
    else:
        case = b.split("__")[0]
    if "_B0_" not in case:
        continue
    if "PairID" in names:
        pid = str(col("PairID")[0])
    else:
        m = re.search(r"Pair[_-]?([A-Za-z0-9_]+)", b)
        pid = m.group(1) if m else "?"
    if "SequenceIndex" in names:
        order = np.argsort(col("SequenceIndex"))
    else:
        order = np.arange(len(col("ix")))
    ix = col("ix")[order].astype(int); iy = col("iy")[order].astype(int); iz = col("iz")[order].astype(int)
    # 1-based -> 0-based
    sx, sy, sz = int(ix[0] - 1), int(iy[0] - 1), int(iz[0] - 1)
    gx, gy, gz = int(ix[-1] - 1), int(iy[-1] - 1), int(iz[-1] - 1)
    pairs.setdefault(case, {})
    pairs[case].setdefault(pid, [sy, sx, sz, gy, gx, gz])
    files_used.setdefault(case, set()).add(b)

out = {}
for case, d in sorted(pairs.items()):
    lst = [d[k] for k in sorted(d.keys())]
    out[case] = lst
    summary.append("CASE %s pairs=%d files=%d sample=%s" % (case, len(lst), len(files_used[case]), lst[0]))
outp = os.path.join(radmap_dir(), "kbs_pairs.json")
with open(outp, "w", encoding="utf-8") as f:
    json.dump(out, f)
summary.append("wrote %s cases=%d" % (outp, len(out)))
# 4) feasibility check against true fields
try:
    from radmap_metrics import load_kbs_case
    for case, lst in sorted(out.items()):
        city = case.split("_")[0]
        m = re.search(r"_(\d+)dB", case)
        tau = float(m.group(1)) if m else 5.0
        inp = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_1000.npz" % city)
        if not os.path.isfile(inp):
            continue
        z = np.load(inp)
        Y = z["Y_dB"]; M = z["valid_mask"].astype(bool)
        ny, nx, nz = Y.shape
        ok = 0; bad = 0
        for (sy, sx, sz, gy, gx, gz) in lst:
            if not (0 <= sy < ny and 0 <= sx < nx and 0 <= sz < nz and 0 <= gy < ny and 0 <= gx < nx and 0 <= gz < nz):
                bad += 1; continue
            fs = M[sy, sx, sz] and np.isfinite(Y[sy, sx, sz]) and Y[sy, sx, sz] >= tau
            fg = M[gy, gx, gz] and np.isfinite(Y[gy, gx, gz]) and Y[gy, gx, gz] >= tau
            if fs and fg:
                ok += 1
            else:
                bad += 1
        summary.append("FEAS %s tau=%g endpoints_ok=%d bad=%d / %d" % (case, tau, ok, bad, len(lst)))
except Exception as e:
    summary.append("feas err %r" % (e,))

for l in summary[:40]:
    log(l)
log("=== SUMMARY kbs_pairs ===")
for l in summary:
    log(l)
