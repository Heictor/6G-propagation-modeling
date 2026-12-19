#!/usr/bin/env python3
"""Cost-aware planner: 26-neighbour A* over free voxels with a Lagrangian length budget."""
import os, sys, glob, math, heapq, time, zipfile
import h5py, numpy as np, pandas as pd
from scipy.spatial import cKDTree
from scipy.io import loadmat

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
DEP = os.path.join(WORK, "deposits")
B1ROOT = os.path.join(DEP, r"FR3_B1_PowerControl_v1.0.0\Dataset\6G\Results\B1_PowerOnly")
B2ROOT = os.path.join(DEP, r"FR3_B2_BeamControl_v1.0.0\Dataset\6G\Results\B2_Hybrid_SVD_DFT")
CASES = os.path.join(DEP, r"KBS_Cases_v1.0.0\Dataset\KBS\Cases")
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
TMP = os.path.join(WORK, "out", "_axes")
OUT = os.path.join(WORK, "uavcost")
LIM = {"Chicago": ((41.8781, 41.8845), (-87.6354, -87.6279)),
       "SaoPaulo": ((-23.569061, -23.560555), (-46.657155, -46.647595)),
       "Tokyo": ((35.68280, 35.69460), (139.72856, 139.75384))}
TGT = 5.0
MAXP = float(sys.argv[1]) if len(sys.argv) > 1 else 0.0
os.makedirs(os.path.join(OUT, "plans"), exist_ok=True)
NSTEP = int(sys.argv[2]) if len(sys.argv) > 2 else 14
MARGIN = float(sys.argv[3]) if len(sys.argv) > 3 else 250.0
out = []

axes = {}
with zipfile.ZipFile(ZIP) as z:
    names = z.namelist()
    for city in LIM:
        vn = [n for n in names if ("%s_2000" % city) in n and n.endswith("_volumeField.mat")][0]
        vp = os.path.join(TMP, os.path.basename(vn))
        if not os.path.exists(vp):
            with z.open(vn) as src, open(vp, "wb") as dst:
                dst.write(src.read())
        m = loadmat(vp, squeeze_me=True)
        axes[city] = (np.asarray(m["xVec"], float).ravel(), np.asarray(m["yVec"], float).ravel(),
                      np.asarray(m["zRefined"], float).ravel())

# user tables: power, feasibility, beams, per layer
tables = {}
for city in LIM:
    b1 = pd.read_csv(os.path.join(B1ROOT, city, "2000", "B1_MinimumPower_%s_2000.csv" % city),
                     usecols=["ue_id", "lat", "lon", "height_m", "SINR_target_dB", "SelectedDiscretePower_dBm",
                              "FeasibleWithinActionSet"])
    b1 = b1[b1["SINR_target_dB"] == 5].copy()
    b2 = pd.read_csv(os.path.join(B2ROOT, city, "2000", "B2_Hybrid_SelectedMode_%s_2000.csv" % city),
                     usecols=["ue_id", "height_m", "SelectedMode", "tx_beam_id", "rx_beam_id"])
    df = b1.merge(b2, on=["ue_id", "height_m"], how="left")
    (la0, la1), (lo0, lo1) = LIM[city]
    latC, lonC = 0.5 * (la0 + la1), 0.5 * (lo0 + lo1)
    df["x"] = (df["lon"].values - lonC) * 111320.0 * math.cos(math.radians(latC))
    df["y"] = (df["lat"].values - latC) * 111320.0
    feas = df["FeasibleWithinActionSet"].values == 1
    df["P"] = np.where(feas, 10.0 ** (df["SelectedDiscretePower_dBm"].values / 10.0), 10.0 ** 4.0)
    df["inf"] = (~feas).astype(np.int8)
    df["cb"] = df["SelectedMode"].astype(str).values == "DFT_Codebook"
    layers = np.sort(df["height_m"].unique())
    per = {}
    for h, g in df.groupby("height_m"):
        per[float(h)] = dict(tree=cKDTree(np.c_[g["x"].values, g["y"].values]), P=g["P"].values,
                             inf=g["inf"].values, cb=g["cb"].values,
                             tx=g["tx_beam_id"].values.astype(float), rx=g["rx_beam_id"].values.astype(float))
    tables[city] = (layers, per)

