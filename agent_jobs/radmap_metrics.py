"""Metrics (voxel + boundary + planning-aware) for the radmap study (TH-1 section 5)."""
import os, json, math, heapq, time
import numpy as np
from radmap_common import THRESHOLDS, load_mat, struct_to_dict, kbs_case_paths, radmap_dir

# ---------------------------------------------------------------- voxel metrics
def compute_metrics(pred, true, mask):
    """pred/true in dB, arrays [ny,nx,nz]; mask bool. Returns nested dict."""
    pred = np.asarray(pred, dtype=np.float64)
    true = np.asarray(true, dtype=np.float64)
    mask = np.asarray(mask, dtype=bool) & np.isfinite(true) & np.isfinite(pred)
    p = pred[mask]
    t = true[mask]
    n = int(p.size)
    out = {"n_voxels": n}
    if n == 0:
        return out
    d = p - t
    out["rmse"] = float(np.sqrt(np.mean(d * d)))
    out["mae"] = float(np.mean(np.abs(d)))
    out["bias"] = float(np.mean(d))
    out["frac_outside_range"] = float(np.mean((p < -30.0) | (p > 40.0)))
    # per-altitude
    nz = pred.shape[2]
    per_z_rmse, per_z_mae, per_z_n = [], [], []
    for iz in range(nz):
        mz = mask[:, :, iz]
        if mz.any():
            dz = pred[:, :, iz][mz] - true[:, :, iz][mz]
            per_z_rmse.append(float(np.sqrt(np.mean(dz * dz))))
            per_z_mae.append(float(np.mean(np.abs(dz))))
            per_z_n.append(int(mz.sum()))
        else:
            per_z_rmse.append(None)
            per_z_mae.append(None)
            per_z_n.append(0)
    out["per_z_rmse"] = per_z_rmse
    out["per_z_mae"] = per_z_mae
    out["per_z_n"] = per_z_n
    # boundary metrics
    b = {}
    for tau in THRESHOLDS:
        key = "tau%g" % tau
        band = np.abs(t - tau) <= 1.0
        bmae = float(np.mean(np.abs(d[band]))) if band.any() else None
        po = p < tau
        to = t < tau
        mis = float(np.mean(po != to))
        tp = int(np.sum(po & to))
        fp = int(np.sum(po & ~to))
        fn = int(np.sum(~po & to))
        denom = 2 * tp + fp + fn
        f1 = float(2.0 * tp / denom) if denom > 0 else None
        prec = float(tp / (tp + fp)) if (tp + fp) > 0 else None
        rec = float(tp / (tp + fn)) if (tp + fn) > 0 else None
        b[key] = {"boundary_mae": bmae, "n_boundary": int(band.sum()),
                  "misclass_rate": mis, "outage_f1": f1,
                  "outage_precision": prec, "outage_recall": rec,
                  "tp": tp, "fp": fp, "fn": fn}
    out["boundary"] = b
    return out


# ---------------------------------------------------------------- planner (contract section 5)
def _make_offsets(spacing=(10.0, 10.0, 2.0)):
    offs = []
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                if dy == 0 and dx == 0 and dz == 0:
                    continue
                cells = []
                rng_y = range(0, dy + 1) if dy >= 0 else range(dy, 1)
                rng_x = range(0, dx + 1) if dx >= 0 else range(dx, 1)
                rng_z = range(0, dz + 1) if dz >= 0 else range(dz, 1)
                for ay in rng_y:
                    for ax in rng_x:
                        for az in rng_z:
                            if ay == 0 and ax == 0 and az == 0:
                                continue
                            cells.append((ay, ax, az))
                cost = math.sqrt((spacing[0] * dy) ** 2 + (spacing[1] * dx) ** 2 + (spacing[2] * dz) ** 2)
                offs.append((dy, dx, dz, cells, cost))
    return offs


OFFSETS = _make_offsets()


