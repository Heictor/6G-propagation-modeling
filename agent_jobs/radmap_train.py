"""radmap_train.py — training, evaluation and result recording for all learned models + 2D U-Net.

Implements TH-1 v1.0 section 3 (models), section 2 (splits/protocols), section 5 (metrics).
"""
import os, sys, json, time, math, hashlib, argparse
import numpy as np
from radmap_common import (CITY_ORDER, MODELS_ALL, MODELS_LEARNED, PRIMARY_COMBOS,
                           radmap_dir, out_dir, save_json, load_json, run_plan, run_id,
                           loco_sources, fold_strip_mask, results_path, pred_path,
                           volume_path, sha256_file, N0_DBM, PTX_DBM, FC, C0)
from radmap_metrics import compute_metrics
import radmap_models as RM
import torch
import torch.nn as nn
import torch.nn.functional as F
from contextlib import nullcontext

STEPS = {"unet3d": 8000, "pifno": 6000, "nf": 20000, "cnnt": 10000, "unet2d": 10000, "tlpinn": 10000}
EVAL_EVERY = {"unet3d": 1000, "pifno": 1000, "nf": 1000, "cnnt": 1000, "unet2d": 1000, "tlpinn": 1000}
PATIENCE = 10
CROP3D = (64, 64, 32)
CROP2D = 128
SLICE_BATCH = 16
NF_BATCH = 16384


def log(*a):
    print(*a, flush=True)


def autocast_ctx(device):
    if device == "cuda":
        try:
            return torch.amp.autocast("cuda", dtype=torch.float16)
        except Exception:
            return torch.cuda.amp.autocast(dtype=torch.float16)
    return nullcontext()


def make_scaler(device, enabled=True):
    en = bool(device == "cuda" and enabled)
    try:
        return torch.amp.GradScaler("cuda", enabled=en)
    except Exception:
        return torch.cuda.amp.GradScaler(enabled=en)


def load_npz(city, N):
    p = os.path.join(radmap_dir("inputs"), "radmap_inputs_v1.0_%s_%d.npz" % (city, N))
    if not os.path.isfile(p):
        raise FileNotFoundError(p)
    z = np.load(p)
    X = z["X"].astype(np.float32)
    Y = z["Y_dB"].astype(np.float32)
    M = z["valid_mask"].astype(bool)
    H = z["H"].astype(np.float32)
    xVec = z["xVec"].astype(float)
    yVec = z["yVec"].astype(float)
    zVec = z["zRefined"].astype(float)
    y = np.clip(Y, -30.0, 40.0) / 10.0
    y[~M] = 0.0
    return {"X": X, "Y": Y, "y": y.astype(np.float32), "M": M, "H": H,
            "xVec": xVec, "yVec": yVec, "zVec": zVec, "city": city, "N": N}


def pad3d_vol(vol, min_dims=(64, 64, 32), mult=8):
    ny, nx, nz = vol["M"].shape
    py = max(min_dims[0], int(math.ceil(ny / mult) * mult))
    px = max(min_dims[1], int(math.ceil(nx / mult) * mult))
    pz = max(min_dims[2], int(math.ceil(nz / mult) * mult))
    dy, dx, dz = py - ny, px - nx, pz - nz
    X = np.pad(vol["X"], ((0, 0), (0, dy), (0, dx), (0, dz)), mode="constant")
    y = np.pad(vol["y"], ((0, dy), (0, dx), (0, dz)), mode="constant")
    M = np.pad(vol["M"], ((0, dy), (0, dx), (0, dz)), mode="constant")
    out = dict(vol)
    out["Xp"], out["yp"], out["Mp"] = X, y, M
    out["pad"] = (dy, dx, dz)
    for key in ("train_mask", "val_mask", "test_mask"):
        if key in vol:
            out[key + "p"] = np.pad(vol[key], ((0, dy), (0, dx), (0, dz)), mode="constant")
    return out


def pad2d_vol(vol, mult=16, min_side=128):
    ny, nx, nz = vol["M"].shape
    py = max(min_side, int(math.ceil(ny / mult) * mult))
    px = max(min_side, int(math.ceil(nx / mult) * mult))
    dy, dx = py - ny, px - nx
    X = np.pad(vol["X"], ((0, 0), (0, dy), (0, dx), (0, 0)), mode="constant")
    y = np.pad(vol["y"], ((0, dy), (0, dx), (0, 0)), mode="constant")
    M = np.pad(vol["M"], ((0, dy), (0, dx), (0, 0)), mode="constant")
    out = dict(vol)
    out["Xp"], out["yp"], out["Mp"] = X, y, M
    out["pad"] = (dy, dx)
    for key in ("train_mask", "val_mask", "test_mask"):
        if key in vol:
            out[key + "p"] = np.pad(vol[key], ((0, dy), (0, dx), (0, 0)), mode="constant")
    return out


