# Applications & Execution Guide

This guide provides a comprehensive catalog of all simulation tools, propagation engines, and optimization applications available in the **6G Propagation Modeling & Routing** repository. 

For each application, this document details:
1. **What it does** and the scientific/engineering problem it solves.
2. **The exact executable script or function** to run.
3. **The parameters to configure** (with ready-to-run MATLAB code snippets).
4. **The visual and numerical results produced**, with matching figures.
5. **Where outputs are saved** on disk.

---

## Table of Contents
1. [Application 1: 3D Volumetric SINR Mapping & Isosurface Generation](#1-3d-volumetric-sinr-mapping--isosurface-generation)
2. [Application 2: Geographic 2D/3D Urban Digital Twin & Building Footprints](#2-geographic-2d3d-urban-digital-twin--building-footprints)
3. [Application 3: 3D Ray-Tracing & Multipath Propagation in MathWorks SiteViewer](#3-3d-ray-tracing--multipath-propagation-in-mathworks-siteviewer)
4. [Application 4: Communication-Aware 3D UAV Path Planning (SWA* & Heap-SWA*)](#4-communication-aware-3d-uav-path-planning-swa--heap-swa)
5. [Application 5: Dynamic Power & Beam Management (DynaSlicer-Power / B0, B1, B2)](#5-dynamic-power--beam-management-dynaslicer-power--b0-b1-b2)
6. [Application 6: KBS Benchmark Suite (SSWO, A*, LCB, Diversity Analysis)](#6-kbs-benchmark-suite-sswo-a-lcb-diversity-analysis)

---

## 1. 3D Volumetric SINR Mapping & Isosurface Generation

### What it does
Computes and visualizes continuous 3D radio-frequency coverage across urban environments. Rather than evaluating isolated ground receivers, this engine drops thousands of User Equipments (UEs) across a dense 3D grid of altitudes (from 1.5 m pedestrian height up to 100 m UAV flight corridors). It calculates line-of-sight (LOS), non-line-of-sight (NLOS), and multipath interference from serving and interfering gNodeBs (gNBs), interpolates the field in 3D, and renders four distinct volumetric visualization styles.

### Visual Results
| 2D Altitude Slice (Chicago, 100 m) | 3D Volumetric Continuous Coverage Shells |
| :---: | :---: |
| ![Chicago SINR at 100m](images/chicago-sinr-100m.png) | *Rendered over extruded 3D buildings* |
| *Sampled SINR field, serving gNB (pentagram), and interferers.* | *4 continuous rendering modes: VolumeField, SlicePlanes, VertexAlpha, and TransferFunction.* |

### Executables to Run
- **Data Generator:** `src/6g/runSINR3D.m` (function) or `src/6g/SINR6G_Volumetric3D_driver.m` (multi-city batch driver).
- **Volumetric Visualizer:** `src/6g/plotSINR3D_volume.m`.

### How to Run: Example for Tokyo 3D Volumetric Mapping
To generate and plot a 3D interpolated SINR mapping over Tokyo:

```matlab
% Step 1: Initialize 6G environment
P = start_6g;

% Step 2: Define parameters
cityName  = "Tokyo";                  % Options: "Tokyo", "SaoPaulo", "Chicago"
numberUEs = 1000;                     % Number of spatial UE drops (e.g., 500, 1000, 2000, 4000)
heights_m = [1.5, 5:5:100];           % 21 altitude levels from 1.5m to 100m

params = struct();
params.seed             = 'default';  % Reproducible random UE drops
params.exportCSV        = true;       % Export flattened CSV for Python/ML analysis
params.makePlots        = true;       % Render quick sanity figures during sweep
params.useGPU           = [];         % [] = auto-detect CUDA GPU for ray acceleration

% Step 3: Run the 3D SINR computation
fprintf('Running 3D volumetric SINR simulation for %s...\n', cityName);
results = runSINR3D(cityName, numberUEs, heights_m, params);

% Step 4: Render the continuous 3D field and isosurfaces
opts = struct();
opts.gridResXY      = 10;             % Horizontal grid spacing in meters (10m)
opts.zRes           = 2;              % Vertical grid spacing in meters (2m)
opts.smoothVolume   = true;           % Apply 3D spatial Gaussian smoothing
opts.showSlicePlane = true;           % Render perpendicular cross-cutting planes
opts.showBuildings  = true;           % Extrude 3D building polygons

plotSINR3D_volume(cityName, numberUEs, opts);
```

### Where to Find Results
- **Numerical Matrices:** `Dataset/6G/Results/Data/Tokyo/1000/SINR_3D_Tokyo_1000.mat`
- **Flattened ML CSV:** `Dataset/6G/Results/Data/Tokyo/1000/SINR_3D_Tokyo_1000.csv`
- **Cached Interpolated Field:** `Dataset/6G/Results/Data/Tokyo/1000/SINR_3D_Tokyo_1000_volumeField.mat`
- **High-Resolution Figures:**
  - `Dataset/6G/Results/Figures/Tokyo/1000/SINR3D_Tokyo_VolumeField.png`
  - `Dataset/6G/Results/Figures/Tokyo/1000/SINR3D_Tokyo_SlicePlanes.png`
  - `Dataset/6G/Results/Figures/Tokyo/1000/SINR3D_Tokyo_VolumeField_VertexAlpha.png`
  - `Dataset/6G/Results/Figures/Tokyo/1000/SINR3D_Tokyo_VolumeField_TransferFunction.png`

---

## 2. Geographic 2D/3D Urban Digital Twin & Building Footprints

### What it does
Imports real-world OpenStreetMap (OSM) vector data, filters out ghost zones/non-building layers, clips geometry to geographic Areas of Interest (AOI), computes building heights, and constructs digital twin environments in latitude/longitude and local East-North-Up (ENU) coordinates.

### Visual Results
| 2D Building Footprints (Chicago, SP, Tokyo) | 3D Extruded Digital Twin Models |
| :---: | :---: |
| ![2D Scenarios](images/urban-scenarios-2d.png) | ![3D Scenarios](images/urban-scenarios-3d.png) |
| *Plan-view street layouts and base station sites.* | *Extruded 3D building meshes for line-of-sight obstruction testing.* |

### Executables to Run
- **Digital Twin Manager:** `src/6g/RegionOfInterest.m`
- **OSM Geometry Parser:** `src/6g/process_osm_buildings.m`
- **Geographic Plotter:** `src/6g/plotSINR3D_geo.m`

### How to Run: Inspect Urban Scenario Geometry
```matlab
start_6g;

% Load Tokyo building digital twin
osmFile = fullfile(sixgRepositoryPath('maps'), 'Tokyo.osm');
latROILim = [35.68280 35.69460];
lonROILim = [139.72856 139.75384];

ROI = RegionOfInterest(osmFile, latROILim, lonROILim);
ROI.buildings = process_osm_buildings(ROI.buildings);

% Display 2D map with building boundaries and AOI
ROI.plotMap(true);

% Generate 500 valid outdoor drops avoiding building footprints
validDrops = ROI.GenerateRandomDrops(500);
ROI.plotMap(true, validDrops);
```

### Where to Find Results
- **OSM XML Sources:** `Resources/OpenStreetMaps/` or `Dataset/6G/OpenStreetMaps/`
- **Precomputed City Geometry Caches:** `Dataset/6G/Results/CityCaches/`

---

## 3. 3D Ray-Tracing & Multipath Propagation in MathWorks SiteViewer

### What it does
Recreates high-fidelity 3D physical ray-tracing propagation between gNB arrays and mobile receivers/drones in an interactive MathWorks SiteViewer globe. Traces line-of-sight paths, single/multiple surface reflections, and edge diffractions against building geometry at 14 GHz (FR3), with dynamic video recording.

### Executables to Run
- **Replay & Interactive Viewer:** `src/6g/open_saved_siteviewer_with_rays.m`
- **Channel Cache Generator:** `src/6g/generate_B2_channel_caches.m`
- **Channel Cache Writer:** `src/6g/saveB2ChannelCache.m`

### How to Run: Launch 3D Ray-Tracing Simulation
```matlab
start_6g;

% Open interactive SiteViewer replay with saved ray trajectories
open_saved_siteviewer_with_rays;
```

To run a customized ray-tracing sweep:
```matlab
start_6g;
cityName = "Tokyo";
fc = 14e9;                  % 14 GHz carrier frequency (FR3 band)
txArray = phased.URA('Size', [4 4], 'ElementSpacing', 0.5 * physconst('LightSpeed')/fc);
rxArray = phased.URA('Size', [2 2], 'ElementSpacing', 0.5 * physconst('LightSpeed')/fc);

% Launch channel cache generation with ray-tracing
generate_B2_channel_caches;
```

### Where to Find Results
- **SiteViewer Sessions & Recipes:** `Dataset/6G/Results/ViewerSessions/<City>/<N>/siteviewer_recipe_*.mat`
- **Recorded MP4 Flight Videos:** `Dataset/6G/Results/ViewerSessions/<City>/<N>/raytrace_replay.mp4`
- **MIMO Channel Matrices (H and Rin):** `Dataset/6G/Results/B2_Channel_Caches/`

---

## 4. Communication-Aware 3D UAV Path Planning (SWA* & Heap-SWA*)

### What it does
Solves 3D Unmanned Aerial Vehicle (UAV) trajectory optimization through dense urban canyons under dual objectives: minimizing physical flight distance/energy while maintaining communication connectivity above a critical SINR threshold. Features standard A*, Dijkstra, length-constrained bottleneck (LCB), and the custom binary-heap accelerated **Signal-Weighted A* (SWA*)**.

### Visual Results
![Representative Routes and Profiles](images/representative-routes.png)
*Left: 3D flight trajectories avoiding building obstacles. Right: Along-route SINR and outage profiles across algorithms.*

### Executables to Run
- **Single-Flight Path Planner:** `src/6g/runDronePathPlanning3D_fromSINRVolume.m`
- **Binary-Heap Fast Solver:** `src/6g/swaStar3DHeap.m` (test harness: `src/6g/test_swaStar3DHeap.m`)
- **Multi-Algorithm Comparison:** `src/6g/pathPlanningComparison.m`
- **Flight Animation Visualizer:** `src/6g/drone_Animation.m`
- **Fleet Evaluator:** `src/6g/evaluateSWAStarFleet.m`

### How to Run: Plan a 3D UAV Mission
```matlab
start_6g;

% Load continuous volume field
volFile = fullfile(sixgRepositoryPath('results'), 'Data', 'Chicago', '1000', 'SINR_3D_Chicago_1000_volumeField.mat');
vol = load(volFile);

% Define mission start and target points in local ENU coordinates [x, y, z] (meters)
startPt  = [-150, -100, 30];    % [East, North, Altitude]
targetPt = [ 180,  120, 60];

% Optimization parameters
alpha_comm = 0.5;               % Balance: 0.0 = shortest path, 1.0 = maximum SINR
minSINR_dB = 0.0;               % Minimum acceptable communication threshold

% Execute path search
route = runDronePathPlanning3D_fromSINRVolume(vol, startPt, targetPt, alpha_comm, minSINR_dB);

% Animate UAV along trajectory
drone_Animation(route);
```

### Where to Find Results
- **Planned Trajectory Coordinates:** `Dataset/6G/Results/UAV_Routes/`
- **Route Comparisons:** `Dataset/KBS/Results/KBS_Fig06_Routes_v1/`

---

## 5. Dynamic Power & Beam Management (DynaSlicer-Power / B0, B1, B2)

### What it does
Implements the baseline and adaptive radio resource control frameworks:
- **B0 (Fixed Power / SVD):** Unconstrained upper-bound capacity reference.
- **B1 (Power Adaptation):** Radiated power reduction with fixed beams.
- **B2 DFT (Practical Codebook):** Codebook-constrained transmit/receive beam pairing.
- **B2 Hybrid (Fallback Policy):** Baseline-preserving fallback that adopts DFT beam pairs only when they outperform SVD or satisfy QoS.

### Executables to Run
- **B2 Builder:** `src/6g/run_build_B2.m` and `src/6g/buildB2BeamOnlyDataset.m`
- **Hybrid Fallback Engine:** `src/6g/run_B2_hybrid_fallback.m` and `src/6g/buildB2HybridFallbackAnalysis.m`
- **Result Freezing Tool:** `src/6g/freeze_B2_hybrid_results.m`
- **Experiment Summarizer:** `src/6g/summarizeB2StrengthenedExperiment.m`

### How to Run: Build B2 Hybrid Dataset
```matlab
start_6g;

% 1. Build beam selection dataset
run_build_B2;

% 2. Evaluate hybrid fallback policy
run_B2_hybrid_fallback;

% 3. Freeze verified results for publication
freeze_B2_hybrid_results;
```

### Where to Find Results
- **B2 Output Tables:** `Dataset/6G/Results/B2_Hybrid_Results/`
- **Frozen Benchmark Snapshots:** `Dataset/6G/Results/Frozen_B2_Hybrid/`

---

## 6. KBS Benchmark Suite (SSWO, A*, LCB, Diversity Analysis)

### What it does
Full reproducibility test harness for the Knowledge-Based Systems (KBS) benchmark, comparing Spider Wasp Optimizer (SSWO), Particle Swarm Optimization (PSO), A*, and Length-Constrained Bottleneck (LCB) across dozens of multi-scenario route corridors.

### Executables to Run
- **Environment Selector:** `start_kbs.m`
- **Master Stage 2 Runner:** `src/kbs/run_KBS_stage2.m`
- **Parallel Campaign Runner:** `src/kbs/runKBSBenchmarkParallel.m`
- **Figure 6 Route Generator:** `src/kbs/run_KBS_Fig06_routes.m`
- **Result Validator:** `src/kbs/validate_KBS_stage2.m`

### How to Run: Launch KBS Stage 2 Benchmark
```matlab
PK = start_kbs;
check_kbs_layout;

% Quick smoke test (runs 1 test case to verify paths)
run_KBS_stage2_threshold_smoke;

% Full multi-core campaign (uses configured parallel pool)
run_KBS_stage2_full;

% Validate results against baseline tolerances
validate_KBS_stage2;
```

### Where to Find Results
- **Stage 2 Checkpoints & Tables:** `Dataset/KBS/Results/KBS_Stage2_Full_v10_1_2/`
- **Diversity & Corridor Metrics:** `Dataset/KBS/Results/diversity_metrics.csv`
- **Publication Figures:** `Dataset/KBS/figures/`
