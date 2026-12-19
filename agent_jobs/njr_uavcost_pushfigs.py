#!/usr/bin/env python3
"""Copy the generated figures into the repository and push them to GitHub."""
import os, shutil, subprocess

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
REPO = r"D:\Documets\GitHub\6G-propagation-modeling"
SRC = os.path.join(WORK, "uavcost", "fig")
DST = os.path.join(REPO, "agent_jobs", "figs")
out = []
os.makedirs(DST, exist_ok=True)
for f in ["Fig1_power_by_method.png", "Fig2_switches_vs_dft.png", "Fig3_altitude.png", "uavcost_routes_final.csv"]:
    s = os.path.join(SRC, f)
    if os.path.exists(s):
        shutil.copy2(s, os.path.join(DST, f))
        out.append("copied %s %d bytes" % (f, os.path.getsize(s)))
    else:
        out.append("MISSING %s" % f)
def run(args):
    p = subprocess.run(args, cwd=REPO, capture_output=True, text=True, timeout=180)
    out.append("$ %s -> %d" % (" ".join(args[:3]), p.returncode))
    tail = (p.stdout + p.stderr).strip().splitlines()[-4:]
    out.extend("   " + t[:160] for t in tail)
run(["git", "add", "agent_jobs/figs"])
run(["git", "commit", "-m", "Add generated figures 1-3 and per-route cost table"])
run(["git", "push", "origin", "HEAD:main"])
run(["git", "log", "--oneline", "-1"])
print("\n".join(out[-22:]))
