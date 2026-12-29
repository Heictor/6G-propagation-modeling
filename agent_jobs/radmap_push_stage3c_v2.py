"""radmap_push_stage3c_v2.py — commit the Stage 3c manuscript package to main and patch TH-1 strings.

Self-contained: needs no Notion access. Run by the Notion Compute Jobs runner on any machine
that has a clone of Heictor/6G-propagation-modeling (with push credentials) and
numpy/pandas/matplotlib.

Steps:
  1. Locate the repo clone (the directory containing this script's agent_jobs/ parent).
  2. git fetch origin && git reset --hard origin/main.
  3. Download the five frozen tables at radmap-exp-v1 commit b79fc21 from raw.githubusercontent
     into a temp dir and verify their SHA-256 against papers/radmap/data/HASHES.md.
  4. Run papers/radmap/scripts/build_figures.py --data-dir <tmp> --out-dir papers/radmap/figures.
  5. Patch TH-1 v1.0 -> v1.1 strings in agent_jobs/radmap_common.py, radmap_train.py, radmap_prep_inputs.py.
  6. Commit papers/radmap and the three patched files, push HEAD:main. Prints a short summary.
"""
import hashlib, os, subprocess, sys, tempfile, urllib.request

COMMIT = "b79fc21"
RAW = "https://raw.githubusercontent.com/Heictor/6G-propagation-modeling/%s/results/radmap_exp_v1/" % COMMIT
TABLES = {
    "aggregate.csv": "753efe7b23b0977d968b42c30524c859659a4ee198327485bb4f1aaf9aed275a",
    "manifest.csv": "ef56730dd5dc41a28fb4d39c3a44f300ce12c36c47e8d4787bd1500c561a4fca",
    "per_altitude.csv": "b66b61cf6bd97ac288e403505b265de9d3891b3a143abb1a679bc09cd89ae23b",
    "planning.csv": "39298375a0c65b6b260e140443317a01d948e8ecdf7aa8c43a6fcd09dfb91d46",
    "runs.csv": "d26eb377d70b6b83e7145f3216b46cce2aa2787c4f4440afded7711dd34cd1e7",
}
EXPECTED_FIGS = [
    "Fig1_error_vs_altitude.png", "Fig1_error_vs_altitude.pdf", "Fig1_per_layer_rmse_data.csv",
    "Fig2_loco_matrix.png", "Fig2_loco_matrix.pdf", "Fig2_loco_matrix_data.csv",
    "Fig3_route_feasibility.png", "Fig3_route_feasibility.pdf", "Fig3_route_feasibility_table.png",
    "Fig4_head_to_head_ranking.png", "Fig4_head_to_head_ranking.pdf", "Fig4_rank_matrix_data.csv",
    "city_equal_macro_planning.csv", "verification_report.json",
]
PATCHES = {
    "agent_jobs/radmap_common.py": [("Contract: TH-1 v1.0", "Contract: TH-1 v1.1")],
    "agent_jobs/radmap_train.py": [("Implements TH-1 v1.0 section 3", "Implements TH-1 v1.1 section 3")],
    "agent_jobs/radmap_prep_inputs.py": [('manifest["contract"] = "TH-1 v1.0"', 'manifest["contract"] = "TH-1 v1.1"')],
}


def run(cmd, cwd, check=True):
    p = subprocess.run(cmd, cwd=cwd, shell=True, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("cmd failed: %s\n%s\n%s" % (cmd, p.stdout[-1200:], p.stderr[-1200:]))
    return p


def locate_repo():
    here = os.path.dirname(os.path.abspath(__file__))
    cands = []
    if os.environ.get("RADMAP_REPO"):
        cands.append(os.environ["RADMAP_REPO"])
    cands.append(os.path.dirname(here))  # <repo>/agent_jobs/this.py -> <repo>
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
    raise RuntimeError("repo clone not found; set RADMAP_REPO or run from the repo's agent_jobs/")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    print("=== push stage3c v2 (no Notion access) ===")
    repo = locate_repo()
    print("repo", repo)
    run("git fetch origin", repo)
    run("git reset --hard origin/main", repo)
    print("base HEAD", run("git rev-parse --short HEAD", repo).stdout.strip())

    papers = os.path.join(repo, "papers", "radmap")
    for rel in ["main_radmap_v1.tex", "scripts/build_figures.py", "data/HASHES.md"]:
        if not os.path.isfile(os.path.join(papers, rel)):
            print("ERROR: missing papers/radmap/%s on origin/main — commit the Stage 3c text files first." % rel)
            sys.exit(2)

    tmp = tempfile.mkdtemp(prefix="radmap_s3c_v2_")
    for name, want in TABLES.items():
        dst = os.path.join(tmp, name)
        urllib.request.urlretrieve(RAW + name, dst)
        got = sha256(dst)
        if got != want:
            print("ERROR: sha256 mismatch for %s: got %s want %s" % (name, got, want))
            sys.exit(2)
        print("downloaded", name, os.path.getsize(dst), "bytes, sha256 ok")

    try:
        import numpy, pandas, matplotlib  # noqa: F401
    except Exception as e:
        print("ERROR: missing Python package for build_figures.py:", e)
        sys.exit(2)

    figdir = os.path.join(papers, "figures")
    os.makedirs(figdir, exist_ok=True)
    p = run('"%s" "%s" --data-dir "%s" --out-dir "%s"' % (
        sys.executable, os.path.join(papers, "scripts", "build_figures.py"), tmp, figdir), repo)
    print(p.stdout[-600:])
    missing = [f for f in EXPECTED_FIGS if not os.path.isfile(os.path.join(figdir, f))]
    if missing:
        print("ERROR: figures missing after build:", missing)
        sys.exit(2)
    print("figures built:", len(EXPECTED_FIGS))

    for rel, reps in PATCHES.items():
        path = os.path.join(repo, rel)
        t = open(path, "r", encoding="utf-8").read()
        for a, b in reps:
            if a in t:
                t = t.replace(a, b)
                print("patched", rel)
            else:
                print("WARN: pattern not found in", rel)
        open(path, "w", encoding="utf-8").write(t)

    run("git add papers/radmap agent_jobs/radmap_common.py agent_jobs/radmap_train.py agent_jobs/radmap_prep_inputs.py", repo)
    st = run("git status --porcelain", repo).stdout.strip()
    if not st:
        print("nothing to commit")
        return
    print("staged files:", len(st.splitlines()))
    msg = "Stage 3c manuscript package (main_radmap_v1.tex, figures, scripts, docs) + TH-1 v1.1 contract strings"
    run('git -c user.name="Heictor" -c user.email="39010251+Heictor@users.noreply.github.com" commit -m "%s"' % msg, repo)
    newsha = run("git rev-parse HEAD", repo).stdout.strip()
    run("git push origin HEAD:main", repo)
    print("=== SUMMARY push v2 === commit %s | staged %d" % (newsha, len(st.splitlines())))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print("ERROR:", e)
        sys.exit(1)
