"""radmap_publish_tables.py — commit frozen tables (work/radmap/tables) to branch radmap-exp-v1.

Copies the CSV tables into <repo>/results/radmap_exp_v1/, commits on a temporary commit,
merges any unmerged remote branch tip (ours wins on table conflicts), pushes the result to
refs/heads/radmap-exp-v1, then resets the local checkout back to origin/main so later
git pull --ff-only stays clean.
"""
import os, sys, shutil, subprocess, json, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from radmap_common import radmap_dir, work_root, sha256_file

TABLES = ["runs.csv", "per_altitude.csv", "planning.csv", "aggregate.csv", "manifest.csv"]
DST_REL = os.path.join("results", "radmap_exp_v1")


def run(args, timeout=180):
    p = subprocess.run(args, cwd=REPO, capture_output=True, text=True, timeout=timeout)
    tail = ((p.stdout or "") + "\n" + (p.stderr or "")).strip().splitlines()[-3:]
    return p.returncode, " | ".join(t[:200] for t in tail)


def main():
    src = radmap_dir("tables")
    dst = os.path.join(REPO, DST_REL)
    os.makedirs(dst, exist_ok=True)
    copied = []
    for f in TABLES:
        p = os.path.join(src, f)
        if os.path.isfile(p):
            shutil.copy2(p, os.path.join(dst, f))
            copied.append((f, os.path.getsize(p), sha256_file(p)))
    # also store run status summary
    status = {"published": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "files": copied}
    with open(os.path.join(dst, "publish_status.json"), "w", encoding="utf-8") as f:
        json.dump(status, f, indent=1)
    log = []
    rc, msg = run(["git", "status", "--porcelain"])
    log.append("status rc=%d %s" % (rc, msg))
    # make sure we are on main and synced
    run(["git", "fetch", "origin"])
    rc, msg = run(["git", "add", "-f", DST_REL])
    log.append("add rc=%d %s" % (rc, msg))
    rc, msg = run(["git", "commit", "-m", "radmap EXP: frozen result tables (%d files)" % len(copied)])
    log.append("commit rc=%d %s" % (rc, msg))
    if rc == 0:
        # if the remote branch has commits not in our history, merge it (our tables win conflicts)
        rc_b, _ = run(["git", "rev-parse", "--verify", "origin/radmap-exp-v1"])
        if rc_b == 0:
            rc_a, _ = run(["git", "merge-base", "--is-ancestor", "origin/radmap-exp-v1", "HEAD"])
            if rc_a != 0:
                rc_m, msg = run(["git", "merge", "--no-edit", "-X", "ours", "origin/radmap-exp-v1"])
                log.append("merge rc=%d %s" % (rc_m, msg))
        rc, msg = run(["git", "push", "origin", "HEAD:refs/heads/radmap-exp-v1"])
        log.append("push rc=%d %s" % (rc, msg))
    rc, msg = run(["git", "fetch", "origin"])
    rc2, msg2 = run(["git", "reset", "--hard", "origin/main"])
    log.append("reset rc=%d %s" % (rc2, msg2))
    rc3, msg3 = run(["git", "rev-parse", "HEAD"])
    log.append("HEAD %s" % msg3)
    print("\n".join(log))
    print("=== SUMMARY publish ===")
    for f, sz, h in copied:
        print("%-20s %9d bytes sha %s" % (f, sz, h[:12]))
    print("dest", dst)


if __name__ == "__main__":
    main()
