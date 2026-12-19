#!/usr/bin/env python3
"""Read the Chicago 2000 volume field axes (v7 mat) and the SINR_3D csv header."""
import os
import zipfile
import numpy as np

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
ZIP = os.path.join(WORK, r"downloads\FR3_B0_Canonical_Volumetric_SINR_v1.0.0.zip")
out = []

try:
    with zipfile.ZipFile(ZIP) as z:
        names = z.namelist()
        vol = [n for n in names if "Chicago_2000" in n and n.endswith("_volumeField.mat")][0]
        csv = [n for n in names if "Chicago_2000" in n and n.endswith("2000.csv")][0]
        tmp = os.path.join(WORK, "out", "_vol.mat")
        os.makedirs(os.path.dirname(tmp), exist_ok=True)
        with z.open(vol) as src, open(tmp, "wb") as dst:
            dst.write(src.read())
        out.append("vol bytes %d magic %s" % (os.path.getsize(tmp), open(tmp, "rb").read(8)))
        try:
            from scipy.io import loadmat
            m = loadmat(tmp, squeeze_me=True)
            for k, v in m.items():
                if k.startswith("__"):
                    continue
                a = np.asarray(v)
                out.append("  %-24s %-18s %s" % (k, a.shape, a.dtype))
                if a.dtype.kind in "fiu" and a.size <= 400:
                    r = a.ravel().astype(float)
                    out.append("      min=%.6f max=%.6f first=%s last=%s" % (r.min(), r.max(), np.round(r[:2], 6).tolist(), np.round(r[-2:], 6).tolist()))
        except Exception as exc:  # noqa: BLE001
            out.append("loadmat failed %s" % str(exc)[:150])
        with z.open(csv) as src:
            for i, line in enumerate(src):
                if i > 2:
                    break
                out.append("CSV%d %s" % (i, line.decode("utf-8", "replace").strip()[:280]))
except Exception as exc:  # noqa: BLE001
    out.append("FATAL %s" % str(exc)[:200])

print("\n".join(out[-40:]))
