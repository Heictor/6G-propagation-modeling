# Dataset release v1.0.0

The scientific data produced by this repository is published separately from the code.
`Dataset/` is excluded from Git (see `.gitignore`); only this page and `Dataset/manifest.csv`
are tracked.

## Records

| Record | Title | Version | DOI |
| --- | --- | --- | --- |
| D1 | Three-City FR3 Volumetric Radio Fields and DynaSlicer-Power Benchmark Data | 1.0.0 | reserved on publication |
| D2 | Three-City Communication-Aware 3D UAV Routing Benchmark: Cases and Frozen Results | 1.0.0 | reserved on publication |
| S | Software release of this repository | 1.0.0 | Zenodo GitHub integration DOI, minted with the release |

Each dataset record carries its own version, independent of the software tag. Cite the
exact version DOI you used.

The dataset records are prepared as Zenodo drafts and are not published, so they have no
DOI yet. `Dataset/manifest.csv` and the per-record documentation identify every archive by
name, size and SHA-256, so the data stays citable by archive checksum in the meantime.

## What the data covers

Nine canonical radio scenarios: Tokyo, Sao Paulo (Avenida Paulista) and Chicago (Loop) at
1000, 2000 and 4000 UE drops, each resolved over 21 altitude layers
(`1.5, 5:5:100` m). That is 441,000 UE-height records, each with serving signal,
aggregate interference, SINR, line-of-sight flag and minimum ray path loss.

On top of those fields: the DynaSlicer-Power benchmarks (B1 power-only sweep, B2 DFT64 and
hybrid SVD/DFT beam control with complex channel caches) and 18 communication-aware 3D
routing cases with their frozen benchmark results.

## Restoring the data

Every archive stores paths relative to the repository root, so extraction restores the
canonical layout that `sixgRepositoryPath.m` and `kbsRepositoryPath.m` expect:

```bash
cd /path/to/6G-propagation-modeling
unzip FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip
unzip FR3_B1_PowerControl_v1.0.0.zip
unzip FR3_B2_BeamControl_v1.0.0.zip
unzip FR3_Audits_and_PaperFigures_v1.0.0.zip
unzip FR3_Figures_v1.0.0.zip
unzip KBS_Cases_v1.0.0.zip
unzip KBS_Stage2_Frozen_v10_1_2_v1.0.0.zip
unzip KBS_MultiAlgorithm_Benchmark_v1.0.0.zip
unzip KBS_Stage1_Exploration_v1.0.0.zip
unzip KBS_Fig06_Routes_v1.0.0.zip
unzip SWASTAR_Routing_Experiments_v1.0.0.zip
```

Then verify:

```bash
sha256sum -c SHA256SUMS.txt
```

The raw OpenStreetMap scenes are a separate optional package (ODbL). Extract
`OSM_Scenes_ODbL_v1.0.0.zip` into the repository root to restore
`Dataset/6G/OpenStreetMaps/` (note the exact folder name used by `sixgRepositoryPath('maps')`).

## Package list

| Archive | Record | Contents |
| --- | --- | --- |
| `FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip` | D1 | Canonical fields, enriched CSVs, interpolation caches, run statistics |
| `FR3_B1_PowerControl_v1.0.0.zip` | D1 | B1 power-only sweep and post-analysis |
| `FR3_B2_BeamControl_v1.0.0.zip` | D1 | DFT64 selection, hybrid fallback, channel caches |
| `FR3_Audits_and_PaperFigures_v1.0.0.zip` | D1 | Dataset audits and paper figure sets |
| `FR3_Figures_v1.0.0.zip` | D1 | Rendered figures, animations, editable `.fig` files |
| `KBS_Cases_v1.0.0.zip` | D2 | 18 prepared routing cases |
| `KBS_Stage2_Frozen_v10_1_2_v1.0.0.zip` | D2 | Definitive Stage-2 benchmark |
| `KBS_MultiAlgorithm_Benchmark_v1.0.0.zip` | D2 | Six-algorithm benchmark and 5 dB confirmation |
| `KBS_Stage1_Exploration_v1.0.0.zip` | D2 | Stage-1 / 1b / 1c exploration runs |
| `KBS_Fig06_Routes_v1.0.0.zip` | D2 | Representative routes and audit |
| `SWASTAR_Routing_Experiments_v1.0.0.zip` | D2 | B0/B2 paired SW-A* experiment, fleet replay, media |

Per-file checksums and restore paths are in `FILE_MANIFEST.csv` inside each record.

## Layout notes

- `SINR_3D_<City>_<N>.mat` stores `SINR_dB` as `N x 21` (UE-major), matching
  `runSINR3D.m` and `plotSINR3D_volume.m`. The flattened CSVs use the transposed
  row order `r = (height_layer-1)*N + ue_id`.
- `B2_ChannelCache_*.mat` stores `Hdesired` and `Rint_W` in the same height-major record
  order as the CSVs.
- Some manifest CSVs contain the historical absolute paths of the machine that produced
  them. They are preserved as recorded; treat those columns as provenance text.

## Licence

Data: CC BY 4.0, with ODbL attribution for the OpenStreetMap-derived geometry.
Code: MIT.
