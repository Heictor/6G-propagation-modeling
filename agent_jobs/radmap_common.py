"""Shared utilities for the cross-city 3D FR3 radio-map experiment (EXP).

Contract: TH-1 v1.0, manuscript 6fb3d6db750e83ee9b0a81a4446ddc08.
All paths resolve from NJR_OUT_DIR on the workstation (notion-job-runner).
"""
import os, sys, glob, json, hashlib, math, time
import numpy as np

CITIES = {
    "Chicago":  {"lat": (41.8781, 41.8845),       "lon": (-87.6354, -87.6279)},
    "SaoPaulo": {"lat": (-23.569061, -23.560555), "lon": (-46.657155, -46.647595)},
    "Tokyo":    {"lat": (35.68280, 35.69460),     "lon": (139.72856, 139.75384)},
}
CITY_ORDER = ["Chicago", "SaoPaulo", "Tokyo"]
PRIMARY_COMBOS = [("Chicago", 1000), ("Chicago", 2000),
                  ("SaoPaulo", 1000), ("SaoPaulo", 2000), ("SaoPaulo", 4000),
                  ("Tokyo", 1000), ("Tokyo", 2000), ("Tokyo", 4000)]

FC = 14e9
C0 = 299792458.0
PTX_DBM = 40.0
PTX_INTF_DBM = 43.0
NOC_DBM_HZ = -145.0
NRB = 52
SCS_KHZ = 15.0   # verified: pre6GCarrierConfig(NSizeGrid=52).SubcarrierSpacing = 15 kHz (MATLAB check job); N0 = -75.2872 dBm
N0_DBM = NOC_DBM_HZ + 10.0 * math.log10(NRB * 12.0 * SCS_KHZ * 1e3)
GNB_HEIGHT = 30.0
M_PER_DEG = 111320.0   # matches deposited xVec/yVec and prepareSWASTARCityCache.m
EPS = 1e-6
THRESHOLDS = [5.0, 8.0, 10.0]
INTF_TEMPLATE = np.array([[41.884085, -87.637310], [41.885208, -87.625557],
                          [41.877766, -87.635363], [41.877684, -87.625858]])
MODELS_LEARNED = ["unet3d", "nf", "pifno", "cnnt", "tlpinn"]
MODELS_ALL = ["unet3d", "nf", "pifno", "cnnt", "tlpinn", "unet2d"]


def work_root():
    out = os.environ.get("NJR_OUT_DIR", "")
    if out:
        w = os.path.dirname(os.path.dirname(out))
        if os.path.isdir(os.path.join(w, "out")):
            return w
    return r"C:\Users\Heictor\.notion-job-runner\work"


def radmap_dir(*parts):
    d = os.path.join(work_root(), "radmap", *parts)
    os.makedirs(d, exist_ok=True)
    return d


def out_dir():
    return os.environ.get("NJR_OUT_DIR", ".")


def deposits_roots():
    w = work_root()
    roots = []
    for cand in glob.glob(os.path.join(w, "out", "*", "deposits")):
        if os.path.isdir(cand):
            roots.append(cand)
    for cand in glob.glob(os.path.join(w, "**", "deposits"), recursive=True):
        if os.path.isdir(cand) and cand not in roots:
            roots.append(cand)
    return roots


def find_files(patterns):
    hits = []
    for root in deposits_roots() + [work_root()]:
        for pat in patterns:
            hits += glob.glob(os.path.join(root, pat), recursive=True)
    return sorted(set(hits))


def volume_path(city, N):
    pats = ["**/SINR_3D_%s_%d_volumeField.mat" % (city, N)]
    hits = find_files(pats)
    # prefer Data/<City>/<N>
    pref = [h for h in hits if ("Data" + os.sep + city) in h or ("Data/" + city) in h]
    return (pref or hits or [None])[0]


def frozen_path(city, N):
    pats = ["**/Data_B0_Frozen/SINR_3D_%s_%d.mat" % (city, N),
            "**/SINR_3D_%s_%d.mat" % (city, N)]
    hits = find_files(pats)
    pref = [h for h in hits if "Data_B0_Frozen" in h]
    return (pref or hits or [None])[0]


