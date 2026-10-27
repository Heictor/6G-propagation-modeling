# 6G Propagation Modeling

**Urban radio digital twins, adaptive radio management, and communication-aware 3D UAV routing in MATLAB.**

This repository connects OpenStreetMap-based urban geometry with FR3 propagation modeling, altitude-resolved SINR fields, power/beam analysis, and UAV route evaluation. It includes the DynaSlicer-Power studies and the KBS routing benchmark for **Tokyo, São Paulo, and Chicago**.

## Capabilities

- **Urban digital twins:** load OSM building geometry and prepare geographic regions of interest.
- **Radio-field generation:** simulate serving/interfering links and export SINR across multiple receiver heights.
- **Power and beam management:** evaluate power-only actions, practical beam codebooks, and SVD–DFT fallback policies.
- **3D UAV routing:** plan and compare paths using obstacle and communication-quality fields.
- **Evaluation and visualization:** export numerical datasets, coverage summaries, urban maps, route comparisons, and along-route SINR profiles.

## Example outputs

These are saved project outputs, not newly generated results or a single combined experiment. See the [figure sources](docs/images/README.md) for their original filenames and provenance.

### Altitude-resolved urban SINR

![Chicago SINR map at a receiver height of 100 metres](docs/images/chicago-sinr-100m.png)

*Chicago at 100 m receiver height: sampled SINR, building footprints, the serving station, and interfering stations. Basemap © OpenStreetMap contributors. This is one altitude slice, not a continuous measured coverage map.*

### Three-city urban scenarios

![Plan-view building footprints in Chicago, Sao Paulo, and Tokyo](docs/images/urban-scenarios-2d.png)

*Plan-view scenario geometry used by the routing benchmark. The panels have different spatial extents.*

![Three-dimensional urban building geometry in Chicago, Sao Paulo, and Tokyo](docs/images/urban-scenarios-3d.png)

*Three-dimensional building geometry over the corresponding plan-view surfaces.*

### Communication-aware routes and signal profiles

![Representative three-dimensional routes and along-route SINR profiles](docs/images/representative-routes.png)

*Saved representative routes from the KBS figure archive, with along-route SINR and service-threshold profiles. These selected examples illustrate the output format; they do not establish aggregate performance or validate every current revision.*

## Requirements

- MATLAB and the products required by the selected workflow.
- The 6G Exploration Library for workflows using `pre6G` APIs.
- Matching map inputs, radio-field datasets, and/or prepared routing cases.
- Sufficient RAM and CPU capacity for the selected campaign; ray tracing and channel-cache generation can be expensive.

Depending on the workflow, relevant products include **Mapping Toolbox, Antenna Toolbox, Communications Toolbox, Phased Array System Toolbox, 5G Toolbox, and Parallel Computing Toolbox**. This is a workflow-dependent list, not a certified minimum dependency matrix. MATLAB and add-ons must be installed and licensed separately.

The reviewed example/helper comparison used **R2025b**. A minimum supported release for the entire combined application has not yet been established.

## Quick start

### 1. Obtain the code and matching assets

Clone or download this repository. Bulk scientific data is kept outside source tracking under `Dataset/`; a source-only checkout does **not** include all inputs needed for simulations.

| Asset | Local directory |
| --- | --- |
| OSM city inputs | `Dataset/6G/OpenStreetMaps/` |
| Volumetric fields, B0/B1/B2 results, and channel caches | `Dataset/6G/Results/` |
| Prepared KBS routing cases | `Dataset/KBS/Cases/` |
| KBS campaign results | `Dataset/KBS/Results/` |
| KBS figure outputs | `Dataset/KBS/figures/` |

Obtain the dataset version corresponding to the intended study from the maintainer; no public dataset download is specified here. See [Dataset/README.md](Dataset/README.md) for the local data layout. Do not substitute older, similarly named caches without checking scenario configuration and record alignment.

### 2. Select a workflow in MATLAB

Open a **fresh MATLAB session**, change to the repository root, and select the 6G source path:

```matlab
P6 = start_6g;
check_6g_layout;
```

Or select the KBS benchmark:

```matlab
PK = start_kbs;
check_kbs_layout;
```

These startup/layout checks do not launch a simulation or establish numerical correctness. Avoid `addpath(genpath(pwd))`: it can include historical implementations and cause name shadowing.

### 3. Run the relevant stage

Review the selected entry point's parameters, required assets, and output destination before running it. The entries below launch computations or write outputs; they are not installation checks.

