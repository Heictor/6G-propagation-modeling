#!/usr/bin/env python3
"""Block 1: which move set reproduces the deposited lengths?  Block 2: where does the per-route gap sit?"""
import os, glob, math, heapq, time, zipfile
import h5py, numpy as np, pandas as pd
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
OUT = os.path.join(WORK, "uavcost")
out = []

# ---------------- Block 2: where does the per-route gap sit? ----------------
res = pd.read_csv(os.path.join(OUT, "uavcost_routes_final.csv"))
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int); bench["case"] = bench["CaseID"].astype(str)
b = bench[["case", "pair", "Method", "PlannerCost", "Length_m"]].rename(columns={"Method": "method"})
m = res.merge(b, on=["case", "pair", "method"], how="left")
out.append("PlannerCost: non-null %d  mean %.4g  min %.4g  max %.4g  corr with cost %.3f" % (
    int(m["PlannerCost"].notna().sum()), m["PlannerCost"].mean(), m["PlannerCost"].min(),
    m["PlannerCost"].max(), m[["PlannerCost", "cost"]].corr().iloc[0, 1]))
d = m[m["method"] == "Dijkstra"].copy()
out.append("Dijkstra routes %d  length<50 m %d  length<=2 m %d  length>=100 m %d" % (
    len(d), int((d["Length_m"] < 50).sum()), int((d["Length_m"] <= 2).sum()), int((d["Length_m"] >= 100).sum())))
out.append("all 1080: length<50 m %d  length<=2 m %d" % (
    int((m["Length_m"] < 50).sum()), int((m["Length_m"] <= 2).sum())))
d["bucket"] = pd.cut(d["Length_m"], [0, 50, 100, 300, 600, 900, 1200, 5000])
tot = d["cost"].sum()
out.append("Dijkstra cost by length bucket: n  meanL  per_km  infeas  share of total cost")
for bk, g in d.groupby("bucket", observed=True):
    out.append("  %-12s n=%3d L=%7.1f per_km=%5.3f infeas=%.3f share=%.3f" % (
        str(bk), len(g), g["Length_m"].mean(), g["per_km"].mean() / 1e6, g["infeas"].mean(), g["cost"].sum() / tot))
out.append("Dijkstra corr(infeas, Length) %.3f  corr(per_km, Length) %.3f  corr(cost, Length) %.3f" % (
    d["infeas"].corr(d["Length_m"]), d["per_km"].corr(d["Length_m"]), d["cost"].corr(d["Length_m"])))
d2 = d[d["Length_m"] >= 100]
out.append("Dijkstra >=100 m: mean cost %.3f (x1e6)  mean per_km %.3f  infeas %.3f" % (
    d2["cost"].mean() / 1e6, d2["per_km"].mean() / 1e6, d2["infeas"].mean()))

# ---------------- Block 1: move-set and free-set variants ----------------
axes = {}
with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in ("Chicago", "SaoPaulo", "Tokyo"):
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        if not os.path.exists(vp):
            with z.open(vn) as src, open(vp, "wb") as dst:
                dst.write(src.read())
        mm = loadmat(vp, squeeze_me=True)
        axes[city] = (np.asarray(mm["xVec"], float).ravel(), np.asarray(mm["yVec"], float).ravel(),
                      np.asarray(mm["zRefined"], float).ravel())

def offs(kind):
    O = []
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if dz == 0 and dx == 0 and dy == 0:
                    continue
                k = sum(1 for v in (dz, dx, dy) if v != 0)
                if kind == 6 and k != 1:
                    continue
                if kind == 18 and k == 3:
                    continue
                corners = []
                if k >= 2:
                    for cz in ([0, dz] if dz else [0]):
                        for cx in ([0, dx] if dx else [0]):
                            for cy in ([0, dy] if dy else [0]):
                                if (cz, cx, cy) in ((0, 0, 0), (dz, dx, dy)):
                                    continue
                                corners.append((cz, cx, cy))
                step = math.sqrt((dz * 2.0) ** 2 + (dx * 10.0) ** 2 + (dy * 10.0) ** 2)
                O.append((dz, dx, dy, step, corners))
    return O

