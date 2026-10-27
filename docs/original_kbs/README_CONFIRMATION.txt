KBS Stage 2 v10.0 — Hotfix 4.3 all-case 5 dB confirmation

Replace these files in KBS_Stage2_v10_0:
- kbsStage2Config.m
- run_KBS_stage2.m
- run_KBS_stage2_preflight.m
- validate_KBS_stage2.m
- kbsSSWOPlan3D.m

Add:
- run_KBS_stage2_confirmation.m

Frozen confirmation design:
- Threshold: 5 dB
- Cases: all six city x field files
- Fixed pair rows per case: [1 8 15 22 30]
- Missions: 30
- Hard-SINR rows: 30
- LCB-A* rows: 30
- SSWO-FR replicates per mission: 5
- SSWO-FR rows: 150
- SSWO-FR population: 50
- SSWO-FR iterations: 500
- Total expected rows: 210
- Length budget: 1.10 L0
- Output: Results/KBS_Stage2_5dB_Confirmation_v10_0_hotfix4_3

Run from KBS_SWASTAR_Benchmark:
clear functions;
rehash toolboxcache;
restoredefaultpath;
addpath(genpath(fullfile(pwd,'KBS_Stage2_v10_0')));
report = run_KBS_stage2_confirmation;

Upload:
- KBS_Stage2_All_Runs.csv
- KBS_Stage2_Summary.csv
- KBS_Stage2_Report.mat
- KBS_Stage2_Failures.log, if present
- complete command-window output

Do not start the full 5/8/10 dB campaign until this confirmation is analyzed and the 8/10 dB cases are validated.
