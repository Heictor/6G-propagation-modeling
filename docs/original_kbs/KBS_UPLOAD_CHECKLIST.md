# Upload checklist for analysis

Upload one ZIP per completed campaign, preserving CSV column names and the run configuration.

## 1. Dataset and cohort audit
- Case MAT manifest (not necessarily all large fields)
- City, radio field, threshold, endpoint class and OD-pair counts
- Excluded endpoint/pair report
- Configuration and random seeds

## 2. Primary planner benchmark
- `KBS_Route_Benchmark.csv`
- `KBS_Method_Summary.csv`
- `KBS_Benchmark_Report.mat`
- Runtime environment: MATLAB release, CPU, RAM, worker count
- Logs for failures/timeouts

## 3. Diversity experiment
- `KBS_Diversity_Benchmark.csv`
- `KBS_Diversity_Summary.csv`
- Fleet replay CSVs for each corridor policy
- Primary/secondary path coordinates for representative and failed missions

## 4. Parameter sensitivity
- One route CSV per frozen setting or one combined CSV retaining all parameters
- `wSINR`, `wObstacle`, comfort SINR, heuristic weight, diversity radius and penalty
- Validation/test split declaration

## 5. Endpoint-class extension
- Rooftop, ground, rooftop-ground, ground-rooftop and facade labels
- Pair eligibility and failure reasons by class
- Paired B0/B2 results within each threshold and class

## 6. Stochastic/literature methods
- Per-seed results (minimum 30 seeds per mission)
- Parameter-tuning record and frozen test parameters
- Exact source/version/commit of external implementation
- License and any deviations from the cited paper

## 7. Fleet/scalability
- Fleet size, departure seed, speed, departure window, time step, safety radius
- Conflict-pair-time, peak occupancy and secondary availability
- Runtime, expanded nodes/evaluations, memory and termination reason

## 8. Minimum files to upload first
1. `KBS_Route_Benchmark.csv`
2. `KBS_Diversity_Benchmark.csv`
3. `KBS_Method_Summary.csv`
4. `KBS_Diversity_Summary.csv`
5. `KBS_Benchmark_Report.mat`
6. console log and configuration file
