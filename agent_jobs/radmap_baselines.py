"""radmap_baselines.py — IDW and ordinary kriging baselines on within-city folds (TH-1 section 4)."""
import os, sys, json, time, math, argparse
import numpy as np
from radmap_common import (PRIMARY_COMBOS, radmap_dir, out_dir, save_json, load_json,
                           frozen_path, load_mat, latlon_to_xy, fold_strip_mask,
                           results_path, pred_path)
from radmap_metrics import compute_metrics

T0 = time.time()


def log(*a):
    print(*a, flush=True)


def load_samples(city, N):
    p = frozen_path(city, N)
    if p is None:
        raise FileNotFoundError("frozen drops missing for %s N=%d" % (city, N))
    S = load_mat(p)
    keys = [k for k in S.keys() if not k.startswith("__")]
    ue = np.asarray(S["ueLocations"], dtype=float)
    sinr = np.asarray(S["SINR_dB"], dtype=float)
    h = np.asarray(S["heights_m"], dtype=float).ravel()
    if sinr.shape == (len(h), ue.shape[0]):
        sinr = sinr.T
    if ue.shape[1] == 2:
        lat, lon = ue[:, 0], ue[:, 1]
    else:
        raise RuntimeError("ueLocations shape %s" % (ue.shape,))
    x, y = latlon_to_xy(city, lat, lon)
    # [n, 21] -> long table
    nn, nh = sinr.shape
    xs = np.repeat(x[:, None], nh, axis=1).ravel()
    ys = np.repeat(y[:, None], nh, axis=1).ravel()
    zs = np.tile(h[None, :], (nn, 1)).ravel()
    vals = sinr.ravel()
    good = np.isfinite(vals) & np.isfinite(xs) & np.isfinite(ys) & np.isfinite(zs)
    return {"x": xs[good], "y": ys[good], "z": zs[good], "S": vals[good],
            "path": p, "keys": keys, "n_samples": int(good.sum()), "N": N}


def fit_variogram(xs, ys, zs, S, rng, max_pairs_samples=3000):
    """Empirical variogram in voxel units (x/10,y/10,z/2); WLS fit of exponential model."""
    from scipy.spatial.distance import cdist
    from scipy.optimize import least_squares
    n = len(S)
    sel = rng.choice(n, size=min(max_pairs_samples, n), replace=False)
    P = np.stack([xs[sel] / 10.0, ys[sel] / 10.0, zs[sel] / 2.0], axis=1)
    v = S[sel]
    # domain diagonal in voxel units
    diag = math.sqrt((P[:, 0].max() - P[:, 0].min()) ** 2 + (P[:, 1].max() - P[:, 1].min()) ** 2 +
                     (P[:, 2].max() - P[:, 2].min()) ** 2)
    nbins = int(max(10, min(200, math.floor(diag / 2.0))))
    edges = np.arange(0, nbins + 1, 1.0)
    sq_sum = np.zeros(nbins); cnt = np.zeros(nbins)
    for i0 in range(0, len(P), 400):
        D = cdist(P[i0:i0 + 400], P)
        DV = (v[i0:i0 + 400, None] - v[None, :]) ** 2
        iu = np.triu_indices(len(D), k=1) if False else None
        for r in range(D.shape[0]):
            d = D[r]
            mask = d > 1e-9
            # avoid double counting: only pairs with column index > global row index
            j = np.arange(len(P))
            gidx = i0 + r
            mask &= (j > gidx)
            b = np.floor(d[mask]).astype(int)
            ok = (b >= 0) & (b < nbins)
            if ok.any():
                np.add.at(sq_sum, b[ok], DV[r][mask][ok])
                np.add.at(cnt, b[ok], 1.0)
    centers = edges[:-1] + 0.5
    gamma = np.where(cnt > 0, 0.5 * sq_sum / np.maximum(cnt, 1), np.nan)
    ok = np.isfinite(gamma) & (cnt > 0)
    centers_f = centers[ok]; gamma_f = gamma[ok]; w_f = cnt[ok]
    var = float(np.var(S))
    if len(gamma_f) < 3:
        return {"c0": 0.05 * var, "c": 0.95 * var, "a": 30.0, "fit": "default_few_bins", "var": var, "nbins": nbins}
    def model(p, h):
        return p[0] + p[1] * (1.0 - np.exp(-3.0 * h / max(p[2], 1e-3)))
    def resid(p):
        return np.sqrt(w_f) * (model(p, centers_f) - gamma_f)
    p0 = [max(1e-4, 0.05 * var), max(1e-4, 0.95 * var), 30.0]
    bounds = ([0.0, 0.0, 1.0], [10.0 * var + 1e-6, 20.0 * var + 1e-6, 500.0])
    try:
        r = least_squares(resid, p0, bounds=bounds, max_nfev=200)
        c0, c, a = [float(x) for x in r.x]
        return {"c0": c0, "c": c, "a": a, "fit": "wls", "var": var, "nbins": nbins,
                "n_bins_used": int(ok.sum()), "cost": float(r.cost)}
    except Exception as e:
        return {"c0": 0.05 * var, "c": 0.95 * var, "a": 30.0, "fit": "default_error:%r" % (e,), "var": var, "nbins": nbins}


