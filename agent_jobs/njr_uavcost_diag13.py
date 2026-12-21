#!/usr/bin/env python3
"""Block 1: list src/ files of the repo and find the Dijkstra / move-set definition."""
import os, re
REPO = r"D:\Documets\GitHub\6G-propagation-modeling"
SRC = os.path.join(REPO, "src")
out = []
files = []
for dp, dn, fn in os.walk(SRC):
    for f in fn:
        if f.lower().endswith(".m"):
            files.append(os.path.join(dp, f))
out.append("src .m files: %d" % len(files))
for f in sorted(files):
    out.append("  " + os.path.relpath(f, REPO))
pat = re.compile(r"function\s+\w+\s*=\s*\w*[Dd]ijkstra|function\s+\w*[Dd]ijkstra|dijkstra", re.I)
out.append("--- files defining/mentioning dijkstra ---")
for f in sorted(files):
    s = open(f, "r", errors="replace").read()
    if pat.search(s):
        out.append("  %s (%d chars)" % (os.path.relpath(f, REPO), len(s)))
print("\n".join(out[-40:]))
