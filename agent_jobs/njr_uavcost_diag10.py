#!/usr/bin/env python3
"""Block 1: locate the benchmark's own planner source in the deposits or the repo."""
import os, re
WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ROOTS = [os.path.join(WORK, "deposits"), os.path.join(WORK, "njrb"),
         r"D:\Documets\GitHub\6G-propagation-modeling"]
EXT = (".m", ".py", ".ipynb", ".r", ".jl", ".mlx", ".txt", ".md", ".json", ".yaml", ".yml")
out = []
hits = []
codefiles = []
for root in ROOTS:
    if not os.path.isdir(root):
        out.append("MISSING %s" % root); continue
    n = 0
    for dp, dn, fn in os.walk(root):
        dn[:] = [d for d in dn if d not in (".git", "__pycache__", "node_modules")]
        for f in fn:
            if f.lower().endswith(EXT):
                p = os.path.join(dp, f); n += 1
                if f.lower().endswith((".m", ".py", ".ipynb", ".r", ".jl")):
                    codefiles.append(p)
    out.append("%s : %d text/code files" % (root, n))
out.append("code files (m/py/ipynb/r/jl): %d" % len(codefiles))
pat = re.compile(r"dijkstra|hardsinrastar|geometricastar|swastar|neighbou?r|corner", re.I)
for p in codefiles:
    try:
        s = open(p, "r", errors="replace").read()
    except Exception:
        continue
    ms = [m.start() for m in pat.finditer(s)]
    if ms:
        hits.append((len(ms), p, s))
hits.sort(key=lambda t: -t[0])
out.append("--- files mentioning a planner/neighbour term (top 8 of %d) ---" % len(hits))
for c, p, s in hits[:8]:
    out.append("%3d hits  %s" % (c, p.replace(WORK, "work")))
out.append("--- snippets ---")
for c, p, s in hits[:4]:
    for m in list(pat.finditer(s))[:3]:
        a = max(0, m.start() - 90); b = min(len(s), m.end() + 140)
        out.append("%s :: %s" % (os.path.basename(p), s[a:b].replace("\n", " ").replace("\r", " ")[:230]))
print("\n".join(out[-40:]))
