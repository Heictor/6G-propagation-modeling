#!/usr/bin/env python3
"""Build the journal-format (v4) figure set for the RADMAP manuscript.

Every former multi-panel dashboard is split into single-panel 600-dpi figures.
Inputs: the frozen tables (runs.csv, aggregate.csv, planning.csv, per_altitude.csv)
from branch radmap-exp-v1, commit b79fc21.
Usage:
  python build_figures_v3.py --data-dir <dir with CSVs> --out-dir <figures dir>
"""
import argparse, os, sys
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_figures as bf

COL, MK, LS, LAB, CITIES, CITY_LAB, T95_DF2 = (
    bf.COL, bf.MK, bf.LS, bf.LAB, bf.CITIES, bf.CITY_LAB, bf.T95_DF2)
LEARNED = bf.LEARNED
LEARNED6 = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft"]


def _save(fig, out_dir, name):
    fig.savefig(os.path.join(out_dir, name + ".png"), bbox_inches="tight", dpi=600)
    fig.savefig(os.path.join(out_dir, name + ".pdf"), bbox_inches="tight")
    plt.close(fig)


def _legend(fig, ax, ncol=4, y=-0.02):
    h, l = ax.get_legend_handles_labels()
    fig.legend(h, l, loc="lower center", ncol=ncol, frameon=False,
               bbox_to_anchor=(0.5, y), fontsize=8)


# ---------------- per-altitude error, one figure per city and protocol ----------------
def fig_alt(pa, out_dir, recs):
    for proto in ("loco", "within"):
        for city in CITIES:
            fig, ax = plt.subplots(figsize=(6.6, 4.0))
            d = pa[(pa.protocol == proto) & (pa.N == 2000) & (pa.city == city)]
            for mk in LEARNED:
                s = d[d.model_row == mk]
                if s.empty:
                    continue
                g = bf.nweighted_layers(s)
                ax.plot(g.index, g.values, LS[mk], marker=MK[mk], ms=3.0, markevery=4,
                        color=COL[mk], lw=1.3, label=LAB[mk])
                for z, v in g.items():
                    recs.append({"protocol": proto, "city": city, "model_row": mk,
                                 "z_m": float(z), "rmse_n_weighted": float(v)})
            ax.axvspan(0.5, 6.5, color="#D9D9D9", alpha=0.6, lw=0)
            ax.set_xlim(0, 101)
            ax.set_xlabel("Altitude $z$ (m)")
            ax.set_ylabel("RMSE (dB)")
            ax.grid(alpha=0.25, lw=0.5)
            ylo, yhi = ax.get_ylim()
            if city == "Chicago":
                if proto == "loco":
                    txt = "layers 1–3 shaded: $n=147$ vs 4,536 valid voxels"
                else:
                    txt = "layer-0 $n$ per fold: 2–61 (ground layers 1–3 masked)"
                ax.text(8.0, yhi - 0.02 * (yhi - ylo), txt, fontsize=7.2, va="top", color="#333333")
            _legend(fig, ax, ncol=4, y=-0.04)
            fig.tight_layout(rect=[0, 0.10, 1, 1])
            _save(fig, out_dir, "Fig_Alt_%s_%s" % ("LOCO" if proto == "loco" else "Within", city))