def idw_predict(sx, sy, sz, sval, tx, ty, tz, k=16, p=2.0, chunk=200000):
    from scipy.spatial import cKDTree
    pts = np.stack([sx, sy, sz], axis=1)
    tree = cKDTree(pts)
    out = np.zeros(len(tx), dtype=np.float32)
    for i in range(0, len(tx), chunk):
        q = np.stack([tx[i:i + chunk], ty[i:i + chunk], tz[i:i + chunk]], axis=1)
        kk = min(k, len(sval))
        d, idx = tree.query(q, k=kk)
        if kk == 1:
            d = d[:, None]; idx = idx[:, None]
        exact = d <= 1e-12
        w = 1.0 / np.maximum(d, 1e-12) ** p
        v = sval[idx]
        pred = (w * v).sum(axis=1) / w.sum(axis=1)
        has_exact = exact.any(axis=1)
        if has_exact.any():
            first = exact.argmax(axis=1)
            pred[has_exact] = v[np.arange(len(pred))[has_exact], first[has_exact]]
        out[i:i + chunk] = pred
    return out


def kriging_predict(sx, sy, sz, sval, tx, ty, tz, vg, k=8, chunk=20000, jitter=1e-6):
    from scipy.spatial import cKDTree
    c0, c, a = vg["c0"], vg["c"], vg["a"]
    pts = np.stack([sx / 10.0, sy / 10.0, sz / 2.0], axis=1)
    tree = cKDTree(pts)
    kk = min(k, len(sval))
    out = np.zeros(len(tx), dtype=np.float32)
    for i in range(0, len(tx), chunk):
        q = np.stack([tx[i:i + chunk] / 10.0, ty[i:i + chunk] / 10.0, tz[i:i + chunk] / 2.0], axis=1)
        d, idx = tree.query(q, k=kk)
        if kk == 1:
            d = d[:, None]; idx = idx[:, None]
        nb = pts[idx]  # [m,k,3]
        diff = nb[:, :, None, :] - nb[:, None, :, :]
        hh = np.sqrt((diff ** 2).sum(axis=-1))  # [m,k,k]
        m = len(d)
        A = np.zeros((m, kk + 1, kk + 1), dtype=np.float64)
        A[:, :kk, :kk] = c0 + c * (1.0 - np.exp(-3.0 * hh / a))
        A[:, :kk, kk] = 1.0
        A[:, kk, :kk] = 1.0
        b = np.zeros((m, kk + 1), dtype=np.float64)
        b[:, :kk] = c0 + c * (1.0 - np.exp(-3.0 * d / a))
        b[:, kk] = 1.0
        try:
            sol = np.linalg.solve(A, b[..., None])[..., 0]
        except np.linalg.LinAlgError:
            A[:, np.arange(kk), np.arange(kk)] += jitter
            sol = np.linalg.solve(A, b[..., None])[..., 0]
        w = sol[:, :kk]
        out[i:i + chunk] = (w * sval[idx]).sum(axis=1)
    return out