def make_val_mask(train_mask, seed):
    idx = np.flatnonzero(train_mask.ravel())
    rng = np.random.default_rng(seed)
    nval = max(1, int(round(0.1 * len(idx))))
    sel = rng.choice(len(idx), size=nval, replace=False)
    val = np.zeros(train_mask.size, dtype=bool)
    val[idx[sel]] = True
    return val.reshape(train_mask.shape)


# ---------------------------------------------------------------- physics loss (shared PI-FNO / TL-PINN)
def physics_loss(S_hat_db, r_m, los, mask, rng, lambda_bound=1.0, lambda_rank=1.0):
    """S_hat_db [B,N] dB predictions; r_m [B,N] metres; los [B,N] bool; mask [B,N] bool."""
    loss = S_hat_db.new_zeros(())
    bm = mask & los
    if bm.any():
        r = torch.clamp(r_m[bm], min=1.0)
        fspl = 20.0 * torch.log10(4.0 * math.pi * r * FC / C0)
        smax = PTX_DBM - fspl - N0_DBM
        v = torch.relu(S_hat_db[bm] - smax)
        loss = loss + lambda_bound * (v * v).mean()
    # rank term: 4096 pairs matched in r within 10 m
    los_idx = torch.nonzero(mask & los, as_tuple=False)
    nlos_idx = torch.nonzero(mask & (~los), as_tuple=False)
    if los_idx.shape[0] > 0 and nlos_idx.shape[0] > 0:
        r_l = r_m[los_idx[:, 0], los_idx[:, 1]].detach().cpu().numpy()
        r_n = r_m[nlos_idx[:, 0], nlos_idx[:, 1]].detach().cpu().numpy()
        order = np.argsort(r_l)
        r_ls = r_l[order]
        npairs = min(4096, nlos_idx.shape[0] * 4)
        pick = rng.integers(0, nlos_idx.shape[0], size=npairs)
        left = np.searchsorted(r_ls, r_n[pick] - 10.0, side="left")
        right = np.searchsorted(r_ls, r_n[pick] + 10.0, side="right")
        ok = right > left
        if ok.any():
            pick_ok = pick[ok]
            l_ok = left[ok]
            r_ok = right[ok]
            off = (rng.random(pick_ok.shape[0]) * (r_ok - l_ok)).astype(np.int64)
            j_los = order[l_ok + off]
            i_nl = nlos_idx[pick_ok]
            i_lo = los_idx[j_los]
            s_nl = S_hat_db[i_nl[:, 0], i_nl[:, 1]]
            s_lo = S_hat_db[i_lo[:, 0], i_lo[:, 1]]
            v = torch.relu(s_nl - s_lo + 3.0)
            loss = loss + lambda_rank * (v * v).mean()
    return loss


# ---------------------------------------------------------------- 3D volume family (unet3d, pifno)
def random_crop3d(pad_vols, masks_key, rng):
    for _ in range(8):
        v = pad_vols[int(rng.integers(0, len(pad_vols)))]
        Xp = v["Xp"]; yp = v["yp"]; Mp = v[masks_key + "p"]
        py, px, pz = Mp.shape
        y0 = int(rng.integers(0, py - CROP3D[0] + 1))
        x0 = int(rng.integers(0, px - CROP3D[1] + 1))
        z0 = int(rng.integers(0, pz - CROP3D[2] + 1))
        sl = (slice(y0, y0 + CROP3D[0]), slice(x0, x0 + CROP3D[1]), slice(z0, z0 + CROP3D[2]))
        m = Mp[sl]
        if m.any():
            return Xp[:, sl[0], sl[1], sl[2]], yp[sl], m, v["Xp"][:, sl[0], sl[1], sl[2]]
    return None


