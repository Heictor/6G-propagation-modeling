"""radmap_snapshot.py — off-machine snapshot of radmap results to branch radmap-exp-snapshots.

Copies work/radmap/tables/*.csv, per-run result.json/error.json, compact telemetry summaries
(config + eval + final records, not per-step), the inputs manifest and a manifest of prediction
files (names, bytes, sha256) into <repo>/results/radmap_exp_v1/snapshot/, commits and
force-pushes that commit to refs/heads/radmap-exp-snapshots, then resets the local checkout to
origin/main so later git pull --ff-only stays clean.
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
    for sub in ("tables", "runs", "telemetry", "telemetry_rerun"):
        os.makedirs(os.path.join(dst, sub), exist_ok=True)
    n = {"tables": 0, "runs": 0, "errors": 0, "preds": 0, "preds_bytes": 0, "telemetry": 0, "telemetry_rerun": 0}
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
    # inputs manifest written by radmap_prep_inputs.py (wherever it lives under the work root)
    for cand in glob.glob(os.path.join(work_root(), "**", "radmap_inputs_manifest.json"), recursive=True):
        try:
            shutil.copy2(cand, os.path.join(dst, "radmap_inputs_manifest.json"))
            break
        except Exception:
            pass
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
              "note": "prediction .npy arrays and per-step telemetry JSONL stay on the workstation; "
                      "this branch holds tables, per-run result JSONs, compact telemetry summaries "
                      "(config + eval + final) and prediction hashes"}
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
    print("tables %d | run results %d | errors %d | pred files %d (%.1f MB, hashed only) | telemetry %d | telemetry_rerun %d" % (
        n["tables"], n["runs"], n["errors"], n["preds"], n["preds_bytes"] / 1e6, n["telemetry"], n["telemetry_rerun"]))
    print("branch %s pushed=%s dest %s" % (BRANCH, pushed, dst))


if __name__ == "__main__":
    main()
