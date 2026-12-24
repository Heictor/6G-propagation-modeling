"""njr_radmap_inventory.py
Inventory of the deposited 3D FR3 radio volumes for the cross-city radio-map
learning study (Learning 3D FR3 radio maps that transfer between cities).

Read-only with respect to the deposits. Reports:
  - every *volumeField.mat under Dataset/6G/Results (city, N, dims, axis ranges,
    finite fraction, min/max/mean of volField)
  - OSM scene files and KBS case files
  - Python stack available on the workstation (numpy/scipy/h5py/torch/sklearn/matplotlib)
  - CPU/GPU visibility

Writes a JSON summary into NJR_OUT_DIR and prints a compact text table.
"""
import os, sys, json, glob, importlib, platform

def find_deposits():
    out_dir = os.environ.get("NJR_OUT_DIR", "")
    if not out_dir:
        return None
    work = os.path.dirname(os.path.dirname(out_dir))
    for cand in glob.glob(os.path.join(work, "out", "**", "deposits"), recursive=True):
        if os.path.isdir(os.path.join(cand, "Dataset", "KBS", "Cases")):
            return cand
    return None

def load_mat(path):
    try:
        import scipy.io as sio
        return sio.loadmat(path, squeeze_me=True, struct_as_record=False)
    except Exception:
        import h5py
        out = {}
        with h5py.File(path, "r") as f:
            for k in f.keys():
                if k.startswith("#"):
                    continue
                out[k] = f[k][()]
        return out

def main():
    print("=== njr_radmap_inventory ===")
    print("python", sys.version.split()[0], platform.platform())
    mods = ["numpy", "scipy", "h5py", "torch", "sklearn", "matplotlib", "pandas"]
    deps = {}
    for m in mods:
        try:
            mod = importlib.import_module(m)
            deps[m] = getattr(mod, "__version__", "ok")
        except Exception as e:
            deps[m] = "MISSING"
    print("deps:", json.dumps(deps))
    try:
        import torch
        print("torch cuda available:", torch.cuda.is_available(),
              "device:", torch.cuda.get_device_name(0) if torch.cuda.is_available() else "none")
    except Exception:
        pass

    root = find_deposits()
    print("deposits root:", root)
    summary = {"deps": deps, "root": root, "volumes": [], "cases": [], "osm": []}
    if not root:
        print("FAIL: no deposits root")
        return

    vol_files = sorted(glob.glob(os.path.join(root, "Dataset", "6G", "Results", "**", "*volumeField.mat"), recursive=True))
    print("volume files:", len(vol_files))
    for p in vol_files:
        rec = {"path": os.path.relpath(p, root), "size": os.path.getsize(p)}
        try:
            S = load_mat(p)
            keys = [k for k in S.keys() if not k.startswith("__")]
            rec["keys"] = keys
            if "volField" in S:
                import numpy as np
                v = np.asarray(S["volField"], dtype=float)
                rec["shape"] = list(v.shape)
                fin = np.isfinite(v)
                rec["finite_frac"] = float(fin.mean())
                if fin.any():
                    rec["min"] = float(np.nanmin(v[fin]))
                    rec["max"] = float(np.nanmax(v[fin]))
                    rec["mean"] = float(np.nanmean(v[fin]))
            for ax in ("xVec", "yVec", "zRefined"):
                if ax in S:
                    import numpy as np
                    a = np.asarray(S[ax], dtype=float).ravel()
                    rec[ax] = [len(a), float(a[0]), float(a[-1])]
        except Exception as e:
            rec["error"] = str(e)
        summary["volumes"].append(rec)
        print(" ", rec["path"], rec.get("shape"), "finite", round(rec.get("finite_frac", -1), 3),
              "range", round(rec.get("min", float("nan")), 2), round(rec.get("max", float("nan")), 2),
              "x", rec.get("xVec"), "y", rec.get("yVec"), "z", rec.get("zRefined"))

    cases = sorted(glob.glob(os.path.join(root, "Dataset", "KBS", "Cases", "*.mat")))
    print("kbs case files:", len(cases))
    summary["cases"] = [os.path.basename(c) for c in cases]

    osm = sorted(glob.glob(os.path.join(root, "Dataset", "6G", "OpenStreetMaps", "*")))
    summary["osm"] = [(os.path.basename(o), os.path.getsize(o)) for o in osm]
    print("osm files:", summary["osm"])

    out = os.environ.get("NJR_OUT_DIR", ".")
    with open(os.path.join(out, "radmap_inventory.json"), "w") as f:
        json.dump(summary, f, indent=1)
    print("wrote radmap_inventory.json")

if __name__ == "__main__":
    main()
