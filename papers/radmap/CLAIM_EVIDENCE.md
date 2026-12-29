# Claim-to-evidence map (headline claims) — v1 (Stage 3c, R2-1 revision)

| Claim in the manuscript | Value | Evidence (frozen source) |
| --- | --- | --- |
| 50 altitude layers, 1.5-99.5 m, 10x10x2 m | 50 layers | DS-1; per_altitude.csv z grid; figures/verification_report.json |
| Dataset density N | N = user drops per city used to build the dense target volume; not a model input | Data section; TH-1 |
| LOCO N=2000 macro RMSE | CNN-T 3.239; TL-PINN-FT 3.247; 3D U-Net 3.371; 2D-per-layer U-Net 3.469 (4th of 7 models with LOCO results); PI-FNO 4.014; TL-PINN-zero 4.252; NF 5.109 dB | runs.csv; aggregate.csv; Fig2 data csv; STAT-1 §6.1 |
| LOCO N=1000 macro RMSE | 3D U-Net 3.217; CNN-T 3.275; TL-PINN-FT 3.289; 2D-per-layer U-Net 3.807; PI-FNO 3.881; TL-PINN-zero 4.287; NF 5.075 dB | runs.csv; aggregate.csv |
| 2D-per-layer U-Net baseline position | 4th of 7 on LOCO N=2000 RMSE; best on FR@10 LOCO 0.547; 2nd of 9 on within-city N=2000 RMSE 3.740 dB; single seed (seed 0) | runs.csv; planning.csv; Fig4 |
| IDW/kriging scope | within-city only; no LOCO cell | planning.csv; runs.csv |
| Within-city N=2000 macro RMSE, 3D U-Net best in each city | 3.100 dB; Chicago 2.744±0.560, Sao Paulo 2.960±1.234, Tokyo 3.597±0.945 | runs.csv; STAT-1 §6.1 |
| Seed SD (population, ddof=0) | 0.006-0.233 dB (LOCO N=2000) | runs.csv |
| City-level 95% CI widths (LOCO macro, t df=2) | 3.42-8.58 dB | runs.csv; Fig2 |
| Within-city macro SD across cities | 0.44-2.03 dB | runs.csv |
| Outage F1@5 LOCO N=2000 macro | TL-PINN-FT 0.750 ... NF 0.508 | runs.csv |
| FR@5 LOCO N=2000 city-equal macro | 0.500-0.619 | planning.csv recomputed; Fig3; Table tab:planloco |
| FR@10 LOCO N=2000 | 0.227-0.547 | planning.csv recomputed; Table tab:planloco |
| Nine macro cells with rho>1.05 | CNN-T within N=4000 tau=8 1.478; 3D U-Net within N=4000 tau=8 1.430; kriging within N=1000 tau=8 1.252; PI-FNO LOCO N=2000 tau=8 1.111; TL-PINN-zero LOCO N=4000 tau=10 1.106; TL-PINN-FT LOCO N=2000 tau=10 1.095; TL-PINN-FT LOCO N=2000 tau=8 1.093; CNN-T within N=1000 tau=8 1.079; kriging within N=2000 tau=5 1.050 | planning.csv recomputed; Fig3; STAT-1 §4.4 |
| Raw feasibility equals FR (|gap|<0.001) | 125 of 144 macro cells; max gap 0.167 at TL-PINN-zero LOCO N=4000 tau=10 (FR 0.167, raw 0.333) | planning.csv recomputed |
| Negative mean g_min | 7 of 384 city-level rows (82 of the 5,296 usable pairs in the 384 seed-0 rows, 1.55%; the seven configurations cover 246 of the 7,120 pairs across all 492 rows, 3.46%); largest 3D U-Net within Sao Paulo tau=5 -1.670 dB (N=2000, FR 0.433) and -2.055 dB (N=4000, FR 0.500); one macro cell NF LOCO N=4000 tau=8 -0.272 dB (FR 0.438) | planning.csv; Table tab:neggmin |
| Predictions outside [-30,40] dB (within-city N=2000) | TL-PINN-zero mean 0.64%, max 9.0%; TL-PINN-FT 0.37%, 4.7%; NF <=0.04%; others 0; Chicago fold 4 RMSE 18.40 dB zero-shot / 13.96 dB fine-tuned | runs.csv |
| Density: N=4000 two-city rise for 3D U-Net / CNN-T / NF | 3.604/3.773/4.759; 3.695/3.691/4.842; 5.515/5.542/6.365 dB | runs.csv; STAT-1 §6.1; Fig4(d) |
| Altitude (n-weighted): error falls with height in Chicago LOCO | 3D U-Net 3.64->2.20 dB (bands 1.5-5.5 to 57.5-99.5 m); CNN-T 3.23->1.88 dB; CNN-T lower in 50/50 layers | per_altitude.csv; Fig1; Fig1_per_layer_rmse_data.csv |
| Training cost | 44.27 GPU-h, one wall per unique run id (318 unique run ids); Stage-1-only TL-PINN 44.03 GPU-h; 372-row sum 46.91 GPU-h (double-counts TL-PINN) | runs.csv; Table tab:cost |
| per_altitude consistency | 22,600 rows = 452 profiles x 50 layers; 398 unique run ids; 108 TL-PINN profiles; max |delta| 3.6e-15 dB | figures/verification_report.json |
| Error logs | 58 = 55 NF + 1 PI-FNO + 2 3D U-Net, all rerun | snapshot manifest |
| Telemetry coverage | 183 original + 135 rerun = 318 | snapshot manifest |
