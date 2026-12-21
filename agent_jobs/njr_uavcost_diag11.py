#!/usr/bin/env python3
"""Block 1: list code files in the benchmark/routing deposit and the runner workspace."""
import os
WORK = r"C:\Users\Heictor\.notion-job-runner\work"
EXT = (".m", ".py", ".ipynb", ".r", ".jl", ".mlx")
out = []
for root in [os.path.join(WORK, "njrb"), os.path.join(WORK, "deposits")]:
    if not os.path.isdir(root):
        out.append("MISSING " + root); continue
    code = []
    for dp, dn, fn in os.walk(root):
        dn[:] = [d for d in dn if d not in (".git", "__pycache__")]
        for f in fn:
            if f.lower().endswith(EXT):
                code.append(os.path.join(dp, f).replace(root, "").lstrip("\\"))
    out.append("== %s : %d code files" % (os.path.basename(root), len(code)))
    for c in code[:18]:
        out.append("   " + c[-110:])
# also: any matlab/py file anywhere in WORK whose name names a planner
names = []
for dp, dn, fn in os.walk(WORK):
    dn[:] = [d for d in dn if d not in (".git", "__pycache__", "out")]
    for f in fn:
        low = f.lower()
        if low.endswith(EXT) and any(k in low for k in ("dijkstra", "hardsinr", "astar", "planner", "kbs")):
            names.append(os.path.join(dp, f).replace(WORK, "work"))
out.append("== planner-named files in work: %d" % len(names))
for c in names[:20]:
    out.append("   " + c[-120:])
print("\n".join(out[-40:]))
