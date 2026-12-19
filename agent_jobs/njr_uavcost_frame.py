#!/usr/bin/env python3
"""Locate the FR3 B0 volume axes (lat/lon grid) for the case-frame mapping. v2."""
import os
import zipfile
import numpy as np

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
out = []


def dump_mat(tmp):
    try:
        import h5py
        with h5py.File(tmp, "r") as f:
            def show(name, obj):
                if isinstance(obj, h5py.Dataset):
                    out.append("  H5 %-30s %-18s %s" % (name, obj.shape, obj.dtype))
            f.visititems(show)
            for k in ("xVec", "yVec", "zRefined", "latVec", "lonVec"):
                if k in f:
                    a = np.array(f[k]).ravel()
                    out.append("%s n=%d first=%s last=%s" % (k, a.size, np.round(a[:2], 5).tolist(), np.round(a[-2:], 5).tolist()))
        return
    except Exception as exc:  # noqa: BLE001
        out.append("  h5py failed: %s" % str(exc)[:120])
    try:
        from scipy.io import loadmat
        m = loadmat(tmp, squeeze_me=True)
        for k, v in m.items():
            if k.startswith("__"):
                continue
            a = np.asarray(v)
            out.append("  MAT %-28s %-18s %s" % (k, a.shape, a.dtype))
            if a.size <= 300 and a.ndim <= 2 and k.lower() in ("xvec", "yvec", "zrefined", "latvec", "lonvec"):
                r = a.ravel()
                out.append("    first=%s last=%s" % (np.round(r[:2], 5).tolist(), np.round(r[-2:], 5).tolist()))
    except Exception as exc:  # noqa: BLE001
        out.append("  scipy loadmat failed: %s" % str(exc)[:120])


try:
    with zipfile.ZipFile(ZIP) as z:
        names = z.namelist()
        hits = [n for n in names if "SINR_3D" in n]
        out.append("members %d  SINR_3D %d" % (len(names), len(hits)))
        for n in hits[:10]:
            out.append("  %9d  %s" % (z.getinfo(n).file_size, n))
        cand = [n for n in hits if "Chicago" in n]
        n0 = (cand or hits or [None])[0]
        if n0:
            tmp = os.path.join(WORK, "out", "_frame_probe.mat")
            os.makedirs(os.path.dirname(tmp), exist_ok=True)
            with z.open(n0) as src, open(tmp, "wb") as dst:
                dst.write(src.read())
            out.append("read %s -> %d bytes, magic %s" % (n0, os.path.getsize(tmp), open(tmp, "rb").read(8)[:4]))
            dump_mat(tmp)
except Exception as exc:  # noqa: BLE001
    out.append("FATAL: %s" % str(exc)[:200])

print("\n".join(out[-40:]))
