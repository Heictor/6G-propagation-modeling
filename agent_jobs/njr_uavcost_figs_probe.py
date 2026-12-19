#!/usr/bin/env python3
"""Probe the runner machine for the artifacts behind the five manuscript figures.

Read-only. Prints only the tail of its report, because the runner keeps the last
lines of the log. Full report written to the work directory.
"""
import os
import sys

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
SKIP = ("\\deposits\\", "\\downloads\\", "\\.git\\")

rep = []
rep.append("python %s  cwd %s" % (sys.version.split()[0], os.getcwd()))
for m in ("numpy", "matplotlib", "pandas", "scipy"):
    try:
        mod = __import__(m)
        rep.append("  module %-11s %s" % (m, getattr(mod, "__version__", "?")))
    except Exception as exc:  # noqa: BLE001
        rep.append("  module %-11s MISSING (%s)" % (m, exc))


def walk(root, needles, maxdepth=8):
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
            p = os.path.join(dp, f)
            if any(s in p.lower() for s in SKIP):
                continue
            if any(k in f.lower() for k in needles):
                hits.append(p)
    return sorted(hits)


for sub in ("", "downloads", "out"):
    d = os.path.join(WORK, sub)
    try:
        names = sorted(os.listdir(d))[:20]
    except OSError as exc:
        names = ["<%s>" % exc]
    rep.append("== %s top level ==" % (sub or "work"))
    rep += ["   " + n for n in names]

for label, needles in (
    ("png", [".png"]),
    ("csv", [".csv"]),
    ("uavcost/cost/planner/selection", ["uavcost", "cost", "planner", "selection"]),
    ("mat", [".mat"]),
):
    h = walk(WORK, needles)
    rep.append("== %s: %d ==" % (label, len(h)))
    for p in h[:20]:
        try:
            sz = os.path.getsize(p)
        except OSError:
            sz = -1
        rep.append("  %10d %s" % (sz, p))
    if len(h) > 20:
        rep.append("   ... %d more" % (len(h) - 20))

aj = os.path.join(os.getcwd(), "agent_jobs")
try:
    rep.append("== agent_jobs == " + ", ".join(sorted(os.listdir(aj))[:40]))
except OSError as exc:
    rep.append("== agent_jobs == <%s>" % exc)

out = os.path.join(WORK, "uavcost_figs_probe.txt")
try:
    with open(out, "w") as fh:
        fh.write("\n".join(rep) + "\n")
    rep.append("full report: " + out)
except OSError as exc:
    rep.append("no write: %s" % exc)

print("\n".join(rep[-45:]))
