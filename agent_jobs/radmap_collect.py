"""radmap_collect.py — collect frozen result JSONs into CSV tables + manifest (EXP deliverable)."""
import os, sys, json, glob, csv, time, hashlib, subprocess
import numpy as np
from radmap_common import (CITY_ORDER, THRESHOLDS, radmap_dir, out_dir, save_json, load_json,
                           sha256_file, volume_path)

T0 = time.time()
HERE = os.path.dirname(os.path.abspath(__file__))


def log(*a):
    print(*a, flush=True)


def git_head():
    try:
        repo = os.path.dirname(HERE)
        r = subprocess.run(["git", "-C", repo, "rev-parse", "HEAD"], capture_output=True, text=True, timeout=30)
        return r.stdout.strip()
    except Exception:
        return None


def script_hashes():
    out = {}
    for f in ["radmap_common.py", "radmap_osm.py", "radmap_prep_inputs.py", "radmap_metrics.py",
              "radmap_models.py", "radmap_train.py", "radmap_baselines.py", "radmap_plan_eval.py",
              "radmap_collect.py", "radmap_job.py"]:
        p = os.path.join(HERE, f)
        if os.path.isfile(p):
            out[f] = sha256_file(p)
    return out


def main():
    rows = []
    for rp in sorted(glob.glob(os.path.join(radmap_dir("runs"), "*", "result.json"))):
        try:
            d = load_json(rp)
        except Exception:
            continue
        for r in d.get("rows", []):
            rows.append(r)
    log("result rows:", len(rows))
    if not rows:
        log("no results yet")
        return
    tables = radmap_dir("tables")
    sh = script_hashes()
    head = git_head()
    # ---------------- runs.csv
    def g(row, *keys, default=None):
        cur = row
        for k in keys:
            if not isinstance(cur, dict):
                return default
            cur = cur.get(k, None)
            if cur is None:
                return default
        return cur
    cols = ["run_id", "model_row", "model", "protocol", "city", "N", "fold", "seed", "n_source",
            "steps_run", "best_step", "best_val_rmse_db", "wall_s", "n_train_voxels", "n_val_voxels",
            "n_test_voxels", "rmse", "mae", "bias", "frac_outside_range"]
    for tau in THRESHOLDS:
        for m in ["boundary_mae", "misclass_rate", "outage_f1", "outage_precision", "outage_recall"]:
            cols.append("tau%g_%s" % (tau, m))
    cols += ["pred_path", "created"]
    with open(os.path.join(tables, "runs.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=cols, extrasaction="ignore")
        w.writeheader()
        for r in rows:
            rec = {k: r.get(k) for k in ["run_id", "model_row", "model", "protocol", "city", "N", "fold", "seed",
                                         "n_source", "steps_run", "best_step", "best_val_rmse_db", "wall_s",
                                         "n_train_voxels", "n_val_voxels", "n_test_voxels", "pred_path", "created"]}
            for k in ["rmse", "mae", "bias", "frac_outside_range"]:
                rec[k] = g(r, "metrics", k)
            for tau in THRESHOLDS:
                for m in ["boundary_mae", "misclass_rate", "outage_f1", "outage_precision", "outage_recall"]:
                    rec["tau%g_%s" % (tau, m)] = g(r, "metrics", "boundary", "tau%g" % tau, m)
            w.writerow(rec)
    # ---------------- per_altitude.csv
    with open(os.path.join(tables, "per_altitude.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["run_id", "model_row", "protocol", "city", "N", "fold", "seed", "z_index", "z_m", "rmse", "mae", "n"])
        for r in rows:
            zr = g(r, "metrics", "per_z_rmse", default=[]) or []
            zm = g(r, "metrics", "per_z_mae", default=[]) or []
            zn = g(r, "metrics", "per_z_n", default=[]) or []
            for iz in range(len(zr)):
                w.writerow([r.get("run_id"), r.get("model_row"), r.get("protocol"), r.get("city"), r.get("N"),
                            r.get("fold"), r.get("seed"), iz, 1.5 + 2.0 * iz, zr[iz], zm[iz], zn[iz]])
    # ---------------- planning.csv
    pcols = ["model_row", "protocol", "city", "N", "seed", "tau", "n_pairs_total", "n_pairs_used",
             "n_excluded_no_true_route", "no_route_count", "fr", "raw_feasible", "gmin_mean", "gmin_median",
             "gmin_p5", "rho_mean", "rho_median", "rho_p95", "frac_rho_le_1p10"]
    plan_rows = []
    for pp in sorted(glob.glob(os.path.join(radmap_dir("planning"), "*.json"))):
        if os.path.basename(pp).startswith("ref_"):
            continue
        d = load_json(pp)
        if not d or "tau_results" not in d:
            continue
        for tr in d["tau_results"]:
            rec = {k: tr.get(k, d.get(k)) for k in pcols}
            for k in ("model_row", "protocol", "city", "N", "seed"):
                rec[k] = d.get(k)
            rec["tau"] = tr.get("tau")
            plan_rows.append(rec)
    with open(os.path.join(tables, "planning.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=pcols, extrasaction="ignore")
        w.writeheader()
        for rec in plan_rows:
            w.writerow(rec)
    # ---------------- aggregate.csv (mean/std across folds or seeds)
    def key_of(r):
        return (r["model_row"], r["protocol"], r["city"], int(r["N"]))
    groups = {}
    for r in rows:
        groups.setdefault(key_of(r), []).append(r)
    pgroups = {}
    for rec in plan_rows:
        pgroups.setdefault((rec["model_row"], rec["protocol"], rec["city"], int(rec["N"]), float(rec["tau"])), []).append(rec)
    agg = []
    for (model_row, protocol, city, N), rs in sorted(groups.items()):
        def ms(fn):
            vals = []
            for r in rs:
                try:
                    v = fn(r)
                    if v is not None and np.isfinite(v):
                        vals.append(float(v))
                except Exception:
                    pass
            if not vals:
                return None, None, 0
            return float(np.mean(vals)), float(np.std(vals)), len(vals)
        rec = {"model_row": model_row, "protocol": protocol, "city": city, "N": N,
               "n_runs": len(rs), "agg_unit": "folds" if protocol == "within" else "seeds"}
        for name, fn in [("rmse", lambda r: g(r, "metrics", "rmse")),
                         ("mae", lambda r: g(r, "metrics", "mae")),
                         ("frac_outside_range", lambda r: g(r, "metrics", "frac_outside_range"))]:
            mu, sd, n = ms(fn)
            rec[name + "_mean"] = mu; rec[name + "_std"] = sd; rec[name + "_n"] = n
        for tau in THRESHOLDS:
            for m in ["boundary_mae", "misclass_rate", "outage_f1"]:
                mu, sd, n = ms(lambda r, tau=tau, m=m: g(r, "metrics", "boundary", "tau%g" % tau, m))
                rec["tau%g_%s_mean" % (tau, m)] = mu
                rec["tau%g_%s_std" % (tau, m)] = sd
        for tau in THRESHOLDS:
            ps = pgroups.get((model_row, protocol, city, N, float(tau)), [])
            for m in ["fr", "raw_feasible", "gmin_mean", "rho_mean", "frac_rho_le_1p10", "no_route_count"]:
                vals = [float(p[m]) for p in ps if p.get(m) is not None]
                rec["tau%g_plan_%s_mean" % (tau, m)] = float(np.mean(vals)) if vals else None
                rec["tau%g_plan_%s_std" % (tau, m)] = float(np.std(vals)) if vals else None
        agg.append(rec)
    # macro-average across cities (labelled)
    macro = []
    by_mpn = {}
    for rec in agg:
        by_mpn.setdefault((rec["model_row"], rec["protocol"], rec["N"]), []).append(rec)
    for (model_row, protocol, N), recs in sorted(by_mpn.items()):
        mrec = {"model_row": model_row, "protocol": protocol, "city": "MACRO_AVG", "N": N,
                "n_runs": sum(r["n_runs"] for r in recs), "agg_unit": "macro_avg_cities",
                "n_cities": len(recs), "cities": ";".join(r["city"] for r in recs)}
        for k in recs[0].keys():
            if k.endswith("_mean"):
                vals = [r[k] for r in recs if r.get(k) is not None]
                mrec[k] = float(np.mean(vals)) if vals else None
            elif k.endswith("_std"):
                mrec[k] = None
        macro.append(mrec)
    allcols = sorted(set().union(*[set(r.keys()) for r in agg + macro]))
    ordered = ["model_row", "protocol", "city", "N", "n_runs", "agg_unit", "n_cities", "cities"] + \
              [c for c in allcols if c not in ("model_row", "protocol", "city", "N", "n_runs", "agg_unit", "n_cities", "cities")]
    with open(os.path.join(tables, "aggregate.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=ordered, extrasaction="ignore")
        w.writeheader()
        for r in agg + macro:
            w.writerow(r)
    # ---------------- manifest.csv
    man_path = os.path.join(tables, "manifest.csv")
    mcols = ["run_id", "model_row", "protocol", "city", "N", "fold", "seed", "n_source", "steps_run",
             "best_val_rmse_db", "wall_s", "git_commit", "script_sha_radmap_train", "script_sha_radmap_models",
             "script_sha_radmap_metrics", "torch_version", "gpu", "device", "volume_sha256", "pred_path", "created"]
    vol_sha = {}
    with open(man_path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=mcols, extrasaction="ignore")
        w.writeheader()
        for r in rows:
            k = (r["city"], int(r["N"]))
            if k not in vol_sha:
                vp = volume_path(r["city"], int(r["N"]))
                vol_sha[k] = sha256_file(vp) if vp else None
            rec = dict(r)
            rec["git_commit"] = head
            rec["script_sha_radmap_train"] = sh.get("radmap_train.py")
            rec["script_sha_radmap_models"] = sh.get("radmap_models.py")
            rec["script_sha_radmap_metrics"] = sh.get("radmap_metrics.py")
            rec["volume_sha256"] = vol_sha[k]
            w.writerow(rec)
    # copy to artifact dir
    try:
        import shutil
        tdir = os.path.join(out_dir(), "tables")
        os.makedirs(tdir, exist_ok=True)
        for f in ["runs.csv", "per_altitude.csv", "planning.csv", "aggregate.csv", "manifest.csv"]:
            shutil.copy2(os.path.join(tables, f), os.path.join(tdir, f))
    except Exception:
        pass
    # ---------------- console summary
    log("\n=== SUMMARY collect ===")
    log("rows %d; planning rows %d; tables in %s" % (len(rows), len(plan_rows), tables))
    models = sorted(set(r["model_row"] for r in rows))
    log("models: %s" % models)
    log("-- headline N=2000 RMSE (mean over folds/seeds) --")
    for rec in agg:
        if rec["N"] == 2000 and rec.get("rmse_mean") is not None:
            log("%-10s %-6s %-8s rmse %6.3f +- %5.3f  f1@5 %.3f  FR@5 %s" % (
                rec["model_row"], rec["protocol"], rec["city"], rec["rmse_mean"], rec["rmse_std"] or 0,
                rec.get("tau5_outage_f1_mean") or float("nan"),
                ("%.3f" % rec["tau5_plan_fr_mean"]) if rec.get("tau5_plan_fr_mean") is not None else "NA"))
    log("elapsed_s %.1f" % (time.time() - T0))


if __name__ == "__main__":
    main()