def predict_volume_3d(model, pad_vol, device, stride=(32, 32, 16), use_amp=True):
    Xp = pad_vol["Xp"]
    py, px, pz = pad_vol["Mp"].shape
    acc = np.zeros((py, px, pz), dtype=np.float32)
    cnt = np.zeros((py, px, pz), dtype=np.float32)
    def starts(L, W, S):
        ss = list(range(0, max(L - W + 1, 1), S))
        if L - W not in ss:
            ss.append(max(L - W, 0))
        return sorted(set(ss))
    model.eval()
    with torch.no_grad():
        for y0 in starts(py, CROP3D[0], stride[0]):
            for x0 in starts(px, CROP3D[1], stride[1]):
                for z0 in starts(pz, CROP3D[2], stride[2]):
                    crop = Xp[:, y0:y0 + CROP3D[0], x0:x0 + CROP3D[1], z0:z0 + CROP3D[2]]
                    t = torch.from_numpy(crop[None]).to(device)
                    if device == "cuda":
                        t = t.contiguous(memory_format=torch.channels_last_3d)
                    ctx = autocast_ctx(device) if use_amp else nullcontext()
                    with ctx:
                        p = model(t)
                    if torch.is_complex(p):
                        p = p.real
                    p = p.float().cpu().numpy()[0, 0] * 10.0
                    acc[y0:y0 + CROP3D[0], x0:x0 + CROP3D[1], z0:z0 + CROP3D[2]] += p
                    cnt[y0:y0 + CROP3D[0], x0:x0 + CROP3D[1], z0:z0 + CROP3D[2]] += 1.0
    out = acc / np.maximum(cnt, 1e-6)
    dy, dx, dz = pad_vol["pad"]
    ny, nx, nz = pad_vol["M"].shape
    return out[:ny, :nx, :nz]


def val_rmse_3d(model, pad_vols, device, use_amp=True):
    se = 0.0
    n = 0
    for v in pad_vols:
        m = v.get("val_maskp")
        if m is None or not m.any():
            continue
        pred = predict_volume_3d(model, v, device, use_amp=use_amp)
        sel = m[:v["M"].shape[0], :v["M"].shape[1], :v["M"].shape[2]]
        p = pred[sel]
        t = v["Y"][sel]
        se += float(np.sum((p - t) ** 2))
        n += int(sel.sum())
    return math.sqrt(se / max(n, 1)), n


def train_3d(model_name, src_vols, target_vol, device, seed, rng, log_fn=log):
    torch.manual_seed(seed); np.random.seed(seed)
    pad_src = [pad3d_vol(v) for v in src_vols]
    pad_tgt = pad3d_vol(target_vol)
    steps = STEPS[model_name]
    eval_every = EVAL_EVERY[model_name]
    if model_name == "unet3d":
        model = RM.UNet3D(26)
    else:
        model = RM.PIFNO(26, width=32, modes=(12, 12, 8), n_layers=4)
    if device == "cuda":
        torch.backends.cudnn.benchmark = True
        model = model.to(device, memory_format=torch.channels_last_3d)
    else:
        model = model.to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=steps, eta_min=1e-5)
    use_amp = (device == "cuda" and model_name != "pifno")
    scaler = make_scaler(device, enabled=use_amp)
    best = float("inf"); best_state = None; best_step = 0; bad = 0
    t0 = time.time()
    for step in range(1, steps + 1):
        model.train()
        opt.zero_grad(set_to_none=True)
        # batch 2 crops
        xb_list, yb_list, mb_list = [], [], []
        tries = 0
        while len(xb_list) < 2 and tries < 12:
            tries += 1
            c = random_crop3d(pad_src, "train_mask", rng)
            if c is None:
                continue
            xb_list.append(c[0]); yb_list.append(c[1]); mb_list.append(c[2])
        if not xb_list:
            continue
        xb = torch.from_numpy(np.stack(xb_list)).to(device)
        if device == "cuda":
            xb = xb.contiguous(memory_format=torch.channels_last_3d)
        yb = torch.from_numpy(np.stack(yb_list)).to(device)
        mb = torch.from_numpy(np.stack(mb_list)).to(device)
        ctx = autocast_ctx(device) if use_amp else nullcontext()
        with ctx:
            out = model(xb)[:, 0]
            if torch.is_complex(out):
                out = out.real
            m = mb.float()
            l_data = (((out - yb) ** 2) * m).sum() / torch.clamp(m.sum(), min=1.0)
            loss = l_data
            if model_name == "pifno":
                lam = 0.1 * min(1.0, step / 1000.0)
                if lam > 0:
                    S_db = (out * 10.0).float()
                    r_m = xb[:, 9] * 1000.0
                    los = xb[:, 25] > 0.5
                    l_phys = physics_loss(S_db.reshape(S_db.shape[0], -1), r_m.reshape(r_m.shape[0], -1),
                                          los.reshape(los.shape[0], -1), mb.reshape(mb.shape[0], -1), rng)
                    loss = loss + lam * l_phys
        scaler.scale(loss).backward()
        scaler.unscale_(opt)
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        scaler.step(opt)
        scaler.update()
        sched.step()
        if step % eval_every == 0 or step == steps:
            vr, nv = val_rmse_3d(model, pad_src, device, use_amp=use_amp)
            if vr < best - 1e-4:
                best = vr; best_step = step; bad = 0
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            else:
                bad += 1
            log_fn("  [%s] step %d/%d val_rmse %.4f dB best %.4f (bad %d) t=%.0fs" % (
                model_name, step, steps, vr, best, bad, time.time() - t0))
            if bad >= PATIENCE:
                log_fn("  early stop at step %d" % step)
                break
    if best_state is not None:
        model.load_state_dict(best_state)
    pred = predict_volume_3d(model, pad_tgt, device, use_amp=use_amp)
    return {"model": model, "pred_db": pred, "best_val_rmse_db": best, "best_step": best_step,
            "steps_run": step, "wall_s": time.time() - t0}