# ---------------- LOCO N=2000: matrix and macro CI, separate ----------------
def fig_loco(r, out_dir):
    st = bf.loco_stats(r)
    models = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
    M = np.array([[st[(mk, c)][0] for c in CITIES] for mk in models])
    # matrix
    fig, ax = plt.subplots(figsize=(6.0, 4.4))
    im = ax.imshow(M, cmap="viridis", aspect="auto")
    for i, mk in enumerate(models):
        for j, c in enumerate(CITIES):
            mu, sd, n = st[(mk, c)]
            txt = f"{mu:.3f} ± {sd:.3f}" if n > 1 else f"{mu:.3f}\u2020"
            ax.text(j, i, txt, ha="center", va="center", fontsize=8.5,
                    color="white" if mu < 3.9 else "black")
    ax.set_xticks(range(3)); ax.set_xticklabels([CITY_LAB[c] for c in CITIES])
    ax.set_yticks(range(len(models))); ax.set_yticklabels([LAB[m] for m in models])
    ax.set_xlabel("Target city")
    cb = fig.colorbar(im, ax=ax, fraction=0.046, pad=0.02); cb.set_label("RMSE (dB)")
    ax.set_title("RMSE mean ± population seed SD (dB); \u2020 single seed", fontsize=9)
    fig.tight_layout()
    _save(fig, out_dir, "Fig_LOCO_Matrix")
    # macro CI
    mac = M.mean(axis=1)
    ci = T95_DF2 * M.std(axis=1, ddof=1) / np.sqrt(3)
    order = np.argsort(mac)
    fig, ax = plt.subplots(figsize=(6.2, 3.6))
    y = np.arange(len(models))
    ax.errorbar(mac[order], y, xerr=ci[order], fmt="o", color="#0072B2", ecolor="#555555",
                capsize=3, ms=5.5, lw=1.3)
    ax.set_yticks(y)
    ax.set_yticklabels([f"{LAB[models[k]]} ({mac[k]:.3f})" for k in order])
    ax.invert_yaxis()
    ax.set_xlabel("Macro RMSE over the three cities (dB), 95% CI ($t$, df $=2$)")
    ax.grid(axis="x", alpha=0.25, lw=0.5)
    ax.axvline(mac.min(), color="#D55E00", ls=":", lw=1)
    fig.tight_layout()
    _save(fig, out_dir, "Fig_LOCO_MacroCI")
    rows = []
    for k, mk in enumerate(models):
        row = {"model": mk}
        for j, c in enumerate(CITIES):
            mu, sd, n = st[(mk, c)]
            row[f"{c}_mean"] = mu; row[f"{c}_sd"] = sd; row[f"{c}_n"] = n
        row["macro_mean"] = float(mac[k]); row["macro_ci95_halfwidth"] = float(ci[k])
        rows.append(row)
    pd.DataFrame(rows).to_csv(os.path.join(out_dir, "Fig2_loco_matrix_data.csv"), index=False)


# ---------------- route feasibility: one figure per protocol and N ----------------
def fig_fr(M, out_dir):
    taus = [5.0, 8.0, 10.0]
    lmodels = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
    wmodels = lmodels + ["idw", "kriging"]
    for proto, models in (("loco", lmodels), ("within", wmodels)):
        for N in (1000, 2000, 4000):
            fig, ax = plt.subplots(figsize=(5.6, 0.42 * len(models) + 1.5))
            F = np.full((len(models), 3), np.nan)
            R = np.full((len(models), 3), np.nan)
            G = np.full((len(models), 3), np.nan)
            for a, mk in enumerate(models):
                for b, t in enumerate(taus):
                    row = M[(M.protocol == proto) & (M.N == N) & (M.model_row == mk) & (M.tau == t)]
                    if not row.empty:
                        F[a, b] = row.fr.iloc[0]; R[a, b] = row.rho_mean.iloc[0]; G[a, b] = row.gmin_mean.iloc[0]
            im = ax.imshow(F, cmap="cividis", vmin=0.15, vmax=0.76, aspect="auto")
            for a in range(len(models)):
                for b in range(3):
                    if np.isnan(F[a, b]):
                        ax.text(b, a, "—", ha="center", va="center", fontsize=9)
                    else:
                        mark = ("*" if R[a, b] > 1.05 else "") + ("†" if G[a, b] < 0 else "")
                        ax.text(b, a, f"{F[a, b]:.3f}{mark}", ha="center", va="center", fontsize=9,
                                color="black" if F[a, b] > 0.50 else "white")
            ax.set_xticks(range(3)); ax.set_xticklabels([f"$\\tau$ = {int(t)} dB" for t in taus])
            ax.set_yticks(range(len(models)))
            ax.set_yticklabels([LAB[m] for m in models], fontsize=8.5)
            ax.set_title(("Leave-one-city-out" if proto == "loco" else "Within-city spatial blocks")
                         + f", $N={N}$", fontsize=9.5)
            cb = fig.colorbar(im, ax=ax, fraction=0.05, pad=0.03)
            cb.set_label("Feasibility retention FR")
            fig.tight_layout()
            _save(fig, out_dir, "Fig_FR_%s_N%d" % ("LOCO" if proto == "loco" else "Within", N))


