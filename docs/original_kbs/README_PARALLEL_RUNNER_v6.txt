KBS parallel/resumable runner v6

Complete replacement files:
- run_KBS_benchmark.m
- runKBSBenchmarkParallel.m
- kbsDefaultConfig.m

Fix in v6
- buildPrimaryJobs and buildDiversityJobs now create the first job structure
  directly and append only structures with the same fields. This removes the
  MATLAB error: "Subscripted assignment between dissimilar structures."

All v5 features remain:
- 4/8/12/24 automatic or manual process workers
- START/DONE command-window messages
- elapsed time and ETA summaries
- atomic per-job checkpoints
- interruption recovery and resume
- persistent progress log
- unique PSO seeds

Install
1. Replace all three files, not individual lines.
2. Run:
   clear functions
   rehash
   run_KBS_benchmark

The v5 failure occurred before job execution, so there are no useful v5 job
checkpoints to migrate. v6 uses a new study version and output directory.
