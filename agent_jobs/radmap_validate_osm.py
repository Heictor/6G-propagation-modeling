"""radmap_validate_osm.py — validate H raster vs KBS obstacleMask, audit OSM coverage, locate OD pairs."""
import os, sys, glob, json
import numpy as np
from radmap_common import (CITIES, CITY_ORDER, PRIMARY_COMBOS, radmap_dir, out_dir, save_json, load_json,
                           kbs_case_paths, load_mat, struct_to_dict, work_root, deposits_roots)

def log(*a):
    print(*a, flush=True)

import h5py

def case_obstacle(city):
    cases = sorted([c for c in kbs_case_paths() if city in os.path.basename(c) and "_B0_" in os.path.basename(c)])
    p = cases[0]
    with h5py.File(p, "r") as f:
        g = f["caseData"]
        raw = g["obstacleMask"].shape
        cls = g["obstacleMask"].attrs.get("MATLAB_class", b"")
    S = load_mat(p)
    cd = struct_to_dict(S.get("caseData", S))
    obs = np.asarray(cd["obstacleMask"]).astype(bool)
    sinr = np.asarray(cd["sinrField"], dtype=np.float32)
    return p, raw, cls, obs, sinr, cd

def main():
    log("=== radmap_validate_osm ===")
    man_path = os.path.join(radmap_dir("inputs"), "radmap_inputs_manifest.json")
    man = load_json(man_path, {}) or {}
    for city in CITY_ORDER:
        p, raw, cls, obs, sinr, cd = case_obstacle(city)
        log("%s case %s raw_h5=%s MATLAB_class=%s loaded_obs=%s" % (city, os.path.basename(p), raw, cls, obs.shape))
        inp = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_%d.npz" % (city, 1000))
        z = np.load(inp)
        H = z["H"].astype(np.float32); zVec = z["zRefined"].astype(np.float32)
        if obs.shape != (H.shape[0], H.shape[1], len(zVec)):
            log("  SHAPE MISMATCH still:", obs.shape, "vs", (H.shape[0], H.shape[1], len(zVec)))
            continue
        ras = (H[:, :, None] > zVec[None, None, :])
        mism = float(np.mean(ras != obs))
        log("  mismatch(H>z vs obs) = %.5f  obs_frac=%.4f  raster_frac=%.4f" % (mism, float(obs.mean()), float(ras.mean())))
        # variants
        for dz in (0.0, 2.0, 4.0):
            r2 = (H[:, :, None] > (zVec[None, None, :] - dz))
            log("    variant H>z-%.0f mismatch %.5f" % (dz, float(np.mean(r2 != obs))))
        obs_fp = obs.any(axis=2); ras_fp = H > 0
        inter = float((obs_fp & ras_fp).sum())
        prec = inter / max(ras_fp.sum(), 1); rec = inter / max(obs_fp.sum(), 1)
        log("  footprint: obs_cells=%d raster_cells=%d precision=%.3f recall=%.3f IoU=%.3f" % (
            int(obs_fp.sum()), int(ras_fp.sum()), prec, rec, inter / max((obs_fp | ras_fp).sum(), 1)))
        # obstacle-derived height vs OSM height
        zmax = np.where(obs.any(axis=2), zVec[obs.argmax(axis=2)], 0.0)
        both = obs_fp & ras_fp
        if both.any():
            d = H[both] - zmax[both]
            log("  height diff (H - obs_top_z) on common footprint: mean %.2f median %.2f p10 %.2f p90 %.2f" % (
                float(d.mean()), float(np.median(d)), float(np.percentile(d, 10)), float(np.percentile(d, 90))))
        # update manifest
        for N in (1000, 2000, 4000):
            e = man.get("cities", {}).get(city, {}).get(str(N))
            if e:
                e["raster_validation"] = {"mismatch_frac": mism, "n_voxels": int(obs.size),
                                          "case_file": os.path.basename(p), "obstacle_key": "obstacleMask",
                                          "footprint_precision": prec, "footprint_recall": rec,
                                          "footprint_iou": inter / max((obs_fp | ras_fp).sum(), 1),
                                          "acceptance_lt_1pct": bool(mism < 0.01)}
        # decoded char fields
        log("  caseData fields:", {k: (v if isinstance(v, str) else getattr(v, "shape", type(v).__name__)) for k, v in cd.items() if k in ("caseId", "city", "endpointClass", "odPairs", "radioField")})
    save_json(man, man_path)
    try:
        import shutil
        os.makedirs(out_dir(), exist_ok=True)
        shutil.copy2(man_path, os.path.join(out_dir(), "radmap_inputs_manifest.json"))
    except Exception:
        pass

    # OSM audit
    log("\n-- OSM audit --")
    osm_dir = radmap_dir("osm")
    for city in CITY_ORDER:
        p = os.path.join(osm_dir, "%s_overpass.json" % city)
        if os.path.isfile(p):
            j = json.load(open(p, encoding="utf-8"))
            els = j.get("elements", [])
            ways = sum(1 for e in els if e.get("type") == "way")
            rels = sum(1 for e in els if e.get("type") == "relation")
            heights = [e.get("tags", {}).get("height") for e in els if e.get("tags", {}).get("height")]
            lv = [e for e in els if any(k in e.get("tags", {}) for k in ("building:levels", "levels"))]
            log("%s overpass elements=%d ways=%d rels=%d with_height_tag=%d with_levels_tag=%d" % (
                city, len(els), ways, rels, len(heights), len(lv)))
    tdir = os.path.join(osm_dir, "tiles")
    if os.path.isdir(tdir):
        rows = []
        for f in sorted(glob.glob(os.path.join(tdir, "Tokyo_*.json"))):
            try:
                j = json.load(open(f, encoding="utf-8"))
                rows.append((os.path.basename(f), len(j.get("elements", [])), j.get("remark", ""), j.get("bbox")))
            except Exception as e:
                rows.append((os.path.basename(f), -1, repr(e), None))
        log("Tokyo tile files:", len(rows))
        for r in rows[:40]:
            log("  ", r[0], r[1], str(r[2])[:80])
    # KBS deposit layout + pairs search (concise)
    log("\n-- KBS layout --")
    kdirs = {}
    all_files = []
    for r in deposits_roots():
        for dp, dn, fn in os.walk(r):
            if "kbs" in dp.lower():
                for f in fn:
                    rel = os.path.relpath(os.path.join(dp, f), r)
                    kdirs.setdefault(os.path.dirname(rel), 0)
                    kdirs[os.path.dirname(rel)] += 1
                    all_files.append((rel, os.path.join(dp, f)))
    for k in sorted(kdirs):
        log("  dir %-70s files=%d" % (k[-70:], kdirs[k]))
    uniq = {}
    for rel, fp in all_files:
        key = os.path.basename(rel)
        if key not in uniq:
            uniq[key] = fp
    cand = [fp for rel, fp in all_files if "pairs" in rel.lower() or "od" in os.path.basename(rel).lower()]
    log("  pair-named files:", len(cand), [os.path.basename(x) for x in cand[:10]])
    csvs = sorted(set(fp for rel, fp in all_files if fp.lower().endswith(".csv")))
    log("  csv files:", len(csvs))
    for p in csvs[:4]:
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                head = f.readline().strip()[:260]
            log("   CSV", os.path.basename(p), "|", head)
        except Exception as e:
            log("   CSV err", e)
    mats = sorted(set(fp for rel, fp in all_files if fp.lower().endswith(".mat") and "Cases" not in rel))
    log("  non-case mats:", len(mats), [os.path.basename(x) for x in mats[:20]])
    for p in mats[:5]:
        try:
            S = load_mat(p)
            ks = list(S.keys())
            info = []
            for k in ks[:8]:
                v = S[k]
                info.append((k, list(v.keys())[:10] if isinstance(v, dict) else getattr(np.asarray(v), "shape", None)))
            log("   MAT", os.path.basename(p), info)
        except Exception as e:
            log("   MAT err", os.path.basename(p), repr(e)[:120])
    log("=== radmap_validate_osm done ===")

if __name__ == "__main__":
    main()
