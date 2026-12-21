#!/usr/bin/env python3
"""Block 1: reproduce the deposited routes using the benchmark's own cost model
(edge cost = stepLength * mean(nodeW), nodeW = wLen + wObstacle*op + wSINR*risk,
risk = clip((15-sinr)/10,0,1), wLen=1, wSINR=2, wObstacle=10, op=0)."""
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

def astar(free, nodeW, start, goal, weighted=True):
    nz, nx, ny = free.shape
    NX, NY = nx + 2, ny + 2
    N = (nz + 2) * NX * NY
    fr = np.zeros((nz + 2, nx + 2, ny + 2), bool); fr[1:-1, 1:-1, 1:-1] = free; fr = fr.ravel()
    W = np.ones((nz + 2, nx + 2, ny + 2)); W[1:-1, 1:-1, 1:-1] = nodeW; W = W.ravel()
    s = (start[2] + 1) * NX * NY + (start[0] + 1) * NY + (start[1] + 1)
    g = (goal[2] + 1) * NX * NY + (goal[0] + 1) * NY + (goal[1] + 1)
    gz, gx, gy = goal[2], goal[0], goal[1]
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
            ng = gu + step * (0.5 * (wu + W[v]) if weighted else 1.0)
            if ng < gsc[v]:
                gsc[v] = ng; parent[v] = u
                if weighted:
                    iz = v // (NX * NY) - 1 - gz; r = v % (NX * NY)
                    ix = r // NY - 1 - gx; iy = r % NY - 1 - gy
                    hv = math.sqrt((iz * 2.0) ** 2 + (ix * 10.0) ** 2 + (iy * 10.0) ** 2) * float(W.min())
                else:
                    iz = v // (NX * NY) - 1 - gz; r = v % (NX * NY)
                    ix = r // NY - 1 - gx; iy = r % NY - 1 - gy
                    hv = math.sqrt((iz * 2.0) ** 2 + (ix * 10.0) ** 2 + (iy * 10.0) ** 2)
                heapq.heappush(pq, (ng + hv, v))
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

def glen(pth):
    d = np.diff(pth, axis=0)
    return float(np.sqrt((d[:, 0] * 10.0) ** 2 + (d[:, 1] * 10.0) ** 2 + (d[:, 2] * 2.0) ** 2).sum())

out = []
for cf in ["Chicago_B0_Rooftop_05dB"]:
    with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
        sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
        ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
    free = np.isfinite(sf) & (sf >= 5.0) & (~ob)
    risk = np.clip((15.0 - sf) / 10.0, 0.0, 1.0)
    nodeW = 1.0 + 2.0 * risk
    for pr in (1, 2, 3, 4):
        sub = bench[(bench["case"] == cf) & (bench["pair"] == pr)]
        line = "P%02d " % pr
        for m in ["Dijkstra", "HardSINRAStar", "GeometricAStar"]:
            r = sub[sub["Method"] == m].iloc[0]
            line += "| %s L=%7.1f exp=%7d %s " % (m[:6], r.Length_m, r.ExpandedNodes, str(r.TerminationReason)[:9])
        out.append(line)
        ck = glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", cf + "__T5__P%04d__Dijkstra__*.mat" % pr), recursive=True)
        with h5py.File(ck[0], "r") as f:
            p = np.array(f["payload"]["result"]["pathXYZ"], float)
        idx = np.round(p).astype(int) - 1
        if idx.shape[0] != 3:
            idx = idx.T
        st = (int(idx[0, 0]), int(idx[1, 0]), int(idx[2, 0])); gl = (int(idx[0, -1]), int(idx[1, -1]), int(idx[2, -1]))
        pthw, cw = astar(free, nodeW, st, gl, True)
        pthl, cl = astar(free, nodeW, st, gl, False)
        Ld = sub[sub["Method"] == "Dijkstra"].iloc[0].Length_m
        Lh = sub[sub["Method"] == "HardSINRAStar"].iloc[0].Length_m
        out.append("   weighted A*: len=%7.1f (dep %7.1f, ratio %.4f) nodes=%d depnodes=%d same=%s | pure A*: len=%7.1f (HardSINR %7.1f, ratio %.4f)"
                   % (glen(pthw), Ld, glen(pthw) / Ld, len(pthw), idx.shape[1], bool(len(pthw) == idx.shape[1]),
                      glen(pthl), Lh, glen(pthl) / Lh))
print("\n".join(out[-14:]))
