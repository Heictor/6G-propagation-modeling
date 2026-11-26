# 6G Propagation Modeling & UAV Routing

**Urban radio digital twins, 3D volumetric SINR fields, adaptive beam/power management, and communication-aware UAV routing in MATLAB.**

This repository provides an end-to-end framework connecting OpenStreetMap (OSM) vector geometry with FR3 propagation modeling, continuous 3D altitude-resolved SINR fields, dynamic power/beam codebook optimization, and autonomous 3D UAV route planning. It contains the complete simulation pipelines for the **DynaSlicer-Power** studies and the **KBS multi-algorithm routing benchmark** across **Tokyo, São Paulo, and Chicago**.

---

## Visual Results & Output Gallery

All figures below are generated directly from the repository's simulation engines and are stored in `docs/images/`:

| Altitude-Resolved SINR (Chicago 100 m) | Representative 3D Routes & Profiles |
| :---: | :---: |
| ![Chicago SINR at 100m](docs/images/chicago-sinr-100m.png) | ![Representative Routes](docs/images/representative-routes.png) |
| *2D slice of 3D volumetric SINR at 100 m altitude over Chicago, showing serving station, interferers, and building boundaries.* | *Planned 3D UAV trajectories through urban canyons, showing along-route SINR, outage boundaries, and flight clearance.* |

| 2D Urban Building Footprints | 3D Extruded Digital Twin Models |
| :---: | :---: |
| ![2D Scenarios](docs/images/urban-scenarios-2d.png) | ![3D Scenarios](images/../docs/images/urban-scenarios-3d.png) |
| *Plan-view OSM building footprints and transmitter layouts for Chicago, São Paulo, and Tokyo.* | *3D extruded digital twin geometry used for physical line-of-sight and multipath ray tracing.* |

---

## Applications Catalog & Execution Guide

The table below provides a quick reference to all core applications, their executable scripts, required parameters, and generated outputs. For the complete guide with in-depth code examples, see [**docs/APPLICATIONS_GUIDE.md**](docs/APPLICATIONS_GUIDE.md).

| Application | Primary Executable | Key Parameters & Inputs | Outputs & Generated Artifacts |
| :--- | :--- | :--- | :--- |
| **3D Volumetric SINR Mapping** | `src/6g/runSINR3D.m`<br>`src/6g/SINR6G_Volumetric3D_driver.m` | `city` ("Tokyo", "SaoPaulo", "Chicago")<br>`numberUEs` (1000)<br>`heights_m` (1.5, 5:5:100) | `Dataset/6G/Results/Data/<City>/<N>/SINR_3D_<City>_<N>.mat`<br>`Dataset/6G/Results/Data/<City>/<N>/SINR_3D_<City>_<N>.csv` |
| **3D Continuous Volume Rendering** | `src/6g/plotSINR3D_volume.m` | `cityName`, `numberUEs`<br>`opts.gridResXY=10`, `opts.zRes=2`<br>`opts.smoothVolume=true` | 4 figures: `VolumeField.png`, `SlicePlanes.png`, `VertexAlpha.png`, `TransferFunction.png`<br>`..._volumeField.mat` cache |
| **Urban Digital Twin & Drops** | `src/6g/RegionOfInterest.m`<br>`src/6g/process_osm_buildings.m` | `filename` (*.osm)<br>`latroi`, `lonroi`<br>`numDrops` (e.g. 500) | Validated building geometry table, indoor/outdoor logical masks, non-building zone filtering |
| **3D Ray-Tracing & Multipath** | `src/6g/open_saved_siteviewer_with_rays.m`<br>`src/6g/generate_B2_channel_caches.m` | `fc` (14 GHz), `txArray` (4x4), `rxArray` (2x2)<br>`PtxdBm` (40 dBm), `txHeight` (30 m) | Interactive MathWorks SiteViewer 3D globe, multipath rays, and dynamic MP4 video (`raytrace_replay.mp4`) |
| **3D UAV Trajectory Planning** | `src/6g/runDronePathPlanning3D_fromSINRVolume.m`<br>`src/6g/swaStar3DHeap.m` | `vol` (volumeField.mat)<br>`startPt`, `targetPt` [x, y, z]<br>`alpha_comm` (0.5), `minSINR_dB` (0 dB) | 3D waypoint coordinates, flight distance, outage time, along-route SINR, and flight animation (`drone_Animation.m`) |
| **B2 Beam Selection & Fallback** | `src/6g/run_build_B2.m`<br>`src/6g/run_B2_hybrid_fallback.m` | DFT beam codebooks, SVD reference baseline, power scaling targets | Feasibility matrices, power savings tables, and frozen baseline snapshots (`freeze_B2_hybrid_results.m`) |
| **KBS Multi-Algorithm Benchmark** | `src/kbs/run_KBS_stage2.m`<br>`src/kbs/run_KBS_stage2_full.m` | `kbsStage2Config.m`<br>Campaign: 'preflight', 'threshold_smoke', 'full' | Multi-scenario benchmark datasets (`Dataset/KBS/Results/KBS_Stage2_Full_v10_1_2/`), diversity metrics, and Fig06 plots |
| **Dataset & Power Auditing** | `src/6g/run_dataset_audit.m`<br>`src/6g/auditDynaSlicerPowerDataset.m` | Volumetric datasets, subcarrier power allocations | Validation tables (`audit_report.csv`), power conservation checks (`power_audit_summary.json`) |

