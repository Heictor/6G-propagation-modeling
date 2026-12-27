"""radmap_snapshot.py — off-machine snapshot of radmap results to branch radmap-exp-snapshots.

Copies work/radmap/tables/*.csv, per-run result.json/error.json, compact telemetry summaries
(config + eval + final records, not per-step), the authoritative inputs manifest
(work/radmap/inputs/radmap_inputs_manifest.json, explicit path), the superseded N0-30kHz runs
(work/radmap/runs_superseded/n0_30khz/), and a manifest of prediction files (names, bytes, sha256)
into <repo>/results/radmap_exp_v1/snapshot/, commits and force-pushes that commit to
refs/heads/radmap-exp-snapshots, then resets the local checkout to origin/main.
Read-only with respect to the work tables and predictions.
"""
import os, sys, glob, json, shutil, subprocess, time, csv

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from radmap_common import radmap_dir, work_root, sha256_file

DST_REL = os.path.join("results", "radmap_exp_v1", "snapshot")
BRANCH = "radmap-exp-snapshots"


def run(args, timeout=240):
    p = subprocess.run(args, cwd=REPO, capture_output=True, text=True, timeout=timeout)
    tail = ((p.stdout or "") + "\n" + (p.stderr or "")).strip().splitlines()[-3:]
    return p.returncode, " | ".join(t[:200] for t in tail)


