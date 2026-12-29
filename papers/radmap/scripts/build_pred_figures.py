"""build_pred_figures.py -- render single-panel figures of the learned SINR predictions.

Reads the prepared input archive (true B0 volume) and the saved model predictions
(float16, normalised y = clip(SINR,-30,40)/10) for one leave-one-city-out target city,
and writes 600-dpi PNG figures:

  Fig_SINR_True_Slice30m_<City>.png        true SINR, horizontal slice z = 29.5 m
  Fig_SINR_True_Section_<City>.png         true SINR, vertical section y = 0 (serving gNB)
  Fig_Pred_<Tag>_Slice30m_<City>.png       predicted SINR, horizontal slice z = 29.5 m
  Fig_Pred_<Tag>_Section_<City>.png        predicted SINR, vertical section y = 0

Usage:
  python build_pred_figures.py --inputs-dir <work>/radmap/inputs --preds-dir <work>/radmap/preds \
      --out-dir papers/radmap/figures [--city Chicago] [--N 2000] [--seed 0]
"""
import argparse, json, os, sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

DPI = 600
VMIN, VMAX = -15.0, 25.0

# model_row -> (file prefix, file suffix, tag, label)
MODELS = [
    ("unet3d", "unet3d__loco__%s__N%d__f-1__s%d.npy", "3DUNet", "3D U-Net"),
    ("cnnt", "cnnt__loco__%s__N%d__f-1__s%d.npy", "CNNTransformer", "CNN-T"),
    ("pifno", "pifno__loco__%s__N%d__f-1__s%d.npy", "PIFNO", "PI-FNO"),
    ("nf", "nf__loco__%s__N%d__f-1__s%d.npy", "NeuralField", "Neural field"),
    ("tlpinn0", "tlpinn__loco__%s__N%d__f-1__s%d__tlpinn0.npy", "TLPINNzero", "TL-PINN-zero"),
    ("tlpinnft", "tlpinn__loco__%s__N%d__f-1__s%d__tlpinnft.npy", "TLPINNFT", "TL-PINN-FT"),
    ("unet2d", "unet2d__loco__%s__N%d__f-1__s%d.npy", "2DperLayerUNet", "2D-per-layer U-Net"),
]


def _markers(ax, gnb, y_s=None):
    s = gnb.get("serving", [0.0, 0.0, 30.0])
    ax.plot(s[0], s[1], marker="*", ms=15, mfc="white", mec="black", mew=1.0, ls="none", zorder=6)
    for g in gnb.get("interferers", []):
        ax.plot(g[0], g[1], marker="^", ms=8, mfc="white", mec="black", mew=1.0, ls="none", zorder=6)


def _slice_fig(x, y, S, gnb, title, path):
    fig, ax = plt.subplots(figsize=(5.6, 5.0))
    cm = plt.get_cmap("turbo").copy(); cm.set_bad("0.85")
    im = ax.pcolormesh(x, y, np.ma.masked_invalid(S), cmap=cm, vmin=VMIN, vmax=VMAX, shading="nearest")
    _markers(ax, gnb)
    ax.set_aspect("equal"); ax.set_xlabel("Local $x$ (m)"); ax.set_ylabel("Local $y$ (m)")
    ax.set_title(title, fontsize=10)
    cb = fig.colorbar(im, ax=ax, fraction=0.046, pad=0.03); cb.set_label("SINR (dB)")
    fig.tight_layout(); fig.savefig(path, dpi=DPI); plt.close(fig)


def _section_fig(x, z, S, gnb, title, path):
    fig, ax = plt.subplots(figsize=(6.4, 2.9))
    cm = plt.get_cmap("turbo").copy(); cm.set_bad("0.85")
    im = ax.pcolormesh(x, z, np.ma.masked_invalid(S), cmap=cm, vmin=VMIN, vmax=VMAX, shading="nearest")
    s = gnb.get("serving", [0.0, 0.0, 30.0])
    ax.plot(s[0], s[2], marker="*", ms=13, mfc="white", mec="black", mew=1.0, ls="none", zorder=6)
    ax.set_xlabel("Local $x$ (m)"); ax.set_ylabel("Altitude $z$ (m)")
    ax.set_title(title, fontsize=10)
    cb = fig.colorbar(im, ax=ax, fraction=0.035, pad=0.02); cb.set_label("SINR (dB)")
    fig.tight_layout(); fig.savefig(path, dpi=DPI); plt.close(fig)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--inputs-dir", required=True)
    ap.add_argument("--preds-dir", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--city", default="Chicago")
    ap.add_argument("--N", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=0)
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)

    inp = os.path.join(a.inputs_dir, "radmap_inputs_v1.0_%s_%d.npz" % (a.city, a.N))
    if not os.path.isfile(inp):
        print("MISSING input archive:", inp); return 2
    z = np.load(inp, allow_pickle=True)
    Y = z["Y_dB"].astype(np.float32)              # [ny, nx, nz]
    x = np.asarray(z["xVec"], dtype=float).ravel()
    y = np.asarray(z["yVec"], dtype=float).ravel()
    zz = np.asarray(z["zRefined"], dtype=float).ravel()
    gnb = json.loads(str(z["gnb"]))
    kz = int(np.argmin(np.abs(zz - 29.5)))
    jy = int(np.argmin(np.abs(y - 0.0)))
    print("city %s N %d: shape %s, slice layer %d z=%.1f m, section row y=%.1f m" % (
        a.city, a.N, Y.shape, kz, zz[kz], y[jy]))

    n_ok = 0
    _slice_fig(x, y, Y[:, :, kz], gnb,
               "True SINR, $z$ = %.1f m (%s, $N$ = %d)" % (zz[kz], a.city, a.N),
               os.path.join(a.out_dir, "Fig_SINR_True_Slice30m_%s.png" % a.city))
    _section_fig(x, zz, Y[jy, :, :].T, gnb,
                 "True SINR, section $y$ = %.1f m (%s, $N$ = %d)" % (y[jy], a.city, a.N),
                 os.path.join(a.out_dir, "Fig_SINR_True_Section_%s.png" % a.city))
    n_ok += 2

    for row, pat, tag, label in MODELS:
        fn = os.path.join(a.preds_dir, pat % (a.city, a.N, a.seed))
        if not os.path.isfile(fn):
            print("missing prediction:", fn); continue
        P = np.load(fn).astype(np.float32) * 10.0
        if P.shape != Y.shape:
            print("shape mismatch", row, P.shape, Y.shape); continue
        rmse = float(np.sqrt(np.nanmean((P - Y) ** 2)))
        _slice_fig(x, y, P[:, :, kz], gnb,
                   "%s, predicted SINR, $z$ = %.1f m (RMSE %.2f dB)" % (label, zz[kz], rmse),
                   os.path.join(a.out_dir, "Fig_Pred_%s_Slice30m_%s.png" % (tag, a.city)))
        _section_fig(x, zz, P[jy, :, :].T, gnb,
                     "%s, predicted SINR, section $y$ = %.1f m (RMSE %.2f dB)" % (label, y[jy], rmse),
                     os.path.join(a.out_dir, "Fig_Pred_%s_Section_%s.png" % (tag, a.city)))
        print("rendered %-10s %-22s RMSE %.3f dB" % (row, tag, rmse))
        n_ok += 2
    print("prediction figures written:", n_ok)
    return 0


if __name__ == "__main__":
    sys.exit(main())
