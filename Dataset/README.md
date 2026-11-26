# Dataset Organization & Storage Guide

This directory holds all scientific data, simulation inputs, volumetric fields, channel caches, and benchmark results for the **6G Propagation Modeling** project.

> **Note on Version Control:** Large binary and MAT files are excluded from Git commits via `.gitignore`. The directory layout below defines the canonical paths expected by all MATLAB functions (`sixgRepositoryPath.m` and `kbsRepositoryPath.m`).

---

## Canonical Directory Structure

```text
Dataset/
├── 6G/
│   ├── OpenStreetMaps/           # Raw OSM XML map files (*.osm)
│   │   ├── Tokyo.osm
│   │   ├── SaoPaulo.osm
│   │   └── chicago.osm
│   └── Results/                  # Propagation and 6G study outputs
│       ├── CityCaches/           # Extracted building & boundary polygons
│       ├── Data/                 # Volumetric SINR matrices (*.mat, *.csv)
│       │   └── <City>/<N>/       # e.g., Tokyo/1000/
│       ├── Figures/              # High-resolution generated visual figures
│       │   └── <City>/<N>/       # VolumeField, SlicePlanes, etc.
│       ├── ViewerSessions/       # MathWorks SiteViewer recipes & MP4 videos
│       ├── B2_Channel_Caches/    # MIMO H and Rin channel matrices
│       ├── B2_Hybrid_Results/    # Beam codebook & fallback tables
│       ├── Frozen_B2_Hybrid/     # Locked baseline results for paper reproduction
│       ├── UAV_Routes/           # 3D planned flight trajectories and profiles
│       └── audit/                # Structural integrity and power audit reports
├── KBS/
│   ├── Cases/                    # Frozen start/goal pairs and problem cases
│   ├── Results/                  # Benchmark execution outputs
│   │   ├── KBS_Stage1/           # Single-agent exploratory runs
│   │   ├── KBS_Stage1b/          # Route diversity studies
│   │   ├── KBS_Stage1c/          # Bottleneck corridor analysis
│   │   └── KBS_Stage2_Full_v10_1_2/ # Definitive multi-algorithm benchmark dataset
│   └── figures/                  # Publication-ready KBS figures (Fig00 - Fig06)
└── Archives/                     # Compressed source archives and historical bundles
```

---

## Detailed Directory Breakdown

### 1. `Dataset/6G/OpenStreetMaps/`
Contains the raw geospatial data files downloaded from OpenStreetMap:
- `Tokyo.osm` (Minato/Chiyoda district)
- `SaoPaulo.osm` (Avenida Paulista district)
- `chicago.osm` (Chicago Loop / River North)

### 2. `Dataset/6G/Results/Data/<City>/<N>/`
Contains altitude-resolved SINR datasets. For each run with N user drops:
- `SINR_3D_<City>_<N>.mat`: MATLAB structure with `ueLocations` [N x 2], `heights_m` [1 x K], and `SINR_dB` [N x K].
- `SINR_3D_<City>_<N>.csv`: Flattened tabular format with columns `[Lat, Lon, Height_m, SINR_dB]` for machine learning and Python integration.
- `SINR_3D_<City>_<N>_volumeField.mat`: Precomputed continuous 3D interpolated volume on a 10 m horizontal and 2 m vertical grid.

### 3. `Dataset/6G/Results/Figures/<City>/<N>/`
Contains high-resolution plots (300 DPI `.png`) and editable MATLAB figures (`.fig`):
- `SINR3D_<City>_VolumeField.png`: 3D isosurface coverage shells over extruded buildings.
- `SINR3D_<City>_SlicePlanes.png`: Perpendicular cross-cutting planes through the urban center.
- `SINR3D_<City>_VolumeField_VertexAlpha.png`: Per-vertex alpha modulated by local gradient magnitude.
- `SINR3D_<City>_VolumeField_TransferFunction.png`: Direct 80-slice transfer-function volume rendering.

### 4. `Dataset/6G/Results/ViewerSessions/<City>/<N>/`
SiteViewer 3D globe recipes and ray-tracing animations:
- `siteviewer_recipe_*.mat`: Saved camera positions, transmitter configurations, and receiver coordinates.
- `raytrace_replay.mp4`: Rendered MP4 video of 3D multipath rays between base stations and mobile drones.

### 5. `Dataset/KBS/Cases/`
Standardized test cases used by the KBS benchmark:
- Each case MAT file defines `latGrid`, `lonGrid`, `heightGrid`, `obstacleMask`, `sinrPenaltyGrid`, and start/destination waypoints.

---

For a comprehensive explanation of audit and frozen records, see [docs/RESULTS_AND_AUDIT_CATALOG.md](../docs/RESULTS_AND_AUDIT_CATALOG.md).
