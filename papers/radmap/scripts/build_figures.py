#!/usr/bin/env python3
"""Build Figures 1-4 (and the route-feasibility macro table) for main_radmap_v1.tex.

Stage 3c (R2-1 revision). Figure numbering after removing the volume-slice
placeholder: Fig. 1 = error vs altitude, Fig. 2 = LOCO matrix, Fig. 3 = route
feasibility, Fig. 4 = head-to-head ranking.

Inputs (frozen tables, branch radmap-exp-v1, commit b79fc21):
  runs.csv, aggregate.csv, planning.csv, per_altitude.csv
Usage:
  python build_figures.py --data-dir <dir with the CSVs> --out-dir <figures dir>
All outputs are deterministic; numbers are read from the CSVs only.
"""
import argparse, json, os
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Patch
from matplotlib.lines import Line2D

# Okabe-Ito colour-blind safe palette; markers and line styles are varied too so
# every figure survives greyscale printing.
COL = {
    "unet3d": "#0072B2", "cnnt": "#D55E00", "pifno": "#009E73", "nf": "#CC79A7",
    "tlpinn0": "#E69F00", "tlpinnft": "#56B4E9", "unet2d": "#000000",
    "idw": "#8C8C8C", "kriging": "#B8B8B8",
}
MK = {
    "unet3d": "o", "cnnt": "s", "pifno": "^", "nf": "D",
    "tlpinn0": "v", "tlpinnft": "P", "unet2d": "X", "idw": "h", "kriging": "*",
}
LS = {
    "unet3d": "-", "cnnt": "-", "pifno": "-", "nf": "-",
    "tlpinn0": "-", "tlpinnft": "-", "unet2d": "--", "idw": ":", "kriging": ":",
}
LAB = {
    "unet3d": "3D U-Net", "cnnt": "CNN-T", "pifno": "PI-FNO", "nf": "Neural field",
    "tlpinn0": "TL-PINN-zero", "tlpinnft": "TL-PINN-FT", "unet2d": "2D-per-layer U-Net",
    "idw": "IDW", "kriging": "Ordinary kriging",
}
LEARNED = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
CITIES = ["Chicago", "SaoPaulo", "Tokyo"]
CITY_LAB = {"Chicago": "Chicago", "SaoPaulo": "São Paulo", "Tokyo": "Tokyo"}
T95_DF2 = 4.302652729911275  # t(0.975, df=2)

plt.rcParams.update({
    "font.family": "DejaVu Sans", "font.size": 9, "axes.titlesize": 10,
    "axes.labelsize": 9, "legend.fontsize": 7.5, "xtick.labelsize": 8,
    "ytick.labelsize": 8, "axes.spines.top": False, "axes.spines.right": False,
    "savefig.dpi": 600, "figure.dpi": 150,
})

def city_equal_macro(p):
    rows = []
    for (N, proto), sub in p.groupby(["N", "protocol"]):
        cols = ["fr", "raw_feasible", "gmin_mean", "rho_mean", "frac_rho_le_1p10",
                "no_route_count", "n_pairs_used"]
        g = sub.groupby(["model_row", "tau", "city"])[cols].mean().reset_index()
        m = g.groupby(["model_row", "tau"])[cols].mean().reset_index()
        m["N"] = N; m["protocol"] = proto; rows.append(m)
    return pd.concat(rows, ignore_index=True)

