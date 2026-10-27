# KBS Stage 1c v9.2 — length-constrained bottleneck A*

## Purpose
Replace the rejected cumulative signal-penalty objective with an epsilon-constraint graph-search method aligned with bottleneck radio quality.

For each mission, the method:
1. computes the shortest 5 dB Hard-SINR route with length `L0`;
2. sets `Lmax = 1.10 * L0`;
3. raises the enforced SINR floor by monotone binary search;
4. returns the shortest route at the highest floor feasible within `Lmax`.

The floor is resolved to 0.10 dB. This optimizes a guaranteed minimum SINR subject to an explicit 10% route-length budget. P05/P10 remain independent evaluation metrics.

## Frozen experiment
- 3 cities x B0/B2Hybrid = 6 cases.
- All 30 OD pairs per city.
- HardSINR and LCB_AStar_10pct.
- 360 exported rows.
- At most 12 graph searches per LCB job.
- 300 s per subsearch and 1800 s overall per LCB job.
- Atomic checkpoints and resume enabled.

## Install
Copy the six files from this overlay into the existing benchmark project root after Stage 1 v7/Stage 1b v8. Existing files and results are not replaced.

## Run
```matlab
cd('C:\Users\Heictor\Documents\GitHub\6G-propagation-modeling\KBS_SWASTAR_Benchmark')
clear functions
rehash
test_KBS_stage1c
run_KBS_stage1c
```

Expected smoke-test message begins with:
`PASS: Stage 1c config and synthetic bottleneck search.`

A complete experiment ends with:
`PASS: 360 Stage 1c rows exported.`

To resume, rerun `run_KBS_stage1c`. Completed checkpoints are skipped.

## Expected outputs
Under `Results/KBS_Stage1c_v9_2/`:
- `KBS_Stage1c_Confirmation.csv`
- `KBS_Stage1c_Confirmation_Summary.csv`
- `KBS_Stage1c_All_Pairs.csv`
- `KBS_Stage1c_FloorSearch_Diagnostics.csv`
- `KBS_Stage1c_Progress.log`
- `KBS_Stage1c_Report.mat`

## Upload for analysis
Upload the six files above plus the executed `kbsStage1cConfig.m`. Do not upload checkpoints unless an error occurs.

## Acceptance checks
- Baseline-matched success.
- Every LCB row has `FloorSearchComplete = 1`.
- No length ratio above 1.10, apart from numerical tolerance.
- Positive pooled P05/P10 changes.
- No city-field mean P05 change below -0.10 dB.
- Positive floor gain establishes the method's direct bottleneck guarantee.

## Scope
Stage 1c does not rerun diversity, Linear w2, Quadratic w4, or SSWO. Those results already exist; the rejected signal penalties should not be carried into the final campaign.

## v9.1 smoke-test correction
MATLAB collapses `size(A)` to two elements when `Nz == 1`. The cache and planner now construct dimensions explicitly as `[size(A,1) size(A,2) size(A,3)]`, so the synthetic one-layer test and real 3D cases use the same indexing logic.

## v9.2 singleton-dimension correction
The extra-penalty assertion and route-metric indexing now compare/use explicit three-dimensional extents. MATLAB represents an `Ny x Nx x 1` array with a two-element `size(A)` vector, although `size(A,3)` correctly returns 1.
