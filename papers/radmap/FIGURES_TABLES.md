# Figure and table inventory — Stage 3c (v2)

All figures are built from the frozen tables (branch `radmap-exp-v1`, commit `b79fc21`) by
`papers/radmap/scripts/build_figures.py` (v2; matplotlib 3.11.2, 600 dpi PNG + vector PDF).
Colours use the Okabe-Ito colour-blind safe palette and every series also has a distinct marker
and line style (greyscale-safe). Figure numbering in `main_radmap_v1.tex` matches the file names.
The Stage 3b F3 volume-slice placeholder was removed (prediction volumes not retrievable);
the former F4/F5 are renumbered Fig. 3/Fig. 4.

| ID | File | Source tables | Status |
| --- | --- | --- | --- |
| Fig. 1 | figures/Fig1_error_vs_altitude.png (.pdf) + Fig1_per_layer_rmse_data.csv | per_altitude.csv | final; n-weighted per-layer RMSE (formula in text); Chicago LOCO layers 1-3 n=147 vs 4,536; within-city Chicago layer-0 n=2-61 per fold; markers + line styles |
| Fig. 2 | figures/Fig2_loco_matrix.png (.pdf) + Fig2_loco_matrix_data.csv | runs.csv (loco, N=2000) | final; mean ± population seed SD (ddof=0); city-level 95% CI (t, df=2); 2D-per-layer U-Net single seed |
| Fig. 3 | figures/Fig3_route_feasibility.png (.pdf), Fig3_route_feasibility_table.png + city_equal_macro_planning.csv | planning.csv | final; 2x3 panels (LOCO/within x N=1000/2000/4000), city-equal macro; * on all 9 rho>1.05 cells; dagger on negative macro g_min cell |
| Fig. 4 | figures/Fig4_head_to_head_ranking.png (.pdf) + Fig4_rank_matrix_data.csv | runs.csv, planning.csv, per_altitude.csv | final; rank matrix, mean rank, paired CIs (single-seed open markers), density sweep (N defined), altitude bands with Chicago ground-layer caveat |
| — | figures/verification_report.json | all four CSVs | verification record (22,600 per_altitude rows, 398 run_ids, 7 negative-g_min rows, 82/5,296 seed-0 pairs (1.55%), 9 rho>1.05 cells) |

| Table | TeX label | Source |
| --- | --- | --- |
| LOCO N=2000 per city | tab:loco | runs.csv |
| Within-city N=2000 | tab:within | runs.csv |
| Density sweep | tab:density | aggregate.csv |
| Excluded pairs | tab:excluded | planning.csv |
| Negative mean g_min city-level rows (7) | tab:neggmin | planning.csv |
| Planning LOCO N=2000 city-equal | tab:planloco | planning.csv (recomputed) |
| Planning within N=2000 city-equal | tab:planwithin | planning.csv (recomputed) |
| Per-city FR@5 N=2000 | tab:plancity | planning.csv |
| Training cost (total 44.27 GPU-h) | tab:cost | runs.csv |
