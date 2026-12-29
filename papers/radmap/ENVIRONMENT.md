# Environment record — radmap benchmark (frozen campaign)

Captured from the run snapshot / manifest (`runs.csv`, `manifest.csv`) and the frozen package.
Nothing here is reconstructed after the fact.

| Item | Value | Status |
| --- | --- | --- |
| GPU | 1 x NVIDIA RTX 3060 Ti (8 GB), driver 621.47 | recorded |
| PyTorch | 2.7.1+cu118 (cu118 wheel index) | pinned |
| CUDA | 11.8 | pinned |
| numpy | 2.5.5 | pinned |
| scipy | 1.18.1 | pinned |
| h5py | 3.16.0 | pinned |
| matplotlib | 3.11.2 | pinned |
| pandas | 3.1.2 | pinned |
| Python interpreter version | not captured in the run snapshot | unavailable |
| cuDNN version | not captured in the run snapshot | unavailable |
| full `pip freeze` lockfile | not captured in the run snapshot | unavailable |

Figure scripts in this package were run with Python 3.13 and matplotlib 3.11.2 in the
figure-generation environment; that environment is not the training environment.

Code labels: `radmap_common.py`, `radmap_train.py` and the `radmap_prep_inputs.py` manifest
still carry TH-1 v1.0 strings; they are labels only and do not affect the frozen tables.
