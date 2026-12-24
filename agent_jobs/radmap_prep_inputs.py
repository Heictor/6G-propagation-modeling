"""radmap_prep_inputs.py — build the 26-channel input tensor, targets and manifest (TH-1 section 0-1).

Saves radmap_inputs_v1.0_<City>_<N>.npz per city/N under work/radmap/inputs/ and
radmap_inputs_manifest.json. Idempotent: skips existing valid npz unless FORCE=1.
"""
import os, sys, json, time, glob, hashlib
import numpy as np
from radmap_common import (CITIES, CITY_ORDER, PRIMARY_COMBOS, EPS, GNB_HEIGHT, FC, C0,
                           N0_DBM, SCS_KHZ, NRB, M_PER_DEG, radmap_dir, out_dir,
                           volume_path, load_mat, sha256_file, city_center, gnb_local,
                           save_json, load_json)
import radmap_osm

T0 = time.time()


def log(*a):
    print(*a, flush=True)


def compute_los(H, xVec, yVec, zVec, gnb):
    """3D DDA LoS from serving gNB to each voxel centre (voxel-scale sampling)."""
    xs, ys, zs = gnb
    ny, nx = H.shape
    nz = len(zVec)
    dxs = xVec[None, :] - xs
    dys = yVec[:, None] - ys
    dxy = np.sqrt(dxs * dxs + dys * dys)
    ns_h = np.ceil(dxy / 10.0).astype(np.int32)
    LoS = np.ones((ny, nx, nz), dtype=np.float32)
    dx_step = float(xVec[1] - xVec[0])
    dy_step = float(yVec[1] - yVec[0])
    for iz in range(nz):
        dz_tot = float(zVec[iz]) - zs
        ns = np.maximum(ns_h, int(np.ceil(abs(dz_tot) / 2.0)))
        ns = np.maximum(ns, 1)
        maxns = int(ns.max())
        blocked = np.zeros((ny, nx), dtype=bool)
        for s in range(1, maxns + 1):
            active = (~blocked) & (s <= ns)
            if not active.any():
                break
            t = s / np.maximum(ns, 1)
            px = xs + t * dxs
            py = ys + t * dys
            pz = zs + t * dz_tot
            ix = np.rint((px - xVec[0]) / dx_step).astype(np.int32)
            iy = np.rint((py - yVec[0]) / dy_step).astype(np.int32)
            inb = (ix >= 0) & (ix < nx) & (iy >= 0) & (iy < ny)
            ixc = np.clip(ix, 0, nx - 1)
            iyc = np.clip(iy, 0, ny - 1)
            hit = inb & (H[iyc, ixc] > pz)
            blocked |= active & hit
        LoS[:, :, iz] = (~blocked).astype(np.float32)
    return LoS


def build_input_tensor(H, xVec, yVec, zVec, gnb):
    ny, nx = H.shape
    nz = len(zVec)
    X = np.zeros((26, ny, nx, nz), dtype=np.float32)
    X[0] = np.broadcast_to((H / 100.0)[:, :, None], (ny, nx, nz))
    X[1] = np.broadcast_to((H > 0).astype(np.float32)[:, :, None], (ny, nx, nz))
    X[2] = np.broadcast_to((zVec / 100.0).astype(np.float32)[None, None, :], (ny, nx, nz))
    X[3] = np.broadcast_to((xVec / 1000.0).astype(np.float32)[None, :, None], (ny, nx, nz))
    X[4] = np.broadcast_to((yVec / 1000.0).astype(np.float32)[:, None, None], (ny, nx, nz))
    xs, ys, zs = gnb["serving"]
    dxs = (xVec[None, :, None] - xs)
    dys = (yVec[:, None, None] - ys)
    dzs = (zVec[None, None, :] - zs)
    dhs = np.sqrt(dxs * dxs + dys * dys)
    rs = np.sqrt(dhs * dhs + dzs * dzs)
    X[5] = np.broadcast_to((dxs / 1000.0).astype(np.float32), (ny, nx, nz))
    X[6] = np.broadcast_to((dys / 1000.0).astype(np.float32), (ny, nx, nz))
    X[7] = np.broadcast_to((dzs / 100.0).astype(np.float32), (ny, nx, nz))
    X[8] = np.broadcast_to((dhs / 1000.0).astype(np.float32), (ny, nx, nz))
    X[9] = np.broadcast_to((rs / 1000.0).astype(np.float32), (ny, nx, nz))
    X[10] = np.broadcast_to((dys / np.maximum(dhs, EPS)).astype(np.float32), (ny, nx, nz))
    X[11] = np.broadcast_to((dxs / np.maximum(dhs, EPS)).astype(np.float32), (ny, nx, nz))
    X[12] = np.broadcast_to((dzs / np.maximum(rs, EPS)).astype(np.float32), (ny, nx, nz))
    for i, (xi, yi, zi) in enumerate(gnb["interferers"]):
        dxi = (xVec[None, :, None] - xi)
        dyi = (yVec[:, None, None] - yi)
        dhi = np.sqrt(dxi * dxi + dyi * dyi)
        base = 13 + 3 * i
        X[base] = np.broadcast_to((dhi / 1000.0).astype(np.float32), (ny, nx, nz))
        X[base + 1] = np.broadcast_to((dyi / np.maximum(dhi, EPS)).astype(np.float32), (ny, nx, nz))
        X[base + 2] = np.broadcast_to((dxi / np.maximum(dhi, EPS)).astype(np.float32), (ny, nx, nz))
    LoS = compute_los(H, xVec, yVec, zVec, gnb["serving"])
    X[25] = LoS
    return X, LoS