# ---------------------------------------------------------------- slice family (cnnt, unet2d)
def predict_volume_2d(model, pad_vol, device):
    Xp = pad_vol["Xp"]
    ny, nx, nz = pad_vol["M"].shape
    py, px = pad_vol["Mp"].shape[:2]
    out = np.zeros((py, px, nz), dtype=np.float32)
    model.eval()
    with torch.no_grad():
        for iz in range(nz):
            sl = Xp[:, :, :, iz][None]
            t = torch.from_numpy(sl).to(device)
            with autocast_ctx(device):
                p = model(t)
            out[:, :, iz] = p.float().cpu().numpy()[0, 0] * 10.0
    dy, dx = pad_vol["pad"]
    return out[:ny, :nx, :nz]


def val_rmse_2d(model, pad_vols, device):
    se = 0.0; n = 0
    for v in pad_vols:
        m = v.get("val_maskp")
        if m is None or not m.any():
            continue
        pred = predict_volume_2d(model, v, device)
        ny, nx, nz = v["M"].shape
        sel = m[:ny, :nx, :nz]
        se += float(np.sum((pred[sel] - v["Y"][sel]) ** 2))
        n += int(sel.sum())
    return math.sqrt(se / max(n, 1)), n


def train_2d(model_name, src_vols, target_vol, device, seed, rng, log_fn=log):
    torch.manual_seed(seed); np.random.seed(seed)
    pad_src = [pad2d_vol(v) for v in src_vols]
    pad_tgt = pad2d_vol(target_vol)
    steps = STEPS[model_name]
    eval_every = EVAL_EVERY[model_name]
    model = RM.CNNT(26) if model_name == "cnnt" else RM.UNet2D(26)
    model = model.to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=steps, eta_min=1e-5)
    scaler = make_scaler(device)
    best = float("inf"); best_state = None; best_step = 0; bad = 0
    t0 = time.time()
    for step in range(1, steps + 1):
        model.train()
        opt.zero_grad(set_to_none=True)
        xs, ys, ms = [], [], []
        tries = 0
        while len(xs) < SLICE_BATCH and tries < 40:
            tries += 1
            v = pad_src[int(rng.integers(0, len(pad_src)))]
            Xp = v["Xp"]; yp = v["yp"]; Mp = v["train_maskp"]
            py, px, nz = Mp.shape
            iz = int(rng.integers(0, nz))
            y0 = int(rng.integers(0, py - CROP2D + 1))
            x0 = int(rng.integers(0, px - CROP2D + 1))
            m = Mp[y0:y0 + CROP2D, x0:x0 + CROP2D, iz]
            if not m.any():
                continue
            xs.append(Xp[:, y0:y0 + CROP2D, x0:x0 + CROP2D, iz])
            ys.append(yp[y0:y0 + CROP2D, x0:x0 + CROP2D, iz])
            ms.append(m)
        if not xs:
            continue
        xb = torch.from_numpy(np.stack(xs)).to(device)
        yb = torch.from_numpy(np.stack(ys)).to(device)
        mb = torch.from_numpy(np.stack(ms)).to(device)
        with autocast_ctx(device):
            out = model(xb)[:, 0]
            m = mb.float()
            loss = (((out - yb) ** 2) * m).sum() / torch.clamp(m.sum(), min=1.0)
        scaler.scale(loss).backward()
        scaler.unscale_(opt)
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        scaler.step(opt)
        scaler.update()
        sched.step()
        if step % eval_every == 0 or step == steps:
            vr, nv = val_rmse_2d(model, pad_src, device)
            if vr < best - 1e-4:
                best = vr; best_step = step; bad = 0
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            else:
                bad += 1
            log_fn("  [%s] step %d/%d val_rmse %.4f dB best %.4f (bad %d) t=%.0fs" % (
                model_name, step, steps, vr, best, bad, time.time() - t0))
            if bad >= PATIENCE:
                log_fn("  early stop at step %d" % step)
                break
    if best_state is not None:
        model.load_state_dict(best_state)
    pred = predict_volume_2d(model, pad_tgt, device)
    return {"model": model, "pred_db": pred, "best_val_rmse_db": best, "best_step": best_step,
            "steps_run": step, "wall_s": time.time() - t0}


