"""radmap_push_r2.py — rebuild Fig 2 and Fig 4 on the runner machine and push the R2-2 figure commit.

Run by the Notion Compute Jobs runner on a machine with the repo clone, push credentials and
numpy/pandas/matplotlib. The R2-2 text files (main_radmap_v1.tex, R2_1_RESPONSE.md, docs,
scripts/build_figures.py) are already on origin/main; this job regenerates the figure binaries
from the frozen tables at b79fc21 and refreshes their SHA-256 entries in data/HASHES.md.
"""
import hashlib, os, re, subprocess, sys, tempfile, urllib.request

COMMIT = "b79fc21"
RAW = "https://raw.githubusercontent.com/Heictor/6G-propagation-modeling/%s/results/radmap_exp_v1/" % COMMIT
TABLES = {
    "aggregate.csv": "753efe7b23b0977d968b42c30524c859659a4ee198327485bb4f1aaf9aed275a",
    "manifest.csv": "ef56730dd5dc41a28fb4d39c3a44f300ce12c36c47e8d4787bd1500c561a4fca",
    "per_altitude.csv": "b66b61cf6bd97ac288e403505b265de9d3891b3a143abb1a679bc09cd89ae23b",
    "planning.csv": "39298375a0c65b6b260e140443317a01d948e8ecdf7aa8c43a6fcd09dfb91d46",
    "runs.csv": "d26eb377d70b6b83e7145f3216b46cce2aa2787c4f4440afded7711dd34cd1e7",
}
FIG_FILES = [
    "Fig1_error_vs_altitude.pdf", "Fig1_error_vs_altitude.png", "Fig1_per_layer_rmse_data.csv",
    "Fig2_loco_matrix.pdf", "Fig2_loco_matrix.png", "Fig2_loco_matrix_data.csv",
    "Fig3_route_feasibility.pdf", "Fig3_route_feasibility.png", "Fig3_route_feasibility_table.png",
    "Fig4_head_to_head_ranking.pdf", "Fig4_head_to_head_ranking.png", "Fig4_rank_matrix_data.csv",
    "city_equal_macro_planning.csv", "verification_report.json",
]


def run(cmd, cwd, check=True):
    p = subprocess.run(cmd, cwd=cwd, shell=True, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("cmd failed: %s\n%s\n%s" % (cmd, p.stdout[-1200:], p.stderr[-1200:]))
    return p


def locate_repo():
    here = os.path.dirname(os.path.abspath(__file__))
    cands = [os.environ.get("RADMAP_REPO"), os.path.dirname(here)]
    home = os.path.expanduser("~")
    cands += [r"D:\Documets\GitHub\6G-propagation-modeling",
              os.path.join(home, "Documents", "GitHub", "6G-propagation-modeling"),
              os.path.join(home, "6G-propagation-modeling")]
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


def main():
    print("=== radmap push r2 figures ===")
    repo = locate_repo()
    print("repo", repo)
    run("git fetch origin", repo)
    run("git reset --hard origin/main", repo)
    print("base HEAD", run("git rev-parse --short HEAD", repo).stdout.strip())
    papers = os.path.join(repo, "papers", "radmap")
    tmp = tempfile.mkdtemp(prefix="radmap_r2_")
    for name, want in TABLES.items():
        dst = os.path.join(tmp, name)
        urllib.request.urlretrieve(RAW + name, dst)
        got = sha256(dst)
        if got != want:
            raise RuntimeError("sha256 mismatch for %s" % name)
        print("table ok", name)
    figdir = os.path.join(papers, "figures")
    p = run('"%s" "%s" --data-dir "%s" --out-dir "%s"' % (
        sys.executable, os.path.join(papers, "scripts", "build_figures.py"), tmp, figdir), repo)
    print(p.stdout[-400:])
    missing = [f for f in FIG_FILES if not os.path.isfile(os.path.join(figdir, f))]
    if missing:
        raise RuntimeError("figures missing: %s" % missing)
    hp = os.path.join(papers, "data", "HASHES.md")
    s = open(hp, "r", encoding="utf-8").read()
    for f in FIG_FILES:
        data = open(os.path.join(figdir, f), "rb").read()
        h = hashlib.sha256(data).hexdigest()
        s = re.sub(r"(- figures/%s: bytes )\d+( sha256 )[0-9a-f]{64}" % re.escape(f),
                   r"\g<1>%d\g<2>%s" % (len(data), h), s)
    open(hp, "w", encoding="utf-8").write(s)
    run("git add papers/radmap/figures papers/radmap/data/HASHES.md", repo)
    st = run("git status --porcelain", repo).stdout.strip()
    if not st:
        print("nothing to commit")
        return
    print("changed files:", len(st.splitlines()))
    msg = "R2-2 figures rebuilt (Fig 2 single-seed dagger, Fig 4b white hatch) and hashes refreshed"
    run('git -c user.name="Heictor" -c user.email="39010251+Heictor@users.noreply.github.com" commit -m "%s"' % msg, repo)
    newsha = run("git rev-parse HEAD", repo).stdout.strip()
    run("git push origin HEAD:main", repo)
    print("=== SUMMARY r2 push === commit %s | changed %d" % (newsha, len(st.splitlines())))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print("ERROR:", e)
        sys.exit(1)