# offsets for the 26-neighbourhood
OFF = []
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
            step = math.sqrt((dz * 2.0) ** 2 + (dx * 10.0) ** 2 + (dy * 10.0) ** 2)
            OFF.append((dz, dx, dy, step, corners))
out.append("offsets %d" % len(OFF))


def build(casefield, city, start, goal):
    """Free-voxel grid and mapped power/beam arrays, cropped to a box around the endpoints."""
    xv, yv, zv = axes[city]
    with h5py.File(os.path.join(CASES, casefield + ".mat"), "r") as f:
        sf = np.array(f["caseData"]["sinrField"], dtype=np.float32)
        ob = np.array(f["caseData"]["obstacleMask"])
    if ob.ndim == 2:
        ob = np.broadcast_to(ob, sf.shape)
    free = (sf >= TGT) & (~ob.astype(bool))
    layers, per = tables[city]
    # crop
    ix0 = max(0, min(start[0], goal[0]) - int(MARGIN / 10)); ix1 = min(xv.size - 1, max(start[0], goal[0]) + int(MARGIN / 10))
    iy0 = max(0, min(start[1], goal[1]) - int(MARGIN / 10)); iy1 = min(yv.size - 1, max(start[1], goal[1]) + int(MARGIN / 10))
    iz0, iz1 = 0, zv.size - 1
    free = free[iz0:iz1 + 1, ix0:ix1 + 1, iy0:iy1 + 1]
    nz, nx, ny = free.shape
    P = np.full((nz, nx, ny), np.nan, np.float32)
    INF = np.zeros((nz, nx, ny), np.int8)
    TX = np.zeros((nz, nx, ny), np.float32); RX = np.zeros((nz, nx, ny), np.float32)
    CB = np.zeros((nz, nx, ny), bool)
    xs = xv[ix0:ix1 + 1]; ys = yv[iy0:iy1 + 1]; zs = zv[iz0:iz1 + 1]
    for k in range(nz):
        h = layers[int(np.argmin(np.abs(layers - zs[k])))]
        d = per[float(h)]
        sel = free[k]
        if not sel.any():
            continue
        ii, jj = np.nonzero(sel)
        _, m = d["tree"].query(np.c_[xs[ii], ys[jj]])
        P[k][ii, jj] = d["P"][m]; INF[k][ii, jj] = d["inf"][m]; CB[k][ii, jj] = d["cb"][m]
        TX[k][ii, jj] = d["tx"][m]; RX[k][ii, jj] = d["rx"][m]
    return free, P, INF, TX, RX, CB, (ix0, iy0, iz0)