# ---------------- ranking: five separate figures ----------------
def _rank_matrix(r, pa, p):
    M = bf.city_equal_macro(p)
    d = r[(r.protocol == "loco") & (r.N == 2000)]
    dw = r[(r.protocol == "within") & (r.N == 2000)]

    def macro_rmse(df):
        return df.groupby(["model_row", "city"]).rmse.mean().groupby("model_row").mean()
    lr = macro_rmse(d); wr = macro_rmse(dw)

    def fr(proto, t):
        return M[(M.protocol == proto) & (M.N == 2000) & (M.tau == t)].set_index("model_row").fr
    f5l = fr("loco", 5); f5w = fr("within", 5); f10l = fr("loco", 10)
    ss = d[d.model_row != "unet2d"].groupby(["model_row", "city"]).rmse.std(ddof=0).groupby("model_row").mean()
    wall = r.groupby("model_row").wall_s.mean()
    models = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
    crit = [
        ("LOCO\nRMSE\n(low = 1)", lr.reindex(models), False),
        ("Within\nRMSE\n(low = 1)", wr.reindex(models), False),
        ("FR@5\nLOCO\n(high = 1)", f5l.reindex(models), True),
        ("FR@5\nwithin\n(high = 1)", f5w.reindex(models), True),
        ("FR@10\nLOCO\n(high = 1)", f10l.reindex(models), True),
        ("Seed\nSD\n(low = 1)", ss.reindex(models), False),
        ("Wall\ntime\n(low = 1)", wall.reindex(models), False),
    ]
    R = np.full((len(models), len(crit)), np.nan)
    for j, (name, s, higher) in enumerate(crit):
        vals = s.reindex(models).astype(float)
        order = vals.sort_values(ascending=not higher).index
        rk = {m: i + 1 for i, m in enumerate(order) if not np.isnan(vals[m])}
        for i, m in enumerate(models):
            R[i, j] = rk.get(m, np.nan)
    return models, crit, R