# ---------------------------------------------------------------- point family (nf, tlpinn)
def build_point_data(src_vols, target_vol, kind):
    """Build feature matrices and index maps for source and target volumes."""
    src = []
    for v in src_vols:
        feats, vidx = RM.build_features(v["X"], v["H"], v["xVec"], v["yVec"], v["zVec"], v["M"], kind=kind)
        tr = v["train_mask"].ravel()[vidx]
        va = v["val_mask"].ravel()[vidx]
        yv = v["y"].ravel()[vidx]
        ydb = v["Y"].ravel()[vidx]
        src.append({"feats": feats, "vidx": vidx, "train": tr, "val": va, "y": yv, "Y_dB": ydb})
    tfeats, tvidx = RM.build_features(target_vol["X"], target_vol["H"], target_vol["xVec"],
                                      target_vol["yVec"], target_vol["zVec"], target_vol["M"], kind=kind)
    tgt = {"feats": tfeats, "vidx": tvidx, "Y_dB": target_vol["Y"].ravel()[tvidx]}
    return src, tgt


def predict_point_chunks(model, feats, device, chunk=200000):
    out = np.zeros(feats.shape[0], dtype=np.float32)
    model.eval()
    with torch.no_grad():
        for i in range(0, feats.shape[0], chunk):
            f = torch.from_numpy(feats[i:i + chunk]).to(device)
            with autocast_ctx(device):
                p = model(f)
            out[i:i + chunk] = p.float().cpu().numpy().reshape(-1) * 10.0
    return out


def predict_point_volume(model, target_vol, tgt, device):
    ny, nx, nz = target_vol["M"].shape
    out = np.full(ny * nx * nz, np.nan, dtype=np.float32)
    pred = predict_point_chunks(model, tgt["feats"], device)
    out[tgt["vidx"]] = pred
    return out.reshape(ny, nx, nz)


