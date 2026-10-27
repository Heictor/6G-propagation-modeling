# SSWO integration gate

The package contains the validated SSWO adapter (`kbsSSWOPlanner3D.m`) and the required core contract (`sswoCoreTemplate.m`), but it deliberately does **not** invent the SSWO operators.

Before enabling SSWO, supply one of:

1. the authors' MATLAB/Python source code and its license;
2. the complete KBS article and supplementary algorithm/equations;
3. an official repository snapshot with commit/version.

Then implement the exact operators inside a new function such as `sswoCoreKBS2025.m`, returning:

- `pathXYZ` (N-by-3 voxel coordinates `[x y z]`)
- `success`
- `cost`
- `runtime_s`
- `objectiveEvaluations`

After independent verification, set:

```matlab
cfg.sswo.enabled = true;
cfg.sswo.sourceConfirmed = true;
cfg.sswo.coreFunction = "sswoCoreKBS2025";
```

Do not rename the generic PSO or another optimizer as SSWO. Any stochastic SSWO comparison must use independent seeds and a frozen validation/test protocol.
