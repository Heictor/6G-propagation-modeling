# Literature comparison register

## Directly implemented controls

1. **Dijkstra on the identical weighted 26-connected graph** — verifies SW-A* cost optimality independently of its heuristic.
2. **Geometric A*** — obstacle-aware, radio-unaware route planning.
3. **Hard-SINR A*** — communication threshold as feasibility only.
4. **Pointwise Signal-Weighted A*** — current proposed planner.
5. **Weighted Signal-Weighted A*** — speed/optimality trade-off.
6. **PSO waypoint planning** — literature-aligned population/metaheuristic comparator.

## Recent literature to reproduce after obtaining equations/source

- *Efficient algorithms for optimal path planning of unmanned aerial vehicles in complex three-dimensional environments*, Knowledge-Based Systems 316 (2025), Article 113344. Candidate methods: SSWO, SSBOA, SISWO. Use authors' implementation or reproduce every operator and constraint from the full text; do not label the generic PSO control as one of these methods.
- *Cooperative path planning optimization for multiple UAVs with communication constraints*, Knowledge-Based Systems 260 (2023), Article 110164. Candidate communication-constrained multi-UAV comparison; first check whether its assumptions and objective are compatible with the static volumetric SINR field.
- *A review of graph-based multi-agent pathfinding solvers*, Knowledge-Based Systems (2024). Use it to select a true MAPF comparator only if the journal paper upgrades from exposure indicators to collision-free joint scheduling.

## Fair-comparison rules

- Same obstacle/SINR volume, endpoints, threshold, spacing, timeout and random seeds.
- Report failures and timeouts; never condition quality comparisons on the proposed method alone.
- Tune every method on a validation set, then freeze parameters before test runs.
- Separate deterministic graph planners from stochastic optimizers; use at least 30 seeds per mission for stochastic methods.
- Report objective-compatible results and also objective-independent physical metrics.
