# KBS Stage 2 v10.1.1 — multi-threshold campaign package

## Why LCB-A* was slow in the 5 dB confirmation

LCB-A* is a sequence of shortest-path searches, not one A* call. Stage 2 v10.0 also recomputed the Hard-SINR baseline inside LCB after the runner had already computed it, used the global maximum map SINR as the binary-search upper bound, and executed an unoptimized MATLAB neighbor loop. The 30-mission confirmation therefore had a mean LCB runtime of 3312 s, median 1395 s, and maximum 12772 s; the mean was pulled upward by long SaoPaulo/Tokyo jobs.

v10.1.1 also corrects the Stage-2 reference planner to enforce the frozen no-corner-cutting contract. Because this can change routes, rerun the 5 dB confirmation before the full campaign.

v10.1.1 preserves the LCB optimization problem while:
- reusing the runner's Hard-SINR route;
- using the baseline route bottleneck as a feasible lower bound;
- using min(start SINR, goal SINR) as the valid upper bound;
- limiting floor refinement to the frozen 12-search cap;
- removing expensive anonymous functions and repeated step-length norms from the A* inner loop;
- reporting total LCB expansions;
- adding atomic batch checkpoints and resume.

A speedup is expected but must be measured with the supplied smoke/regression tests; no runtime is guaranteed.

## New threshold pipeline

From the KBS_SWASTAR_Benchmark root, install this folder as KBS_Stage2_v10_1_1 and run:

```matlab
clear functions;
rehash toolboxcache;
restoredefaultpath;
addpath(genpath(fullfile(pwd,'KBS_Stage2_v10_1_1')));
test_KBS_stage2_v10_1;
outputs = run_KBS_stage2_next_steps(false);
```

The pipeline:
1. creates matched B0/B2 8 and 10 dB cases from the validated 5 dB endpoint pool plus deterministic same-altitude neighborhoods;
2. requires every selected endpoint to be obstacle-free, finite, and at/above the target threshold in both fields;
3. creates 30 deterministic, distance-spread pairs per city and threshold;
4. validates all 18 cases and paired B0/B2 coordinates;
5. runs a 36-job Hard-SINR threshold smoke test.

Review/upload:
- Cases/KBS_Stage2_Threshold_Case_Manifest.csv
- Cases/KBS_Stage2_Case_Validation.csv
- Results/KBS_Stage2_Threshold_Smoke_v10_1/KBS_Stage2_Threshold_Smoke.csv
- command-window output

Do not launch full until the threshold smoke is reviewed and the 5 dB confirmation has been rerun under v10.1.1. Run:

```matlab
report5 = run_KBS_stage2_confirmation;
```

After review, run:

```matlab
report = run_KBS_stage2_full;
```

Full configuration: 5/8/10 dB, all 18 cases, all 30 pairs, 25 SSWO-FR seeds, 50 population, 500 iterations, 1.10 L0 length budget. Results and atomic checkpoints are written under Results/KBS_Stage2_Full_v10_1_1. Rerunning the command resumes completed pair jobs.

If threshold case files already exist, the preparation function fails closed. Review them or regenerate explicitly with:

```matlab
outputs = run_KBS_stage2_next_steps(true);
```