def verify(data_dir, out_dir):
    r = pd.read_csv(os.path.join(data_dir, "runs.csv"))
    pa = pd.read_csv(os.path.join(data_dir, "per_altitude.csv"))
    p = pd.read_csv(os.path.join(data_dir, "planning.csv"))
    pa["key"] = pa.run_id + "|" + pa.model_row
    r["key"] = r.run_id + "|" + r.model_row
    w = pa.assign(w2=pa.n * pa.rmse ** 2, wm=pa.n * pa.mae).groupby("key")[["w2", "wm", "n"]].sum()
    w["rmse_w"] = np.sqrt(w.w2 / w.n); w["mae_w"] = w.wm / w.n
    w["rows"] = pa.groupby("key").size()
    m = w.join(r.set_index("key")[["n_test_voxels", "rmse", "mae"]])
    ch_l = pa[(pa.city == "Chicago") & (pa.protocol == "loco") & (pa.N == 2000) &
              (pa.model_row == "unet3d") & (pa.seed == 0)].sort_values("z_index")
    ch_w = pa[(pa.city == "Chicago") & (pa.protocol == "within") & (pa.N == 2000) &
              (pa.model_row == "unet3d") & (pa.z_index == 0)].sort_values("fold")
    layer0_ranges = {}
    for c in CITIES:
        s = pa[(pa.city == c) & (pa.protocol == "within") & (pa.N == 2000) &
               (pa.model_row == "unet3d") & (pa.z_index == 0)]
        layer0_ranges[c] = [int(s.n.min()), int(s.n.max())]
    M = city_equal_macro(p)
    rho_hi = M[M.rho_mean > 1.05].sort_values("rho_mean", ascending=False)
    rho_list = [{"model_row": row.model_row, "protocol": row.protocol, "N": int(row.N),
                 "tau": float(row.tau), "rho_mean": round(float(row.rho_mean), 3)}
                for row in rho_hi.itertuples()]
    neg = p[p.gmin_mean < 0]
    rep = {
        "per_altitude_data_rows": int(len(pa)),
        "per_altitude_unique_run_ids": int(pa.run_id.nunique()),
        "per_altitude_profiles_keyed_run_id_model_row": int(pa.key.nunique()),
        "per_altitude_tlpinn_profiles": int(pa[pa.model_row.isin(["tlpinn0", "tlpinnft"])].key.nunique()),
        "runs_csv_rows": int(len(r)),
        "keys_match_runs_csv": bool(set(pa.key) == set(r.key)),
        "rows_per_profile_all_50": bool((m.rows == 50).all()),
        "max_abs_dn_vs_n_test_voxels": float((m.n - m.n_test_voxels).abs().max()),
        "max_abs_drmse_weighted": float((m.rmse_w - m.rmse).abs().max()),
        "max_abs_dmae_weighted": float((m.mae_w - m.mae).abs().max()),
        "note": ("452 profiles x 50 layers = 22,600 data rows; 398 unique run_ids; "
                 "54 TL-PINN run_ids appear twice (model_row tlpinn0 and tlpinnft); "
                 "key = (run_id, model_row)."),
        "z_grid_first_last": [float(pa.z_m.min()), float(pa.z_m.max())],
        "n_layers": int(pa.z_m.nunique()),
        "chicago_loco_n2000_ground_n_layers_1_3": [int(v) for v in ch_l.n.values[:3]],
        "chicago_loco_n2000_n_layer_4": int(ch_l.n.values[3]),
        "chicago_within_n2000_layer0_n_by_fold": [int(v) for v in ch_w.n.values],
        "within_n2000_layer0_n_range_by_city": layer0_ranges,
        "planning_city_level_rows": int(len(p)),
        "planning_usable_pairs_total_all_rows": int(p.n_pairs_used.sum()),
        "planning_seed0_rows": int(len(p[p.seed == 0])),
        "planning_seed0_usable_pairs_total": int(p[p.seed == 0].n_pairs_used.sum()),
        "planning_negative_gmin_rows": int(len(neg)),
        "planning_negative_gmin_usable_pairs": int(neg.n_pairs_used.sum()),
        "planning_negative_gmin_share_of_seed0_usable": round(float(neg.n_pairs_used.sum() / p[p.seed == 0].n_pairs_used.sum()), 5),
        "planning_city_equal_macro_cells": int(len(M)),
        "planning_rho_gt_1p05_cells": rho_list,
        "planning_macro_cells_negative_gmin": [
            {"model_row": row.model_row, "protocol": row.protocol, "N": int(row.N),
             "tau": float(row.tau), "gmin_mean": round(float(row.gmin_mean), 3),
             "fr": round(float(row.fr), 4), "raw_feasible": round(float(row.raw_feasible), 4)}
            for row in M[M.gmin_mean < 0].itertuples()],
    }
    with open(os.path.join(out_dir, "verification_report.json"), "w") as f:
        json.dump(rep, f, indent=2)
    return rep