def train_point(model_name, src_vols, target_vol, device, seed, rng, log_fn=log, ft_calib_vol=None):
    torch.manual_seed(seed); np.random.seed(seed)
    kind = "nf" if model_name == "nf" else "tlpinn"
    src, tgt = build_point_data(src_vols, target_vol, kind)
    if model_name == "nf":
        model = RM.MLPRes(src[0]["feats"].shape[1], width=256, n_hidden=5).to(device)
    else:
        model = RM.MLPRes6(src[0]["feats"].shape[1], width=256).to(device)
    steps = STEPS[model_name]
    eval_every = EVAL_EVERY[model_name]
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=steps, eta_min=1e-5)
    scaler = make_scaler(device)
    best = float("inf"); best_state = None; best_step = 0; bad = 0
    t0 = time.time()

    # concatenate training voxel pools across sources
    train_pool = []
    for si, s in enumerate(src):
        idx = np.flatnonzero(s["train"])
        train_pool.append((si, idx))
    total_train = sum(len(i) for _, i in train_pool)

    def sample_train(n):
        pick = rng.integers(0, total_train, size=n)
        # map global index to (source, local)
        out_f = np.zeros((n, src[0]["feats"].shape[1]), dtype=np.float32)
        out_y = np.zeros((n,), dtype=np.float32)
        out_v = np.zeros((n,), dtype=np.int64)
        out_si = np.zeros((n,), dtype=np.int64)
        off = 0
        for si, idx in train_pool:
            mask = (pick >= off) & (pick < off + len(idx))
            if mask.any():
                loc = idx[pick[mask] - off]
                out_f[mask] = src[si]["feats"][loc]
                out_y[mask] = src[si]["y"][loc]
                out_v[mask] = src[si]["vidx"][loc]
                out_si[mask] = si
            off += len(idx)
        return out_f, out_y, out_si

    def val_rmse():
        se = 0.0; n = 0
        for s in src:
            vi = np.flatnonzero(s["val"])
            if len(vi) == 0:
                continue
            p = predict_point_chunks(model, s["feats"][vi], device)
            t = s["Y_dB"][vi]
            se += float(np.sum((p - t) ** 2)); n += len(vi)
        return math.sqrt(se / max(n, 1)), n

    lam_phys = 0.1 if model_name == "tlpinn" else 0.0
    for step in range(1, steps + 1):
        model.train()
        opt.zero_grad(set_to_none=True)
        fb, yb, sib = sample_train(NF_BATCH)
        ft = torch.from_numpy(fb).to(device)
        yt = torch.from_numpy(yb).to(device)
        with autocast_ctx(device):
            out = model(ft).reshape(-1)
            loss = ((out - yt) ** 2).mean()
            if lam_phys > 0:
                S_db = (out * 10.0).float().reshape(1, -1)
                r_m = (ft[:, 9] * 1000.0).float().reshape(1, -1)
                los = (ft[:, 25] > 0.5).reshape(1, -1)
                msk = torch.ones_like(los)
                l_phys = physics_loss(S_db, r_m, los, msk, rng)
                loss = loss + lam_phys * l_phys
        scaler.scale(loss).backward()
        scaler.unscale_(opt)
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        scaler.step(opt)
        scaler.update()
        sched.step()
        if step % eval_every == 0 or step == steps:
            vr, nv = val_rmse()
            if vr < best - 1e-4:
                best = vr; best_step = step; bad = 0
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            else:
                bad += 1
            log_fn("  [%s] step %d/%d val_rmse %.4f dB best %.4f (bad %d) t=%.0fs" % (
                model_name, step, steps, vr, best, bad, time.time() - t0))
            if bad >= PATIENCE:
                log_fn("  early stop at step %d" % step)
                break
    if best_state is not None:
        model.load_state_dict(best_state)
    res = {"model": model, "best_val_rmse_db": best, "best_step": best_step,
           "steps_run": step, "wall_s": time.time() - t0}
    res["pred_zero"] = predict_point_volume(model, target_vol, tgt, device)
    if model_name == "tlpinn":
        # Stage 2: freeze first 2 hidden layers (lin_in, lins[0]); fine-tune rest on K=1000 target calibration voxels
        cal_vol = ft_calib_vol if ft_calib_vol is not None else target_vol
        if cal_vol is target_vol:
            cf, cidx = tgt["feats"], tgt["vidx"]
        else:
            cf, cidx = RM.build_features(cal_vol["X"], cal_vol["H"], cal_vol["xVec"], cal_vol["yVec"],
                                         cal_vol["zVec"], cal_vol["M"], kind="tlpinn")
        cmask = cal_vol.get("calib_mask")
        if cmask is not None:
            keep = cmask.ravel()[cidx]
            cf = cf[keep]; cidx = cidx[keep]
        rng_c = np.random.default_rng(0)
        K = min(1000, cf.shape[0])
        sel = rng_c.choice(cf.shape[0], size=K, replace=False)
        cal_f = cf[sel]
        cal_y = cal_vol["Y"].ravel()[cidx[sel]]
        cal_y_norm = np.clip(cal_y, -30.0, 40.0) / 10.0
        for p in model.parameters():
            p.requires_grad = True
        for p in model.lin_in.parameters():
            p.requires_grad = False
        for p in model.lins[0].parameters():
            p.requires_grad = False
        params = [p for p in model.parameters() if p.requires_grad]
        opt2 = torch.optim.AdamW(params, lr=1e-4, weight_decay=1e-4)
        sched2 = torch.optim.lr_scheduler.CosineAnnealingLR(opt2, T_max=2000, eta_min=1e-5)
        scaler2 = make_scaler(device)
        cal_ft = torch.from_numpy(cal_f).to(device)
        cal_yt = torch.from_numpy(cal_y_norm.astype(np.float32)).to(device)
        t2 = time.time()
        for step2 in range(1, 2001):
            model.train()
            opt2.zero_grad(set_to_none=True)
            with autocast_ctx(device):
                out = model(cal_ft).reshape(-1)
                loss = ((out - cal_yt) ** 2).mean()
                S_db = (out * 10.0).float().reshape(1, -1)
                r_m = (cal_ft[:, 9] * 1000.0).float().reshape(1, -1)
                los = (cal_ft[:, 25] > 0.5).reshape(1, -1)
                l_phys = physics_loss(S_db, r_m, los, torch.ones_like(los), rng_c)
                loss = loss + 0.1 * l_phys
            scaler2.scale(loss).backward()
            scaler2.unscale_(opt2)
            torch.nn.utils.clip_grad_norm_(params, 1.0)
            scaler2.step(opt2)
            scaler2.update()
            sched2.step()
            if step2 % 500 == 0:
                log_fn("  [tlpinn-ft] step %d/2000 loss %.5f t=%.0fs" % (step2, float(loss), time.time() - t2))
        res["pred_ft"] = predict_point_volume(model, target_vol, tgt, device)
        res["ft_wall_s"] = time.time() - t2
        res["calib_K"] = int(K)
        res["frozen_layers"] = "lin_in,lins[0]"
    return res