---

### Example: Running a 3D Interpolated Mapping of Tokyo

To compute the volumetric radio field and render continuous 3D coverage shells for Tokyo:

```matlab
% 1. Start the 6G environment
P = start_6g;

% 2. Run the 3D volumetric engine for Tokyo (1,000 UEs across 21 altitudes)
cityName  = "Tokyo";
numberUEs = 1000;
heights_m = [1.5, 5:5:100];
params    = struct('exportCSV', true, 'makePlots', true);

results = runSINR3D(cityName, numberUEs, heights_m, params);

% 3. Generate 3D continuous volume plots (isosurface shells, cross-slices, vertex-alpha)
opts = struct('gridResXY', 10, 'zRes', 2, 'smoothVolume', true, 'showBuildings', true);
plotSINR3D_volume(cityName, numberUEs, opts);
```
Outputs are automatically saved to `Dataset/6G/Results/Data/Tokyo/1000/` and `Dataset/6G/Results/Figures/Tokyo/1000/`.

---

## Where to Find Results & Datasets

Bulk scientific data, MAT files, and large campaign outputs live outside Git tracking in `Dataset/`. For a complete folder-by-folder explanation of all data categories and legacy archives, consult [**docs/RESULTS_AND_AUDIT_CATALOG.md**](docs/RESULTS_AND_AUDIT_CATALOG.md).

```text
Dataset/
├── 6G/
│   ├── OpenStreetMaps/           # Raw OSM XML map files (Tokyo.osm, SaoPaulo.osm, chicago.osm)
│   └── Results/                  # 6G Propagation, ray tracing, and beamforming outputs
│       ├── CityCaches/           # Extracted building & boundary polygon caches
│       ├── Data/<City>/<N>/      # Height-indexed SINR matrices (*.mat) and ML tables (*.csv)
│       ├── Figures/<City>/<N>/   # 300 DPI publication plots (VolumeField, SlicePlanes, etc.)
│       ├── ViewerSessions/       # MathWorks SiteViewer recipes and MP4 ray-tracing videos
│       ├── B2_Channel_Caches/    # MIMO H and Rin channel matrices for beam studies
│       ├── B2_Hybrid_Results/    # Power savings and beam codebook fallback tables
│       ├── Frozen_B2_Hybrid/     # Locked baseline results for paper figure reproduction
│       ├── UAV_Routes/           # Optimal 3D flight trajectories and waypoint records
│       └── audit/                # Structural bounds and power audit verification reports
└── KBS/
    ├── Cases/                    # Frozen start/goal pairs and problem test cases
    ├── Results/                  # Multi-algorithm benchmark execution datasets (Stage 1 to Stage 2)
    └── figures/                  # Output figures for KBS paper (Fig00 to Fig06)
```

---

## Auditing, Frozen Datasets & Legacy Code

1. **Audit Tools:**
   - `src/6g/run_dataset_audit.m`: Checks matrix dimensions, finite physical bounds ($-40\text{ dB} \le \text{SINR} \le +60\text{ dB}$), and building penetration violations.
   - `src/6g/auditDynaSlicerPowerDataset.m`: Validates gNB total radiated power conservation across subcarrier allocations.
   - `docs/6g/path_patch_records.json`: Documents the migration from hardcoded Windows paths to dynamic resolution.
   - `docs/original_kbs/PACKAGE_MANIFEST.sha256`: Cryptographic checksums of baseline benchmark code.

2. **Frozen Datasets:**
   - `Dataset/6G/Results/Frozen_B2_Hybrid/`: Preserved baseline matrices ensuring future runs do not overwrite published paper figures.
   - `Dataset/KBS/Cases/`: Standardized start-goal coordinates and obstacle configurations.

3. **Legacy Folders (`legacy/`):**
   - Historical monoliths (`legacy/6g/mainOld.m`), pre-v10.1.1 benchmarks (`legacy/kbs/Backup_Stage2_Before_v10_1_1/`), and historical installers (`legacy/kbs/_install_KBS_Stage2_v10_1_1/`) are stored in `legacy/` for historical provenance.
   - **Excluded from startup paths:** `start_6g` and `start_kbs` deliberately omit `legacy/` from MATLAB's search path to prevent name shadowing.

---

## Quick Start & Verification

### 1. Requirements
- **MATLAB R2024b / R2025b** with: Mapping Toolbox, Antenna Toolbox, Communications Toolbox, Phased Array System Toolbox, 5G Toolbox, and Parallel Computing Toolbox.
- Optional: CUDA-capable GPU for accelerated ray-tracing and 3D Gaussian volume smoothing (`imgaussfilt3`).

### 2. Startup in MATLAB
In a clean MATLAB session, navigate to the repository root:

```matlab
% For 6G propagation and UAV routing:
P6 = start_6g;
check_6g_layout;

% For the KBS multi-algorithm routing benchmark:
PK = start_kbs;
check_kbs_layout;
```

---

## License & Attribution

- **Source Code:** Released under the [MIT License](LICENSE).
- **Adapted Code:** `src/6g/RegionOfInterest.m` is adapted from MathWorks' *Analyze SINR in 6G FR3 Network Using Digital Twin* example. See [docs/6g/RegionOfInterest_PROVENANCE.md](docs/6g/RegionOfInterest_PROVENANCE.md).
- **Map Data:** OpenStreetMap data and basemap tiles &copy; [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).
- **Full Notices:** See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
