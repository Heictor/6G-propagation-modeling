KBS parallel/resumable runner v5

Complete replacement files:
- run_KBS_benchmark.m
- runKBSBenchmarkParallel.m
- kbsDefaultConfig.m

Keep the remaining helper files from KBS_Benchmark_Update_v3/v4 in the same folder.

Features
- Two parallel phases: primary planners, then diversity policies.
- Automatic worker selection from 4, 8, 12, or 24 based on the local profile.
- Manual worker selection by setting cfg.parallel.numWorkers to 4, 8, 12, or 24.
- START, DONE, elapsed-time, failure-count, and ETA messages in the MATLAB command window.
- Persistent progress log: Results/KBS_Benchmark_05dB_Parallel/KBS_Parallel_Progress.log
- Atomic per-job checkpoints after every completed job.
- Resume support after interruption or MATLAB restart.
- Separate output directory so it does not overwrite the previous serial campaign.
- Unique PSO seed per case, mission, method, and replicate.

Install
1. Stop the old serial campaign if desired. Its in-memory progress cannot be imported because it did not create per-job checkpoints.
2. Replace run_KBS_benchmark.m and kbsDefaultConfig.m.
3. Add runKBSBenchmarkParallel.m.
4. Run:
   clear functions
   rehash
   run_KBS_benchmark

Worker selection
- Automatic: cfg.parallel.numWorkers = "auto";
- Manual:    cfg.parallel.numWorkers = 4;  % or 8, 12, 24

Resume
- Keep cfg.checkpoint.resume = true.
- Re-run run_KBS_benchmark after interruption.
- Completed checkpoint files are skipped.

Clean restart
- Set cfg.checkpoint.resume = false once.
- The versioned checkpoint folder will be deleted before the new run.