def run_fold(model_name, city, N, fold, samples, xVec, yVec, zVec, valid, rng_base=0):
    rid = "%s__within__%s__N%d__f%d__s0" % (model_name, city, N, fold)
    rpath = results_path(rid)
    if os.path.isfile(rpath):
        return "skip", None
    ny, nx, nz = valid.shape
    strip = fold_strip_mask(ny, nx, fold)
    strip3 = np.broadcast_to(strip[:, :, None], valid.shape)
    test_mask = valid & strip3
    # sample -> nearest cell -> training strips
    ix = np.clip(np.rint((samples["x"] - xVec[0]) / (xVec[1] - xVec[0])).astype(int), 0, nx - 1)
    iy = np.clip(np.rint((samples["y"] - yVec[0]) / (yVec[1] - yVec[0])).astype(int), 0, ny - 1)
    in_grid = (samples["x"] >= xVec[0] - 5) & (samples["x"] <= xVec[-1] + 5) & (samples["y"] >= yVec[0] - 5) & (samples["y"] <= yVec[-1] + 5)
    train_s = in_grid & (~strip[iy, ix])
    sx, sy, sz, sval = samples["x"][train_s], samples["y"][train_s], samples["z"][train_s], samples["S"][train_s]
    ty, tx, tz = np.nonzero(test_mask)
    txm = xVec[tx].astype(np.float64); tym = yVec[ty].astype(np.float64); tzm = zVec[tz].astype(np.float64)
    t0 = time.time()
    info = {}
    if model_name == "idw":
        pred = idw_predict(sx, sy, sz, sval, txm, tym, tzm, k=16, p=2.0)
    else:
        rng = np.random.default_rng(12345 + fold)
        vg = fit_variogram(sx, sy, sz, sval, rng)
        info["variogram"] = vg
        pred = kriging_predict(sx, sy, sz, sval, txm, tym, tzm, vg, k=8)
    full = np.full(valid.shape, np.nan, dtype=np.float32)
    full[ty, tx, tz] = pred
    true = np.asarray(valid, dtype=bool)
    # metrics need true dB volume: passed via closure (load below)
    wall = time.time() - t0
    ppath = pred_path(rid)
    np.save(ppath, full.astype(np.float16))
    return "computed", {"rid": rid, "full": full, "test_mask": test_mask, "info": info, "wall": wall,
                        "n_train_samples": int(train_s.sum()), "ppath": ppath}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--budget_s", type=float, default=1800.0)
    ap.add_argument("--models", type=str, default="idw,kriging")
    args = ap.parse_args()
    models = [m for m in args.models.split(",") if m]
    t0 = time.time()
    done = 0
    for (city, N) in PRIMARY_COMBOS:
        inp = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_%d.npz" % (city, N))
        if not os.path.isfile(inp):
            log("inputs missing for", city, N)
            continue
        z = np.load(inp)
        xVec = z["xVec"].astype(float); yVec = z["yVec"].astype(float); zVec = z["zRefined"].astype(float)
        Y = z["Y_dB"].astype(np.float32); valid = z["valid_mask"].astype(bool)
        samples = load_samples(city, N)
        log("city %s N=%d samples=%d keys=%s" % (city, N, samples["n_samples"], samples["keys"]))
        for fold in range(5):
            for m in models:
                rid = "%s__within__%s__N%d__f%d__s0" % (m, city, N, fold)
                if os.path.isfile(results_path(rid)):
                    continue
                if time.time() - t0 > args.budget_s:
                    log("budget exhausted; stopping")
                    break
                status, res = run_fold(m, city, N, fold, samples, xVec, yVec, zVec, valid)
                if status != "computed":
                    continue
                metrics = compute_metrics(res["full"], Y, res["test_mask"])
                row = {"run_id": rid, "model": m, "model_row": m, "protocol": "within",
                       "city": city, "N": N, "fold": fold, "seed": 0,
                       "steps_run": 0, "best_step": 0, "best_val_rmse_db": None,
                       "wall_s": res["wall"], "metrics": metrics,
                       "pred_key": rid, "pred_path": res["ppath"],
                       "n_train_samples": res["n_train_samples"],
                       "variogram": res["info"].get("variogram"),
                       "baseline": True}
                save_json({"run_id": rid, "spec": {"model": m, "protocol": "within", "city": city, "N": N, "fold": fold, "seed": 0},
                           "rows": [row], "wall_s_total": res["wall"]}, results_path(rid))
                done += 1
                log("DONE %s rmse %.3f wall %.1fs" % (rid, metrics.get("rmse", float("nan")), res["wall"]))
    log("\n=== SUMMARY baselines ===")
    log("computed %d; elapsed_s %.1f" % (done, time.time() - t0))


if __name__ == "__main__":
    main()