def nweighted_layers(d):
    """n-weighted per-layer RMSE: sqrt(sum(n*rmse^2)/sum(n)) over seeds/folds."""
    x = d.assign(w2=d.n * d.rmse ** 2).groupby("z_m")[["w2", "n"]].sum()
    return pd.Series(np.sqrt(x.w2 / x.n), index=x.index).sort_index()

# ---------------- Fig. 1: error vs altitude ----------------
def fig1(r, pa, out_dir):
    fig, axes = plt.subplots(2, 3, figsize=(11.0, 6.4), sharex=True)
    rows = [("loco", "Leave-one-city-out (LOCO)"), ("within", "Within-city spatial blocks")]
    recs = []
    for i, (proto, rlab) in enumerate(rows):
        for j, city in enumerate(CITIES):
            ax = axes[i, j]
            d = pa[(pa.protocol == proto) & (pa.N == 2000) & (pa.city == city)]
            for mk in LEARNED:
                s = d[d.model_row == mk]
                if s.empty:
                    continue
                g = nweighted_layers(s)
                ax.plot(g.index, g.values, LS[mk], marker=MK[mk], ms=2.6, markevery=4,
                        color=COL[mk], lw=1.2, label=LAB[mk])
                for z, v in g.items():
                    recs.append({"protocol": proto, "city": city, "model_row": mk,
                                 "z_m": float(z), "rmse_n_weighted": float(v)})
            ax.axvspan(0.5, 6.5, color="#D9D9D9", alpha=0.6, lw=0)
            ax.set_xlim(0, 101)
            ax.set_title(f"{CITY_LAB[city]}" + (" — LOCO" if i == 0 else " — within-city"))
            if j == 0:
                ax.set_ylabel(f"{rlab}\nRMSE (dB)")
            if i == 1:
                ax.set_xlabel("Altitude z (m)")
            ax.grid(alpha=0.25, lw=0.5)
            if city == "Chicago":
                if proto == "loco":
                    txt = "layers 1–3 shaded: n = 147\nvs 4,536 valid voxels"
                else:
                    txt = "layer-0 n per fold: 2–61\n(ground layers 1–3 masked)"
                ax.text(7.5, ax.get_ylim()[1] * 0.98, txt, fontsize=6.4, va="top", color="#333333")
    h, l = axes[0, 0].get_legend_handles_labels()
    fig.legend(h, l, loc="lower center", ncol=7, frameon=False, bbox_to_anchor=(0.5, -0.015))
    fig.suptitle("Per-altitude RMSE, N = 2000 (n-weighted over seeds/folds; 50 layers, 1.5–99.5 m)", y=0.99)
    fig.tight_layout(rect=[0, 0.055, 1, 0.96])
    fig.savefig(os.path.join(out_dir, "Fig1_error_vs_altitude.png"), bbox_inches="tight")
    fig.savefig(os.path.join(out_dir, "Fig1_error_vs_altitude.pdf"), bbox_inches="tight")
    plt.close(fig)
    pd.DataFrame(recs).to_csv(os.path.join(out_dir, "Fig1_per_layer_rmse_data.csv"), index=False)

# ---------------- Fig. 2: LOCO matrix ----------------
def loco_stats(r):
    d = r[(r.protocol == "loco") & (r.N == 2000)]
    out = {}
    for mk in LEARNED:
        for c in CITIES:
            v = d[(d.model_row == mk) & (d.city == c)].rmse.values
            out[(mk, c)] = (float(np.mean(v)), float(np.std(v, ddof=0)), int(len(v)))
    return out