def git_commit():
    try:
        import subprocess
        repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        r = subprocess.run(["git", "-C", repo, "rev-parse", "HEAD"], capture_output=True, text=True, timeout=30)
        return r.stdout.strip()
    except Exception:
        return None


def height_from_obstacle_mask(city, zVec, shape):
    """Last-resort fallback: derive height raster from deposited KBS obstacleMask."""
    cases = [c for c in radmap_osm.kbs_case_paths() if city in os.path.basename(c) and "_B0_" in os.path.basename(c)]
    if not cases:
        return None, "no case"
    S = load_mat(sorted(cases)[0])
    d = radmap_osm.struct_to_dict(S.get("caseData", S))
    obs = None
    for k, v in d.items():
        if "obstacle" in k.lower():
            obs = np.asarray(v).astype(bool)
            break
    if obs is None or obs.ndim != 3:
        return None, "no 3D obstacleMask"
    if obs.shape != tuple(shape):
        return None, "shape mismatch %s" % (obs.shape,)
    H = np.zeros(obs.shape[:2], dtype=np.float32)
    zmax = obs.argmax(axis=2)  # first True layer
    has = obs.any(axis=2)
    H[has] = zVec[zmax[has]].astype(np.float32) + 2.0
    return H, "derived_from_obstacleMask"


