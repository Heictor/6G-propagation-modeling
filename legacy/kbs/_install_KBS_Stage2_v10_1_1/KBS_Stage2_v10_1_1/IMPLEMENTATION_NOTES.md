# Implementation notes

## Faithful components

`kbsSSWO.m` implements the update families in the supplied KBS paper: exploration Eqs. 11–16; following/escaping Eqs. 17–22; nesting Eqs. 23–27; mating Eqs. 28–31; population schedule Eq. 32. The constants are the SSWO values reported in Section 6, not the defaults in the older generic SWO repository.

## Necessary study adaptation

The published objective is a weighted sum of route length, cylindrical-threat cost, altitude cost, and smoothness. Our urban 6G problem instead compares solvers on a common constrained max–min objective:

`maximize min SINR, subject to obstacle freedom, SINR >= threshold, and L <= 1.10 L0`.

Therefore this is a faithful SSWO search operator and spherical representation applied to our common objective, not a replication of the Christmas Island experiment.

## Differences requiring disclosure

1. Full polar interval `[0,pi]` is used with Eqs. 38–40 because the printed `[-pi/2,pi/2]` interval makes `rho*cos(psi)` nonnegative and cannot represent descent.
2. Hard-SINR baseline seeding is used for 25% of the initial population; the rest is random.
3. Obstacles/SINR are evaluated by dense segment sampling and voxel rasterization.
4. SSWO is stochastic and must be reported over all 25 runs, not best-run only.
5. The supplied paper says both “500 iterations” and uses pseudocode where `t` is incremented per evaluation. This package defines 500 full population sweeps and records exact objective evaluations.

These decisions are frozen for v10.0 and must not be changed during the full campaign without a new version.