class GridPlanner:
    """26-connected hard-threshold A* with strict no-corner-cutting (TH-1 section 5)."""

    def __init__(self, sinr_dB, valid_mask, tau, spacing=(10.0, 10.0, 2.0)):
        self.sinr = np.asarray(sinr_dB, dtype=np.float32)
        self.valid = np.asarray(valid_mask, dtype=bool)
        self.feas = self.valid & np.isfinite(self.sinr) & (self.sinr >= tau)
        self.ny, self.nx, self.nz = self.feas.shape
        self.spacing = spacing
        self.tau = tau
        ny, nx, nz = self.ny, self.nx, self.nz
        self.feas_flat = self.feas.ravel()
        pad = np.zeros((ny + 2, nx + 2, nz + 2), dtype=bool)
        pad[1:-1, 1:-1, 1:-1] = self.feas
        core = pad[1:-1, 1:-1, 1:-1]
        self.allowed = []
        self.flat_off = []
        self.costs = []
        for (dy, dx, dz, cells, cost) in OFFSETS:
            a = core.copy()
            for (ay, ax, az) in cells:
                a &= pad[1 + ay:1 + ay + ny, 1 + ax:1 + ax + nx, 1 + az:1 + az + nz]
            self.allowed.append(a.ravel())
            self.flat_off.append((dy * nx + dx) * nz + dz)
            self.costs.append(cost)
        self.iy = np.repeat(np.arange(ny, dtype=np.int16), nx * nz)
        self.ix = np.tile(np.repeat(np.arange(nx, dtype=np.int16), nz), ny)
        self.iz = np.tile(np.arange(nz, dtype=np.int16), ny * nx)

    def idx(self, iy, ix, iz):
        return (int(iy) * self.nx + int(ix)) * self.nz + int(iz)

    def plan(self, start, goal, max_expanded=4000000):
        """start/goal = (iy, ix, iz). Returns dict(success, length, path_idx, expanded)."""
        s = self.idx(*start)
        g = self.idx(*goal)
        if not self.feas_flat[s] or not self.feas_flat[g]:
            return {"success": False, "length": float("inf"), "path_idx": None,
                    "expanded": 0, "reason": "invalid_endpoint"}
        N = self.feas_flat.size
        gscore = np.full(N, np.inf, dtype=np.float32)
        parent = np.full(N, -1, dtype=np.int32)
        closed = np.zeros(N, dtype=bool)
        gscore[s] = 0.0
        ny, nx, nz = self.ny, self.nx, self.nz
        sp = self.spacing
        gy, gx, gz = goal

        def heur(idx):
            return math.sqrt((sp[0] * (int(self.iy[idx]) - gy)) ** 2 +
                             (sp[1] * (int(self.ix[idx]) - gx)) ** 2 +
                             (sp[2] * (int(self.iz[idx]) - gz)) ** 2)

        heap = [(heur(s), s, 0.0)]
        expanded = 0
        allowed = self.allowed
        flat_off = self.flat_off
        costs = self.costs
        while heap:
            f, u, gu = heapq.heappop(heap)
            if closed[u]:
                continue
            if gu > gscore[u] + 1e-6:
                continue
            closed[u] = True
            expanded += 1
            if u == g:
                # reconstruct
                path = [g]
                while path[-1] != s:
                    path.append(int(parent[path[-1]]))
                path.reverse()
                length = float(gscore[g])
                return {"success": True, "length": length, "path_idx": np.array(path, dtype=np.int64),
                        "expanded": expanded, "reason": "success"}
            if expanded > max_expanded:
                return {"success": False, "length": float("inf"), "path_idx": None,
                        "expanded": expanded, "reason": "max_expanded"}
            for o in range(26):
                if allowed[o][u]:
                    v = u + flat_off[o]
                    if closed[v]:
                        continue
                    ng = gu + costs[o]
                    if ng < gscore[v] - 1e-7:
                        gscore[v] = ng
                        parent[v] = u
                        heapq.heappush(heap, (ng + heur(v), v, ng))
        return {"success": False, "length": float("inf"), "path_idx": None,
                "expanded": expanded, "reason": "open_set_empty"}