def main():
    inp_dir = radmap_dir("inputs")
    osm_dir = radmap_dir("osm")
    manifest_path = os.path.join(inp_dir, "radmap_inputs_manifest.json")
    manifest = load_json(manifest_path, {}) or {}
    manifest.setdefault("version", "1.0")
    manifest["contract"] = "TH-1 v1.0"
    manifest["scs_khz"] = SCS_KHZ
    manifest["n0_dbm"] = N0_DBM
    manifest["fc_hz"] = FC
    manifest["m_per_deg"] = M_PER_DEG
    manifest["projection_note"] = ("x=(lon-lon0)*cosd(lat0)*111320, y=(lat-lat0)*111320; "
                                   "reproduces deposited xVec/yVec and prepareSWASTARCityCache.m "
                                   "(contract's pi*R/180 with R=6371000 differs by 0.11%)")
    manifest["git_commit"] = git_commit()
    manifest.setdefault("cities", {})

    prov = radmap_osm.locate_or_fetch_osm()
    log("OSM provenance:", json.dumps({k: {kk: vv for kk, vv in v.items() if kk != 'query'} for k, v in prov.items()})[:500])
    manifest["osm_sources"] = prov

    for city in CITY_ORDER:
        t_city = time.time()
        # load all volumes for the city to verify identical grids
        vols = {}
        for (c, N) in PRIMARY_COMBOS:
            if c != city:
                continue
            vp = volume_path(city, N)
            if vp is None:
                log("MISSING volume", city, N)
                continue
            S = load_mat(vp)
            vol = np.asarray(S["volField"], dtype=np.float32)
            xVec = np.asarray(S["xVec"], dtype=float).ravel()
            yVec = np.asarray(S["yVec"], dtype=float).ravel()
            zVec = np.asarray(S["zRefined"], dtype=float).ravel()
            assert vol.shape == (len(yVec), len(xVec), len(zVec)), (vol.shape, len(yVec), len(xVec), len(zVec))
            vols[N] = dict(path=vp, vol=vol, xVec=xVec, yVec=yVec, zVec=zVec,
                           sha=sha256_file(vp), valid=bool(np.isfinite(vol).mean()))
        if not vols:
            continue
        N0 = sorted(vols.keys())[0]
        xVec, yVec, zVec = vols[N0]["xVec"], vols[N0]["yVec"], vols[N0]["zVec"]
        ny, nx, nz = vols[N0]["vol"].shape
        for N in vols:
            assert np.allclose(vols[N]["xVec"], xVec) and np.allclose(vols[N]["yVec"], yVec) and np.allclose(vols[N]["zVec"], zVec)

        # height raster
        H_path = os.path.join(osm_dir, "H_%s.npy" % city)
        H_meta_path = os.path.join(osm_dir, "H_%s.json" % city)
        H_meta = load_json(H_meta_path, {}) or {}
        if os.path.isfile(H_path) and H_meta.get("rasterized"):
            H = np.load(H_path)
            log(city, "loaded cached H raster", H.shape)
        else:
            src = prov.get(city, {})
            H = None
            if src.get("path") and os.path.isfile(src["path"]):
                fmt = src.get("format", "overpass_json")
                buildings = radmap_osm.load_buildings(src["path"], fmt, city)
                log(city, "parsed buildings:", len(buildings), "from", os.path.basename(src["path"]))
                if buildings:
                    H = radmap_osm.rasterize_heights(buildings, xVec, yVec)
                    H_meta = {"rasterized": True, "source": src.get("source"),
                              "extract_date": src.get("extract_date"),
                              "n_buildings": len(buildings),
                              "height_rule": "explicit height; else levels*3.0; else 6.0 m (2 floors)"}
            if H is None:
                H, note = height_from_obstacle_mask(city, zVec, (ny, nx, nz))
                if H is None:
                    raise RuntimeError("no OSM and fallback failed for %s: %s" % (city, note))
                H_meta = {"rasterized": True, "source": "fallback", "note": note,
                          "flag": "DERIVED_FROM_OBSTACLE_MASK"}
                log(city, "FALLBACK height raster from obstacle mask")
            np.save(H_path, H.astype(np.float32))
            save_json(H_meta, H_meta_path)

        val = radmap_osm.validate_raster(city, H, xVec, yVec, zVec)
        log(city, "raster validation:", json.dumps(val)[:300])
        gnb = gnb_local(city)
        # build input tensor once per city (identical across N by construction)
        X, LoS = build_input_tensor(H, xVec, yVec, zVec, gnb)
        assert X.shape == (26, ny, nx, nz)
        assert np.isfinite(X).all(), "non-finite input tensor"
        LoS_frac = float(LoS.mean())
        log(city, "X built", X.shape, "LoS frac %.4f" % LoS_frac, "t=%.1fs" % (time.time() - t_city))

        for N, V in vols.items():
            vol = V["vol"]
            valid = np.isfinite(vol)
            outp = os.path.join(inp_dir, "radmap_inputs_v1.0_%s_%d.npz" % (city, N))
            if os.path.isfile(outp) and not os.environ.get("FORCE"):
                try:
                    z = np.load(outp)
                    if z["X"].shape == X.shape and z["Y_dB"].shape == vol.shape:
                        log("skip existing", os.path.basename(outp))
                        entry = manifest["cities"].setdefault(city, {}).setdefault(str(N), {})
                        if entry:
                            continue
                except Exception:
                    pass
            np.savez(outp, X=X, Y_dB=vol.astype(np.float32), valid_mask=valid,
                     xVec=xVec, yVec=yVec, zRefined=zVec, H=H.astype(np.float32),
                     gnb=json.dumps(gnb))
            entry = {
                "npz": outp, "npz_bytes": os.path.getsize(outp),
                "volume_path": V["path"], "volume_sha256": V["sha"],
                "shape": [ny, nx, nz], "valid_frac": float(valid.mean()),
                "valid_count": int(valid.sum()),
                "x_range": [float(xVec[0]), float(xVec[-1])],
                "y_range": [float(yVec[0]), float(yVec[-1])],
                "z_range": [float(zVec[0]), float(zVec[-1])],
                "input_finite": bool(np.isfinite(X).all()),
                "los_frac": LoS_frac,
                "raster_validation": val,
                "gnb": gnb,
                "osm": {k: H_meta.get(k) for k in ("source", "extract_date", "n_buildings", "flag")},
                "created": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            }
            manifest["cities"].setdefault(city, {})[str(N)] = entry
            save_json(manifest, manifest_path)
            log(city, N, "saved", os.path.basename(outp), "valid %.4f" % valid.mean())

    # write summary + artifact copy
    save_json(manifest, manifest_path)
    try:
        import shutil
        os.makedirs(out_dir(), exist_ok=True)
        shutil.copy2(manifest_path, os.path.join(out_dir(), "radmap_inputs_manifest.json"))
    except Exception:
        pass
    log("\n=== SUMMARY prep_inputs ===")
    for city in CITY_ORDER:
        for N in (1000, 2000, 4000):
            e = manifest["cities"].get(city, {}).get(str(N))
            if e:
                rv = e.get("raster_validation", {})
                log("%-8s N=%4d valid=%.4f shape=%s raster_mismatch=%s src=%s" % (
                    city, N, e["valid_frac"], e["shape"], rv.get("mismatch_frac"), e.get("osm", {}).get("source")))
            else:
                log("%-8s N=%4d MISSING" % (city, N))
    log("elapsed_s %.1f" % (time.time() - T0))


if __name__ == "__main__":
    main()
