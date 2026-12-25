"""radmap_plan_eval.py — planning-aware evaluation on frozen predictions (TH-1 section 5)."""
import os, sys, json, glob, time, argparse
import numpy as np
from radmap_common import (CITY_ORDER, THRESHOLDS, radmap_dir, out_dir, save_json, load_json,
                           fold_strip_mask, pred_path, run_plan)
from radmap_metrics import (GridPlanner, evaluate_planning, case_paths_by_city_tau, load_kbs_case)

T0 = time.time()


def log(*a):
    print(*a, flush=True)


def load_volume(city, N):
    inp = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_%d.npz" % (city, N))
    z = np.load(inp)
    return {"Y": z["Y_dB"].astype(np.float32), "valid": z["valid_mask"].astype(bool),
            "xVec": z["xVec"].astype(float), "yVec": z["yVec"].astype(float), "zVec": z["zRefined"].astype(float)}


def gather_groups():
    """Find completed result rows grouped by (model_row, protocol, city, N, seed)."""
    groups = {}
    for rp in sorted(glob.glob(os.path.join(radmap_dir("runs"), "*", "result.json"))):
        try:
            d = load_json(rp)
        except Exception:
            continue
        for row in d.get("rows", []):
            if row.get("model") in ("idw", "kriging") and row.get("protocol") != "within":
                continue
            key = (row["model_row"], row["protocol"], row["city"], int(row["N"]), int(row.get("seed", 0)))
            groups.setdefault(key, []).append(row)
    return groups


def stitch_within(rows):
    """Stitch the 5 fold predictions into a full volume using only each fold's test strip."""
    by_fold = {int(r["fold"]): r for r in rows}
    if any(k not in by_fold for k in range(5)):
        return None
    ref = by_fold[0]
    inp = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_%d.npz" % (ref["city"], ref["N"]))
    z = np.load(inp)
    valid = z["valid_mask"].astype(bool)
    ny, nx, nz = valid.shape
    out = np.full((ny, nx, nz), np.nan, dtype=np.float32)
    for k in range(5):
        pred = np.load(pred_path(by_fold[k]["pred_key"])).astype(np.float32)
        strip = fold_strip_mask(ny, nx, k)
        strip3 = np.broadcast_to(strip[:, :, None], out.shape)
        out[strip3] = pred[strip3]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--budget_s", type=float, default=1800.0)
    args = ap.parse_args()
    groups = gather_groups()
    cases = case_paths_by_city_tau()
    plan_index = {}
    for i, spec in enumerate(run_plan()):
        plan_index[(spec["model"], spec["protocol"], spec["city"], spec["N"], spec["fold"], spec["seed"])] = i
    work = []
    for (model_row, protocol, city, N, seed), rows in groups.items():
        key = "%s__%s__%s__N%d__s%d" % (model_row, protocol, city, N, seed)
        if os.path.isfile(os.path.join(radmap_dir("planning"), key + ".json")):
            continue
        if protocol == "within":
            if len(rows) < 5:
                continue
            if model_row not in ("idw", "kriging") and any(int(r["fold"]) not in range(5) for r in rows):
                continue
        work.append((N, protocol, city, seed, model_row, key, rows))
    work.sort(key=lambda w: (0 if w[0] == 2000 else 1, 0 if w[1] == "loco" else 1, w[2], w[4]))
    log("pending planning groups: %d" % len(work))
    done = 0
    errors = {}
    vol_cache = {}
    planner_cache = {}
    for (N, protocol, city, seed, model_row, key, rows) in work:
        if time.time() - T0 > args.budget_s:
            log("planning budget exhausted")
            break
        if city not in [c for c in CITY_ORDER]:
            continue
        try:
            vkey = (city, N)
            if vkey not in vol_cache:
                vol_cache[vkey] = load_volume(city, N)
            vol = vol_cache[vkey]
            true = vol["Y"]; valid = vol["valid"]
            if protocol == "within":
                pred = stitch_within(rows)
                if pred is None:
                    continue
            else:
                pred = np.load(pred_path(rows[0]["pred_key"])).astype(np.float32)
            tau_results = []
            for tau in THRESHOLDS:
                case_path = cases.get((city, tau))
                if case_path is None:
                    tau_results.append({"city": city, "tau": float(tau), "note": "no case file"})
                    continue
                case = load_kbs_case(case_path)
                obs = case.get("obs")
                if obs is not None and obs.shape != true.shape:
                    obs = None
                vmask = valid if obs is None else (valid & (~obs))
                pkey = (city, N, tau)
                if pkey not in planner_cache:
                    ref_path = os.path.join(radmap_dir("planning"), "ref_%s_N%d_t%g.json" % (city, N, tau))
                    ref_routes = load_json(ref_path, None)
                    if ref_routes is None:
                        ref_routes = {}
                        planner = GridPlanner(true, vmask, tau)
                        planner_cache[pkey] = (planner, ref_routes, ref_path)
                    else:
                        planner = GridPlanner(true, vmask, tau)
                        # keep only well-formed cached reference routes (must carry 'L')
                        ref_routes = {int(k): v for k, v in ref_routes.items()
                                      if isinstance(v, dict) and "L" in v}
                        planner_cache[pkey] = (planner, ref_routes, ref_path)
                planner, ref_routes, ref_path = planner_cache[pkey]
                t1 = time.time()
                r = evaluate_planning(pred, true, vmask, city, tau, case, planner=planner, ref_routes=ref_routes)
                save_json({str(k): v for k, v in ref_routes.items()}, ref_path)
                r["eval_s"] = time.time() - t1
                r["pred_key"] = key
                r["model_row"] = model_row
                r["protocol"] = protocol
                r["N"] = N
                r["seed"] = seed
                # keep per-pair details out of the summary file to keep it small? keep them
                tau_results.append(r)
                log("PLAN %s tau=%g pairs=%s FR=%s raw=%s rho_mean=%s gmin_mean=%s noroute=%s t=%.1fs" % (
                    key, tau, r.get("n_pairs_used"), _fmt(r.get("fr")), _fmt(r.get("raw_feasible")),
                    _fmt(r.get("rho_mean")), _fmt(r.get("gmin_mean")), r.get("no_route_count"), r["eval_s"]))
            save_json({"key": key, "model_row": model_row, "protocol": protocol, "city": city,
                       "N": N, "seed": seed, "tau_results": tau_results,
                       "created": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())},
                      os.path.join(radmap_dir("planning"), key + ".json"))
            done += 1
        except Exception as e:
            import traceback
            traceback.print_exc()
            log("planning ERROR %s: %r" % (key, e))
            ek = "%s: %s" % (type(e).__name__, str(e)[:140])
            errors[ek] = errors.get(ek, 0) + 1
    log("\n=== SUMMARY planning ===")
    log("evaluated_groups %d; elapsed_s %.1f" % (done, time.time() - T0))
    if errors:
        log("errors %d groups:" % sum(errors.values()))
        for ek, cnt in sorted(errors.items(), key=lambda kv: -kv[1])[:6]:
            log("  %dx %s" % (cnt, ek))
    try:
        save_json({"evaluated_groups": done, "errors": errors, "elapsed_s": time.time() - T0},
                  os.path.join(out_dir(), "radmap_plan_status.json"))
    except Exception:
        pass


def _fmt(x):
    return "%.3f" % x if isinstance(x, (int, float)) and np.isfinite(x) else str(x)


if __name__ == "__main__":
    main()
