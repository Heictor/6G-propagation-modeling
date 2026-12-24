"""njr_radmap_manifest_report.py
Reads the newest radmap_manifest.json written by njr_radmap_manifest.py and
prints a compact section of the DS-1 manifest (kept short for the runner's
Result field). Sections: volumes, chicago, osm, docs, kbs, all.
Read-only; writes nothing.
"""
import os, sys, json, glob, hashlib, csv

def sha256_file(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()

def find_manifest():
    out_dir = os.environ.get("NJR_OUT_DIR", "")
    cands = []
    if out_dir:
        work = os.path.dirname(os.path.dirname(out_dir))
        cands = glob.glob(os.path.join(work, "out", "**", "radmap_manifest.json"), recursive=True)
    if not cands:
        cands = glob.glob(os.path.join(os.getcwd(), "**", "radmap_manifest.json"), recursive=True)
    if not cands:
        return None
    cands.sort(key=os.path.getmtime, reverse=True)
    return cands[0]

def find_deposits():
    out_dir = os.environ.get("NJR_OUT_DIR", "")
    if not out_dir:
        return None
    work = os.path.dirname(os.path.dirname(out_dir))
    for cand in glob.glob(os.path.join(work, "out", "**", "deposits"), recursive=True):
        if os.path.isdir(os.path.join(cand, "Dataset", "KBS", "Cases")):
            return cand
    return None

def load_mat(path):
    try:
        import scipy.io as sio
        return sio.loadmat(path, squeeze_me=True, struct_as_record=False), 'scipy'
    except Exception:
        import h5py
        out = {}
        with h5py.File(path, 'r') as f:
            for k in f.keys():
                if k.startswith('#'):
                    continue
                try:
                    out[k] = f[k][()]
                except Exception:
                    pass
        return out, 'h5py'

def rle(vals):
    if not vals:
        return ""
    parts = []
    start = 0
    for i in range(1, len(vals) + 1):
        if i == len(vals) or vals[i] != vals[start]:
            a, b = start + 1, i
            seg = str(vals[start]) if a == b else "%sx%d-%d" % (vals[start], a, b)
            parts.append(seg)
            start = i
    return ",".join(parts)

def section_volumes(M):
    print("VOLUMES (newest manifest):", M.get("deposits_root"))
    for v in M.get("volumes", []):
        p = v.get("path", "").replace("Dataset\\6G\\Results\\", "")
        ax = v.get("axes", {})
        def a(k):
            x = ax.get(k)
            if not x:
                return "-"
            return "%d:%.3f..%.3f s%.4g d%.2g %s %s" % (x["n"], x["first"], x["last"], x["step"], x["max_dev"], "U" if x["uniform"] else "NU", x["sha256_12"])
        lc = v.get("layer_finite_counts", [])
        pat = "maskDistinct=%s allNan=%s allFin=%s partial=%s counts=%s" % (
            v.get("layer_mask_distinct"), v.get("layers_all_nan"), v.get("layers_all_finite"),
            (v.get("layers_partial") or [])[:8], rle(lc) if len(set(lc)) <= 4 else "varies")
        print("%s | %s %s | fin %.4f nan %s inf %s | %.2f/%.2f/%.2f | %s | x[%s] y[%s] z[%s] | sha %s match %s | %s B" % (
            p, v.get("field_key"), v.get("shape"), v.get("finite_frac", -1), v.get("nan_count"),
            (v.get("posinf_count", 0) + v.get("neginf_count", 0)), v.get("min", float("nan")),
            v.get("mean", float("nan")), v.get("max", float("nan")), pat,
            a("xVec"), a("yVec"), a("zRefined") if ax.get("zRefined") else a("zVec"),
            str(v.get("sha256", ""))[:12], v.get("sha_match"), v.get("bytes")))

def section_chicago(M, root):
    print("CHICAGO N=4000")
    for e in M.get("chicago_4000", {}).get("deposit_files", []):
        print("  ", e.get("path", "").replace("Dataset\\6G\\Results\\", ""), e.get("bytes"), "keys", e.get("keys"))
    print("  repo Dataset:", M.get("chicago_4000", {}).get("repo_files"))
    print("  Data/Chicago entries:", M.get("chicago_4000", {}).get("data_dir_entries"))
    if root:
        p = os.path.join(root, "Dataset", "6G", "Results", "Data", "Chicago", "4000", "SINR_3D_Chicago_4000.mat")
        if os.path.isfile(p):
            try:
                S, _ = load_mat(p)
                import numpy as np
                for k in ["SINR_dB", "ueLocations", "heights_m", "Signal_dBm", "Interference_dBm"]:
                    if k in S:
                        a = np.asarray(S[k], dtype=float)
                        fin = np.isfinite(a)
                        print("  SINR_3D_Chicago_4000.mat", k, list(a.shape), "finite", round(float(fin.mean()), 4),
                              "min/max", round(float(np.nanmin(a)), 2), round(float(np.nanmax(a)), 2))
            except Exception as e:
                print("  SINR_3D_Chicago_4000.mat read error", repr(e))
        b2 = os.path.join(root, "Dataset", "6G", "Results", "B2_ChannelCache", "B2_ChannelCache_Chicago_4000.mat")
        if os.path.isfile(b2):
            try:
                S, _ = load_mat(b2)
                import numpy as np
                print("  B2_ChannelCache_Chicago_4000.mat keys", [k for k in S if not str(k).startswith("__")],
                      {k: list(np.asarray(S[k]).shape) for k in ["Hdesired", "Rint_W"] if k in S})
            except Exception as e:
                print("  B2 cache read error", repr(e))
    print("  verdict: volumeField cache absent; sparse SINR_3D_Chicago_4000.mat + enriched CSV present; rebuild by interpolation (plotSINR3D_volume.m) is possible; needs chicago.osm for ground mask or mask from Chicago 1000/2000 ground layer")

def section_osm(M, root, repo):
    print("OSM / GEOMETRY INPUTS")
    for e in M.get("osm_deposits", []):
        print("  deposit:", e.get("path"), e.get("bytes"))
    repo_osm = M.get("osm_repo", {})
    print("  repo dirs:", repo_osm.get("dirs"))
    print("  repo .osm files:", repo_osm.get("osm_files"))
    print("  repo Dataset files:", [x.get("path") for x in repo_osm.get("dataset_files", [])][:10])
    ras = M.get("rasteriser", {})
    print("  rasteriser files:", {k: (v if isinstance(v, str) else v.get("tokens")) for k, v in ras.get("files", {}).items()})
    print("  src hits:", {k: v for k, v in ras.get("code_hits", {}).items() if "prepareSWASTAR" in k or "plotSINR3D_volume" in k or "RegionOfInterest" in k or "runDronePath" in k})
    if root:
        for rel in [os.path.join("Dataset", "6G", "Results", "Data", "OSM_Debug_Data.mat"),
                    os.path.join("Dataset", "6G", "Results", "Data", "Tokyo", "4000", "OSM_Debug_Data.mat")]:
            p = os.path.join(root, rel)
            if os.path.isfile(p):
                try:
                    S, loader = load_mat(p)
                    import numpy as np
                    info = {}
                    for k in S:
                        if str(k).startswith("__"):
                            continue
                        a = np.asarray(S[k])
                        if a.dtype == object:
                            o = a.ravel()[0] if a.size else None
                            fn = getattr(o, "_fieldnames", None) or getattr(o, "dtype", None)
                            info[k] = ("obj", getattr(o, "__class__", type(o)).__name__, list(fn) if fn is not None else None)
                        else:
                            info[k] = (list(a.shape), str(a.dtype))
                    print("  OSM_Debug_Data.mat", rel, "loader", loader, "keys", info)
                except Exception as e:
                    print("  OSM_Debug_Data.mat", rel, "error", repr(e))
    mp = os.path.join(repo, "Dataset", "manifest.csv") if repo else None
    if mp and os.path.isfile(mp):
        with open(mp, newline='', encoding='utf-8', errors='replace') as f:
            for row in csv.DictReader(f):
                if "osm" in (row.get("archive", "") + row.get("record", "")).lower():
                    print("  manifest.csv OSM row:", row)
    print("  conclusion: OSM .osm files are NOT in deposits; repo Dataset tree has only README.md + manifest.csv; OSM scenes are the separate optional ODbL bundle OSM_Scenes_ODbL_v1.0.0.zip (restore root Dataset/6G/OpenStreetMaps/); rasteriser = src/6g/prepareSWASTARCityCache.m (roofHeightGrid + obs from ROI.isIndoor/process_osm_buildings) and building mask in plotSINR3D_volume.m")

def section_docs(M, repo):
    print("DOCS / LICENCE / ARCHIVES")
    print("  docs:", M.get("docs", {}).get("paths"))
    print("  sha256sums entries:", M.get("checksums", {}).get("sha256sums_entries"))
    print("  SCENARIOS header:", M.get("docs", {}).get("scenarios_header"))
    for r in M.get("docs", {}).get("scenarios_chicago", []):
        print("  SCENARIOS chicago:", r)
    print("  LICENSE:", " | ".join(M.get("docs", {}).get("license_lines", [])[:4]))
    print("  README:", " | ".join(M.get("docs", {}).get("readme_lines", [])[:6]))
    mp = os.path.join(repo, "Dataset", "manifest.csv") if repo else None
    if mp and os.path.isfile(mp):
        with open(mp, newline='', encoding='utf-8', errors='replace') as f:
            rows = list(csv.DictReader(f))
        for row in rows:
            print("  archive:", row.get("archive"), row.get("record"), row.get("files"), row.get("archive_bytes"), row.get("sha256", "")[:16], row.get("restore_root"))
    vols = M.get("volumes", [])
    print("  volume sha matches:", sum(1 for v in vols if v.get("sha_match") is True), "mismatch:", sum(1 for v in vols if v.get("sha_match") is False), "none:", sum(1 for v in vols if v.get("sha_match") is None))

def section_kbs(root):
    print("KBS CASES")
    if not root:
        print("  no deposits root")
        return
    d = os.path.join(root, "Dataset", "KBS", "Cases")
    fs = sorted(glob.glob(os.path.join(d, "*.mat")))
    print("  count:", len(fs))
    for p in fs:
        print("  ", os.path.basename(p), os.path.getsize(p), sha256_file(p)[:12])

def main():
    args = sys.argv[1:]
    sec = args[0].lower() if args else "all"
    mpath = args[1] if len(args) > 1 and os.path.isfile(args[1]) else find_manifest()
    if not mpath or not os.path.isfile(mpath):
        print("manifest json not found")
        return
    M = json.load(open(mpath))
    root = find_deposits() or M.get("deposits_root")
    repo = M.get("repo_root") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    print("section", sec, "json", mpath)
    if sec in ("volumes", "all"):
        section_volumes(M)
    if sec in ("chicago", "all"):
        section_chicago(M, root)
    if sec in ("osm", "all"):
        section_osm(M, root, repo)
    if sec in ("docs", "all"):
        section_docs(M, repo)
    if sec in ("kbs", "all"):
        section_kbs(root)

if __name__ == "__main__":
    main()
