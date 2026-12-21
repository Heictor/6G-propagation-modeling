#!/usr/bin/env python3
"""Block 1: what makes the deposited routes longer than my free-voxel optimum?
Tests: (a) route restricted to the 21 user altitude layers, (b) stricter field threshold,
(c) obstacles inflated by one voxel."""
import os, glob, math, heapq, time
import h5py, numpy as np, pandas as pd
from scipy import ndimage

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
out = []
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int); bench["case"] = bench["CaseID"].astype(str)
L0 = {(r.case, r.pair): r.Length_m for r in bench[bench["Method"] == "Dijkstra"].itertuples()}

def offs():
    O = []
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if dz == 0 and dx == 0 and dy == 0:
                    continue
                k = sum(1 for v in (dz, dx, dy) if v != 0)
                corners = []
                if k >= 2:
                    for cz in ([0, dz] if dz else [0]):
                        for cx in ([0, dx] if dx else [0]):
                            for cy in ([0, dy] if dy else [0]):
                                if (cz, cx, cy) in ((0, 0, 0), (dz, dx, dy)):
                                    continue
                                corners.append((cz, cx, cy))
                O.append((dz, dx, dy, math.sqrt((dz * 2.0) ** 2 + (dx * 10.0) ** 2 + (dy * 10.0) ** 2), corners))
    return O
OFF = offs()

def astar(free, start, goal):
    nz, nx, ny = free.shape
    NX, NY = nx + 2, ny + 2
    N = (nz + 2) * NX * NY
    fr = np.zeros((nz + 2, nx + 2, ny + 2), bool)
    fr[1:-1, 1:-1, 1:-1] = free
    fr = fr.ravel()
    s = (start[2] + 1) * NX * NY + (start[0] + 1) * NY + (start[1] + 1)
    g = (goal[2] + 1) * NX * NY + (goal[0] + 1) * NY + (goal[1] + 1)
    gz, gx, gy = goal[2], goal[0], goal[1]
    gsc = np.full(N, np.inf)
    gsc[s] = 0.0
    parent = {}
    O = [(dz * NX * NY + dx * NY + dy, step, tuple(c[0] * NX * NY + c[1] * NY + c[2] for c in cor))
         for dz, dx, dy, step, cor in OFF]
    pq = [(math.sqrt(((start[2] - gz) * 2.0) ** 2 + ((start[0] - gx) * 10.0) ** 2 + ((start[1] - gy) * 10.0) ** 2), s)]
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
            ng = gu + step
            if ng < gsc[v]:
                gsc[v] = ng
                parent[v] = u
                iz = v // (NX * NY) - 1 - gz; r = v % (NX * NY)
                ix = r // NY - 1 - gx; iy = r % NY - 1 - gy
                heapq.heappush(pq, (ng + math.sqrt((iz * 2.0) ** 2 + (ix * 10.0) ** 2 + (iy * 10.0) ** 2), v))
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

S6 = ndimage.generate_binary_structure(3, 1)
fields = {}
cks = sorted([c for c in glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True)
              if "__Dijkstra__" in c])
pairs = []
for c in cks:
    parts = os.path.basename(c).replace(".mat", "").split("__")
    cf, pr = parts[0], int(parts[2][1:])
    if L0.get((cf, pr), 0) >= 100:
        pairs.append((cf, pr, c))
pairs.sort()
t0 = time.time()
LAY = np.array([1.5] + list(range(5, 101, 5)), float)
for cf, pr, c in pairs[:4]:
    if cf not in fields:
        with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
            sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
            ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
        fields[cf] = (sf, ob)
    sf, ob = fields[cf]
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    if idx.shape[0] != 3:
        idx = idx.T
    st = (int(idx[0, 0]), int(idx[1, 0]), int(idx[2, 0]))
    gl = (int(idx[0, -1]), int(idx[1, -1]), int(idx[2, -1]))
    zlev = np.round((LAY - 1.5) / 2.0).astype(int)
    lay = np.zeros(sf.shape[0], bool); lay[zlev] = True
    base = (sf >= 5.0) & (~ob)
    variants = {"base": base,
                "lay21": base & lay[:, None, None],
                "t55": (sf >= 5.5) & (~ob),
                "t60": (sf >= 6.0) & (~ob),
                "t65": (sf >= 6.5) & (~ob),
                "t70": (sf >= 7.0) & (~ob),
                "obd1": (sf >= 5.0) & (~ndimage.binary_dilation(ob, S6))}
    line = "%s P%02d L0=%7.1f" % (cf.split("_")[0][:4] + cf.split("_")[1][:2], pr, L0[(cf, pr)])
    for k, fv in variants.items():
        if not (fv[st[2], st[0], st[1]] and fv[gl[2], gl[0], gl[1]]):
            line += "  %s:endpt" % k
            continue
        pth = astar(fv, st, gl)
        if pth is None:
            line += "  %s:none" % k
            continue
        seg = np.sqrt(np.diff(pth[:, 2] * 2.0) ** 2 + np.diff(pth[:, 0] * 10.0) ** 2 + np.diff(pth[:, 1] * 10.0) ** 2)
        line += "  %s:%.4f" % (k, seg.sum() / L0[(cf, pr)])
    out.append(line)
out.append("elapsed %.0fs" % (time.time() - t0))
print("\n".join(out[-12:]))