def kbs_case_paths():
    return find_files(["**/KBS/Cases/*.mat"])


def sha256_file(p, max_bytes=None):
    if not p or not os.path.isfile(p):
        return None
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_mat(path):
    """Load a MATLAB .mat file (v7/v6 via scipy; v7.3 HDF5 via h5py with axis reversal)."""
    try:
        import scipy.io as sio
        S = sio.loadmat(path, squeeze_me=True, struct_as_record=False)
        keys = [k for k in S if not str(k).startswith("__")]
        if keys:
            return S
    except Exception:
        pass
    import h5py

    def conv(obj):
        if isinstance(obj, h5py.Group):
            d = {}
            for k in obj.keys():
                if k.startswith("#"):
                    continue
                try:
                    d[k] = conv(obj[k])
                except Exception:
                    pass
            return d
        arr = obj[()]
        cls = obj.attrs.get("MATLAB_class", b"")
        cls = cls.decode() if isinstance(cls, bytes) else str(cls)
        if cls == "char":
            try:
                a = np.asarray(arr)
                if a.dtype.kind in "ui":
                    return "".join(chr(int(c)) for c in a.ravel() if int(c) > 0)
                return str(arr)
            except Exception:
                return arr
        if cls == "logical":
            arr = np.asarray(arr).astype(bool)
        if isinstance(arr, np.ndarray):
            if arr.dtype.kind in "buif" and arr.ndim >= 2:
                arr = np.transpose(arr)
            elif arr.ndim == 1 and cls in ("double", "single", "int8", "uint8", "int16", "uint16",
                                           "int32", "uint32", "int64", "uint64"):
                arr = arr.reshape(-1)
        return arr

    out = {}
    with h5py.File(path, "r") as f:
        for k in f.keys():
            if k.startswith("#"):
                continue
            try:
                out[k] = conv(f[k])
            except Exception:
                pass
    return out


def struct_to_dict(s):
    """Convert scipy loadmat struct_as_record=False struct or nested dict to plain dict."""
    if isinstance(s, dict):
        return {k: struct_to_dict(v) for k, v in s.items()}
    if hasattr(s, "_fieldnames"):
        return {f: struct_to_dict(getattr(s, f)) for f in s._fieldnames}
    if isinstance(s, np.ndarray) and s.dtype == object and s.size == 1:
        return struct_to_dict(s.ravel()[0])
    return s


def city_center(city):
    c = CITIES[city]
    return 0.5 * (c["lat"][0] + c["lat"][1]), 0.5 * (c["lon"][0] + c["lon"][1])


def latlon_to_xy(city, lat, lon):
    lat0, lon0 = city_center(city)
    x = (np.asarray(lon, dtype=float) - lon0) * M_PER_DEG * math.cos(math.radians(lat0))
    y = (np.asarray(lat, dtype=float) - lat0) * M_PER_DEG
    return x, y


def xy_to_latlon(city, x, y):
    lat0, lon0 = city_center(city)
    lat = lat0 + np.asarray(y, dtype=float) / M_PER_DEG
    lon = lon0 + np.asarray(x, dtype=float) / (M_PER_DEG * math.cos(math.radians(lat0)))
    return lat, lon


def gnb_local(city):
    """Serving gNB at local origin (0,0,30) and the four interfering gNBs (SINR6G.m rule)."""
    c = CITIES[city]
    latROILim, lonROILim = c["lat"], c["lon"]
    orig_center = INTF_TEMPLATE.mean(axis=0)
    orig_h = INTF_TEMPLATE[:, 0].max() - INTF_TEMPLATE[:, 0].min()
    orig_w = INTF_TEMPLATE[:, 1].max() - INTF_TEMPLATE[:, 1].min()
    roi_c = np.array([0.5 * (latROILim[0] + latROILim[1]), 0.5 * (lonROILim[0] + lonROILim[1])])
    roi_h = abs(latROILim[1] - latROILim[0])
    roi_w = abs(lonROILim[1] - lonROILim[0])
    final_scale = min(roi_h / orig_h, roi_w / orig_w) * 0.9
    latlon = (INTF_TEMPLATE - orig_center) * final_scale + roi_c
    x, y = latlon_to_xy(city, latlon[:, 0], latlon[:, 1])
    return {"serving": [0.0, 0.0, GNB_HEIGHT],
            "interferers": [[float(x[i]), float(y[i]), GNB_HEIGHT] for i in range(4)],
            "interferer_latlon": latlon.tolist()}