# ---------------------------------------------------------------- run driver
def prepare_run(spec, seed):
    city = spec["city"]; N = spec["N"]; protocol = spec["protocol"]; fold = spec["fold"]
    tgt = load_npz(city, N)
    ny, nx, nz = tgt["M"].shape
    if protocol == "within":
        strip = fold_strip_mask(ny, nx, fold)
        strip3 = np.broadcast_to(strip[:, :, None], tgt["M"].shape)
        train_mask = tgt["M"] & (~strip3)
        test_mask = tgt["M"] & strip3
        val_mask = make_val_mask(train_mask, seed=1000 + fold)
        train_mask = train_mask & (~val_mask)
        tgt["train_mask"] = train_mask; tgt["val_mask"] = val_mask; tgt["test_mask"] = test_mask
        src_vols = [tgt]
        calib_mask = train_mask.copy()
    else:
        srcs = loco_sources(city, N)
        src_vols = []
        for sc in srcs:
            v = load_npz(sc, N)
            vm = make_val_mask(v["M"], seed=2000 + seed)
            v["train_mask"] = v["M"] & (~vm)
            v["val_mask"] = vm
            src_vols.append(v)
        tgt["train_mask"] = np.zeros_like(tgt["M"]); tgt["val_mask"] = np.zeros_like(tgt["M"])
        tgt["test_mask"] = tgt["M"]
        calib_mask = tgt["M"].copy()
    return src_vols, tgt, calib_mask


