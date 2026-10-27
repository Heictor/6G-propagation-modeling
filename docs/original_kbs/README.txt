KBS Stage 2 v10.0 — Hotfix 4.1: SSWO-FR and corrected validator

Replace:
- kbsStage2Config.m
- kbsSSWOPlan3D.m
- validate_KBS_stage2.m
- run_KBS_stage2.m

Keep Hotfix 2's kbsStage2LoadCase.m and Hotfix 3's run_KBS_stage2.m.

Scientific change:
The original continuous piecewise-linear spherical paths could not enter narrow urban feasible corridors (0/6). Hotfix 4 implements SSWO-FR, a disclosed feasibility-preserving adaptation. SWO update operators remain unchanged. Spherical vectors are local offsets from 22 anchors on the Hard-SINR route. A proposed anchor is projected to a nearby hard-feasible voxel and accepted only when both adjacent straight segments remain obstacle-free and above threshold. Unchanged intervals preserve the exact baseline subpath.

This must be reported as SSWO-FR, not as an unmodified reproduction of the paper's original Christmas Island formulation.

Validator correction:
General Success is no longer called SSWO feasibility. The validator separately reports output success, SSWOFoundFeasible, and WarmStartOnly.

Run:
clear functions;
rehash toolboxcache;
restoredefaultpath;
addpath(genpath(fullfile(pwd,'KBS_Stage2_v10_0')));
report=run_KBS_stage2_preflight;
validate_KBS_stage2(report.outputRoot);

The full campaign remains blocked unless genuine SSWOFoundFeasible results appear and constraints remain valid.

Hotfix 4.1 correction:
- Scores the warm start without the no-move search penalty before comparing it with repaired candidates.
- Labels adapted output rows as SSWO-FR.
- Validator accepts SSWO-FR and legacy SSWO labels.