def telemetry_summary(src):
    """Return compact telemetry (config/eval/final records) from a JSONL file, or None."""
    try:
        keep = []
        with open(src, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                try:
                    rec = json.loads(line)
                except Exception:
                    continue
                if rec.get("type") in ("config", "eval", "final"):
                    keep.append(rec)
        return keep if keep else None
    except Exception:
        return None


def main():
    dst = os.path.join(REPO, DST_REL)
    for sub in ("tables", "runs", "telemetry", "telemetry_rerun", "runs_superseded_n0_30khz"):
        os.makedirs(os.path.join(dst, sub), exist_ok=True)
    n = {"tables": 0, "runs": 0, "errors": 0, "preds": 0, "preds_bytes": 0,
         "telemetry": 0, "telemetry_rerun": 0, "superseded": 0}
    for p in sorted(glob.glob(os.path.join(radmap_dir("tables"), "*.csv"))):
        shutil.copy2(p, os.path.join(dst, "tables", os.path.basename(p)))
        n["tables"] += 1
    for p in sorted(glob.glob(os.path.join(radmap_dir("runs"), "*", "result.json"))):
        rid = os.path.basename(os.path.dirname(p))
        shutil.copy2(p, os.path.join(dst, "runs", rid + ".json"))
        n["runs"] += 1
    errs = []
    for p in sorted(glob.glob(os.path.join(radmap_dir("runs"), "*", "error.json"))):
        rid = os.path.basename(os.path.dirname(p))
        errs.append(rid)
        try:
            shutil.copy2(p, os.path.join(dst, "runs", rid + ".error.json"))
            n["errors"] += 1
        except Exception:
            pass
    # compact telemetry summaries (per-step records stay on the workstation)
    for p in sorted(glob.glob(os.path.join(radmap_dir("runs"), "*", "telemetry.jsonl"))):
        rid = os.path.basename(os.path.dirname(p))
        recs = telemetry_summary(p)
        if recs:
            with open(os.path.join(dst, "telemetry", rid + ".json"), "w", encoding="utf-8") as f:
                json.dump(recs, f)
            n["telemetry"] += 1
    for p in sorted(glob.glob(os.path.join(radmap_dir("telemetry_rerun"), "*", "telemetry.jsonl"))):
        rid = os.path.basename(os.path.dirname(p))
        recs = telemetry_summary(p)
        if recs:
            with open(os.path.join(dst, "telemetry_rerun", rid + ".json"), "w", encoding="utf-8") as f:
                json.dump(recs, f)
            n["telemetry_rerun"] += 1
    # superseded N0-30kHz runs: list + per-run result JSONs archived (never deleted) on the workstation
    sup = []
    for p in sorted(glob.glob(os.path.join(radmap_dir("runs_superseded", "n0_30khz"), "*", "result.json"))):
        rid = os.path.basename(os.path.dirname(p))
        sup.append(rid)
        try:
            shutil.copy2(p, os.path.join(dst, "runs_superseded_n0_30khz", rid + ".json"))
            n["superseded"] += 1
        except Exception:
            pass
    with open(os.path.join(dst, "runs_superseded_n0_30khz", "superseded_manifest.json"), "w", encoding="utf-8") as f:
        json.dump({"reason": "SCS corrected 30 kHz -> 15 kHz; N0 -72.2769 -> -75.2872 dBm; "
                             "PI-FNO/TL-PINN runs archived and retrained",
                   "n_superseded": len(sup), "run_ids": sup}, f, indent=1)
    # authoritative inputs manifest: explicit path under work/radmap/inputs
    manifest_path = os.path.join(radmap_dir("inputs"), "radmap_inputs_manifest.json")
    manifest_copied = False
    if os.path.isfile(manifest_path):
        shutil.copy2(manifest_path, os.path.join(dst, "radmap_inputs_manifest.json"))
        manifest_copied = True
    # predictions manifest: arrays stay on the workstation, only names/sizes/hashes are committed
    rows = []
    for p in sorted(glob.glob(os.path.join(radmap_dir("preds"), "*.npy"))):
        sz = os.path.getsize(p)
        rows.append((os.path.basename(p), sz, sha256_file(p)))
        n["preds"] += 1
        n["preds_bytes"] += sz
    with open(os.path.join(dst, "preds_manifest.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["file", "bytes", "sha256"])
        for r in rows:
            w.writerow(r)
    status = {"snapshot_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
              "tables": n["tables"], "run_results": n["runs"], "run_errors": n["errors"],
              "pred_files": n["preds"], "pred_bytes": n["preds_bytes"], "error_runs": errs,
              "telemetry_summaries": n["telemetry"], "telemetry_rerun_summaries": n["telemetry_rerun"],
              "superseded_n0_30khz_runs": n["superseded"],
              "inputs_manifest_copied": manifest_copied,
              "inputs_manifest_path": manifest_path,
              "inputs_manifest_sha256": sha256_file(manifest_path) if manifest_copied else None,
              "note": "prediction .npy arrays and per-step telemetry JSONL stay on the workstation; "
                      "this branch holds tables, per-run result JSONs, compact telemetry summaries "
                      "(config + eval + final), superseded N0-30kHz run results, the authoritative "
                      "inputs manifest and prediction hashes"}
    with open(os.path.join(dst, "snapshot_status.json"), "w", encoding="utf-8") as f:
        json.dump(status, f, indent=1)
    log = []
    run(["git", "fetch", "origin"])
    rc, msg = run(["git", "add", "-f", DST_REL])
    log.append("add rc=%d %s" % (rc, msg))
    rc, msg = run(["git", "diff", "--cached", "--quiet"])
    pushed = False
    if rc == 0:
        log.append("no changes to snapshot")
    else:
        rc, msg = run(["git", "commit", "-m", "radmap snapshot: tables + %d run results + pred manifest" % n["runs"]])
        log.append("commit rc=%d %s" % (rc, msg))
        if rc == 0:
            rc, msg = run(["git", "push", "--force", "origin", "HEAD:refs/heads/" + BRANCH])
            log.append("push rc=%d %s" % (rc, msg))
            pushed = (rc == 0)
    run(["git", "fetch", "origin"])
    rc, msg = run(["git", "reset", "--hard", "origin/main"])
    log.append("reset rc=%d %s" % (rc, msg))
    rc, msg = run(["git", "rev-parse", "HEAD"])
    log.append("HEAD %s" % msg)
    print("\n".join(log))
    print("=== SUMMARY snapshot ===")
    print("tables %d | run results %d | errors %d | pred files %d (%.1f MB, hashed only) | telemetry %d | telemetry_rerun %d | superseded %d | manifest_copied %s" % (
        n["tables"], n["runs"], n["errors"], n["preds"], n["preds_bytes"] / 1e6,
        n["telemetry"], n["telemetry_rerun"], n["superseded"], manifest_copied))
    print("branch %s pushed=%s dest %s" % (BRANCH, pushed, dst))


if __name__ == "__main__":
    main()