def fig2(r, out_dir):
    st = loco_stats(r)
    models = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
    M = np.array([[st[(mk, c)][0] for c in CITIES] for mk in models])
    fig, (ax, ax2) = plt.subplots(1, 2, figsize=(9.5, 4.2), gridspec_kw={"width_ratios": [1.25, 1]})
    im = ax.imshow(M, cmap="viridis", aspect="auto")
    for i, mk in enumerate(models):
        for j, c in enumerate(CITIES):
            mu, sd, n = st[(mk, c)]
            txt = f"{mu:.3f} ± {sd:.3f}" if n > 1 else f"{mu:.3f}\u2020"
            ax.text(j, i, txt, ha="center", va="center", fontsize=7.5,
                    color="white" if mu < 3.9 else "black")
    ax.set_xticks(range(3)); ax.set_xticklabels([CITY_LAB[c] for c in CITIES])
    ax.set_yticks(range(len(models))); ax.set_yticklabels([LAB[m] for m in models])
    ax.set_title("LOCO N = 2000: RMSE mean ± seed SD (population SD, dB)\n(\u2020 single seed, seed 0)")
    cb = fig.colorbar(im, ax=ax, fraction=0.046, pad=0.02); cb.set_label("RMSE (dB)")
    mac = M.mean(axis=1)
    ci = T95_DF2 * M.std(axis=1, ddof=1) / np.sqrt(3)
    order = np.argsort(mac)
    y = np.arange(len(models))
    ax2.errorbar(mac[order], y, xerr=ci[order], fmt="o", color="#0072B2", ecolor="#555555",
                 capsize=3, ms=5, lw=1.2)
    ax2.set_yticks(y); ax2.set_yticklabels([f"{LAB[models[k]]} ({mac[k]:.3f})" for k in order])
    ax2.invert_yaxis()
    ax2.set_xlabel("Macro RMSE over 3 cities (dB), 95% CI (t, df = 2)")
    ax2.set_title("Macro average and city-level 95% CI")
    ax2.grid(axis="x", alpha=0.25, lw=0.5)
    ax2.axvline(mac.min(), color="#D55E00", ls=":", lw=1)
    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "Fig2_loco_matrix.png"), bbox_inches="tight")
    fig.savefig(os.path.join(out_dir, "Fig2_loco_matrix.pdf"), bbox_inches="tight")
    plt.close(fig)
    rows = []
    for mk in models:
        row = {"model": mk}
        for j, c in enumerate(CITIES):
            mu, sd, n = st[(mk, c)]
            row[f"{c}_mean"] = mu; row[f"{c}_sd"] = sd; row[f"{c}_n"] = n
        row["macro_mean"] = float(M[models.index(mk)].mean())
        row["macro_ci95_halfwidth"] = float(ci[models.index(mk)])
        rows.append(row)
    pd.DataFrame(rows).to_csv(os.path.join(out_dir, "Fig2_loco_matrix_data.csv"), index=False)

# ---------------- Fig. 3: route feasibility (all N, both protocols) ----------------
def fig3(p, out_dir):
    M = city_equal_macro(p)
    M.to_csv(os.path.join(out_dir, "city_equal_macro_planning.csv"), index=False)
    taus = [5.0, 8.0, 10.0]
    lmodels = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d"]
    wmodels = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d", "idw", "kriging"]
    fig = plt.figure(figsize=(15.0, 9.2))
    gs = fig.add_gridspec(2, 3, height_ratios=[7, 9], hspace=0.42, wspace=0.42)
    ims = []
    for i, (proto, models, plab) in enumerate([
            ("loco", lmodels, "LOCO (3 cities; N=4000 two-city)"),
            ("within", wmodels, "Within-city spatial blocks")]):
        for j, N in enumerate([1000, 2000, 4000]):
            ax = fig.add_subplot(gs[i, j])
            F = np.full((len(models), 3), np.nan)
            R = np.full((len(models), 3), np.nan)
            G = np.full((len(models), 3), np.nan)
            for a, mk in enumerate(models):
                for b, t in enumerate(taus):
                    row = M[(M.protocol == proto) & (M.N == N) & (M.model_row == mk) & (M.tau == t)]
                    if not row.empty:
                        F[a, b] = row.fr.iloc[0]; R[a, b] = row.rho_mean.iloc[0]; G[a, b] = row.gmin_mean.iloc[0]
            im = ax.imshow(F, cmap="cividis", vmin=0.15, vmax=0.76, aspect="auto")
            ims.append(im)
            for a in range(len(models)):
                for b in range(3):
                    if np.isnan(F[a, b]):
                        ax.text(b, a, "—", ha="center", va="center", fontsize=7.5)
                    else:
                        mark = ("*" if R[a, b] > 1.05 else "") + ("†" if G[a, b] < 0 else "")
                        ax.text(b, a, f"{F[a, b]:.3f}{mark}", ha="center", va="center", fontsize=7.5,
                                color="black" if F[a, b] > 0.50 else "white")
            ax.set_xticks(range(3)); ax.set_xticklabels([f"τ = {int(t)} dB" for t in taus])
            ax.set_yticks(range(len(models)))
            ax.set_yticklabels([LAB[m] for m in models], fontsize=7.5)
            ax.set_title(f"{plab}\nN = {N}", fontsize=9)
    cb = fig.colorbar(ims[0], ax=fig.axes, fraction=0.018, pad=0.02)
    cb.set_label("Feasibility retention FR (city-equal macro)")
    fig.suptitle("Route feasibility retention, city-equal macro (each city group averaged first, then over cities)\n"
                 "* = mean length ratio ρ̄$_L$ > 1.05 (9 cells of 144)   † = negative mean g$_{min}$ (1 macro cell)",
                 y=0.99, fontsize=10)
    fig.savefig(os.path.join(out_dir, "Fig3_route_feasibility.png"), bbox_inches="tight")
    fig.savefig(os.path.join(out_dir, "Fig3_route_feasibility.pdf"), bbox_inches="tight")
    plt.close(fig)

