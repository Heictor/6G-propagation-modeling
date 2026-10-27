# KBS Stage 2 v10.1.2 telemetry/pool update

This cumulative package preserves the v10.1.1 planning semantics and frozen scientific parameters.

Changes only:
- `kbsStage2AStar.m` records `runtime_s` on success and every failure exit, fixing the all-NaN Hard-SINR runtime column found in the v10.1.1 confirmation.
- `run_KBS_stage2.m` reuses an existing parallel pool when `cfg.numWorkers="auto"`; an existing 4/8/12/24-worker pool is no longer deleted merely because `feature('numcores')` reports physical cores.
- The effective worker count is stored as `cfg.effectiveWorkers` in the report MAT file.
- Full-campaign outputs use `Results/KBS_Stage2_Full_v10_1_2`.

The validated v10.1.1 confirmation does not need to be repeated because this update changes telemetry and pool management only, not search paths, objectives, constraints, random seeds, or SSWO-FR operators.

Before the full campaign:
```matlab
clear functions;
restoredefaultpath;
cd('J:\6G-propagation-modeling\KBS_SWASTAR_Benchmark');
parpool('local',24); % or an already-open 4/8/12/24 pool
report = run_KBS_stage2_full;
```
The full wrapper continues to require the validated v10.1.1 confirmation output.
