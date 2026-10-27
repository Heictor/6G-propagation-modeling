# KBS Stage 1 v7

This package is a complete project-root overlay for targeted Stage 1 work. It does not rerun the 70-hour Cartesian campaign.

## Implemented

- Deterministic four-pair-per-city validation subset reused across B0/B2.
- Hard-SINR baseline plus nine signal-penalty configurations.
- Per-search 900 s timeout and `timeLimit` termination reason.
- Expanded/generated nodes, peak open set, preparation/search/total runtime.
- Reusable case-level cache for masks, spacing, neighbor offsets and transition lengths.
- Linear, quadratic, exponential and reciprocal-margin signal penalties.
- P05/P10/P25 SINR, comfort deficit and bottleneck-margin metrics.
- Endpoint-release-excluded node/edge overlap and separation metrics.
- Reanalysis of v6 saved paths without rerouting.
- High-overlap diagnostic export.
- Atomic checkpoints and resume support.
- SSWO adapter and source-verification gate.

## Install

Extract into `KBS_SWASTAR_Benchmark` and overwrite the existing files. Keep the existing `Cases/` and `Results/KBS_Benchmark_05dB_Parallel_v6/` folders.

## Run order

```matlab
clear functions
rehash
test_KBS_stage1
```

Then recompute corrected diversity metrics from the completed v6 paths:

```matlab
run_reanalyze_KBS_v6_diversity
```

Then run the signal-cost screen:

```matlab
run_KBS_stage1
```

Resume after interruption by running `run_KBS_stage1` again. Completed job checkpoints are skipped.

## Outputs to upload

From `Results/KBS_Stage1_v7/`:

- `KBS_Stage1_SignalScreen.csv`
- `KBS_Stage1_SignalScreen_Summary.csv`
- `KBS_Stage1_Validation_Pairs.csv`
- `KBS_Stage1_Progress.log`
- `KBS_Stage1_Report.mat`
- `Diversity_Reanalysis/KBS_Diversity_Corrected_Metrics.csv`
- `Diversity_Reanalysis/KBS_Diversity_Corrected_Summary.csv`
- `Diversity_Reanalysis/KBS_Diversity_HighOverlap_Diagnostics.csv`
- `Diversity_Reanalysis/KBS_Diversity_Reanalysis.mat`
- the executed `kbsStage1Config.m`

Do not upload checkpoint folders unless an error occurs.

## SSWO

SSWO is not enabled until the exact paper/source is supplied. See `SSWO_SOURCE_REQUIRED.md`. The adapter fails closed instead of silently running a different optimizer.
