# VAL-1 corrections applied — Stage 3b (2026-12-27)

Every item below refers to the "Required corrections before submission" list of
Validation & Reproducibility (VAL-1) on the manuscript page
(https://app.notion.com/p/6fb3d6db750e83ee9b0a81a4446ddc08). "Notion page" = edited in
place on that page; "TeX" = applied in `papers/radmap/main_radmap_v1.tex` (Stage 3b revision).

## High priority
1. Snapshot commit `ebb9719` -> `7f51394` (Stage 3b) -> `8a4db18` (Stage 3c follow-up,
   2026-12-28). Notion page: Results (EXP) final header callout, "Frozen artifacts" bullets,
   STAT-1 callout and §1.2; TeX: Experimental setup, provenance and Data availability. The
   re-snapshot job completed (commit 8a4db18 on branch radmap-exp-snapshots).
2. Snapshot `radmap_inputs_manifest.json`: the re-snapshot copied the corrected final manifest
   (`manifest_copied True`; scs_khz 15.0, n0_dbm -75.28724151261895, raster_validation present).
3. 17 superseded N0-30kHz runs (9 PI-FNO + 8 TL-PINN, all N=2000): listed by run id in the
   snapshot inputs manifest under `scs_n0_correction.archived_runs`; their per-run result files
   are not archived in the snapshot (snapshot summary: superseded 0).
4. City-equal macro definition for planning gmin/rho. Recomputed from `planning.csv` (script
   `papers/radmap/scripts/build_figures.py`, output `figures/city_equal_macro_planning.csv`).
   Corrected cells in STAT-1 §4.1 (LOCO N=2000): CNN-T tau=10 gmin 2.647 -> 2.598; NF tau=10
   2.504 -> 2.290; TL-PINN-zero tau=8 3.158 -> 3.031; TL-PINN-FT tau=10 3.683 -> 3.061 and rho
   1.035 -> 1.095; 3D U-Net tau=10 2.380 -> 2.264. Under the city-equal macro, nine of 144 cells
   exceed rho 1.05 (list in §4.4, Table in TeX §6.4, asterisks in F4): kriging within N=1000
   tau=8 (1.252), CNN-T within N=1000 tau=8 (1.079), PI-FNO LOCO N=2000 tau=8 (1.111),
   TL-PINN-FT LOCO N=2000 tau=8 (1.093), TL-PINN-FT LOCO N=2000 tau=10 (1.095), kriging within
   N=2000 tau=5 (1.050), TL-PINN-zero LOCO N=4000 tau=10 (1.106), 3D U-Net within N=4000 tau=8
   (1.430), CNN-T within N=4000 tau=8 (1.478).
5. Stale "appended when the queued headline summary runs" sentence replaced by the completed
   city-equal N=2000 macro tables and a pointer to STAT-1 §4 (Notion page Results (EXP) final;
   TeX Tables 5-8).
6. Error-log breakdown corrected to 55 NF + 1 PI-FNO + 2 3D U-Net = 58 (STAT-1 §1.2 bullet;
   TeX §5).
7. "4-10 of ~20 pairs at tau=5" corrected: applies to N=1000/4000 LOCO cells; at N=2000 all 30
   pairs per city are usable at tau=5 and no-route counts are 0-20 per city group (Notion page
   Results (EXP); TeX §6.4).

## Medium priority
- N=4000 macros are two-city (Sao Paulo, Tokyo) wherever they appear (Results EXP density note,
  STAT-1 §3, TeX Tables 3 and 5 caption, F5 caption).
- Pooled-vs-macro FR differences documented (STAT-1 §4 intro; TeX §3 and §6.4; example CNN-T
  LOCO N=2000 tau=10: macro 0.475 vs pooled 0.515).
- Telemetry coverage: 183 original + 135 rerun = 318 (Results EXP header callout, STAT-1 §1.2,
  TeX §5).
- Manifest provenance: single collection-time git_commit 34595042... and single script SHA-256s
  for all 452 rows; created spans 2026-12-24T15:28Z to 2026-12-26T23:40Z; early runs predate
  later commits (STAT-1 §5 new notes paragraph; TeX §5).
- AMP/cuDNN nondeterminism examples (CNN-T LOCO Chicago N=2000 s0 best_step 10000->9000, val
  1.2266->1.2343 dB; 3D U-Net within Chicago N=2000 f0 val 0.145734->0.145973; NF s0 and PI-FNO
  s1 matched; reruns logging-only) (STAT-1 §5; TeX §5).
- Planner excludes obstacleMask voxels; frac_rho_le_1p10 denominator is finite routed pairs only;
  kriging variogram fitted per fold (STAT-1 §4/§5 notes; TeX §3 and §8).
- TH-1 v1.0 labels updated to v1.1 on the Notion page (interim Results callout; contract heading).
  The `radmap_common.py` docstring and the input manifest still say v1.0 in the repository
  (code change not applied — no repository write access from this environment; open item).
- Python version, dependency freeze, CUDA/cuDNN and a single re-run command block added to TeX
  §5 (version/freeze explicitly marked as not captured in the run snapshot; cu118/CUDA 11.8 and
  package versions from the env probe). Notion STAT-1 §5/§3 reproducibility notes updated.
- Abstract rewritten (gap, method, headline numbers, 50 layers 1.5-99.5 m, N=4000 Sao Paulo and
  Tokyo only, no limitation language, no stale campaign wording); LIT-1 gap statement and
  citations added; reference details corrected (volumes 168/133/133/131/158/167; "de Freitas";
  "Garcia-Alfaro"; Costa & Von Zuben Algorithms 19(8) 666).
- per_altitude.csv cell-verified (see data/verification_report.json): 22,600 data rows =
  452 profiles x 50 layers where 54 TL-PINN run_ids appear twice (tlpinn0 and tlpinnft); keyed on
  (run_id, model_row) the n-weighted RMSE/MAE reproduce runs.csv to 3.6e-15 dB and sum(n) equals
  n_test_voxels exactly; z grid 1.5-99.5 m; Chicago ground layers n=147 vs 4,536.

## Stage 3c (R2-1) corrections to Stage 3b statements
- M4: per_altitude.csv has 22,600 data rows (452 profiles x 50 layers; 398 unique run_ids; 108 TL-PINN profiles). Corrected in the manuscript, TeX and verification report.
- M2: total training cost is 44.27 GPU-h (one wall per unique run id; Stage-1-only TL-PINN 44.03 GPU-h); 46.91 GPU-h double-counts the 54 TL-PINN runs.
- M3: TL-PINN-zero LOCO N=4000 tau=10 is FR 0.167 / raw 0.333 / gap 0.167; 7 city-level rows have negative mean g_min (82 of the 5,296 usable pairs in the 384 seed-0 rows, 1.55%).
- M8: F3 placeholder removed; F4/F5 renumbered Fig. 3/Fig. 4; Fig. 1 uses n-weighted per-layer RMSE; all 9 rho>1.05 cells starred in Fig. 3.


## Stage 3c follow-up (2026-12-28)
- Snapshot commit updated to 8a4db18 on branch radmap-exp-snapshots (re-snapshot completed); the inputs manifest now records scs_khz 15.0, n0_dbm -75.28724151261895 and raster_validation; the "stale inputs manifest" and "interim snapshot" disclosures were removed from the page and v1 .tex.
- Superseded runs worded accurately: the 17 N0-30 kHz runs (9 PI-FNO + 8 TL-PINN, all N=2000) are listed by run id in the manifest under scs_n0_correction.archived_runs; their per-run result files are not archived in the snapshot.
- plan2000 city-equal job completed and confirms the four N=2000 cells with rho_mean > 1.05: PI-FNO LOCO tau=8 1.111; TL-PINN-FT LOCO tau=8 1.093; TL-PINN-FT LOCO tau=10 1.095; kriging within tau=5 1.050.
