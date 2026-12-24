"""njr_radmap_manifest.py
DS-1 data manifest and integrity probe for the paper proposal
"Learning 3D FR3 radio maps that transfer between cities".

Read-only with respect to the deposits and the repository.
Reports, for every deposited *volumeField.mat:
  - keys, field key, shape, orientation check
  - finite fraction, min/mean/max, NaN / Inf counts
  - finite-voxel count and NaN-mask pattern by altitude layer
  - exact axis vectors (summary + full vectors in JSON artifact)
  - SHA-256 and byte size, matched against deposited checksum manifests
Also searches the deposits and the local repository tree for OSM building
geometry inputs, height/footprint caches and rasterisation code, and checks
whether the Chicago N=4000 cache is recoverable from any deposited file.

Writes radmap_manifest.json into NJR_OUT_DIR.
"""
import os, sys, json, glob, csv, hashlib, platform, importlib
import numpy as np

def sha256_file(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()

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

def axis_info(a):
    a = np.asarray(a, dtype=float).ravel()
    n = a.size
    if n == 0:
        return None
    step = float((a[-1] - a[0]) / (n - 1)) if n > 1 else 0.0
    ideal = a[0] + step * np.arange(n)
    dev = float(np.max(np.abs(a - ideal)))
    diffs = np.diff(a)
    uniform = bool(np.all(np.abs(diffs - step) <= 1e-9)) if n > 1 else True
    increasing = bool(np.all(diffs > 0)) if n > 1 else True
    return {
        "n": int(n), "first": float(a[0]), "last": float(a[-1]),
        "step": float(step), "max_dev": dev,
        "uniform": uniform, "increasing": increasing,
        "sha256_12": hashlib.sha256(np.ascontiguousarray(a, dtype=np.float64).tobytes()).hexdigest()[:12],
    }

def find_files(root, names):
    names_l = {n.lower() for n in names}
    hits = []
    if not root or not os.path.isdir(root):
        return hits
    for dp, dn, fn in os.walk(root):
        for f in fn:
            if f.lower() in names_l:
                hits.append(os.path.join(dp, f))
    return sorted(hits)

def read_sha_manifest(paths):
    mapping = {}
    for p in paths:
        try:
            with open(p, 'r', encoding='utf-8', errors='replace') as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    parts = line.split(None, 1)
                    if len(parts) == 2 and len(parts[0]) == 64:
                        h = parts[0].lower()
                        name = parts[1].lstrip('*').strip()
                        mapping.setdefault(os.path.basename(name), []).append((h, name, p))
        except Exception:
            pass
    return mapping

def main():
    print("=== njr_radmap_manifest ===")
    print("python", sys.version.split()[0], platform.platform())
    deps = {}
    for m in ["numpy", "scipy", "h5py", "torch", "sklearn", "pandas"]:
        try:
            mod = importlib.import_module(m)
            deps[m] = getattr(mod, "__version__", "ok")
        except Exception:
            deps[m] = "MISSING"
    print("deps:", json.dumps(deps))

    root = find_deposits()
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.environ.get("NJR_OUT_DIR", ".")
    print("deposits root:", root)
    print("repo root:", repo)
    summary = {"deps": deps, "deposits_root": root, "repo_root": repo,
               "volumes": [], "axis_vectors": {}, "docs": {}, "chicago_4000": {},
               "osm_deposits": [], "osm_repo": {}, "rasteriser": {},
               "checksums": {}}
    if not root:
        print("FAIL: no deposits root")
        return

    # --- deposit documentation ---
    doc_names = ["README_DATASET.md", "DATA_DICTIONARY.csv", "SCENARIOS.csv", "CASES.csv",
                 "FILE_MANIFEST.csv", "EXCLUDED_FILES.csv", "SHA256SUMS.txt", "LICENSE_DATA.md"]
    docs = find_files(root, doc_names)
    summary["docs"]["paths"] = [os.path.relpath(p, root) for p in docs]
    print("deposit docs:", [os.path.relpath(p, root) for p in docs])
    sha_maps = read_sha_manifest([p for p in docs if os.path.basename(p).lower() == "sha256sums.txt"])
    summary["checksums"]["sha256sums_entries"] = sum(len(v) for v in sha_maps.values())

    for p in docs:
        b = os.path.basename(p).lower()
        if b == "scenarios.csv":
            try:
                with open(p, newline='', encoding='utf-8', errors='replace') as f:
                    rows = list(csv.reader(f))
                summary["docs"]["scenarios_header"] = rows[0] if rows else []
                chi = [r for r in rows[1:] if any("chicago" in str(c).lower() for c in r)]
                summary["docs"]["scenarios_chicago"] = chi[:10]
                print("SCENARIOS header:", rows[0] if rows else [])
                for r in chi[:6]:
                    print("SCENARIOS chicago:", r)
            except Exception as e:
                print("SCENARIOS read error:", e)
        if b == "license_data.md":
            try:
                with open(p, encoding='utf-8', errors='replace') as f:
                    lines = [ln.strip() for ln in f if ln.strip()]
                summary["docs"]["license_lines"] = lines[:12]
                print("LICENSE_DATA:", " | ".join(lines[:4]))
            except Exception as e:
                print("LICENSE read error:", e)
        if b == "readme_dataset.md":
            try:
                with open(p, encoding='utf-8', errors='replace') as f:
                    lines = [ln.strip() for ln in f if ln.strip()]
                summary["docs"]["readme_lines"] = lines[:20]
                print("README_DATASET:", " | ".join(lines[:6]))
            except Exception as e:
                print("README read error:", e)

    # --- volume files ---
    vol_files = sorted(glob.glob(os.path.join(root, "Dataset", "6G", "Results", "**", "*volumeField.mat"), recursive=True))
    print("volume files:", len(vol_files))

    for p in vol_files:
        rel = os.path.relpath(p, root)
        rec = {"path": rel, "bytes": os.path.getsize(p)}
        try:
            rec["sha256"] = sha256_file(p)
            base = os.path.basename(p)
            m = sha_maps.get(base, [])
            rec["manifest_sha256"] = m
            if m:
                rec["sha_match"] = any(x[0] == rec["sha256"] for x in m)
            else:
                rec["sha_match"] = None
            S, loader = load_mat(p)
            rec["loader"] = loader
            keys = [k for k in S.keys() if not str(k).startswith("__")]
            rec["keys"] = keys
            field_key = None
            if "volField" in S:
                field_key = "volField"
            else:
                cands = []
                for k in keys:
                    try:
                        a = np.asarray(S[k])
                    except Exception:
                        continue
                    if a.ndim == 3 and np.issubdtype(a.dtype, np.number) and a.size > 1000:
                        cands.append((a.size, k))
                if cands:
                    cands.sort(reverse=True)
                    field_key = cands[0][1]
            rec["field_key"] = field_key
            ax = {}
            for k in ("xVec", "yVec", "zRefined", "zVec"):
                if k in S:
                    ai = axis_info(S[k])
                    ax[k] = ai
                    if ai:
                        summary["axis_vectors"].setdefault(ai["sha256_12"], np.asarray(S[k], dtype=float).ravel().tolist())
            rec["axes"] = ax
            if field_key is not None:
                v = np.asarray(S[field_key], dtype=float)
                rec["raw_shape"] = list(v.shape)
                nx = ax.get("xVec", {}).get("n") if ax.get("xVec") else None
                ny = ax.get("yVec", {}).get("n") if ax.get("yVec") else None
                nz = (ax.get("zRefined") or ax.get("zVec") or {}).get("n")
                transposed = False
                if nx and ny and nz:
                    if v.shape == (ny, nx, nz):
                        pass
                    elif v.shape == (nz, nx, ny):
                        v = np.transpose(v, (2, 1, 0)); transposed = True
                    elif v.shape == (nx, ny, nz):
                        v = np.transpose(v, (1, 0, 2)); transposed = True
                rec["shape"] = list(v.shape)
                rec["transposed"] = transposed
                fin = np.isfinite(v)
                rec["finite_frac"] = float(fin.mean())
                rec["finite_count"] = int(fin.sum())
                rec["total_count"] = int(v.size)
                rec["nan_count"] = int(np.isnan(v).sum())
                rec["posinf_count"] = int(np.isposinf(v).sum())
                rec["neginf_count"] = int(np.isneginf(v).sum())
                if fin.any():
                    vals = v[fin]
                    rec["min"] = float(np.min(vals)); rec["max"] = float(np.max(vals))
                    rec["mean"] = float(np.mean(vals))
                if v.ndim == 3:
                    layer_counts = fin.sum(axis=(0, 1)).astype(int).tolist()
                    rec["layer_finite_counts"] = layer_counts
                    masks = []
                    for k in range(v.shape[2]):
                        masks.append(hashlib.sha1(np.packbits(~fin[:, :, k]).tobytes()).hexdigest()[:10])
                    rec["layer_mask_distinct"] = len(set(masks))
                    rec["layer_counts_distinct"] = sorted(set(layer_counts))
                    rec["layers_all_nan"] = int(sum(1 for c in layer_counts if c == 0))
                    rec["layers_all_finite"] = int(sum(1 for c in layer_counts if c == v.shape[0] * v.shape[1]))
                    rec["layers_partial"] = [i + 1 for i, c in enumerate(layer_counts) if 0 < c < v.shape[0] * v.shape[1]]
                    meta = {}
                    for k in keys:
                        if k in ("volField", "xVec", "yVec", "zRefined", "zVec") or k == field_key:
                            continue
                        try:
                            a = np.asarray(S[k])
                            if a.size <= 12 and (a.dtype.kind in "biuf"):
                                meta[k] = a.ravel().tolist() if a.size > 1 else (bool(a.ravel()[0]) if a.dtype.kind == "b" else float(a.ravel()[0]))
                            elif a.dtype.kind in "US" and a.size <= 4:
                                meta[k] = [str(x) for x in a.ravel()]
                        except Exception:
                            pass
                    rec["meta"] = meta
                def _ax(a):
                    if not a:
                        return "None"
                    return "%d %.4f..%.4f st %.4f dev %.2g %s h=%s" % (a["n"], a["first"], a["last"], a["step"], a["max_dev"], "U" if a["uniform"] else "NU", a["sha256_12"])
                lc = rec.get("layer_finite_counts", [])
                lstr = ("const %d x%d" % (lc[0], len(lc))) if lc and len(set(lc)) == 1 else str(lc)
                print("  ", rel, "|", field_key, rec.get("raw_shape"), "->", rec.get("shape"),
                      "T" if rec.get("transposed") else "", "| fin", round(rec.get("finite_frac", -1), 4),
                      "nan", rec.get("nan_count"), "inf", rec.get("posinf_count", 0) + rec.get("neginf_count", 0),
                      "| min/mean/max", round(rec.get("min", float("nan")), 2), round(rec.get("mean", float("nan")), 2), round(rec.get("max", float("nan")), 2),
                      "| layerFin", lstr, "| zmask", rec.get("layer_mask_distinct"),
                      "| x", _ax(rec["axes"].get("xVec")), "| y", _ax(rec["axes"].get("yVec")),
                      "| z", _ax(rec["axes"].get("zRefined") or rec["axes"].get("zVec")),
                      "| sha", rec.get("sha256", "")[:12], "match", rec.get("sha_match"),
                      "| bytes", rec["bytes"], "" if field_key == "volField" else ("keys " + str(rec.get("keys"))))
            else:
                print("  ", rel, "| NO 3D field; keys", keys, "| sha", rec.get("sha256", "")[:12], "match", rec.get("sha_match"), "| bytes", rec["bytes"])
        except Exception as e:
            rec["error"] = repr(e)
            print("  ", rel, "ERROR", repr(e))
        summary["volumes"].append(rec)

    # --- Chicago N=4000 recoverability ---
    chi4000 = []
    for dp, dn, fn in os.walk(root):
        for f in fn:
            fl = f.lower()
            if "chicago" in fl and "4000" in fl:
                fp = os.path.join(dp, f)
                ent = {"path": os.path.relpath(fp, root), "bytes": os.path.getsize(fp)}
                if fl.endswith(".mat"):
                    try:
                        S, _ = load_mat(fp)
                        ent["keys"] = [k for k in S.keys() if not str(k).startswith("__")]
                    except Exception as e:
                        ent["error"] = repr(e)
                chi4000.append(ent)
    summary["chicago_4000"]["deposit_files"] = chi4000
    print("Chicago4000 deposit files:", chi4000 if chi4000 else "NONE")
    repo_chi4000 = []
    for dp, dn, fn in os.walk(os.path.join(repo, "Dataset")):
        for f in fn:
            if "chicago" in f.lower() and "4000" in f.lower():
                fp = os.path.join(dp, f)
                repo_chi4000.append({"path": os.path.relpath(fp, repo), "bytes": os.path.getsize(fp)})
    summary["chicago_4000"]["repo_files"] = repo_chi4000
    print("Chicago4000 repo Dataset files:", repo_chi4000 if repo_chi4000 else "NONE")
    chi_vols = [v["path"] for v in summary["volumes"] if "chicago" in v["path"].lower() and v.get("shape") == [72, 63, 50]]
    summary["chicago_4000"]["chicago_volumes"] = chi_vols
    print("Chicago volumes (72x63x50):", chi_vols)
    chi_data_dir = os.path.join(root, "Dataset", "6G", "Results", "Data", "Chicago")
    chi_dir_list = sorted(os.listdir(chi_data_dir)) if os.path.isdir(chi_data_dir) else "MISSING"
    summary["chicago_4000"]["data_dir_entries"] = chi_dir_list
    print("Data/Chicago entries:", chi_dir_list)
    if chi4000:
        print("Chicago4000 verdict: deposited files exist ->", [e["path"] for e in chi4000], "keys:", [e.get("keys") for e in chi4000])
    else:
        print("Chicago4000 verdict: NO Chicago N=4000 file in deposits; volume cache not recoverable from any deposited file (would require re-running simulation or the missing cache)")

    # --- OSM / geometry search ---
    osm_hits = []
    keys_osm = ["osm", "openstreet", "citycache", "roofheight", "footprint", "heightgrid", "obstacle"]
    for dp, dn, fn in os.walk(root):
        for f in fn:
            fl = f.lower()
            if any(k in fl for k in keys_osm):
                fp = os.path.join(dp, f)
                osm_hits.append({"path": os.path.relpath(fp, root), "bytes": os.path.getsize(fp)})
    summary["osm_deposits"] = osm_hits[:50]
    print("OSM-like files in deposits:", len(osm_hits), osm_hits[:10])

    repo_osm = {"dirs": {}, "osm_files": [], "dataset_files": []}
    for sub in ["Dataset/6G/OpenStreetMaps", "Resources/OpenStreetMaps", "Dataset/6G/Results/CityCaches",
                "Dataset/6G/Results/ViewerSessions", "Dataset/6G/Results/Data", "Dataset/6G/Results/B2_HybridVolume"]:
        d = os.path.join(repo, sub)
        if os.path.isdir(d):
            ents = []
            for f in sorted(os.listdir(d))[:40]:
                fp = os.path.join(d, f)
                ents.append([f, os.path.getsize(fp) if os.path.isfile(fp) else "DIR"])
            repo_osm["dirs"][sub] = ents
        else:
            repo_osm["dirs"][sub] = "MISSING"
    for dp, dn, fn in os.walk(repo):
        if ".git" in dp.split(os.sep):
            continue
        for f in fn:
            fl = f.lower()
            if fl.endswith(".osm") or "osm_scenes" in fl or "openstreet" in fl:
                fp = os.path.join(dp, f)
                repo_osm["osm_files"].append({"path": os.path.relpath(fp, repo), "bytes": os.path.getsize(fp)})
    for dp, dn, fn in os.walk(os.path.join(repo, "Dataset")):
        for f in fn:
            fp = os.path.join(dp, f)
            if len(repo_osm["dataset_files"]) < 200:
                repo_osm["dataset_files"].append({"path": os.path.relpath(fp, repo), "bytes": os.path.getsize(fp)})
    summary["osm_repo"] = repo_osm
    print("repo OSM dirs:", {k: (v if isinstance(v, str) else (len(v), v[:6])) for k, v in repo_osm["dirs"].items()})
    print("repo .osm files:", repo_osm["osm_files"][:20])
    print("repo Dataset file count:", len(repo_osm["dataset_files"]), "sample:", [x["path"] for x in repo_osm["dataset_files"][:20]])

    # --- rasteriser / geometry code in repo ---
    raster = {"files": {}, "token_hits": {}}
    cand = ["src/6g/prepareSWASTARCityCache.m", "src/6g/process_osm_buildings.m",
            "src/6g/RegionOfInterest.m", "src/6g/plotSINR3D_volume.m",
            "src/6g/runSINR3D.m", "src/6g/SINR6G.m", "src/6g/SINR6G_Volumetric3D_driver.m",
            "src/6g/runDronePathPlanning3D_fromSINRVolume.m"]
    tokens = ["isIndoor", "roofHeightGrid", "obstacleMask", "readgeotable", "geoclip", "raster", "griddata", "interp2", "heightGrid", "latGrid"]
    for rel in sorted(set(cand)):
        fp = os.path.join(repo, rel)
        if os.path.isfile(fp):
            try:
                txt = open(fp, encoding='utf-8', errors='replace').read()
                hits = {t: txt.count(t) for t in tokens if txt.count(t)}
                raster["files"][rel] = {"bytes": os.path.getsize(fp), "tokens": hits}
                if hits:
                    raster["token_hits"][rel] = hits
            except Exception as e:
                raster["files"][rel] = {"error": repr(e)}
        else:
            raster["files"][rel] = "MISSING"
    code_hits = {}
    for dp, dn, fn in os.walk(os.path.join(repo, "src")):
        for f in fn:
            if f.endswith(".m"):
                fp = os.path.join(dp, f)
                try:
                    txt = open(fp, encoding='utf-8', errors='replace').read()
                    if "roofHeightGrid" in txt or "obstacleMask" in txt or "isIndoor" in txt:
                        code_hits[os.path.relpath(fp, repo)] = {t: txt.count(t) for t in ["roofHeightGrid", "obstacleMask", "isIndoor", "readgeotable"] if txt.count(t)}
                except Exception:
                    pass
    raster["code_hits"] = code_hits
    summary["rasteriser"] = raster
    print("rasteriser candidates:", {k: (v if isinstance(v, str) else v.get("tokens")) for k, v in raster["files"].items()})
    print("repo src geometry code hits:", code_hits)

    # --- write artifact ---
    try:
        with open(os.path.join(out_dir, "radmap_manifest.json"), "w") as f:
            json.dump(summary, f, indent=1)
        print("wrote radmap_manifest.json")
    except Exception as e:
        print("write error:", e)

if __name__ == "__main__":
    main()