def astar(free, P, start, goal, lam):
    nz, nx, ny = free.shape
    NX, NY = nx + 2, ny + 2
    N = (nz + 2) * NX * NY
    fr = np.zeros((nz + 2, nx + 2, ny + 2), bool)
    fr[1:-1, 1:-1, 1:-1] = free
    fr = fr.ravel()
    Pg = np.zeros((nz + 2, nx + 2, ny + 2), np.float32)
    Pg[1:-1, 1:-1, 1:-1] = np.nan_to_num(P, nan=1e4)
    Pg = Pg.ravel()
    def fl(v):
        return (v[2] + 1) * NX * NY + (v[0] + 1) * NY + (v[1] + 1)
    s = fl(start); g = fl(goal)
    gz, gx, gy = goal[2], goal[0], goal[1]
    pmin = float(Pg[fr].min()) if fr.any() else 1000.0
    lamc = lam + pmin
    gsc = np.full(N, np.inf, np.float64)
    gsc[s] = 0.0
    parent = {}
    off = []
    for dz, dx, dy, step, corners in OFF:
        d = dz * NX * NY + dx * NY + dy
        off.append((d, step, tuple(c[0] * NX * NY + c[1] * NY + c[2] for c in corners)))
    h0 = lamc * math.sqrt(((start[2] - gz) * 2.0) ** 2 + ((start[0] - gx) * 10.0) ** 2 + ((start[1] - gy) * 10.0) ** 2)
    pq = [(h0, s)]
    closed = set()
    exp = 0
    while pq:
        f, u = heapq.heappop(pq)
        if u in closed:
            continue
        if u == g:
            break
        closed.add(u)
        exp += 1
        gu = gsc[u]
        iz = u // (NX * NY) - 1; r = u % (NX * NY); ix = r // NY - 1; iy = r % NY - 1
        for d, step, cor in off:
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
            ng = gu + (float(Pg[v]) + lam) * step
            if ng < gsc[v]:
                gsc[v] = ng
                parent[v] = u
                dv = v // (NX * NY) - 1 - gz; rv = v % (NX * NY); dxv = rv // NY - 1 - gx; dyv = rv % NY - 1 - gy
                h = lamc * math.sqrt((dv * 2.0) ** 2 + (dxv * 10.0) ** 2 + (dyv * 10.0) ** 2)
                heapq.heappush(pq, (ng + h, v))
    if g not in parent and g != s:
        return None, exp
    path = [g]
    while path[-1] != s:
        path.append(parent[path[-1]])
    path.reverse()
    pts = []
    for u in path:
        iz = u // (NX * NY) - 1; r = u % (NX * NY); ix = r // NY - 1; iy = r % NY - 1
        pts.append((ix, iy, iz))
    return np.array(pts, int), exp


rows = []
cks = sorted(glob.glob(os.path.join(WORK, "njrb", "**", "Checkpoints", "**", "Primary", "*.mat"), recursive=True))
hard = [c for c in cks if "__Dijkstra__" in c]
bench = pd.read_csv(glob.glob(os.path.join(WORK, "njrb", "**", "KBS_Route_Benchmark.csv"), recursive=True)[0])
bench = bench[bench["Threshold_dB"] == 5].copy()
bench["pair"] = bench["PairID"].astype(int); bench["case"] = bench["CaseID"].astype(str)
L0 = {(r.case, r.pair): r.Length_m for r in bench[bench["Method"] == "Dijkstra"].itertuples()}
pairs = []
for c in hard:
    parts = os.path.basename(c).replace(".mat", "").split("__")
    cf, pr = parts[0], int(parts[2][1:])
    if L0.get((cf, pr), 0) >= 100:
        pairs.append((cf, pr, c))
pairs.sort()
out.append("planner pairs %d  (MAXP %s NSTEP %d MARGIN %.0f)" % (len(pairs), MAXP, NSTEP, MARGIN))
if MAXP:
    pairs = pairs[:int(MAXP)]