| Workflow | Entry points | Typical outputs |
| --- | --- | --- |
| Urban propagation | `SINR6G.m`, `SINR6GOptimized.m` | Geographic SINR maps and link analysis |
| Volumetric SINR | `SINR6G_Volumetric3D_driver.m`, `runSINR3D.m` | Height-indexed MAT/CSV fields and visualizations |
| B2 channel inputs | `generate_B2_channel_caches.m` | Desired-channel caches and optional interference covariance |
| Beam selection and fallback | `run_build_B2.m`, `run_B2_hybrid_fallback.m` | Selected beams/modes and feasibility summaries |
| Dataset audit | `run_dataset_audit.m` | Structural validation tables and summary figures |
| CPEEE routing | `run_CPEEE_SWASTAR_experiment.m`, `run_CPEEE_SWASTAR_B2_strengthened.m` | Route comparisons and communication metrics |
| KBS routing benchmark | `run_KBS_stage2.m`, `run_KBS_stage2_full.m` | Per-run results, checkpoints, and summaries |
| KBS result validation | `validate_KBS_stage2.m` | Validation of existing benchmark outputs |

For KBS, inspect `kbsStage2Config.m` before selecting a campaign mode. The runner's `preflight` mode still executes a reduced experiment and writes results—it is **not** a metadata-only check.

## Modeling and result interpretation

The canonical FR3 study configuration uses a **14 GHz** carrier, a **4 × 4** serving-gNB array, **2 × 2** receiver arrays, **40 dBm** serving power, and **43 dBm** interfering-station power. The volumetric campaign uses 21 receiver heights: `1.5` m and `5:5:100` m. Individual scripts and archived studies may use different configurations; the selected configuration and saved metadata are authoritative.

The radio-control studies distinguish:

- **B0:** fixed-power reference with per-record SVD precoding/combining.
- **B1:** serving-power adaptation with fixed propagation, beams, and aggregate interference. Reported savings concern radiated power, not total gNB electrical energy.
- **B2 DFT:** fixed-power selection from practical transmit/receive beam codebooks. Codebook restriction can reduce desired-link gain relative to SVD.
- **B2 hybrid:** retain the SVD reference unless the evaluated DFT action improves SINR. Offline baseline-preserving selection is not, by itself, proof of an online controller's robustness or latency.

Array-aware interference data is required to substantiate receive-beam interference-suppression claims. Scalar SINR values alone are insufficient to evaluate arbitrary beam changes.

In the routing code, **SW-A\*** means *Signal-Weighted A\**. It is distinct from **LCB-A\***, the length-constrained bottleneck formulation. Use the method and study version identified by the selected runner rather than assuming every historical script implements the same method.

## Project-specific OSM region handling

`src/6g/RegionOfInterest.m` is a **project-modified adaptation** of the helper supplied with MathWorks' [Analyze SINR in 6G FR3 Network Using Digital Twin](https://www.mathworks.com/help/5g/ug/analyze-sinr-in-6g-fr3-network-using-digital-twin.html) example—not an unmodified copy and not a new implementation of a MATLAB built-in.

The project adaptation:

1. reads the OSM `multipolygons` layer instead of `buildingparts`;
2. removes rows with missing or empty `building` tags when that variable exists, reducing non-building polygons entering the building set;
3. exposes the `buildings` property for downstream material/geometry processing.

The tag check is not a complete OSM semantic classifier. These input changes can affect UE placement, obstacle geometry, and downstream results. The original MathWorks copyright notice is retained. See [adaptation notes](docs/6g/RegionOfInterest_PROVENANCE.md) and [third-party notices](THIRD_PARTY_NOTICES.md).

`start_6g` checks that each active source name resolves to the repository implementation. To verify the selected ROI class in your session:

```matlab
P6 = start_6g;
which RegionOfInterest -all
assert(strcmpi(which('RegionOfInterest'), ...
    fullfile(P6.codeRoot, 'RegionOfInterest.m')));
```

## Repository structure

```text
src/6g/          Propagation, radio management, and CPEEE routing
src/kbs/         KBS routing benchmark and configuration
Dataset/         External/local scientific inputs and generated outputs
legacy/          Historical implementations; not on startup paths
docs/            Workflow notes and curated documentation images
Resources/       Supporting resources
start_6g.m       Select active 6G paths
start_kbs.m      Select active KBS paths
```

## Reproducibility and contributions

Keep code/configuration versions associated with their dataset and result versions. Preserve frozen studies and write new experiments to distinct destinations. Startup checks do not replace dataset validation, baseline reproduction, or scientific evaluation.

For bug reports, include the MATLAB release, installed products relevant to the failing workflow, selected entry point, configuration, and error message. For changes affecting scientific behavior, describe the affected assumptions and provide a reproducible comparison. Keep bulk datasets and generated campaigns out of ordinary source commits; the small figures in `docs/images/` are intentional documentation assets.

## License and acknowledgments

Project-authored code is provided under the existing [MIT license](LICENSE). Independently licensed dependencies, adapted third-party source, map data, and other external materials retain their applicable terms; the root MIT license does not relicense them.

The ROI adaptation credits the MathWorks example above. OpenStreetMap-derived geometry and basemap imagery credit [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for attribution and the status of the reviewed source terms.
