"""radmap_probe2.py — inspect sparse SINR drop files, KBS case HDF5 structure, OSM_Debug_Data."""
import os, glob, json
import numpy as np
from radmap_common import work_root, radmap_dir, out_dir, deposits_roots, load_mat

def h5_tree(path, maxdepth=3, maxitems=120):
    import h5py
    out = []
    with h5py.File(path, "r") as f:
        def rec(name, obj, depth):
            if len(out) >= maxitems:
                return
            if isinstance(obj, h5py.Group):
                attrs = {k: str(v)[:30] for k, v in obj.attrs.items() if k in ("MATLAB_class", "MATLAB_empty")}
                out.append("G %s %s keys=%s" % (name, attrs, list(obj.keys())[:12]))
                if depth < maxdepth:
                    for k in obj.keys():
                        if k.startswith("#"):
                            continue
                        rec(name + "/" + k, obj[k], depth + 1)
            else:
                try:
                    shp = obj.shape
                except Exception:
                    shp = None
                out.append("D %s shape=%s dtype=%s" % (name, shp, obj.dtype))
        for k in f.keys():
            if k.startswith("#"):
                continue
            rec(k, f[k], 0)
    return out

# 1. sparse SINR drop files
hits = []
for root in deposits_roots():
    for dp, dn, fn in os.walk(root):
        for f in fn:
            if f.startswith("SINR_3D_") and f.endswith(".mat") and "volumeField" not in f:
                hits.append(os.path.join(dp, f))
print("sparse SINR files:", len(hits))
for p in sorted(hits)[:24]:
    print("  ", p.replace(work_root(), "..."), os.path.getsize(p))
insp = None
for p in sorted(hits):
    if "Chicago_2000" in p:
        insp = p
        break
if insp is None and hits:
    insp = sorted(hits)[0]
if insp:
    print("inspect sparse:", insp)
    try:
        import scipy.io as sio
        S = sio.loadmat(insp, squeeze_me=True, struct_as_record=False)
        print("  scipy keys:", [k for k in S if not k.startswith("__")])
        for k in S:
            if not k.startswith("__"):
                a = np.asarray(S[k])
                print("   ", k, a.shape, a.dtype, (float(np.nanmin(a)), float(np.nanmax(a))) if a.dtype.kind in "fiu" and a.size else "")
    except Exception as e:
        print("  scipy fail:", repr(e)[:200])
        print("\n".join(h5_tree(insp, 2, 40)))

# 2. KBS case structure
cases = []
for root in deposits_roots():
    cases += glob.glob(os.path.join(root, "**", "Chicago_B0_Rooftop_05dB.mat"), recursive=True)
print("case candidates:", len(cases))
if cases:
    p = sorted(cases)[0]
    print("case:", p)
    print("\n".join(h5_tree(p, 4, 90)))
    try:
        import scipy.io as sio
        S = sio.loadmat(p, squeeze_me=True, struct_as_record=False)
        print("scipy keys:", [k for k in S if not k.startswith("__")])
    except Exception as e:
        print("scipy loadmat on case failed:", repr(e)[:200])

# 3. OSM_Debug_Data
for p in sorted(glob.glob(os.path.join(work_root(), "**", "OSM_Debug_Data.mat"), recursive=True))[:4]:
    print("OSM_Debug:", p.replace(work_root(), "..."))
    try:
        import scipy.io as sio
        S = sio.loadmat(p, squeeze_me=True, struct_as_record=False)
        print("  scipy keys:", [k for k in S if not k.startswith("__")])
        if "ROI" in S:
            r = S["ROI"]
            print("  ROI fields:", getattr(r, "_fieldnames", None))
            try:
                b = r.buildings
                print("  buildings class:", type(b).__name__, "fields:", getattr(b, "_fieldnames", None),
                      "shape:", getattr(b, "shape", None))
            except Exception as e:
                print("  buildings err:", repr(e)[:200])
    except Exception as e:
        print("  scipy fail:", repr(e)[:200])
        print("\n".join(h5_tree(p, 2, 30)))
print("=== radmap_probe2 done ===")
