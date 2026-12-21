#!/usr/bin/env python3
"""Block 1: list the repo's own routing/benchmark code."""
import os
REPO = r"D:\Documets\GitHub\6G-propagation-modeling"
out = []
code = []
for dp, dn, fn in os.walk(REPO):
    dn[:] = [d for d in dn if d not in (".git", "__pycache__", "node_modules")]
    for f in fn:
        if f.lower().endswith((".m", ".py", ".mlx")):
            code.append(os.path.join(dp, f).replace(REPO + "\\", ""))
out.append("repo code files: %d" % len(code))
key = ("kbs", "benchmark", "rooftop", "dijkstra", "hardsinr", "astar", "corridor", "routing")
sel = [c for c in code if any(k in c.lower() for k in key)]
out.append("matching: %d" % len(sel))
for c in sel[:26]:
    out.append("  " + c[-120:])
tops = sorted(set(c.split("\\")[0] for c in code))
out.append("top dirs: " + ", ".join(tops[:20]))
print("\n".join(out[-40:]))
