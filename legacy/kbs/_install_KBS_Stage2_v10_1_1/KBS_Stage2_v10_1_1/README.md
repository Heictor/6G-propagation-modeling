# KBS Stage 2 v10.0 — LCB-A* vs SSWO

This package implements the next research stage: a controlled comparison of Hard-SINR A*, LCB-A*, and the **spherical vector-based spider wasp optimizer (SSWO)** from Abdel-Basset et al., *Knowledge-Based Systems* 316 (2025) 113344.

## What is implemented

- SWO hunting, following/escaping, nesting, mating, memory saving, and population update (paper Eqs. 11–32; Algorithm 2).
- Spherical waypoint representation and Cartesian conversion (Eqs. 38–40).
- Paper settings: population 50, 500 population sweeps, `TR=0.7`, `Cr=0.02`, `Nmin=50`, 12 total waypoints, 25 independent runs.
- A common-problem adapter: maximize route minimum SINR subject to obstacles, the selected hard SINR threshold, and `L <= 1.10 L0`. This is required for a meaningful solver comparison with LCB-A*; it is not presented as the paper's original four-term objective.
- Independent 26-neighbor Hard-SINR A* and LCB-A* reference implementations.
- Parallel pair-level runner for 4/8/12/24 workers, progress prints, deterministic seeds, CSV/MAT output, and validation.

## Important reproducibility decision

The paper prints `psi in [-pi/2,pi/2]` while Eqs. 38–40 use `z=rho*cos(psi)`. Those two statements cannot represent negative vertical increments. This implementation preserves Eqs. 38–40 and uses the full polar interval `psi in [0,pi]`. The decision is recorded in code and outputs; do not describe it as an exact reproduction of the printed bound.

One quarter of the initial population is seeded from the Hard-SINR route (one exact seed plus small perturbations); the remainder is randomly initialized. This gives SSWO a feasible starting reference and makes the constrained comparison practical. The same Hard-SINR route defines `L0` for LCB-A* and SSWO.

## Install

1. Extract this folder into:
   `C:\Users\Heictor\Documents\GitHub\6G-propagation-modeling\KBS_SWASTAR_Benchmark`
2. In MATLAB, change directory to that project root.
3. Ensure threshold-specific MAT cases are under `Cases\` and contain `obs`, one SINR field, `pairs`, and spacing information.
4. Add the package:

```matlab
addpath(genpath(fullfile(pwd,'KBS_Stage2_v10_0')));
```

## First run: smoke test

```matlab
test_KBS_stage2_sswo
```

Expected final line:

```text
PASS: SSWO core, spherical adapter, A*, and LCB smoke tests.
```

## Stage-2 preflight

Uses one 5-dB case, three pairs, and two short SSWO repetitions:

```matlab
report = run_KBS_stage2_preflight;
validate_KBS_stage2(report.outputRoot);
```

Upload after preflight:

- `KBS_Stage2_All_Runs.csv`
- `KBS_Stage2_Summary.csv`
- `KBS_Stage2_Report.mat`
- `KBS_Stage2_Failures.log`, if created
- the MATLAB command-window output

Do **not** start the full run until the preflight is reviewed.

## Full campaign

Only after 5, 8, and 10 dB threshold-specific cases exist and preflight passes:

```matlab
cfg = kbsStage2Config("full");  % inspect/freeze before running
report = run_KBS_stage2("full");
validate_KBS_stage2(report.outputRoot);
```

Set `cfg.numWorkers` to `4`, `8`, `12`, or `24`. The default `"auto"` chooses the largest multiple of four up to 24.

## Outputs

`Results\KBS_Stage2_v10_0\` contains all-run CSV, grouped summary, MAT report, and a failure log when needed. Each SSWO row records its replicate and deterministic seed-derived run; `WorkUnits` contains objective evaluations.

## Citation

M. Abdel-Basset, R. Mohamed, K. M. Sallam, and S. Elsayed, “Efficient algorithms for optimal path planning of unmanned aerial vehicles in complex three-dimensional environments,” *Knowledge-Based Systems*, vol. 316, 113344, 2025. DOI: 10.1016/j.knosys.2025.113344.

Base SWO: M. Abdel-Basset, R. Mohamed, M. Jameel, and M. Abouhawwash, “Spider wasp optimizer: a novel meta-heuristic optimization algorithm,” *Artificial Intelligence Review*, vol. 56, pp. 11675–11738, 2023. DOI: 10.1007/s10462-023-10446-y.
