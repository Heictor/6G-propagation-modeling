#!/usr/bin/env python3
"""Block 1: which edge cost reproduces the deposited route? Test hop-cost (BFS), 2-D length, z-weighted length."""
import os, glob, math, heapq
import h5py, numpy as np, pandas as pd

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
CASES = os.path.join(WORK, r"deposits\KBS_Cases_v1.0.0\Dataset\KBS\Cases")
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
                O.append((dz, dx, dy, corners))
    return O
OFF = offs()

def astar(free, start, goal, cw):
    """cw(dz,dx,dy) -> edge cost used for optimisation; returns path array (N,3)."""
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
    O = [(dz * NX * NY + dx * NY + dy, cw(dz, dx, dy), tuple(c[0] * NX * NY + c[1] * NY + c[2] for c in cor))
         for dz, dx, dy, cor in OFF]
    pq = [(0.0, s)]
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
                heapq.heappush(pq, (ng, v))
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

def geom(pth):
    d = np.diff(pth, axis=0)
    L = float(np.sqrt((d[:, 0] * 10.0) ** 2 + (d[:, 1] * 10.0) ** 2 + (d[:, 2] * 2.0) ** 2).sum())
    k = (d != 0).sum(1)
    return L, len(d), (int((k == 1).sum()), int((k == 2).sum()), int((k == 3).sum()))

fields = {}
cks = sorted([c for c in glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True)
              if "__Dijkstra__" in c and os.path.basename(c).startswith("Chicago_B0")])
out = []
for c in cks[:4]:
    pr = int(os.path.basename(c).replace(".mat", "").split("__")[2][1:])
    cf = os.path.basename(c).replace(".mat", "").split("__")[0]
    if cf not in fields:
        with h5py.File(os.path.join(CASES, cf + ".mat"), "r") as f:
            sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
            ob = np.array(f["caseData"]["obstacleMask"]).astype(bool)
        fields[cf] = (sf, ob)
    sf, ob = fields[cf]
    free = (sf >= 5.0) & (~ob)
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    if idx.shape[0] != 3:
        idx = idx.T
    st = (int(idx[0, 0]), int(idx[1, 0]), int(idx[2, 0]))
    gl = (int(idx[0, -1]), int(idx[1, -1]), int(idx[2, -1]))
    L, n, h = geom(idx.T)
    out.append("P%02d deposited L=%7.1f hops=%3d moves(ax/face/cube)=%d/%d/%d" % (pr, L, n, h[0], h[1], h[2]))
    for name, cw in (("len", lambda dz, dx, dy: math.sqrt((dz * 2.0) ** 2 + (dx * 10.0) ** 2 + (dy * 10.0) ** 2)),
                     ("hops", lambda dz, dx, dy: 1.0),
                     ("len2d", lambda dz, dx, dy: math.sqrt((dx * 10.0) ** 2 + (dy * 10.0) ** 2)),
                     ("z10", lambda dz, dx, dy: math.sqrt((dz * 10.0) ** 2 + (dx * 10.0) ** 2 + (dy * 10.0) ** 2))):
        pth = astar(free, st, gl, cw)
        if pth is None:
            out.append("    %-5s none" % name); continue
        L2, n2, h2 = geom(pth)
        out.append("    %-5s L=%7.1f (ratio %.4f) hops=%3d moves=%d/%d/%d" % (name, L2, L2 / L, n2, h2[0], h2[1], h2[2]))
print("\n".join(out[-16:]))