def fig_rank(r, pa, p, out_dir):
    models, crit, R = _rank_matrix(r, pa, p)
    # (a) rank matrix
    fig, ax = plt.subplots(figsize=(6.4, 4.2))
    im = ax.imshow(R, cmap=plt.get_cmap("viridis_r"), vmin=1, vmax=7, aspect="auto")
    for i in range(len(models)):
        for j in range(len(crit)):
            if np.isnan(R[i, j]):
                ax.text(j, i, "—", ha="center", va="center", fontsize=9)
            else:
                ax.text(j, i, f"{int(R[i, j])}", ha="center", va="center", fontsize=9,
                        color="black" if R[i, j] > 4 else "white")
    ax.set_xticks(range(len(crit))); ax.set_xticklabels([c[0] for c in crit], fontsize=7)
    ax.set_yticks(range(len(models)))
    ax.set_yticklabels([LAB[m] + (" (1 seed)" if m == "unet2d" else "") for m in models])
    cb = fig.colorbar(im, ax=ax, fraction=0.04, pad=0.02); cb.set_label("rank")
    fig.tight_layout()
    _save(fig, out_dir, "Fig_Rank_Matrix")
    # (b) mean rank
    mr = np.nanmean(R, axis=1)
    order = np.argsort(mr)
    fig, ax = plt.subplots(figsize=(6.4, 3.4))
    ax.barh(range(len(models)), mr[order], color=[COL[models[k]] for k in order], height=0.6,
            hatch=["//" if models[k] == "unet2d" else "" for k in order],
            edgecolor=["white" if models[k] == "unet2d" else COL[models[k]] for k in order],
            linewidth=[1.4 if models[k] == "unet2d" else 0.0 for k in order])
    for ypos, k in enumerate(order):
        ax.text(mr[k] + 0.08, ypos, f"{LAB[models[k]]}  {mr[k]:.3f}", va="center", fontsize=8)
    ax.set_yticks([]); ax.set_xlabel("Mean rank over available criteria"); ax.set_xlim(0, 9.0)
    ax.grid(axis="x", alpha=0.25, lw=0.5)
    fig.tight_layout()
    _save(fig, out_dir, "Fig_Mean_Rank")
    # (c) paired differences
    d = r[(r.protocol == "loco") & (r.N == 2000)]
    fig, ax = plt.subplots(figsize=(6.6, 4.0))
    others = ["cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
    for k, c in enumerate(CITIES):
        base = d[(d.model_row == "unet3d") & (d.city == c)].sort_values("seed").rmse.values
        for i, mk in enumerate(others):
            v = d[(d.model_row == mk) & (d.city == c)].sort_values("seed").rmse.values
            dif = v - base
            mu = dif.mean()
            ci = T95_DF2 * dif.std(ddof=1) / np.sqrt(len(dif)) if len(dif) > 1 else 0.0
            ypos = i + (k - 1) * 0.22
            single = (mk == "unet2d")
            ax.errorbar(mu, ypos, xerr=ci, fmt=MK[mk], ms=4.5, capsize=2, lw=1.0,
                        mfc="white" if single else ["#0072B2", "#009E73", "#CC79A7"][k],
                        mec=["#0072B2", "#009E73", "#CC79A7"][k], mew=1.2,
                        color=["#0072B2", "#009E73", "#CC79A7"][k],
                        label=CITY_LAB[c] if i == 0 else None)
    ax.axvline(0, color="k", lw=0.8)
    ax.set_yticks(range(6))
    ax.set_yticklabels([LAB[m] + (" (1 seed)" if m == "unet2d" else "") for m in others])
    ax.invert_yaxis(); ax.set_xlabel("RMSE difference vs 3D U-Net (dB)")
    ax.grid(axis="x", alpha=0.25, lw=0.5)
    ax.legend(frameon=False, fontsize=7.5, loc="lower right")
    fig.tight_layout()
    _save(fig, out_dir, "Fig_Paired_Differences")
    # (d) density sweep
    fig, ax = plt.subplots(figsize=(6.2, 4.0))
    for mk in LEARNED:
        for proto, ls, alpha, fill in [("loco", LS[mk], 1.0, COL[mk]), ("within", ":", 0.75, "white")]:
            xs, ys = [], []
            for N in [1000, 2000, 4000]:
                sub = r[(r.protocol == proto) & (r.N == N) & (r.model_row == mk) & (r.city.isin(["SaoPaulo", "Tokyo"]))]
                if sub.empty:
                    continue
                xs.append(N); ys.append(sub.groupby("city").rmse.mean().mean())
            if xs:
                ax.plot(xs, ys, ls, marker=MK[mk], ms=4.0, color=COL[mk], lw=1.3, alpha=alpha,
                        mfc=fill, mec=COL[mk], label=LAB[mk] if proto == "loco" else None)
    ax.set_xscale("log"); ax.set_xticks([1000, 2000, 4000]); ax.set_xticklabels(["1k", "2k", "4k"])
    ax.set_xlabel("Dataset density $N$ (user drops per city; not model inputs)")
    ax.set_ylabel("Two-city macro RMSE (dB)")
    ax.grid(alpha=0.25, lw=0.5)
    _legend(fig, ax, ncol=4, y=-0.03)
    fig.tight_layout(rect=[0, 0.12, 1, 1])
    _save(fig, out_dir, "Fig_Density_Sweep")
    # (e) altitude bands
    fig, ax = plt.subplots(figsize=(6.2, 4.0))
    bands = [(0, 2, "1.5–5.5"), (3, 12, "7.5–25.5"), (13, 27, "27.5–55.5"), (28, 49, "57.5–99.5")]
    dpa = pa[(pa.protocol == "loco") & (pa.N == 2000)]
    for mk in LEARNED6:
        vals = []
        for lo, hi, blab in bands:
            s_ = dpa[(dpa.model_row == mk) & (dpa.z_index >= lo) & (dpa.z_index <= hi)]
            per_city = []
            for c in CITIES:
                sc = s_[s_.city == c]
                w2 = (sc.n * sc.rmse ** 2).groupby(sc.seed).sum(); nn = sc.n.groupby(sc.seed).sum()
                per_city.append(np.sqrt((w2 / nn).mean()))
            vals.append(np.mean(per_city))
        ax.plot(range(4), vals, LS[mk], marker=MK[mk], ms=4.0, color=COL[mk], lw=1.3, label=LAB[mk])
    ax.set_xticks(range(4)); ax.set_xticklabels([b[2] for b in bands])
    ax.set_xlabel("Altitude band (m)"); ax.set_ylabel("Band-weighted RMSE (dB)")
    ax.text(0.02, 0.03, "Band 1.5–5.5 m includes Chicago layers 1–3\n($n=147$ vs 4,536 valid voxels, 3.2% support)",
            transform=ax.transAxes, fontsize=7.0, va="bottom", color="#333333")
    ax.grid(alpha=0.25, lw=0.5)
    _legend(fig, ax, ncol=3, y=-0.03)
    fig.tight_layout(rect=[0, 0.11, 1, 1])
    _save(fig, out_dir, "Fig_Altitude_Bands")
    dfr = pd.DataFrame(R, index=models, columns=[c[0].replace("\n", " ") for c in crit])
    dfr["mean_rank"] = np.nanmean(R, axis=1)
    dfr.to_csv(os.path.join(out_dir, "Fig4_rank_matrix_data.csv"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data-dir", required=True)
    ap.add_argument("--out-dir", required=True)
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)
    r = pd.read_csv(os.path.join(a.data_dir, "runs.csv"))
    p = pd.read_csv(os.path.join(a.data_dir, "planning.csv"))
    pa = pd.read_csv(os.path.join(a.data_dir, "per_altitude.csv"))
    recs = []
    fig_alt(pa, a.out_dir, recs)
    pd.DataFrame(recs).to_csv(os.path.join(a.out_dir, "Fig1_per_layer_rmse_data.csv"), index=False)
    fig_loco(r, a.out_dir)
    M = bf.city_equal_macro(p)
    M.to_csv(os.path.join(a.out_dir, "city_equal_macro_planning.csv"), index=False)
    fig_fr(M, a.out_dir)
    fig_rank(r, pa, p, a.out_dir)
    print("split figures written to", a.out_dir)


if __name__ == "__main__":
    main()