def fig3_table(M, out_dir):
    lmodels = ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft", "unet2d", "idw", "kriging"]
    blocks = []
    for proto, label in [("loco", "LOCO"), ("within", "Within-city")]:
        sub = M[(M.protocol == proto) & (M.N == 2000)]
        if sub.empty:
            continue
        header = ["Model"] + [f"tau={int(t)}: FR / raw / gmin dB / rho / no-route" for t in [5, 8, 10]]
        body = []
        for mk in lmodels:
            cells = []
            for t in [5, 8, 10]:
                row = sub[(sub.model_row == mk) & (sub.tau == t)]
                if row.empty:
                    cells.append("\u2014")
                else:
                    r0 = row.iloc[0]
                    cells.append(f"{r0.fr:.3f} / {r0.raw_feasible:.3f} / {r0.gmin_mean:.2f} / {r0.rho_mean:.3f} / {r0.no_route_count:.1f}")
            body.append([LAB[mk]] + cells)
        blocks.append((label, header, body))
    fig, axes = plt.subplots(len(blocks), 1, figsize=(11, 2.2 + 2.6 * len(blocks)))
    if len(blocks) == 1:
        axes = [axes]
    for ax, (label, header, body) in zip(axes, blocks):
        ax.axis("off")
        tab = ax.table(cellText=body, colLabels=header, loc="center", cellLoc="center")
        tab.auto_set_font_size(False); tab.set_fontsize(7.2); tab.scale(1, 1.3)
        ax.set_title(f"{label} N = 2000, city-equal macro (each city group averaged first, then over cities; blank cells ignored within a city)", fontsize=8.5)
    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "Fig3_route_feasibility_table.png"), bbox_inches="tight", dpi=600)
    plt.close(fig)

