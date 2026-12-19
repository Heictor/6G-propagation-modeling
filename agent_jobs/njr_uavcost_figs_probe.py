#!/usr/bin/env python3
"""Probe the runner machine for the artifacts behind the five manuscript figures.

Read-only. Prints a bounded report: the runner environment, whether the Python
interpreter that runs this job has matplotlib/numpy/pandas, and every figure,
cost table, planner table or selection table that exists on disk.
"""
import os
import sys

CAP = 60
WORK = r"C:\Users\Heictor\.notion-job-runner\work"


def show(title, items, n=CAP):
    items = list(items)
    print("== %s (%d) ==" % (title, len(items)))
    for p in items[:n]:
        try:
            sz = os.path.getsize(p)
        except OSError:
            sz = -1
        print("  %10d  %s" % (sz, p))
    if len(items) > n:
        print("  ... %d more" % (len(items) - n))
    print()


def walk(root, needles, maxdepth=7):
    hits = []
    root = os.path.abspath(root)
    if not os.path.isdir(root):
        return hits
    base = root.rstrip(os.sep).count(os.sep)
    for dp, dn, fn in os.walk(root):
        if dp.count(os.sep) - base > maxdepth:
            dn[:] = []
            continue
        for f in fn:
            lf = f.lower()
            if any(k in lf for k in needles):
                hits.append(os.path.join(dp, f))
    return sorted(hits)


def top(root, n=40):
    try:
        return sorted(os.listdir(root))[:n]
    except OSError as exc:
        return ["<%s>" % exc]


def main():
    print("cwd: %s" % os.getcwd())
    print("python: %s" % sys.version.replace("\n", " "))
    keys = sorted(k for k in os.environ if k.upper().startswith("NJR"))
    print("env NJR_*: %s" % keys)
    for k in keys:
        print("   %s = %s" % (k, os.environ[k]))
    print()

    print("== modules ==")
    for mod in ("numpy", "matplotlib", "pandas", "scipy"):
        try:
            m = __import__(mod)
            print("  %-12s %s" % (mod, getattr(m, "__version__", "?")))
        except Exception as exc:  # noqa: BLE001
            print("  %-12s MISSING (%s)" % (mod, exc))
    print()

    print("== work dir (top level) ==")
    for name in top(WORK):
        print("   %s" % name)
    print()
    print("== downloads (top level) ==")
    for name in top(os.path.join(WORK, "downloads")):
        print("   %s" % name)
    print()
    print("== out (top level) ==")
    for name in top(os.path.join(WORK, "out")):
        print("   %s" % name)
    print()

    show("png figures under work", walk(WORK, [".png"]))
    show("csv under work (cost/planner/selection/route/metric)",
         walk(WORK, ["cost", "planner", "selection", "route", "metric", "pair"]))
    show("mat under work (per-route / cost)",
         walk(WORK, ["cost", "planner", "selection"]))
    show("figures anywhere in the repo", walk(os.getcwd(), [".png"]))


if __name__ == "__main__":
    main()
