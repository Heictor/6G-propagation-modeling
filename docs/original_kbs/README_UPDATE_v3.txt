KBS Benchmark cumulative update v3

Replace these five files in KBS_SWASTAR_Benchmark:
- run_prepare_KBS_cases.m
- prepareKBSCaseFromArrays.m
- kbsDefaultConfig.m
- kbsPlanGrid3D.m
- kbsDiverseCorridors.m

The update supports the actual flat CPEEE cache variables:
b0Field, b2Field, metadata, obs, obsPenalty, pairs, xVec, yVec, zVec.

It also includes the earlier planner-spacing and numeric-overlap corrections.
The nominal configuration is frozen to the Threshold_05dB cohort.

Run:
  clear functions
  rehash
  run_prepare_KBS_cases
