"""radmap_kbs_pairs.py — extract the 30 KBS start/goal OD pairs per B0 case from deposited benchmark checkpoints.

Parses per-pair checkpoint .mat files (payload.result.pathXYZ) and route CSVs (ix,iy,iz),
searches the workstation work dir, and if needed downloads KBS_MultiAlgorithm_Benchmark_v1.0.0.zip.
Saves work/radmap/kbs_pairs.json: {case_name: [[sy,sx,sz,gy,gx,gz], ...]} 0-based (y,x,z) voxel indices.
"""
import os, glob, json, re, zipfile, urllib.request
import numpy as np
from radmap_common import work_root, radmap_dir, load_mat, struct_to_dict

W = work_root()
BENCH_DIR = radmap_dir("kbs_bench")
ZIP_URL = "https://zenodo.org/api/records/24851752/files/KBS_MultiAlgorithm_Benchmark_v1.0.0.zip/content"
summary = []
log = print


def find_pathxyz(obj, depth=0):
    """Recursively search nested dict for pathXYZ-like arrays."""
    if depth > 5:
        return None
    if isinstance(obj, dict):
        for k in ("pathXYZ", "path_xyz", "path", "waypoints"):
            if k in obj:
                try:
                    a = np.asarray(obj[k], dtype=float)
                    if a.ndim == 2 and a.shape[1] == 3 and a.shape[0] >= 2:
                        return a
                except Exception:
                    pass
        for k, v in obj.items():
            r = find_pathxyz(v, depth + 1)
            if r is not None:
                return r
    return None


# 1) ensure benchmark archive extracted
zp = os.path.join(BENCH_DIR, "KBS_MultiAlgorithm_Benchmark_v1.0.0.zip")
ext = os.path.join(BENCH_DIR, "extracted")
if not os.path.isdir(ext) or not os.listdir(ext):
    if not os.path.isfile(zp):
        os.makedirs(BENCH_DIR, exist_ok=True)
        log("downloading", ZIP_URL)
        req = urllib.request.Request(ZIP_URL, headers={"User-Agent": "radmap-exp/1.0"})
        with urllib.request.urlopen(req, timeout=300) as r, open(zp, "wb") as f:
            f.write(r.read())
    os.makedirs(ext, exist_ok=True)
    with zipfile.ZipFile(zp) as z:
        z.extractall(ext)
dirs = {}
for dp, dn, fn in os.walk(ext):
    if fn:
        dirs[os.path.relpath(dp, ext)[-80:]] = len(fn)
summary.append("extracted dirs: %s" % dict(list(dirs.items())[:10]))

# 2) collect candidate mats/csvs
cands = []
for base in (ext, os.path.join(W, "njrb"), os.path.join(W, "radmap")):
    if not os.path.isdir(base):
        continue
    for dp, dn, fn in os.walk(base):
        for f in fn:
            fl = f.lower()
            if not (fl.endswith(".mat") or fl.endswith(".csv")):
                continue
            if "__p" in fl or "pair" in fl or "__t" in fl:
                cands.append(os.path.join(dp, f))
cands = sorted(set(cands))
summary.append("candidate files: %d" % len(cands))

pairs = {}
seen_paths = {}
unparsed = []
for p in cands:
    b = os.path.basename(p)
    if p.lower().endswith(".csv"):
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                hdr = f.readline().strip()
        except Exception:
            continue
        cols = [c.strip() for c in hdr.split(",")]
        if not all(k in cols for k in ("ix", "iy", "iz")):
            continue
        try:
            arr = np.genfromtxt(p, delimiter=",", names=True, dtype=None, encoding="utf-8", invalid_raise=False)
            if arr.size == 0:
                continue
        except Exception:
            continue
        names = arr.dtype.names or []
        col = lambda n: np.atleast_1d(arr[n])
        case = str(col("Case")[0]) if "Case" in names else b.split("__")[0]
        if "_B0_" not in case:
            continue
        pid = str(col("PairID")[0]) if "PairID" in names else (re.search(r"P(\d+)", b).group(1) if re.search(r"P(\d+)", b) else "?")
        order = np.argsort(col("SequenceIndex")) if "SequenceIndex" in names else np.arange(len(col("ix")))
        ix = col("ix")[order].astype(int); iy = col("iy")[order].astype(int); iz = col("iz")[order].astype(int)
        rec = [int(iy[0] - 1), int(ix[0] - 1), int(iz[0] - 1), int(iy[-1] - 1), int(ix[-1] - 1), int(iz[-1] - 1)]
        pairs.setdefault(case, {})[pid] = rec
        continue
    # mat checkpoint
    if "_B0_" not in b or "__P" not in b.upper():
        continue
    m = re.match(r"^(.+?__[^_]+_B0_[^_]+_\d+dB)__T\d+__P(\d+)__", b)
    if not m:
        # generic: case before __T
        pre = b.split("__T")[0]
        if "_B0_" not in pre:
            continue
        case = pre
        pm = re.search(r"__P(\d+)__", b)
        pid = pm.group(1) if pm else "?"
    else:
        case, pid = m.group(1), m.group(2)
    key = (case, pid)
    if key in seen_paths:
        continue
    try:
        S = load_mat(p)
        pth = find_pathxyz(S)
        if pth is None:
            if len(unparsed) < 3:
                unparsed.append((b, list(S.keys())[:8]))
            continue
        ix0, iy0, iz0 = pth[0]
        ix1, iy1, iz1 = pth[-1]
        rec = [int(round(iy0)) - 1, int(round(ix0)) - 1, int(round(iz0)) - 1,
               int(round(iy1)) - 1, int(round(ix1)) - 1, int(round(iz1)) - 1]
        pairs.setdefault(case, {})[pid] = rec
        seen_paths[key] = b
    except Exception as e:
        if len(unparsed) < 3:
            unparsed.append((b, repr(e)[:120]))

out = {}
for case, d in sorted(pairs.items()):
    keys = sorted(d.keys(), key=lambda x: (int(x) if str(x).isdigit() else 0, str(x)))
    out[case] = [d[k] for k in keys]
    summary.append("CASE %-34s pairs=%d sample=%s" % (case, len(out[case]), out[case][0]))
outp = os.path.join(radmap_dir(), "kbs_pairs.json")
with open(outp, "w", encoding="utf-8") as f:
    json.dump(out, f)
summary.append("wrote %s cases=%d" % (outp, len(out)))
if unparsed:
    summary.append("unparsed sample: %s" % (unparsed[:2],))
# 3) feasibility check against true fields
try:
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
        summary.append("FEAS %-34s tau=%g endpoints_ok=%d bad=%d / %d" % (case, tau, ok, bad, len(lst)))
except Exception as e:
    summary.append("feas err %r" % (e,))

for l in summary[:15]:
    log(l)
log("=== SUMMARY kbs_pairs ===")
for l in summary:
    log(l)
