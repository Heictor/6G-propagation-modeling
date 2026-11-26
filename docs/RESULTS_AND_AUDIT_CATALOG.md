# Results, Audit & Archive Catalog

This document explains every output directory, audit tool, frozen baseline dataset, and legacy archive folder in the **6G Propagation Modeling** repository.

---

## 1. Directory Overview: Where to Find Every Result

All persistent scientific datasets, simulation outputs, figures, and caches are structured under `Dataset/` and `docs/images/`:

| Result Category | File Types | Exact Directory Location | Description |
| :--- | :--- | :--- | :--- |
| **Volumetric 3D SINR Datasets** | `.mat`, `.csv` | `Dataset/6G/Results/Data/<City>/<N>/` | Raw and interpolated SINR volumes across 21 altitudes (`SINR_3D_<City>_<N>.mat`, `.csv`). |
| **Volume Field Caches** | `.mat` | `Dataset/6G/Results/Data/<City>/<N>/` | Cached 3D volumetric natural-neighbor/PCHIP field grids (`..._volumeField.mat`). |
| **Volumetric Visual Figures** | `.png`, `.fig` | `Dataset/6G/Results/Figures/<City>/<N>/` | Renderings for each city: `VolumeField`, `SlicePlanes`, `VertexAlpha`, and `TransferFunction`. |
| **Ray-Tracing & Viewer Sessions** | `.mat`, `.mp4` | `Dataset/6G/Results/ViewerSessions/<City>/<N>/` | SiteViewer recipes (`siteviewer_recipe_*.mat`) and recorded ray-tracing flight videos (`.mp4`). |
| **MIMO Channel Caches** | `.mat` | `Dataset/6G/Results/B2_Channel_Caches/` | Complex channel matrices (H) and interference covariances (Rin) for beamforming studies. |
| **B2 Hybrid Beam Results** | `.mat`, `.csv` | `Dataset/6G/Results/B2_Hybrid_Results/` | Power savings, SVD-vs-DFT beam comparisons, and fallback policy outcomes. |
| **Frozen Study Results** | `.mat` | `Dataset/6G/Results/Frozen_B2_Hybrid/` | Cryptographically preserved baseline results ensuring paper figure reproducibility. |
| **UAV Route Trajectories** | `.mat`, `.csv` | `Dataset/6G/Results/UAV_Routes/` | Optimal 3D flight paths, waypoint arrays, time-to-destination, and along-route SINR records. |
| **City Geometry Caches** | `.mat` | `Dataset/6G/Results/CityCaches/` | Pre-parsed building polygons and bounding coordinates for Tokyo, São Paulo, and Chicago. |
| **KBS Routing Test Cases** | `.mat` | `Dataset/KBS/Cases/` | Canonical start/goal coordinate pairs, obstacle grids, and service thresholds for benchmark runs. |
| **KBS Stage 1 Results** | `.mat`, `.csv` | `Dataset/KBS/Results/KBS_Stage1/` | Initial exploratory single-agent routing tests. |
| **KBS Stage 1b / 1c Results** | `.mat`, `.csv` | `Dataset/KBS/Results/KBS_Stage1b/`, `.../KBS_Stage1c/` | Corridor diversity experiments, bottleneck constraints, and penalty sweep tables. |
| **KBS Stage 2 Full Results** | `.mat`, `.csv` | `Dataset/KBS/Results/KBS_Stage2_Full_v10_1_2/` | The definitive multi-algorithm benchmark dataset (SSWO vs A* vs PSO vs LCB). |
| **KBS Benchmark Figures** | `.png`, `.fig` | `Dataset/KBS/figures/` and `docs/images/` | High-resolution publication plots (`Fig00` through `Fig06_Representative_Routes`). |
| **Curated Documentation Images**| `.png`, `.json`| `docs/images/` | Version-controlled figures embedded in Markdown documentation. |

---

## 2. Audit Folders & Tools: What Was Audited and Why

Scientific simulations in propagation modeling generate millions of matrix elements. To ensure zero corrupted runs, numeric bounds violations, or broken path dependencies, the repository provides formal auditing tools:

### A. Volumetric Dataset Audit
- **Executable:** `src/6g/run_dataset_audit.m`
- **What it checks:**
  1. **Dimensional Consistency:** Validates that `SINR_dB` has dimensions $[N 	imes K]$ matching $N$ drops and $K=21$ heights.
  2. **Bounds & Outages:** Asserts that finite SINR values stay within physical RF limits (e.g., $-40\text{ dB} \le \text{SINR} \le +60\text{ dB}$) and tracks outage (NaN) rates.
  3. **Spatial Coverage:** Checks that random drops adhere to city bounding boxes and do not penetrate building interiors.
- **Audit Output:** Generates summary tables and confirmation flags: `Dataset/6G/Results/audit/dataset_audit_report.csv`.

### B. Power Management Audit (DynaSlicer-Power)
- **Executable:** `src/6g/auditDynaSlicerPowerDataset.m`
- **What it checks:**
  1. Validates that power allocation across subcarriers conserves total gNB power budgets ($P_{tx} \le 40\text{ dBm}$).
  2. Ensures that power-scaling baseline comparisons (B0 vs B1 vs B2) maintain identical channel noise baselines.
- **Audit Output:** Written to `Dataset/6G/Results/audit/power_audit_summary.json`.

### C. Migration & Path Audit Records
- **Files:** `docs/6g/path_patch_records.json` and `docs/6g/PATH_PATCHES.diff`
- **What it documents:**
  - Audits every code refactoring operation that eliminated hardcoded Windows paths (e.g., `C:\Users\...`) and replaced them with dynamic resolution via `sixgRepositoryPath.m` and `kbsRepositoryPath.m`.
  - Guarantees cross-platform portability between Windows, Linux, and macOS.

### D. Cryptographic Package Integrity Hashes
- **Files:** `docs/original_kbs/PACKAGE_MANIFEST.sha256` and `docs/original_kbs/FILE_HASHES.sha256`
- **What it documents:**
  - Cryptographic SHA-256 checksums of every baseline script in the original KBS distribution before modular integration.
  - Allows researchers to verify that not a single equation or algorithm line was altered during refactoring.

---

## 3. Frozen Folders: What Was Frozen and Why

### A. `Dataset/6G/Results/Frozen_B2_Hybrid/`
- **Generator:** `src/6g/freeze_B2_hybrid_results.m`
- **Why it was frozen:**
  - In dynamic radio studies, codebook fallback decisions (whether to switch between SVD and DFT beams) must be locked after validation so that future parameter exploration does not overwrite published paper tables.
  - Contains locked arrays of beam indices, achievable rates, and feasibility indicators.

### B. `Dataset/KBS/Cases/` (Canonical Benchmark Cases)
- **Generator:** `src/kbs/prepare_KBS_stage2_threshold_cases.m`
- **Why it was frozen:**
  - Fair comparison across stochastic metaheuristics (SSWO, PSO) and deterministic planners (A*, LCB) requires identical problem instances.
  - These cases freeze start coordinates, goal coordinates, building obstacles, and SINR penalty surfaces across 20+ test scenarios.

---

## 4. Legacy Folders: Purpose and Historical Origin

To keep the active codebase clean while preserving 100% of the project's historical provenance, deprecated and monolithic prototypes were moved to `legacy/`. **These files are intentionally excluded from the MATLAB search path by `start_6g` and `start_kbs` to prevent name shadowing.**

| Folder / File | Historical Role | Why It Is Preserved |
| :--- | :--- | :--- |
| `legacy/6g/mainOld.m` | Original 21,000-byte monolithic script that contained mixed ray-tracing, plotting, and GUI code in a single file. | Retained for reference; superseded by modular classes (`RegionOfInterest.m`, `SINR6GOptimized.m`, `runSINR3D.m`). |
| `legacy/kbs/Backup_Stage2_Before_v10_1_1/` | Snapshot of the Stage 2 KBS benchmark prior to version 10.1.1 bugfixes. | Preserved as a historical checkpoint to verify regression fixes. |
| `legacy/kbs/KBS_Stage1b_v8/` | Historic implementation of Stage 1b diversity experiments. | Preserved for historical comparison with Stage 1c and Stage 2. |
| `legacy/kbs/Signal-screen outputs/` | Terminal console logs and screen captures from initial long-running simulation campaigns. | Archival record of raw computational runs. |
| `legacy/kbs/_install_KBS_Stage2_v10_1_1/` | Distribution installer payload from historical release 10.1.1. | Kept for artifact audit. |
