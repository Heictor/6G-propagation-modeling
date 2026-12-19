#!/usr/bin/env python3
"""Read the Chicago 2000 volume field axes and the SINR_3D csv header."""
import os
import zipfile
import numpy as np

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
out = []


try:
    with zipfile.ZipFile(ZIP) as z:
        names = z.namelist()
        vol = [n for n in names if "Chicago_2000" in n and n.endswith("_volumeField.mat")]
        csv = [n for n in names if "Chicago_2000" in n and n.endswith("2000.csv")]
        out.append("vol=%s csv=%s" % (vol[:1], csv[:1]))
        if vol:
            tmp = os.path.join(WORK, "out", "_vol.mat")
            os.makedirs(os.path.dirname(tmp), exist_ok=True)
            with z.open(vol[0]) as src, open(tmp, "wb") as dst:
                dst.write(src.read())
            import h5py
            with h5py.File(tmp, "r") as f:
                def show(name, obj):
                    if isinstance(obj, h5py.Dataset):
                        out.append("  %-26s %-18s %s" % (name, obj.shape, obj.dtype))
                f.visititems(show)
                for k in f.keys():
                    try:
                        a = np.array(f[k])
                    except Exception:
                        continue
                    if a.dtype.kind in "fiu" and a.size <= 500:
                        r = a.ravel().astype(float)
                        out.append("  %s n=%d min=%.6f max=%.6f first=%s" % (k, r.size, r.min(), r.max(), np.round(r[:3], 6).tolist()))
        if csv:
            with z.open(csv[0]) as src:
                for i, line in enumerate(src):
                    if i > 2:
                        break
                    out.append("CSV %d: %s" % (i, line.decode("utf-8", "replace").strip()[:300]))
except Exception as exc:  # noqa: BLE001
    out.append("FATAL %s" % str(exc)[:200])

print("\n".join(out[-40:]))