# ---------------------------------------------------------------- KBS case loading
def load_kbs_case(path):
    """Return dict(obs, sinr, spacing, pairs[(start_iy,start_ix,start_iz,goal_iy,goal_ix,goal_iz), ...], meta)."""
    S = load_mat(path)
    root = S.get("caseData", S)
    d = struct_to_dict(root)
    # obstacle mask
    obs = None
    for k, v in d.items():
        if "obstacle" in k.lower() or k.lower() in ("obs", "occupancy"):
            obs = np.asarray(v).astype(bool)
            break
    sinr = None
    for k, v in d.items():
        kl = k.lower()
        if kl in ("sinrfield", "sinr_d_b", "sinr_db", "sinrfield_db", "sinr", "sinrgrid") or "sinr" in kl:
            try:
                arr = np.asarray(v, dtype=np.float64)
                if arr.ndim == 3:
                    sinr = arr
                    break
            except Exception:
                pass
    spacing = d.get("spacing_m", d.get("spacing", None))
    if spacing is None:
        spacing = (10.0, 10.0, 2.0)
    spacing = tuple(float(x) for x in np.asarray(spacing).ravel())
    # pairs
    pairs_raw = None
    for k, v in d.items():
        if k.lower() in ("pairs", "odpairs", "pairtable", "odtable"):
            pairs_raw = v
            break
    pairs = extract_pairs(pairs_raw)
    if pairs is None:
        # fallback: OD pairs extracted from deposited benchmark routes (radmap_kbs_pairs.py)
        try:
            case_name = os.path.splitext(os.path.basename(path))[0]
            jp = os.path.join(radmap_dir(), "kbs_pairs.json")
            if os.path.isfile(jp):
                J = json.load(open(jp, "r", encoding="utf-8"))
                cand = case_name
                if cand not in J:
                    for alt in (case_name.replace("_08dB", "_05dB"), case_name.replace("_10dB", "_05dB"),
                                case_name.replace("_8dB", "_05dB"), case_name.replace("_10dB", "_5dB")):
                        if alt in J:
                            cand = alt
                            break
                if cand in J and J[cand]:
                    pairs = np.asarray(J[cand], dtype=np.int64)
        except Exception:
            pass
    return {"obs": obs, "sinr": sinr, "spacing": spacing, "pairs": pairs,
            "keys": list(d.keys()), "path": path}


def extract_pairs(p):
    """Extract Nx6 array (start_iy,start_ix,start_iz,goal_iy,goal_ix,goal_iz) from MATLAB table/struct/array."""
    if p is None:
        return None
    d = struct_to_dict(p)
    if isinstance(d, dict):
        keys = {k.lower(): k for k in d.keys()}
        # column-oriented or row-oriented field names
        names = [("start_iy", "start_iy"), ("start_ix", "start_ix"), ("start_iz", "start_iz"),
                 ("goal_iy", "goal_iy"), ("goal_ix", "goal_ix"), ("goal_iz", "goal_iz")]
        cols = {}
        for want, _ in names:
            if want in keys:
                cols[want] = np.asarray(d[keys[want]]).ravel()
        if len(cols) == 6:
            n = len(next(iter(cols.values())))
            out = np.stack([cols[w] for w, _ in names], axis=1).astype(np.int64)
            return out
        # try start/goal xyz fields
        alt = {}
        for k, v in d.items():
            kl = k.lower()
            if "start" in kl and ("_x" in kl or kl.endswith("x")):
                alt["sx"] = np.asarray(v).ravel()
            if "start" in kl and ("_y" in kl or kl.endswith("y")):
                alt["sy"] = np.asarray(v).ravel()
            if "start" in kl and ("_z" in kl or kl.endswith("z")):
                alt["sz"] = np.asarray(v).ravel()
            if "goal" in kl and ("_x" in kl or kl.endswith("x")):
                alt["gx"] = np.asarray(v).ravel()
            if "goal" in kl and ("_y" in kl or kl.endswith("y")):
                alt["gy"] = np.asarray(v).ravel()
            if "goal" in kl and ("_z" in kl or kl.endswith("z")):
                alt["gz"] = np.asarray(v).ravel()
        if len(alt) == 6:
            return np.stack([alt["sy"], alt["sx"], alt["sz"], alt["gy"], alt["gx"], alt["gz"]], axis=1).astype(np.int64)
        return None
    arr = np.asarray(p)
    if arr.dtype.names:
        low = {n.lower(): n for n in arr.dtype.names}
        want = ["start_iy", "start_ix", "start_iz", "goal_iy", "goal_ix", "goal_iz"]
        if all(w in low for w in want):
            return np.stack([arr[low[w]].ravel() for w in want], axis=1).astype(np.int64)
    if arr.ndim == 2 and arr.shape[1] == 6 and np.issubdtype(arr.dtype, np.number):
        return arr.astype(np.int64)
    return None


def case_paths_by_city_tau():
    out = {}
    for p in kbs_case_paths():
        b = os.path.basename(p)
        if "_B0_" not in b:
            continue
        for city in ("Chicago", "SaoPaulo", "Tokyo"):
            if b.startswith(city):
                for tau in THRESHOLDS:
                    if ("_%02ddB" % int(tau)) in b or ("_%gdB" % tau) in b:
                        out[(city, tau)] = p
    return out