def astar(free, start, goal, kind, lam=1e5, w=1000.0):
    nz, nx, ny = free.shape
    NX, NY = nx + 2, ny + 2
    N = (nz + 2) * NX * NY
    fr = np.zeros((nz + 2, nx + 2, ny + 2), bool)
    fr[1:-1, 1:-1, 1:-1] = free
    fr = fr.ravel()
    s = (start[2] + 1) * NX * NY + (start[0] + 1) * NY + (start[1] + 1)
    g = (goal[2] + 1) * NX * NY + (goal[0] + 1) * NY + (goal[1] + 1)
    gz, gx, gy = goal[2], goal[0], goal[1]
    lamc = lam + w
    gsc = np.full(N, np.inf)
    gsc[s] = 0.0
    parent = {}
    O = [(dz * NX * NY + dx * NY + dy, step, tuple(c[0] * NX * NY + c[1] * NY + c[2] for c in cor))
         for dz, dx, dy, step, cor in offs(kind)]
    h0 = lamc * math.sqrt(((start[2] - gz) * 2.0) ** 2 + ((start[0] - gx) * 10.0) ** 2 + ((start[1] - gy) * 10.0) ** 2)
    pq = [(h0, s)]
    closed = set()
    while pq:
        f, u = heapq.heappop(pq)
        if u in closed:
            continue
        if u == g:
            break
        closed.add(u)
        gu = gsc[u]
        for d, step, cor in O:
            v = u + d
            if not fr[v]:
                continue
            bad = False
            for c in cor:
                if not fr[u + c]:
                    bad = True
                    break
            if bad:
                continue
            ng = gu + (w + lam) * step
            if ng < gsc[v]:
                gsc[v] = ng
                parent[v] = u
                iz = v // (NX * NY) - 1 - gz; r = v % (NX * NY)
                ix = r // NY - 1 - gx; iy = r % NY - 1 - gy
                heapq.heappush(pq, (ng + lamc * math.sqrt((iz * 2.0) ** 2 + (ix * 10.0) ** 2 + (iy * 10.0) ** 2), v))
    if g not in parent and g != s:
        return None
    path = [g]
    while path[-1] != s:
        path.append(parent[path[-1]])
    path.reverse()
    pts = []
    for u in path:
        iz = u // (NX * NY) - 1; r = u % (NX * NY)
        pts.append((r // NY - 1, r % NY - 1, iz))
    return np.array(pts, int)

fields = {}
def getfield(cf):
    if cf not in fields:
        with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
            sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
            ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
        fields[cf] = (sf, ob)
    return fields[cf]

L0 = {(r.case, r.pair): r.Length_m for r in bench[bench["Method"] == "Dijkstra"].itertuples()}
cks = sorted([c for c in glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True)
              if "__Dijkstra__" in c])
pairs = []
for c in cks:
    parts = os.path.basename(c).replace(".mat", "").split("__")
    cf, pr = parts[0], int(parts[2][1:])
    if L0.get((cf, pr), 0) >= 100:
        pairs.append((cf, pr, c))
pairs.sort()
sel = pairs[:4]
out.append("PLANNER move-set test on %d pairs" % len(sel))
t0 = time.time()
for cf, pr, c in sel:
    sf, ob = getfield(cf)
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    if idx.shape[0] != 3:
        idx = idx.T
    st = (int(idx[0, 0]), int(idx[1, 0]), int(idx[2, 0]))
    gl = (int(idx[0, -1]), int(idx[1, -1]), int(idx[2, -1]))
    line = "%s P%02d L0=%7.1f" % (cf.split("_")[0][:4] + cf.split("_")[1][:2], pr, L0[(cf, pr)])
    for thr, tlab in [(5.0, ">=5"), (5.0001, ">5")]:
        free = (sf >= thr) & (~ob)
        for kind in (26, 18, 6):
            pth = astar(free, st, gl, kind)
            if pth is None:
                line += "  %s/n%d:none" % (tlab, kind)
                continue
            seg = np.sqrt(np.diff(pth[:, 2] * 2.0) ** 2 + np.diff(pth[:, 0] * 10.0) ** 2 + np.diff(pth[:, 1] * 10.0) ** 2)
            line += "  %s/n%d:%.4f" % (tlab, kind, seg.sum() / L0[(cf, pr)])
    out.append(line)
out.append("elapsed %.0fs" % (time.time() - t0))
print("\n".join(out[-34:]))