def strip_bounds(ny, nx):
    """5 contiguous strips along the longer horizontal axis, equal cell count, last takes remainder."""
    if ny >= nx:
        axis, n = "y", ny
    else:
        axis, n = "x", nx
    base = n // 5
    edges = [0, base, 2 * base, 3 * base, 4 * base, n]
    return axis, edges


def fold_strip_mask(ny, nx, fold):
    """Boolean [ny,nx] mask of the held-out strip for fold k (0..4)."""
    axis, e = strip_bounds(ny, nx)
    m = np.zeros((ny, nx), dtype=bool)
    if axis == "y":
        m[e[fold]:e[fold + 1], :] = True
    else:
        m[:, e[fold]:e[fold + 1]] = True
    return m


def run_plan():
    """Frozen execution plan, ordered per Advisor: N=2000 headline first, then sweep, then replications."""
    plan = []
    # 1. LOCO N=2000 seed 0 (headline cross-city)
    for city in CITY_ORDER:
        for m in MODELS_ALL:
            plan.append(dict(model=m, protocol="loco", city=city, N=2000, fold=-1, seed=0))
    # 2. Within-city N=2000 seed 0
    for city in CITY_ORDER:
        for fold in range(5):
            for m in MODELS_ALL:
                plan.append(dict(model=m, protocol="within", city=city, N=2000, fold=fold, seed=0))
    # 3. LOCO N=1000 and N=4000 seed 0 (Chicago N=4000 target volume missing per TH-1 -> excluded, never synthesised)
    for N in (1000, 4000):
        for city in CITY_ORDER:
            if N == 4000 and city == "Chicago":
                continue
            for m in MODELS_ALL:
                plan.append(dict(model=m, protocol="loco", city=city, N=N, fold=-1, seed=0))
    # 4. Within-city N=1000 and N=4000 seed 0 (Chicago N=4000 missing)
    for N in (1000, 4000):
        for (city, Nc) in PRIMARY_COMBOS:
            if Nc != N:
                continue
            for fold in range(5):
                for m in MODELS_ALL:
                    plan.append(dict(model=m, protocol="within", city=city, N=N, fold=fold, seed=0))
    # 5. Replication seeds 1,2 for headline LOCO N=2000 (five learned models)
    for seed in (1, 2):
        for city in CITY_ORDER:
            for m in MODELS_LEARNED:
                plan.append(dict(model=m, protocol="loco", city=city, N=2000, fold=-1, seed=seed))
    for p in plan:
        p["run_id"] = run_id(p["model"], p["protocol"], p["city"], p["N"], p["fold"], p["seed"])
        p["n_source"] = loco_n_source(p) if p["protocol"] == "loco" else None
    return plan


def run_id(model, protocol, city, N, fold, seed):
    return "%s__%s__%s__N%d__f%d__s%d" % (model, protocol, city, N, fold, seed)


def loco_n_source(spec):
    if spec["protocol"] != "loco":
        return None
    if spec["N"] == 4000:
        # Chicago volume missing: SP and Tokyo targets have 1 source (the other)
        return 1
    return 2


def loco_sources(city, N):
    out = []
    for c in CITY_ORDER:
        if c == city:
            continue
        if N == 4000 and c == "Chicago":
            continue
        if volume_path(c, N) is None:
            continue
        out.append(c)
    return out


def results_path(run):
    d = radmap_dir("runs", run)
    return os.path.join(d, "result.json")


def pred_path(key):
    return os.path.join(radmap_dir("preds"), key + ".npy")


def save_json(obj, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=1, default=lambda o: float(o) if isinstance(o, (np.floating,)) else str(o))
    os.replace(tmp, path)


def load_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default