t0 = time.time()
cache = {}
for cf, pr, c in pairs:
    city = "SaoPaulo" if cf.startswith("SaoPaulo") else ("Chicago" if cf.startswith("Chicago") else "Tokyo")
    with h5py.File(c, "r") as f:
        p = np.array(f["payload"]["result"]["pathXYZ"], float)
    idx = np.round(p).astype(int) - 1
    if idx.shape[0] != 3 and idx.shape[1] == 3:
        idx = idx.T
    xv, yv, zv = axes[city]
    st = (int(np.clip(idx[0, 0], 0, xv.size - 1)), int(np.clip(idx[1, 0], 0, yv.size - 1)),
          int(np.clip(idx[2, 0], 0, zv.size - 1)))
    gl = (int(np.clip(idx[0, -1], 0, xv.size - 1)), int(np.clip(idx[1, -1], 0, yv.size - 1)),
          int(np.clip(idx[2, -1], 0, zv.size - 1)))
    key = (cf, st, gl)
    if key not in cache:
        cache.clear()
        cache[key] = build(cf, city, st, gl)
    free, P, INF, TX, RX, CB, org = cache[key]
    stl = (st[0] - org[0], st[1] - org[1], st[2] - org[2])
    gll = (gl[0] - org[0], gl[1] - org[1], gl[2] - org[2])
    if not free[stl[2], stl[0], stl[1]] or not free[gll[2], gll[0], gll[1]]:
        rows.append(dict(case=cf, pair=pr, ok=False, note="endpoint not free"))
        continue
    t1 = time.time()
    lam_hi = 10.0 ** 5
    path, exp = astar(free, P, stl, gll, lam_hi)
    if path is None:
        rows.append(dict(case=cf, pair=pr, ok=False, note="no path at lam_hi"))
        continue
    def metrics(path):
        seg = np.sqrt(np.diff(path[:, 2] * 2.0) ** 2 + np.diff(path[:, 0] * 10.0) ** 2 + np.diff(path[:, 1] * 10.0) ** 2)
        k = (path[:, 2], path[:, 0], path[:, 1])
        Pp = P[k].astype(float)
        cost = float(np.sum(0.5 * (Pp[:-1] + Pp[1:]) * seg))
        sw = int(np.sum((TX[k][:-1] != TX[k][1:]) | (RX[k][:-1] != RX[k][1:])))
        return float(seg.sum()), cost, sw, float(INF[k].mean()), float(CB[k].mean())
    L, cost, sw, infr, cbr = metrics(path)
    L0v = L0[(cf, pr)]
    rec = dict(case=cf, pair=pr, ok=True, L0=L0v, L_len=round(L, 3), ratio=round(L / L0v, 5),
               t_first=round(time.time() - t1, 2), exp=exp)
    if MAXP and len(rows) >= 3:
        rows.append(rec)
        continue
    lo, hi = 0.0, lam_hi
    best = path
    for it in range(NSTEP):
        mid = math.sqrt(max(lo, 1e-3) * hi) if lo > 0 else hi / 10.0
        pt, e = astar(free, P, stl, gll, mid)
        if pt is None:
            hi = mid
            continue
        Lm = float(np.sum(np.sqrt(np.diff(pt[:, 2] * 2.0) ** 2 + np.diff(pt[:, 0] * 10.0) ** 2 +
                                    np.diff(pt[:, 1] * 10.0) ** 2)))
        if Lm <= 1.10 * L0v:
            best = pt; hi = mid
        else:
            lo = mid
    L, cost, sw, infr, cbr = metrics(best)
    rec.update(L_plan=round(L, 3), inc=round((L / L0v - 1) * 100, 2), cost=round(cost, 1),
               cost_km=round(cost / L * 1000, 1), sw=sw, sw_km=round(sw / L * 1000, 2),
               infeas=round(infr, 4), cb=round(cbr, 4), n_wp=len(best))
    rows.append(rec)
    np.save(os.path.join(OUT, "plans", "%s__P%04d.npy" % (cf, pr)), best)
    if len(rows) % 20 == 0:
        out.append("  %d/%d  %.0fs" % (len(rows), len(pairs), time.time() - t0))

df = pd.DataFrame(rows)
df.to_csv(os.path.join(OUT, "uavcost_plans.csv"), index=False)
out.append("total %.0fs  rows %d" % (time.time() - t0, len(rows)))
ok = df[df["ok"]] if "ok" in df else df
if "ratio" in df:
    out.append("length-optimal vs bench: ratio mean %.4f  min %.4f max %.4f  exact %d/%d" % (
        df["ratio"].mean(), df["ratio"].min(), df["ratio"].max(), int((df["ratio"].abs() < 1e-3).sum()), len(df)))
if "L_plan" in df:
    d = df[df["L_plan"].notna()]
    out.append("plans %d  inc mean %.2f%%  cost/km med %.1f  sw/km med %.2f  infeas %.4f  cb %.3f" % (
        len(d), d["inc"].mean(), d["cost_km"].median(), d["sw_km"].median(), d["infeas"].mean(), d["cb"].mean()))
print("\n".join(out[-30:]))
