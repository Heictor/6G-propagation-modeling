#!/usr/bin/env python3
"""Block 1: which wSINR makes the deposited Dijkstra route optimal? (fixed: non-finite risk set to 1,
constant admissible heuristic weight, as in kbsSignalPenalty/kbsPlanGrid3D.)"""
import os, glob, math, heapq
import h5py, numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int); bench["case"] = bench["CaseID"].astype(str)

def offs():
    O = []
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if dz == 0 and dx == 0 and dy == 0:
                    continue
                corners = []
                if abs(dz) + abs(dx) + abs(dy) > 1:
                    corners = [(a, b, c) for a in ([0, dz] if dz else [0]) for b in ([0, dx] if dx else [0])
                               for c in ([0, dy] if dy else [0]) if (a, b, c) not in ((0, 0, 0), (dz, dx, dy))
                               and abs(a) + abs(b) + abs(c) == 1]
                O.append((dz, dx, dy, math.sqrt((dz * 2.0) ** 2 + (dx * 10.0) ** 2 + (dy * 10.0) ** 2), corners))
    return O
OFF = offs()

def astar(free, nodeW, start, goal):
    nz, nx, ny = free.shape
    NX, NY = nx + 2, ny + 2
    N = (nz + 2) * NX * NY
    fr = np.zeros((nz + 2, nx + 2, ny + 2), bool); fr[1:-1, 1:-1, 1:-1] = free; fr = fr.ravel()
    W = np.ones((nz + 2, nx + 2, ny + 2)); W[1:-1, 1:-1, 1:-1] = nodeW; W = W.ravel()
    s = (start[2] + 1) * NX * NY + (start[0] + 1) * NY + (start[1] + 1)
    g = (goal[2] + 1) * NX * NY + (goal[0] + 1) * NY + (goal[1] + 1)
    gz, gx, gy = goal[2], goal[0], goal[1]
    wmin = 1.0
    gsc = np.full(N, np.inf); gsc[s] = 0.0
    parent = {}
    O = [(dz * NX * NY + dx * NY + dy, step, tuple(c[0] * NX * NY + c[1] * NY + c[2] for c in cor))
         for dz, dx, dy, step, cor in OFF]
    pq = [(0.0, s)]; closed = set()
    while pq:
        f, u = heapq.heappop(pq)
        if u in closed:
            continue
        if u == g:
            break
        closed.add(u)
        gu = gsc[u]; wu = W[u]
        for d, step, cor in O:
            v = u + d
            if not fr[v]:
                continue
            bad = False
            for c in cor:
                if not fr[u + c]:
                    bad = True; break
            if bad:
                continue
            ng = gu + step * 0.5 * (wu + W[v])
            if ng < gsc[v]:
                gsc[v] = ng; parent[v] = u
                iz = v // (NX * NY) - 1 - gz; r = v % (NX * NY)
                ix = r // NY - 1 - gx; iy = r % NY - 1 - gy
                heapq.heappush(pq, (ng + math.sqrt((iz * 2.0) ** 2 + (ix * 10.0) ** 2 + (iy * 10.0) ** 2) * wmin, v))
    if g not in parent and g != s:
        return None, None
    path = [g]
    while path[-1] != s:
        path.append(parent[path[-1]])
    path.reverse()
    pts = []
    for u in path:
        iz = u // (NX * NY) - 1; r = u % (NX * NY)
        pts.append((r // NY - 1, r % NY - 1, iz))
    return np.array(pts, int), gsc[g]

def pathcost(pth, nodeW):
    d = np.diff(pth, axis=0)
    L = np.sqrt((d[:, 0] * 10.0) ** 2 + (d[:, 1] * 10.0) ** 2 + (d[:, 2] * 2.0) ** 2)
    a = pth[:-1]; b = pth[1:]
    wa = nodeW[a[:, 2], a[:, 0], a[:, 1]]; wb = nodeW[b[:, 2], b[:, 0], b[:, 1]]
    return float((L * 0.5 * (wa + wb)).sum()), float(L.sum())

out = []
cf = "Chicago_B0_Rooftop_05dB"
with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
    sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
    ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
free = np.isfinite(sf) & (sf >= 5.0) & (~ob)
risk = np.clip((15.0 - sf) / 10.0, 0.0, 1.0)
risk[~np.isfinite(risk)] = 1.0
for pr in (1, 2):
    ck = glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", cf + "__T5__P%04d__Dijkstra__*.mat" % pr), recursive=True)
    with h5py.File(ck[0], "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    if idx.shape[0] != 3:
        idx = idx.T
    dep = idx.T
    st = (int(idx[0, 0]), int(idx[1, 0]), int(idx[2, 0])); gl = (int(idx[0, -1]), int(idx[1, -1]), int(idx[2, -1]))
    for w in (0.0, 0.1, 0.2, 0.3, 0.5, 1.0, 2.0):
        nodeW = 1.0 + w * risk
        cd, Ld = pathcost(dep, nodeW)
        pth, c = astar(free, nodeW, st, gl)
        c2, L2 = pathcost(pth, nodeW)
        out.append("P%02d w=%.2f  deposited cost=%8.1f (len %7.1f) | optimal cost=%8.1f (len %7.1f)  cost ratio=%.4f"
                   % (pr, w, cd, Ld, c2, L2, c2 / cd))
print("\n".join(out[-16:]))
