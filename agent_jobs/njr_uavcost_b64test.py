#!/usr/bin/env python3
"""Measure figure file sizes and test how much base64 survives in the job Result."""
import os, glob, base64

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
dirs = glob.glob(os.path.join(WORK, "out", "*"))
hits = []
for d in dirs:
    for f in glob.glob(os.path.join(d, "*.png")):
        hits.append(f)
out = []
for f in sorted(hits):
    out.append("%s %d" % (os.path.basename(f), os.path.getsize(f)))
print("\n".join(out))
if hits:
    big = max(hits, key=os.path.getsize)
    b = base64.b64encode(open(big, "rb").read()).decode()
    print("FILE %s B64LEN %d" % (os.path.basename(big), len(b)))
    N = min(len(b), 60000)
    print("B64BEGIN")
    for i in range(0, N, 200):
        print(b[i:i + 200])
    print("B64END len=%d" % N)
