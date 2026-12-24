"""radmap_print_status.py — print validation/OSM summary and locate KBS OD pairs (concise tail)."""
import os, glob, json, csv
import numpy as np
from radmap_common import (CITY_ORDER, radmap_dir, load_json, load_mat, work_root, deposits_roots,
                           kbs_case_paths, struct_to_dict)

W = work_root()
lines_extra = []
man = load_json(os.path.join(radmap_dir("inputs"), "radmap_inputs_manifest.json"), {}) or {}
summary = []

# 1) validation fields
for city in CITY_ORDER:
    e = man.get("cities", {}).get(city, {}).get("1000")
    if not e:
        summary.append("%s: NO MANIFEST ENTRY" % city)
        continue
    rv = e.get("raster_validation", {})
    summary.append("%-8s mismatch=%.5f (<1%%: %s) fp_prec=%.3f fp_rec=%.3f iou=%.3f src=%s bldgs=%s" % (
        city, rv.get("mismatch_frac", float("nan")), rv.get("acceptance_lt_1pct"),
        rv.get("footprint_precision", float("nan")), rv.get("footprint_recall", float("nan")),
        rv.get("footprint_iou", float("nan")), str(e.get("osm", {}).get("source"))[:30], e.get("osm", {}).get("n_buildings")))
    # center cell and LoS
    inp = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_1000.npz" % city)
    if os.path.isfile(inp):
        z = np.load(inp)
        H = z["H"]; xVec = z["xVec"]; yVec = z["yVec"]
        iy = int(np.argmin(np.abs(yVec))); ix = int(np.argmin(np.abs(xVec)))
        summary.append("         H_center(y=%d,x=%d)=%.1f m  LoS_frac=%.4f  H_max=%.1f  H_nonzero=%.3f" % (
            iy, ix, float(H[iy, ix]), float(z["X"][25].mean()), float(H.max()), float((H > 0).mean())))

# 2) OSM audit summary
osm_dir = radmap_dir("osm")
for city in CITY_ORDER:
    p = os.path.join(osm_dir, "%s_overpass.json" % city)
    if os.path.isfile(p):
        j = json.load(open(p, encoding="utf-8"))
        els = j.get("elements", [])
        n_h = sum(1 for e in els if e.get("tags", {}).get("height"))
        n_l = sum(1 for e in els if any(k in e.get("tags", {}) for k in ("building:levels", "levels")))
        summary.append("OSM %-8s elements=%d height_tag=%d levels_tag=%d" % (city, len(els), n_h, n_l))
tdir = os.path.join(osm_dir, "tiles")
if os.path.isdir(tdir):
    bad = 0; tot = 0
    for f in sorted(glob.glob(os.path.join(tdir, "Tokyo_*.json"))):
        try:
            j = json.load(open(f, encoding="utf-8"))
            tot += len(j.get("elements", []))
            if "remark" in j or j.get("split"):
                bad += 1
            lines_extra.append("tile %s n=%d remark=%s split=%s" % (os.path.basename(f), len(j.get("elements", [])), str(j.get("remark"))[:60], j.get("split")))
        except Exception:
            pass
    summary.append("Tokyo tiles: %d files, %d elements, with_remark_or_split=%d" % (len(glob.glob(os.path.join(tdir, "Tokyo_*.json"))), tot, bad))

# 3) case char fields
cases = sorted([c for c in kbs_case_paths() if "Chicago" in os.path.basename(c) and "_B0_" in os.path.basename(c)])
if cases:
    S = load_mat(cases[0])
    cd = struct_to_dict(S.get("caseData", S))
    lines_extra.append("case fields: " + ", ".join("%s=%r" % (k, v) for k, v in cd.items() if isinstance(v, str)))

# 4) KBS dirs & candidate pair files
kdirs = {}
cand = []
csvs = []
frozen_mats = []
for r in deposits_roots():
    for dp, dn, fn in os.walk(r):
        if "kbs" in dp.lower():
            for f in fn:
                rel = os.path.relpath(os.path.join(dp, f), r)
                kdirs[os.path.dirname(rel)] = kdirs.get(os.path.dirname(rel), 0) + 1
                fl = f.lower()
                fp = os.path.join(dp, f)
                if "pair" in fl or "od" in fl:
                    cand.append(rel)
                if fl.endswith(".csv"):
                    csvs.append(fp)
                if "frozen" in rel.lower() and fl.endswith(".mat"):
                    frozen_mats.append(fp)
lines_extra.append("KBS dirs: " + "; ".join("%s(%d)" % (k.split("KBS")[-1][:40], v) for k, v in sorted(kdirs.items())[:12]))
lines_extra.append("pair-named rel paths sample: " + str([c.split("KBS")[-1] for c in sorted(set(cand))[:15]]))
# csv headers (unique basenames)
seen = set()
for p in sorted(csvs):
    b = os.path.basename(p)
    if b in seen:
        continue
    seen.add(b)
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            hdr = f.readline().strip()[:240]
            row = f.readline().strip()[:200]
        lines_extra.append("CSV %s | %s | %s" % (b, hdr, row))
    except Exception as e:
        lines_extra.append("CSV err %s %r" % (b, e))
    if len(seen) > 6:
        break
# frozen mats keys
for p in sorted(set(frozen_mats))[:4]:
    try:
        S = load_mat(p)
        info = []
        for k in list(S.keys())[:10]:
            v = S[k]
            info.append((k, list(v.keys())[:12] if isinstance(v, dict) else getattr(np.asarray(v), "shape", None)))
        lines_extra.append("FROZEN %s: %s" % (os.path.basename(p), info))
    except Exception as e:
        lines_extra.append("FROZEN err %s %r" % (os.path.basename(p), e))
# work/njrb or other benchmark csvs
for p in glob.glob(os.path.join(W, "**", "*KBS_Route_Benchmark*.csv"), recursive=True)[:2]:
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            hdr = f.readline().strip()[:240]
            row = f.readline().strip()[:200]
        lines_extra.append("BENCH %s | %s | %s" % (p.replace(W, "..."), hdr, row))
    except Exception as e:
        lines_extra.append("BENCH err %r" % e)
# search for any csv/mat with start/goal coords in KBS frozen/benchmark dirs
for p in sorted(set(csvs)):
    if "benchmark" in p.lower() or "stage2" in p.lower():
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                hdr = f.readline().strip()[:260]
            lines_extra.append("CANDCSV %s | %s" % (os.path.basename(p), hdr))
        except Exception:
            pass
        break

for l in lines_extra[:40]:
    print(l)
print("=== SUMMARY ===")
for l in summary:
    print(l)
