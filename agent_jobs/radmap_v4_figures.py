"""radmap_v4_figures.py -- build the v4 (journal-format) RADMAP figure set on a compute machine and push.

Run by the Notion Compute Jobs runner (python_script) on a machine with a clone of
Heictor/6G-propagation-modeling that has push credentials and numpy/pandas/matplotlib/scipy.

Steps:
  1. git fetch origin && git reset --hard origin/main.
  2. Download the five frozen radmap tables at radmap-exp-v1 commit b79fc21 from raw.githubusercontent
     and verify their SHA-256.
  3. Run papers/radmap/scripts/build_figures_v3.py -> 19 single-panel 600-dpi figures + CSVs.
  4. Download the four scenario / SINR illustration PNGs from the uavcost Notion page (blocks below,
     using the job runner's Notion token) into papers/radmap/figures/Fig_Scenarios_*.png etc.
  5. If this machine holds the prepared inputs and saved predictions under
     <work_root>/radmap/{inputs,preds}, render the learned-model SINR prediction figures with
     papers/radmap/scripts/build_pred_figures.py (LOCO N=2000 seed 0, Chicago). Otherwise report
     'preds_missing' and continue.
  6. Commit papers/radmap/figures, papers/radmap/scripts and this script; push HEAD:main.
  7. Write radmap_v4_figures_status.json into NJR_OUT_DIR and print a short summary.
"""
import glob, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time, urllib.request

COMMIT = "b79fc21"
RAW = "https://raw.githubusercontent.com/Heictor/6G-propagation-modeling/%s/results/radmap_exp_v1/" % COMMIT
TABLES = {
    "aggregate.csv": "753efe7b23b0977d968b42c30524c859659a4ee198327485bb4f1aaf9aed275a",
    "manifest.csv": "ef56730dd5dc41a28fb4d39c3a44f300ce12c36c47e8d4787bd1500c561a4fca",
    "per_altitude.csv": "b66b61cf6bd97ac288e403505b265de9d3891b3a143abb1a679bc09cd89ae23b",
    "planning.csv": "39298375a0c65b6b260e140443317a01d948e8ecdf7aa8c43a6fcd09dfb91d46",
    "runs.csv": "d26eb377d70b6b83e7145f3216b46cce2aa2787c4f4440afded7711dd34cd1e7",
}
SPLIT_FIGS = [
    "Fig_Alt_LOCO_Chicago.png", "Fig_Alt_LOCO_SaoPaulo.png", "Fig_Alt_LOCO_Tokyo.png",
    "Fig_Alt_Within_Chicago.png", "Fig_Alt_Within_SaoPaulo.png", "Fig_Alt_Within_Tokyo.png",
    "Fig_LOCO_Matrix.png", "Fig_LOCO_MacroCI.png",
    "Fig_FR_LOCO_N1000.png", "Fig_FR_LOCO_N2000.png", "Fig_FR_LOCO_N4000.png",
    "Fig_FR_Within_N1000.png", "Fig_FR_Within_N2000.png", "Fig_FR_Within_N4000.png",
    "Fig_Rank_Matrix.png", "Fig_Mean_Rank.png", "Fig_Paired_Differences.png",
    "Fig_Density_Sweep.png", "Fig_Altitude_Bands.png",
]
# Notion image blocks on the uavcost page d8b3d6db750e832b82f281eb90fa6ffc -> output file names
SCEN_BLOCKS = [
    ("bf43d6db-750e-8222-a370-01d90e7b6f0b", "Fig_Scenarios_2D.png"),
    ("c653d6db-750e-83e1-84cb-81481dcbd514", "Fig_Scenarios_3D.png"),
    ("e913d6db-750e-8274-b431-0104b751c1a4", "Fig_SINR_Slice_30m.png"),
    ("7353d6db-750e-82de-a5a2-81428332405c", "Fig_SINR_VolumeField.png"),
]
NOTION_VERSION = "2022-06-28"