def run_one(spec, budget_end=None, log_fn=log):
    rid = spec["run_id"]
    model_name = spec["model"]; protocol = spec["protocol"]; city = spec["city"]; N = spec["N"]
    fold = spec["fold"]; seed = spec["seed"]
    res_dir = radmap_dir("runs", rid)
    rpath = os.path.join(res_dir, "result.json")
    if os.path.isfile(rpath):
        return "skip", load_json(rpath)
    device = "cuda" if torch.cuda.is_available() else "cpu"
    src_vols, tgt, calib_mask = prepare_run(spec, seed)
    if spec["model"] == "tlpinn":
        tgt["calib_mask"] = calib_mask
    rng = np.random.default_rng(100 + seed + fold + 17)
    log_fn("=== run %s device=%s sources=%s ===" % (rid, device, [v["city"] for v in src_vols]))
    t0 = time.time()
    if model_name in ("unet3d", "pifno"):
        out = train_3d(model_name, src_vols, tgt, device, seed, rng, log_fn)
        rows = [(model_name, out["pred_db"], out["best_val_rmse_db"], out["best_step"], out["steps_run"], out["wall_s"])]
    elif model_name in ("cnnt", "unet2d"):
        out = train_2d(model_name, src_vols, tgt, device, seed, rng, log_fn)
        rows = [(model_name, out["pred_db"], out["best_val_rmse_db"], out["best_step"], out["steps_run"], out["wall_s"])]
    elif model_name in ("nf", "tlpinn"):
        cal_vol = tgt if protocol == "loco" else tgt
        out = train_point(model_name, src_vols, tgt, device, seed, rng, log_fn, ft_calib_vol=cal_vol)
        if model_name == "nf":
            rows = [("nf", out["pred_zero"], out["best_val_rmse_db"], out["best_step"], out["steps_run"], out["wall_s"])]
        else:
            rows = [("tlpinn0", out["pred_zero"], out["best_val_rmse_db"], out["best_step"], out["steps_run"], out["wall_s"]),
                    ("tlpinnft", out["pred_ft"], out["best_val_rmse_db"], out["best_step"], out["steps_run"], out["wall_s"] + out.get("ft_wall_s", 0.0))]
    else:
        raise ValueError(model_name)

    test_mask = tgt["test_mask"] & tgt["M"]
    out_rows = []
    for (row_name, pred, best_val, best_step, steps_run, wall) in rows:
        metrics = compute_metrics(pred, tgt["Y"], test_mask)
        pkey = rid if row_name == model_name else rid + "__" + row_name
        ppath = pred_path(pkey)
        np.save(ppath, pred.astype(np.float16))
        row = {"run_id": rid, "model": model_name, "model_row": row_name,
               "protocol": protocol, "city": city, "N": N, "fold": fold, "seed": seed,
               "n_source": len(src_vols), "sources": [v["city"] for v in src_vols],
               "steps_run": int(steps_run), "best_step": int(best_step),
               "best_val_rmse_db": float(best_val), "wall_s": float(wall),
               "n_train_voxels": int(sum(v["train_mask"].sum() for v in src_vols)),
               "n_val_voxels": int(sum(v["val_mask"].sum() for v in src_vols)),
               "n_test_voxels": int(test_mask.sum()),
               "metrics": metrics, "pred_key": pkey, "pred_path": ppath,
               "device": device, "torch_version": torch.__version__,
               "gpu": torch.cuda.get_device_name(0) if torch.cuda.is_available() else None,
               "created": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
        out_rows.append(row)
    result = {"run_id": rid, "spec": spec, "rows": out_rows, "wall_s_total": time.time() - t0}
    save_json(result, rpath)
    log_fn("DONE %s rows=%s rmse=%s" % (rid, [r["model_row"] for r in out_rows],
                                        [round(r["metrics"].get("rmse", float("nan")), 3) for r in out_rows]))
    return "trained", result


def pending_runs(only_models=None):
    plan = run_plan()
    pend = []
    for spec in plan:
        if only_models and spec["model"] not in only_models:
            continue
        rpath = results_path(spec["run_id"])
        if os.path.isfile(rpath):
            continue
        pend.append(spec)
    return pend


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--budget_s", type=float, default=5400.0)
    ap.add_argument("--max_runs", type=int, default=100)
    ap.add_argument("--only_models", type=str, default="")
    ap.add_argument("--run_id", type=str, default="")
    args = ap.parse_args()
    t0 = time.time()
    only = [x for x in args.only_models.split(",") if x] or None
    if args.run_id:
        specs = [s for s in run_plan() if s["run_id"] == args.run_id]
    else:
        specs = pending_runs(only)
    log("pending runs: %d (only=%s)" % (len(specs), only))
    done = 0
    attempts = 0
    consec_err = 0
    outcomes = []
    for spec in specs:
        if attempts >= args.max_runs:
            break
        rem = args.budget_s - (time.time() - t0)
        if rem < 180:
            log("budget exhausted (%.0f s left); stopping before %s" % (rem, spec["run_id"]))
            break
        attempts += 1
        try:
            status, res = run_one(spec)
            log("run %s -> %s" % (spec["run_id"], status))
            done += 1
            consec_err = 0
            rows = res.get("rows", []) if isinstance(res, dict) else []
            vr = rows[0].get("best_val_rmse_db") if rows else None
            tr = rows[0].get("metrics", {}).get("rmse") if rows else None
            wl = res.get("wall_s_total") if isinstance(res, dict) else None
            outcomes.append("RESULT %s status=%s wall=%.0fs val_rmse=%s test_rmse=%s" % (
                spec["run_id"], status, (wl or 0.0),
                ("%.3f" % vr) if vr is not None else "NA",
                ("%.3f" % tr) if tr is not None else "NA"))
        except Exception as e:
            import traceback
            traceback.print_exc()
            log("ERROR in run %s: %r" % (spec["run_id"], e))
            err_path = os.path.join(radmap_dir("runs", spec["run_id"]), "error.json")
            save_json({"run_id": spec["run_id"], "error": repr(e),
                       "traceback": traceback.format_exc()[-3000:]}, err_path)
            outcomes.append("RESULT %s status=ERROR err=%s" % (spec["run_id"], repr(e)[:150]))
            consec_err += 1
            if consec_err >= 3:
                log("3 consecutive run errors; stopping this job")
                break
    pend = pending_runs(only)
    log("\n=== SUMMARY train ===")
    log("completed_this_job %d; remaining_planned %d; elapsed_s %.1f" % (done, len(pend), time.time() - t0))
    if pend:
        log("next_pending: %s" % pend[0]["run_id"])
    for line in outcomes[-20:]:
        log(line)
    try:
        import shutil
        os.makedirs(out_dir(), exist_ok=True)
        save_json({"pending": len(pend), "next": pend[0]["run_id"] if pend else None,
                   "completed_this_job": done}, os.path.join(out_dir(), "radmap_train_status.json"))
    except Exception:
        pass


if __name__ == "__main__":
    main()
