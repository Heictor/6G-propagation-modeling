"""radmap_env_probe.py
Environment probe + PyTorch install attempt for the cross-city FR3 radio-map study.

1. Locate deposits roots, OSM scenes, sparse drops (Data_B0_Frozen) and KBS cases.
2. Report GPU / driver / disk / python stack.
3. Attempt pip install torch (cu121, cu118, cu124, cu126, cpu) with a time budget.
4. Verify import, CUDA, and a small 3D convolution smoke test.
Writes radmap_env_probe.json to NJR_OUT_DIR and prints a compact summary at the end.
"""
import os, sys, glob, json, time, shutil, platform, subprocess, importlib

T0 = time.time()
OUT = os.environ.get("NJR_OUT_DIR", ".")
WORK = os.path.dirname(os.path.dirname(OUT))
if not os.path.isdir(os.path.join(WORK, "out")):
    WORK = r"C:\Users\Heictor\.notion-job-runner\work"

def sh(cmd, timeout=120):
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except Exception as e:
        return -1, "", repr(e)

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
                try:
                    out[k] = f[k][()]
                except Exception:
                    pass
        return out

summ = {"python": sys.version.split()[0], "platform": platform.platform(),
        "out": OUT, "work": WORK, "deps": {}, "deposits_roots": [],
        "osm_files": [], "frozen_drops": [], "kbs_cases": [],
        "volume_dirs": [], "zips": [], "gpu": {}, "torch_install": {}}

print("=== radmap_env_probe ===")
print("python", summ["python"], summ["platform"])
for m in ["numpy", "scipy", "h5py", "torch", "sklearn", "matplotlib", "pandas"]:
    try:
        mod = importlib.import_module(m)
        summ["deps"][m] = getattr(mod, "__version__", "ok")
    except Exception:
        summ["deps"][m] = "MISSING"
print("deps:", json.dumps(summ["deps"]))

rc, out, err = sh("nvidia-smi --query-gpu=name,driver_version,memory.total,memory.used,utilization.gpu --format=csv,noheader")
print("nvidia-smi rc=%d: %s %s" % (rc, out.replace("\n", " | "), err[:200]))
summ["gpu"]["nvidia_smi"] = out
summ["gpu"]["driver"] = out.split(",")[1].strip() if rc == 0 and "," in out else ""
try:
    du = shutil.disk_usage("C:" if os.name == "nt" else "/")
    summ["disk_free_gb"] = round(du.free / 1e9, 1)
    print("disk free GB:", summ["disk_free_gb"])
except Exception as e:
    print("disk err", e)

# --- locate deposits ---
roots = []
for cand in glob.glob(os.path.join(WORK, "out", "*", "deposits")):
    if os.path.isdir(cand):
        roots.append(cand)
for cand in glob.glob(os.path.join(WORK, "**", "deposits"), recursive=True):
    if os.path.isdir(cand) and cand not in roots:
        roots.append(cand)
summ["deposits_roots"] = roots
print("deposits roots:", roots)
for r in roots:
    ents = sorted(os.listdir(r))
    print("  root", r, "top:", ents[:12])
    for dp, dn, fn in os.walk(r):
        rel = os.path.relpath(dp, r)
        if rel.count(os.sep) > 6:
            dn[:] = []
            continue
        for f in fn:
            fl = f.lower()
            fp = os.path.join(dp, f)
            if fl.endswith(".osm"):
                summ["osm_files"].append(fp)
            if fl.endswith(".zip"):
                summ["zips"].append([os.path.relpath(fp, r), os.path.getsize(fp)])
            if "data_b0_frozen" in rel.lower() and fl.endswith(".mat"):
                summ["frozen_drops"].append(fp)
            if os.path.basename(dp).lower() == "cases" and fl.endswith(".mat"):
                summ["kbs_cases"].append(fp)
        base = os.path.basename(dp)
        if base.lower() in ("data", "openstreetmaps") and "6g" in dp.lower():
            summ["volume_dirs"].append((os.path.relpath(dp, r), sorted(os.listdir(dp))[:12]))
# repo search
repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
for dp, dn, fn in os.walk(repo):
    if ".git" in dp.split(os.sep):
        continue
    for f in fn:
        if f.lower().endswith(".osm"):
            summ["osm_files"].append(os.path.join(dp, f))
print("OSM files found:", len(summ["osm_files"]), summ["osm_files"][:8])
print("frozen drops found:", len(summ["frozen_drops"]), [os.path.basename(x) for x in summ["frozen_drops"][:12]])
print("KBS cases found:", len(summ["kbs_cases"]), [os.path.basename(x) for x in summ["kbs_cases"][:6]])
print("zips found:", summ["zips"][:10])
print("volume dirs:", summ["volume_dirs"][:8])

# inspect one frozen drop file and one KBS case
if summ["frozen_drops"]:
    p = sorted(summ["frozen_drops"])[0]
    try:
        import numpy as np
        S = load_mat(p)
        keys = [k for k in S if not str(k).startswith("__")]
        info = {}
        for k in keys:
            try:
                a = np.asarray(S[k])
                info[k] = [list(a.shape), str(a.dtype)]
            except Exception as e:
                info[k] = repr(e)
        print("frozen sample", os.path.basename(p), "keys", info)
        summ["frozen_sample"] = {"file": p, "keys": info}
    except Exception as e:
        print("frozen sample err", repr(e))
