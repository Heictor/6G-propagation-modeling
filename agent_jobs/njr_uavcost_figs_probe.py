#!/usr/bin/env python3
"""Short probe: which figure inputs exist on the runner machine, and is matplotlib there."""
import os
import sys

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
REPO = r"D:\Documets\GitHub\6G-propagation-modeling"
SKIP = ("\\deposits\\", "\\downloads\\", "\\.git\\")
rep = []
rep.append("python %s" % sys.version.split()[0])
for m in ("numpy", "matplotlib", "pandas", "scipy"):
    try:
        mod = __import__(m)
        rep.append("  %-11s %s" % (m, getattr(mod, "__version__", "?")))
    except Exception as exc:  # noqa: BLE001
        rep.append("  %-11s MISSING" % m)


def scan(root, needles, maxdepth=7):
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


for label, d in (("work", WORK), ("downloads", os.path.join(WORK, "downloads")), ("out", os.path.join(WORK, "out")), ("repo", REPO)):
    try:
        names = sorted(os.listdir(d))
        rep.append("%s (%d): %s" % (label, len(names), ", ".join(names[:14])))
    except OSError as exc:
        rep.append("%s: <%s>" % (label, exc))

for label, needles in (("png", [".png"]), ("csv", [".csv"]), ("cost/planner/selection", ["uavcost", "cost", "planner", "selection"])):
    h = scan(WORK, needles)
    rep.append("%s: %d" % (label, len(h)))
    for p in h[:6]:
        rep.append("    %s" % p)

try:
    rep.append("repo agent_jobs: " + ", ".join(sorted(os.listdir(os.path.join(REPO, "agent_jobs")))[:30]))
except OSError as exc:
    rep.append("repo agent_jobs: <%s>" % exc)

print("\n".join(rep[:40]))