def evaluate_planning(pred, true, valid, city, tau, case_info, pred_mask_valid=True, planner=None, ref_routes=None):
    """Planning-aware metrics for one predicted volume and one threshold (TH-1 section 5)."""
    sinr_true = case_info.get("sinr")
    if sinr_true is None:
        sinr_true = true
    obs = case_info.get("obs")
    pairs = case_info.get("pairs")
    res = {"city": city, "tau": float(tau), "n_pairs_total": 0 if pairs is None else int(len(pairs)),
           "n_pairs_used": 0, "n_excluded_no_true_route": 0,
           "fr": None, "raw_feasible": None, "gmin_mean": None, "gmin_median": None,
           "gmin_p5": None, "rho_mean": None, "rho_median": None, "rho_p95": None,
           "frac_rho_le_1p10": None, "no_route_count": 0, "pairs": []}
    if pairs is None or sinr_true is None:
        res["note"] = "pairs or sinr missing"
        return res
    true_mask = np.isfinite(sinr_true) & (sinr_true > -1e9)
    if obs is not None:
        true_mask &= ~obs
    if planner is None:
        planner = GridPlanner(sinr_true, true_mask, tau)
    pvalid = np.asarray(valid, dtype=bool) if pred_mask_valid else np.ones_like(true_mask)
    pplanner = GridPlanner(pred, pvalid, tau)
    ny, nx, nz = sinr_true.shape
    frs, raws, gmins, rhos = [], [], [], []
    for i, pr in enumerate(pairs):
        sy, sx, sz, gy, gx, gz = [int(x) for x in pr]
        if not (0 <= sy < ny and 0 <= sx < nx and 0 <= sz < nz and 0 <= gy < ny and 0 <= gx < nx and 0 <= gz < nz):
            # try 1-based indices
            sy, sx, sz, gy, gx, gz = sy - 1, sx - 1, sz - 1, gy - 1, gx - 1, gz - 1
            if not (0 <= sy < ny and 0 <= sx < nx and 0 <= sz < nz and 0 <= gy < ny and 0 <= gx < nx and 0 <= gz < nz):
                continue
        if ref_routes is not None and i in ref_routes and isinstance(ref_routes[i], dict) and "L" in ref_routes[i]:
            rr_ref = ref_routes[i]
        else:
            rr_plan = planner.plan((sy, sx, sz), (gy, gx, gz))
            rr_ref = {"success": bool(rr_plan["success"]),
                      "L": float(rr_plan["length"]) if rr_plan["success"] else None}
            if ref_routes is not None:
                ref_routes[i] = rr_ref
        if not rr_ref["success"]:
            res["n_excluded_no_true_route"] += 1
            continue
        res["n_pairs_used"] += 1
        Lopt = rr_ref["L"]
        rr = pplanner.plan((sy, sx, sz), (gy, gx, gz))
        rec = {"pair": i, "L_true_opt": Lopt}
        if not rr["success"]:
            res["no_route_count"] += 1
            frs.append(0.0); raws.append(0.0); gmins.append(-float("inf")); rhos.append(float("inf"))
            rec.update({"success": False, "fr": 0.0, "raw": 0.0, "gmin": None, "rho": None})
            res["pairs"].append(rec)
            continue
        Lp = rr["length"]
        idxs = rr["path_idx"]
        pys = planner.iy[idxs].astype(int)
        pxs = planner.ix[idxs].astype(int)
        pzs = planner.iz[idxs].astype(int)
        s_true_route = sinr_true[pys, pxs, pzs]
        gmin = float(np.min(s_true_route) - tau)
        raw = bool(np.all(s_true_route >= tau))
        rho = float(Lp / Lopt)
        fr = bool(raw and rho <= 1.10)
        frs.append(1.0 if fr else 0.0); raws.append(1.0 if raw else 0.0)
        gmins.append(gmin); rhos.append(rho)
        rec.update({"success": True, "L_pred": Lp, "rho": rho, "gmin": gmin, "raw": raw, "fr": fr})
        res["pairs"].append(rec)
    if res["n_pairs_used"] > 0:
        arr_g = np.array([g for g in gmins if np.isfinite(g)])
        arr_r = np.array([r for r in rhos if np.isfinite(r)])
        res["fr"] = float(np.mean(frs))
        res["raw_feasible"] = float(np.mean(raws))
        if arr_g.size:
            res["gmin_mean"] = float(arr_g.mean())
            res["gmin_median"] = float(np.median(arr_g))
            res["gmin_p5"] = float(np.percentile(arr_g, 5))
        if arr_r.size:
            res["rho_mean"] = float(arr_r.mean())
            res["rho_median"] = float(np.median(arr_r))
            res["rho_p95"] = float(np.percentile(arr_r, 95))
            res["frac_rho_le_1p10"] = float(np.mean(arr_r <= 1.10))
    return res
