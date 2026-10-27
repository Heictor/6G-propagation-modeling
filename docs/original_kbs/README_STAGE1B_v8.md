# KBS Stage 1b v8 — all-pair confirmation

## Purpose
Confirm the Stage 1 signal-cost result on all 30 prepared OD pairs before freezing the 5/8/10 dB final campaign.

## Prespecified experiment
- Threshold: 5 dB.
- Cases: 3 cities x B0/B2Hybrid = 6.
- Pairs: all 30 pairs per city, reused across both radio fields.
- Methods: HardSINR, Linear_w2_current, Quadratic_w4.
- Total: 6 x 30 x 3 = 540 jobs.
- Per-search timeout: 900 seconds.
- Parallel workers: automatic selection from the existing allowed 4/8/12/24 values.
- Resume: enabled through atomic checkpoints.

## Install
Extract this overlay into the existing KBS benchmark project root after KBS_Stage1_v7. It adds files and does not replace the Stage 1 results.

## Run
```matlab
cd('C:\Users\Heictor\Documents\GitHub\6G-propagation-modeling\KBS_SWASTAR_Benchmark')
clear functions
rehash
test_KBS_stage1b_config
run_KBS_stage1b
```

To resume an interrupted run, execute `run_KBS_stage1b` again. Completed checkpoints are skipped.

## Expected outputs
Under `Results/KBS_Stage1b_v8/`:
- KBS_Stage1b_Confirmation.csv
- KBS_Stage1b_Confirmation_Summary.csv
- KBS_Stage1b_All_Pairs.csv
- KBS_Stage1b_Progress.log
- KBS_Stage1b_Report.mat
- Checkpoints/KBS_stage1b_allpairs_v8_20260925/

A successful complete run ends with `PASS: 540 Stage 1b rows exported.`

## Upload for analysis
Upload the five non-checkpoint files above plus the executed `kbsStage1bConfig.m`. Do not upload the Checkpoints folder unless an error occurs.

## Freeze decision
The analysis will compare both SW-A* formulations with Hard-SINR using paired rows overall and by city/radio field. Quadratic_w4 remains provisional until this confirmation is analyzed. Stage 1b does not rerun diversity and does not include SSWO.