if summ["kbs_cases"]:
    p = sorted([c for c in summ["kbs_cases"] if "B2" not in os.path.basename(c)])[0] if any("B2" not in os.path.basename(c) for c in summ["kbs_cases"]) else sorted(summ["kbs_cases"])[0]
    try:
        import numpy as np
        S = load_mat(p)
        keys = [k for k in S if not str(k).startswith("__")]
        info = {}
        for k in keys:
            try:
                a = np.asarray(S[k])
                info[k] = [list(a.shape), str(a.dtype)]
            except Exception:
                try:
                    info[k] = [str(type(S[k])), [f for f in dir(S[k]) if not f.startswith("_")][:15]]
                except Exception as e:
                    info[k] = repr(e)
        print("kbs sample", os.path.basename(p), "keys", json.dumps(info)[:1200])
        summ["kbs_sample"] = {"file": p, "keys": info}
    except Exception as e:
        print("kbs sample err", repr(e))

# --- torch install ---
ti = summ["torch_install"]
torch_ok = summ["deps"].get("torch", "MISSING") != "MISSING"
if not torch_ok:
    budget = 2100.0
    attempts = [("cu121", "https://download.pytorch.org/whl/cu121"),
                ("cu118", "https://download.pytorch.org/whl/cu118"),
                ("cu124", "https://download.pytorch.org/whl/cu124"),
                ("cu126", "https://download.pytorch.org/whl/cu126"),
                ("cpu", "https://download.pytorch.org/whl/cpu")]
    ti["attempts"] = []
    for name, url in attempts:
        left = budget - (time.time() - T0)
        if left < 120:
            ti["attempts"].append([name, "skipped_time_budget"])
            continue
        cmd = [sys.executable, "-m", "pip", "install", "--no-cache-dir", "torch", "--index-url", url]
        t1 = time.time()
        try:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=min(left, 900))
            tail = ((p.stdout or "") + "\n" + (p.stderr or "")).strip().splitlines()[-3:]
            rec = [name, p.returncode, round(time.time() - t1, 1), tail]
        except Exception as e:
            rec = [name, -1, round(time.time() - t1, 1), [repr(e)]]
        ti["attempts"].append(rec)
        print("pip attempt", rec[0], "rc", rec[1], "t", rec[2], "tail", str(rec[3])[:300])
        try:
            import torch  # noqa
            torch_ok = True
            ti["installed_from"] = name
            break
        except Exception:
            torch_ok = False

if torch_ok:
    try:
        import torch
        ti["version"] = torch.__version__
        ti["cuda_available"] = bool(torch.cuda.is_available())
        if ti["cuda_available"]:
            ti["device"] = torch.cuda.get_device_name(0)
            ti["cuda_version"] = torch.version.cuda
            ti["capability"] = torch.cuda.get_device_capability(0)
        dev = "cuda" if ti["cuda_available"] else "cpu"
        t1 = time.time()
        x = torch.randn(2, 1, 16, 16, 16, device=dev)
        conv = torch.nn.Conv3d(1, 8, 3, padding=1).to(dev)
        y = conv(x)
        loss = y.square().mean()
        loss.backward()
        if dev == "cuda":
            torch.cuda.synchronize()
        ti["smoke_ok"] = True
        ti["smoke_device"] = dev
        ti["smoke_time_s"] = round(time.time() - t1, 3)
        try:
            xb = torch.randn(2, 32, 32, 64, 64, device=dev)
            cb = torch.nn.Conv3d(32, 64, 3, padding=1).to(dev)
            t1 = time.time()
            for _ in range(3):
                yb = cb(xb)
                yb.square().mean().backward()
            if dev == "cuda":
                torch.cuda.synchronize()
            ti["bench_conv3d_s_per_step"] = round((time.time() - t1) / 3, 3)
        except Exception as e:
            ti["bench_err"] = repr(e)[:200]
    except Exception as e:
        ti["verify_error"] = repr(e)[:300]
        torch_ok = False
ti["torch_ok"] = torch_ok

with open(os.path.join(OUT, "radmap_env_probe.json"), "w") as f:
    json.dump(summ, f, indent=1)

print("\n=== SUMMARY ===")
print("deps:", json.dumps(summ["deps"]))
print("gpu:", summ["gpu"].get("nvidia_smi", "")[:160], "driver", summ["gpu"].get("driver"))
print("deposits roots:", len(roots))
print("OSM files:", len(summ["osm_files"]), [os.path.basename(x) for x in summ["osm_files"][:10]])
print("frozen drops:", len(summ["frozen_drops"]))
print("kbs cases:", len(summ["kbs_cases"]))
print("torch_ok:", torch_ok, "from:", ti.get("installed_from"), "version:", ti.get("version"), "cuda:", ti.get("cuda_available"), "device:", ti.get("device"))
print("smoke:", ti.get("smoke_ok"), ti.get("smoke_device"), ti.get("smoke_time_s"), "bench_s/step:", ti.get("bench_conv3d_s_per_step"))
print("elapsed_s:", round(time.time() - T0, 1))