# ---------------- Fig. 4: head-to-head ranking ----------------
def fig4(r, pa, p, out_dir):
    M = city_equal_macro(p)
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
        ("LOCO RMSE\n(lower = 1)", lr.reindex(models), False),
        ("Within RMSE\n(lower = 1)", wr.reindex(models), False),
        ("FR@5 LOCO\n(higher = 1)", f5l.reindex(models), True),
        ("FR@5 within\n(higher = 1)", f5w.reindex(models), True),
        ("FR@10 LOCO\n(higher = 1)", f10l.reindex(models), True),
        ("Seed SD\n(lower = 1)", ss.reindex(models), False),
        ("Wall time\n(lower = 1)", wall.reindex(models), False),
    ]
    R = np.full((len(models), len(crit)), np.nan)
    for j, (name, s, higher) in enumerate(crit):
        vals = s.reindex(models).astype(float)
        order = vals.sort_values(ascending=not higher).index
        rk = {m: i + 1 for i, m in enumerate(order) if not np.isnan(vals[m])}
        for i, m in enumerate(models):
            R[i, j] = rk.get(m, np.nan)
    fig = plt.figure(figsize=(14.5, 11.0))
    gs = fig.add_gridspec(2, 3, height_ratios=[1.15, 1], hspace=0.52, wspace=0.50)
    axA = fig.add_subplot(gs[0, :2])
    cmap = plt.get_cmap("viridis_r")
    im = axA.imshow(R, cmap=cmap, vmin=1, vmax=7, aspect="auto")
    for i in range(len(models)):
        for j in range(len(crit)):
            if np.isnan(R[i, j]):
                axA.text(j, i, "\u2014", ha="center", va="center", fontsize=8)
            else:
                axA.text(j, i, f"{int(R[i, j])}", ha="center", va="center", fontsize=8,
                         color="black" if R[i, j] > 4 else "white")
    axA.set_xticks(range(len(crit))); axA.set_xticklabels([c[0] for c in crit], fontsize=7.5)
    axA.set_yticks(range(len(models)))
    axA.set_yticklabels([LAB[m] + (" (1 seed)" if m == "unet2d" else "") for m in models])
    axA.set_title("(a) Rank matrix: 1 = best (lower RMSE, higher FR, lower seed SD, shorter wall time)")
    cb = fig.colorbar(im, ax=axA, fraction=0.03, pad=0.02); cb.set_label("rank")
    axB = fig.add_subplot(gs[0, 2])
    mr = np.nanmean(R, axis=1)
    order = np.argsort(mr)
    axB.barh(range(len(models)), mr[order], color=[COL[models[k]] for k in order], height=0.6,
             hatch=["//" if models[k] == "unet2d" else "" for k in order],
             edgecolor=["white" if models[k] == "unet2d" else COL[models[k]] for k in order],
             linewidth=[1.4 if models[k] == "unet2d" else 0.0 for k in order])
    for ypos, k in enumerate(order):
        axB.text(mr[k] + 0.08, ypos, f"{LAB[models[k]]}  {mr[k]:.3f}", va="center", fontsize=7.5)
    axB.set_yticks([]); axB.set_xlabel("Mean rank over available criteria"); axB.set_xlim(0, 9.0)
    axB.set_title("(b) Mean rank (2D-per-layer U-Net: 6 criteria)")
    axB.grid(axis="x", alpha=0.25, lw=0.5)
    axC = fig.add_subplot(gs[1, 0])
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
            axC.errorbar(mu, ypos, xerr=ci, fmt=MK[mk], ms=4.0, capsize=2, lw=0.9,
                         mfc="white" if single else ["#0072B2", "#009E73", "#CC79A7"][k],
                         mec=["#0072B2", "#009E73", "#CC79A7"][k], mew=1.1,
                         color=["#0072B2", "#009E73", "#CC79A7"][k],
                         label=CITY_LAB[c] if i == 0 else None)
    axC.axvline(0, color="k", lw=0.8)
    axC.set_yticks(range(6))
    axC.set_yticklabels([LAB[m] + (" (1 seed)" if m == "unet2d" else "") for m in others])
    axC.invert_yaxis(); axC.set_xlabel("RMSE difference vs 3D U-Net (dB)")
    axC.set_title("(c) Paired differences vs 3D U-Net, LOCO N=2000\n(mean \u00b1 95% CI over seeds; open marker = single seed)")
    axC.legend(frameon=False, fontsize=6.5, loc="lower right")
    axC.grid(axis="x", alpha=0.25, lw=0.5)
    axD = fig.add_subplot(gs[1, 1])
    for mk in LEARNED:
        for proto, ls, alpha, fill in [("loco", LS[mk], 1.0, COL[mk]), ("within", ":", 0.75, "white")]:
            xs, ys = [], []
            for N in [1000, 2000, 4000]:
                sub = r[(r.protocol == proto) & (r.N == N) & (r.model_row == mk) & (r.city.isin(["SaoPaulo", "Tokyo"]))]
                if sub.empty:
                    continue
                xs.append(N); ys.append(sub.groupby("city").rmse.mean().mean())
            if xs:
                axD.plot(xs, ys, ls, marker=MK[mk], ms=3.6, color=COL[mk], lw=1.3, alpha=alpha,
                         mfc=fill, mec=COL[mk], label=LAB[mk] if proto == "loco" else None)
    axD.set_xscale("log"); axD.set_xticks([1000, 2000, 4000]); axD.set_xticklabels(["1k", "2k", "4k"])
    axD.set_xlabel("Dataset density N (user drops per city that build\nthe target volume; not model inputs)")
    axD.set_ylabel("Two-city macro RMSE (dB)")
    axD.set_title("(d) Density sweep, S\u00e3o Paulo + Tokyo\n(solid LOCO, dotted within-city)")
    axD.grid(alpha=0.25, lw=0.5)
    axE = fig.add_subplot(gs[1, 2])
    bands = [(0, 2, "1.5\u20135.5"), (3, 12, "7.5\u201325.5"), (13, 27, "27.5\u201355.5"), (28, 49, "57.5\u201399.5")]
    dpa = pa[(pa.protocol == "loco") & (pa.N == 2000)]
    for mk in ["unet3d", "cnnt", "pifno", "nf", "tlpinn0", "tlpinnft"]:
        vals = []
        for lo, hi, blab in bands:
            s_ = dpa[(dpa.model_row == mk) & (dpa.z_index >= lo) & (dpa.z_index <= hi)]
            per_city = []
            for c in CITIES:
                sc = s_[s_.city == c]
                w2 = (sc.n * sc.rmse ** 2).groupby(sc.seed).sum(); nn = sc.n.groupby(sc.seed).sum()
                per_city.append(np.sqrt((w2 / nn).mean()))
            vals.append(np.mean(per_city))
        axE.plot(range(4), vals, LS[mk], marker=MK[mk], ms=3.6, color=COL[mk], lw=1.2, label=LAB[mk])
    axE.set_xticks(range(4)); axE.set_xticklabels([b[2] for b in bands], fontsize=7)
    axE.set_xlabel("Altitude band (m)"); axE.set_ylabel("Band-weighted RMSE (dB)")
    axE.set_title("(e) Altitude bands, LOCO N=2000\n(city macro)")
    axE.text(0.02, 0.04, "Band 1.5–5.5 m includes Chicago layers 1–3\n(n = 147 vs 4,536 valid voxels, 3.2% support)",
             transform=axE.transAxes, fontsize=6.0, va="bottom", color="#333333")
    axE.grid(alpha=0.25, lw=0.5)
    h, l = axD.get_legend_handles_labels()
    fig.legend(h, l, loc="lower center", ncol=7, frameon=False, bbox_to_anchor=(0.5, -0.01), fontsize=7.5)
    fig.suptitle("Head-to-head model ranking (frozen tables, N = 2000 unless stated)", y=0.995)
    fig.savefig(os.path.join(out_dir, "Fig4_head_to_head_ranking.png"), bbox_inches="tight")
    fig.savefig(os.path.join(out_dir, "Fig4_head_to_head_ranking.pdf"), bbox_inches="tight")
    plt.close(fig)
    dfr = pd.DataFrame(R, index=models, columns=[c[0].replace("\n", " ") for c in crit])
    dfr["mean_rank"] = np.nanmean(R, axis=1)
    dfr.to_csv(os.path.join(out_dir, "Fig4_rank_matrix_data.csv"))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data-dir", required=True)
    ap.add_argument("--out-dir", required=True)
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)
    rep = verify(a.data_dir, a.out_dir)
    print(json.dumps(rep, indent=2))
    r = pd.read_csv(os.path.join(a.data_dir, "runs.csv"))
    p = pd.read_csv(os.path.join(a.data_dir, "planning.csv"))
    pa = pd.read_csv(os.path.join(a.data_dir, "per_altitude.csv"))
    fig1(r, pa, a.out_dir)
    fig2(r, a.out_dir)
    M = city_equal_macro(p)
    fig3(p, a.out_dir)
    fig3_table(M, a.out_dir)
    fig4(r, pa, p, a.out_dir)
    print("figures written to", a.out_dir)

if __name__ == "__main__":
    main()