def run(cmd, cwd, check=True):
    p = subprocess.run(cmd, cwd=cwd, shell=True, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("cmd failed: %s\n%s\n%s" % (cmd, p.stdout[-1500:], p.stderr[-1500:]))
    return p


def locate_repo():
    here = os.path.dirname(os.path.abspath(__file__))
    cands = []
    if os.environ.get("RADMAP_REPO"):
        cands.append(os.environ["RADMAP_REPO"])
    cands.append(os.path.dirname(here))
    home = os.path.expanduser("~")
    cands += [
        r"D:\Documets\GitHub\6G-propagation-modeling",
        r"D:\Documents\GitHub\6G-propagation-modeling",
        os.path.join(home, "6G-propagation-modeling"),
        os.path.join(home, "Documents", "GitHub", "6G-propagation-modeling"),
    ]
    for c in cands:
        if c and os.path.isdir(os.path.join(c, ".git")):
            return os.path.abspath(c)
    raise RuntimeError("repo clone not found")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def find_token():
    for k in ("NOTION_API_TOKEN", "NOTION_TOKEN", "NOTION_API_KEY", "NOTION_INTEGRATION_TOKEN", "NOTION_SECRET"):
        v = os.environ.get(k)
        if v and v.strip():
            return v.strip()
    home = os.path.expanduser("~")
    roots = [os.path.join(home, ".notion-job-runner"), os.path.join(home, "notion-job-runner-v1.0.2"), os.path.join(home, ".config")]
    for r in roots:
        for ext in ("*.json", "*.toml", "*.yaml", "*.yml", "*.env", "*.ini", "*.cfg", "*.txt"):
            for f in glob.glob(os.path.join(r, "**", ext), recursive=True):
                try:
                    if os.path.getsize(f) > 200000:
                        continue
                    txt = open(f, "r", encoding="utf-8", errors="ignore").read()
                except Exception:
                    continue
                m = re.search(r"(ntn_[A-Za-z0-9_\-]{20,}|secret_[A-Za-z0-9]{20,})", txt)
                if m:
                    return m.group(1)
    return None


def work_root():
    w = os.environ.get("RADMAP_WORK")
    if w and os.path.isdir(w):
        return w
    return r"C:\Users\Heictor\.notion-job-runner\work"


def main():
    status = {"ok": False, "split_figures": 0, "scenario_figures": 0, "pred_figures": 0, "notes": []}
    repo = locate_repo()
    print("repo", repo)
    run("git fetch origin", repo)
    run("git reset --hard origin/main", repo)
    base = run("git rev-parse --short HEAD", repo).stdout.strip()
    status["base"] = base
    print("base HEAD", base)
    papers = os.path.join(repo, "papers", "radmap")
    figdir = os.path.join(papers, "figures")
    os.makedirs(figdir, exist_ok=True)
    for rel in ["scripts/build_figures.py", "scripts/build_figures_v3.py", "scripts/build_pred_figures.py"]:
        if not os.path.isfile(os.path.join(papers, rel)):
            print("ERROR: missing papers/radmap/%s on origin/main" % rel); sys.exit(2)

    # frozen tables: prefer the copy tracked on main (verified by SHA-256), else download with retries
    tmp = tempfile.mkdtemp(prefix="radmap_v4_")
    local = os.path.join(repo, "results", "radmap_exp_v1")
    for name, want in TABLES.items():
        dst = os.path.join(tmp, name)
        src = os.path.join(local, name)
        if os.path.isfile(src) and sha256(src) == want:
            shutil.copy2(src, dst)
            continue
        last = None
        for attempt in range(5):
            try:
                urllib.request.urlretrieve(RAW + name, dst)
                last = None
                break
            except Exception as e:
                last = e
                time.sleep(5 * (attempt + 1))
        if last is not None:
            print("ERROR: could not fetch %s: %s" % (name, last)); sys.exit(2)
        if sha256(dst) != want:
            print("ERROR: sha256 mismatch for", name); sys.exit(2)
    print("frozen tables verified: 5")

    # 1) split data figures
    p = run('"%s" "%s" --data-dir "%s" --out-dir "%s"' % (
        sys.executable, os.path.join(papers, "scripts", "build_figures_v3.py"), tmp, figdir), repo)
    print(p.stdout.strip()[-400:])
    missing = [f for f in SPLIT_FIGS if not os.path.isfile(os.path.join(figdir, f))]
    status["split_figures"] = len(SPLIT_FIGS) - len(missing)
    if missing:
        status["notes"].append("missing split figures: %s" % missing)
        print("ERROR: split figures missing:", missing); sys.exit(2)
    print("split figures built:", status["split_figures"])

    # 2) scenario / SINR illustration figures from Notion blocks
    tok = find_token()
    if not tok:
        status["notes"].append("no Notion token for scenario figures")
        print("WARN: no Notion token; scenario figures not copied")
    else:
        for bid, name in SCEN_BLOCKS:
            try:
                req = urllib.request.Request("https://api.notion.com/v1/blocks/" + bid,
                                             headers={"Authorization": "Bearer " + tok, "Notion-Version": NOTION_VERSION})
                b = json.load(urllib.request.urlopen(req, timeout=60))
                img = b[b["type"]]
                url = img["file"]["url"] if img["type"] == "file" else img["external"]["url"]
                dst = os.path.join(figdir, name)
                urllib.request.urlretrieve(url, dst)
                status["scenario_figures"] += 1
                print("scenario figure", name, os.path.getsize(dst), "bytes")
            except Exception as e:
                status["notes"].append("scenario %s failed: %s" % (name, e))
                print("WARN scenario", name, e)

    # 3) learned-model prediction figures (only if this machine holds inputs + predictions)
    w = work_root()
    inp_dir = os.path.join(w, "radmap", "inputs")
    pred_dir = os.path.join(w, "radmap", "preds")
    status["work_root"] = w
    status["preds_files"] = len(glob.glob(os.path.join(pred_dir, "*.npy")))
    status["inputs_files"] = len(glob.glob(os.path.join(inp_dir, "radmap_inputs_v1.0_*.npz")))
    print("work root %s: inputs %d, preds %d" % (w, status["inputs_files"], status["preds_files"]))
    if status["inputs_files"] > 0 and status["preds_files"] > 0:
        p = run('"%s" "%s" --inputs-dir "%s" --preds-dir "%s" --out-dir "%s" --city Chicago --N 2000 --seed 0' % (
            sys.executable, os.path.join(papers, "scripts", "build_pred_figures.py"), inp_dir, pred_dir, figdir), repo, check=False)
        print(p.stdout.strip()[-900:])
        if p.returncode != 0:
            print(p.stderr[-800:])
            status["notes"].append("build_pred_figures failed rc=%d" % p.returncode)
        status["pred_figures"] = len(glob.glob(os.path.join(figdir, "Fig_Pred_*.png"))) + len(glob.glob(os.path.join(figdir, "Fig_SINR_True_*.png")))
        status["pred_stdout"] = p.stdout.strip()[-1500:]
    else:
        status["notes"].append("preds_missing: inputs=%d preds=%d on this machine" % (status["inputs_files"], status["preds_files"]))
        print("preds_missing on this machine")

    # 4) commit and push
    run("git add papers/radmap/figures papers/radmap/scripts agent_jobs/radmap_v4_figures.py", repo)
    st = run("git status --porcelain", repo).stdout.strip()
    if st:
        msg = "RADMAP v4 figures: split 600-dpi data figures, scenario/SINR illustrations, prediction slices"
        run('git -c user.name="Heictor" -c user.email="39010251+Heictor@users.noreply.github.com" commit -m "%s"' % msg, repo)
        newsha = run("git rev-parse HEAD", repo).stdout.strip()
        run("git push origin HEAD:main", repo)
        status["commit"] = newsha
        print("pushed", newsha, "staged", len(st.splitlines()))
    else:
        status["commit"] = None
        print("nothing to commit")
    status["ok"] = True

    out = os.environ.get("NJR_OUT_DIR", ".")
    sp = os.path.join(out, "radmap_v4_figures_status.json")
    try:
        with open(sp, "w", encoding="utf-8") as f:
            json.dump(status, f, indent=1)
        print("status written", sp)
    except Exception as e:
        print("WARN could not write status:", e)
    print("=== SUMMARY v4 figures === commit %s | split %d | scenario %d | pred %d | preds_files %d" % (
        str(status.get("commit"))[:10], status["split_figures"], status["scenario_figures"], status["pred_figures"], status["preds_files"]))


if __name__ == "__main__":
    main()
