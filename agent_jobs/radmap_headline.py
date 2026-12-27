"""radmap_headline.py — compact headline summary from frozen tables (for manuscript Results (EXP)).

Reads work/radmap/tables/{runs,aggregate,planning}.csv, writes work/radmap/tables/headline_summary.md,
and prints a <=55-line summary as the last output (so the truncated job Result is self-contained).
--part plan2000 prints the N=2000 planning-aware table as a city-equal macro (each city group's
mean first, then the mean over cities; blank cells ignored within a city).
"""
import os, sys, csv, json, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from radmap_common import radmap_dir, save_json

MODELS = ["unet3d", "nf", "pifno", "cnnt", "tlpinn0", "tlpinnft", "unet2d", "idw", "kriging"]


def read_csv(p):
    with open(p, "r", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def fnum(x):
    try:
        v = float(x)
        return v if v == v else None
    except Exception:
        return None


def fmt(x, n=3, sign=False):
    if x is None:
        return "NA"
    return ("%." + str(n) + "f") % x


def main():
    tdir = radmap_dir("tables")
    runs = read_csv(os.path.join(tdir, "runs.csv"))
    agg = read_csv(os.path.join(tdir, "aggregate.csv"))
    plan = read_csv(os.path.join(tdir, "planning.csv")) if os.path.isfile(os.path.join(tdir, "planning.csv")) else []
    learned = [r for r in runs if r.get("model_row") not in ("idw", "kriging")]
    base = [r for r in runs if r.get("model_row") in ("idw", "kriging")]
    L = []
    L.append("=== SUMMARY headline ===")
    L.append("frozen rows total %d (learned rows %d, baseline rows %d); planning rows %d" % (len(runs), len(learned), len(base), len(plan)))
    # completed runs per model/protocol/N (distinct run_id)
    by_mpn = {}
    for r in learned:
        key = (r["model_row"], r["protocol"], int(r["N"]))
        by_mpn.setdefault(key, set()).add(r["run_id"])
    comp = {}
    for (m, p, n), s in by_mpn.items():
        comp.setdefault((p, n), set()).update(s)
    cov = "; ".join("%s N=%d: %d runs" % (p, n, len(s)) for (p, n), s in sorted(comp.items()))
    L.append("coverage: " + cov)
    # ---------- N=2000 LOCO table
    idx = {(a["model_row"], a["protocol"], a["city"], int(a["N"])): a for a in agg if a.get("city") != "MACRO_AVG"}
    macro = {(a["model_row"], a["protocol"], int(a["N"])): a for a in agg if a.get("city") == "MACRO_AVG"}
    L.append("")
    L.append("-- LOCO N=2000 per model x city: RMSE / MAE / F1@5 / F1@8 / F1@10 --")
    for m in MODELS:
        parts = []
        for city in ("Chicago", "SaoPaulo", "Tokyo"):
            a = idx.get((m, "loco", city, 2000))
            if a:
                parts.append("%s %s/%s/%s/%s/%s" % (city[:3], fmt(fnum(a.get("rmse_mean"))), fmt(fnum(a.get("mae_mean"))),
                                                    fmt(fnum(a.get("tau5_outage_f1_mean"))), fmt(fnum(a.get("tau8_outage_f1_mean"))),
                                                    fmt(fnum(a.get("tau10_outage_f1_mean")))))
        if parts:
            ma = macro.get((m, "loco", 2000))
            L.append("%-8s %s | macro %s" % (m, " ; ".join(parts), fmt(fnum(ma.get("rmse_mean"))) if ma else "NA"))
    # ---------- within N=2000
    L.append("")
    L.append("-- within-city N=2000 per model x city: RMSE mean+-std / F1@5 --")
    for m in MODELS:
        parts = []
        for city in ("Chicago", "SaoPaulo", "Tokyo"):
            a = idx.get((m, "within", city, 2000))
            if a:
                parts.append("%s %s+-%s/%s" % (city[:3], fmt(fnum(a.get("rmse_mean"))), fmt(fnum(a.get("rmse_std"))), fmt(fnum(a.get("tau5_outage_f1_mean")))))
        if parts:
            L.append("%-8s %s" % (m, " ; ".join(parts)))
    # ---------- planning-aware macro (per city rows + macro if present)
    L.append("")
    L.append("-- planning-aware (city-equal macro over groups; FR / raw / gmin_mean dB / rho_mean / no_route_mean) --")
    pidx = {}
    for p in plan:
        key = (p["model_row"], p["protocol"], p["city"], int(p["N"]), float(p["tau"]))
        pidx.setdefault(key, []).append(p)

    def avg(vals):
        v = [x for x in vals if x is not None]
        return sum(v) / len(v) if v else None

    def city_macro(ps, key):
        by_city = {}
        for p in ps:
            v = fnum(p.get(key))
            if v is None:
                continue
            by_city.setdefault(p["city"], []).append(v)
        means = [sum(v) / len(v) for v in by_city.values()]
        return sum(means) / len(means) if means else None

    for N in (2000, 1000, 4000):
        for proto in ("loco", "within"):
            lines = []
            for m in MODELS:
                vals = []
                for tau in (5.0, 8.0, 10.0):
                    ps = [p for (mm, pp, cc, nn, tt), lst in pidx.items() if mm == m and pp == proto and nn == N and tt == tau for p in lst]
                    if not ps:
                        continue
                    fr = city_macro(ps, "fr"); raw = city_macro(ps, "raw_feasible")
                    gm = city_macro(ps, "gmin_mean"); rho = city_macro(ps, "rho_mean")
                    nr = city_macro(ps, "no_route_count")
                    vals.append("t%g %s/%s/%s/%s/%s" % (tau, fmt(fr), fmt(raw), fmt(gm, 2), fmt(rho, 3), fmt(nr, 1)))
                if vals:
                    lines.append("%-8s %s" % (m, " | ".join(vals)))
            if lines:
                L.append("[%s N=%d]" % (proto, N))
                L.extend(lines)
    # ---------- density sweep macro RMSE
    L.append("")
    L.append("-- macro RMSE by N (loco / within) --")
    for m in MODELS:
        parts = []
        for N in (1000, 2000, 4000):
            a = macro.get((m, "loco", N)); b = macro.get((m, "within", N))
            if a or b:
                parts.append("N%d %s/%s" % (N, fmt(fnum(a.get("rmse_mean"))) if a else "NA", fmt(fnum(b.get("rmse_mean"))) if b else "NA"))
        if parts:
            L.append("%-8s %s" % (m, " ; ".join(parts)))
    out = "\n".join(L)
    with open(os.path.join(tdir, "headline_summary.md"), "w", encoding="utf-8") as f:
        f.write(out + "\n")
    part = ""
    for i, a in enumerate(sys.argv[1:]):
        if a == "--part" and i + 1 < len(sys.argv) - 1:
            part = sys.argv[i + 2]
    if part == "plan2000":
        print("-- planning-aware N=2000, city-equal macro over city groups: tau -> FR/raw/gmin_dB/rho/no_route --")
        over = []
        for proto in ("loco", "within"):
            for m in MODELS:
                parts = []
                for tau in (5.0, 8.0, 10.0):
                    ps = [p for (mm, pp, cc, nn, tt), lst in pidx.items() if mm == m and pp == proto and nn == 2000 and tt == tau for p in lst]
                    if not ps:
                        continue
                    rho_m = city_macro(ps, "rho_mean")
                    parts.append("t%g %s/%s/%s/%s/%s" % (
                        tau, fmt(city_macro(ps, "fr")), fmt(city_macro(ps, "raw_feasible")),
                        fmt(city_macro(ps, "gmin_mean"), 2), fmt(rho_m, 3),
                        fmt(city_macro(ps, "no_route_count"), 1)))
                    if rho_m is not None and rho_m > 1.05:
                        over.append("%s %s tau=%g rho=%.3f" % (proto, m, tau, rho_m))
                if parts:
                    print("%-5s %-8s %s" % (proto, m, " | ".join(parts)))
        print("city-equal macro cells with rho_mean > 1.05: %d%s" % (
            len(over), (" | " + "; ".join(over)) if over else ""))
    elif part == "top":
        # compact top: counts, coverage, LOCO N=2000, within N=2000, baselines N=2000 (<=45 lines)
        print(L[1]); print(L[2]); print("")
        print("-- LOCO N=2000 (mean over seeds 0,1,2): RMSE+-std / MAE / F1@5/8/10 ; macro RMSE --")
        for m in MODELS:
            parts = []
            for city in ("Chicago", "SaoPaulo", "Tokyo"):
                a = idx.get((m, "loco", city, 2000))
                if a:
                    parts.append("%s %s+-%s/%s/%s/%s/%s" % (city[:3], fmt(fnum(a.get("rmse_mean"))), fmt(fnum(a.get("rmse_std"))),
                                                           fmt(fnum(a.get("mae_mean"))), fmt(fnum(a.get("tau5_outage_f1_mean"))),
                                                           fmt(fnum(a.get("tau8_outage_f1_mean"))), fmt(fnum(a.get("tau10_outage_f1_mean")))))
            if parts:
                ma = macro.get((m, "loco", 2000))
                print("%-8s %s | macro %s" % (m, " ; ".join(parts), fmt(fnum(ma.get("rmse_mean"))) if ma else "NA"))
        print("")
        print("-- within-city N=2000 (mean+-std over 5 folds): RMSE+-std / MAE / F1@5 --")
        for m in MODELS:
            parts = []
            for city in ("Chicago", "SaoPaulo", "Tokyo"):
                a = idx.get((m, "within", city, 2000))
                if a:
                    parts.append("%s %s+-%s/%s/%s" % (city[:3], fmt(fnum(a.get("rmse_mean"))), fmt(fnum(a.get("rmse_std"))),
                                                     fmt(fnum(a.get("mae_mean"))), fmt(fnum(a.get("tau5_outage_f1_mean")))))
            if parts:
                print("%-8s %s" % (m, " ; ".join(parts)))
    else:
        # print: keep the last 55 lines so Result is compact
        for line in L[-55:]:
            print(line)


if __name__ == "__main__":
    main()
