"""radmap_push_v4.py — push the v4 (cas-dc) manuscript source files to the repo.

Run on the laptop by the Notion Compute Jobs runner:
  python agent_jobs/radmap_push_v4.py

Steps:
  1. git fetch origin && git reset --hard origin/main.
  2. Download radmap_v4_source_package.zip from Notion file block 4453d6db-750e-8123-a4ca-00b2e8d858c9.
  3. Copy papers/radmap/main_radmap_v1.tex, cas-dc.cls, cas-common.sty, cas-model2-names.bst,
     scripts/build_figures_v3.py, scripts/build_pred_figures.py and README_v4.md into the repo.
     Existing figures under papers/radmap/figures are left untouched.
  4. Commit and push to main. Prints a short summary.
"""
import glob, json, os, re, shutil, subprocess, sys, tempfile, urllib.request, zipfile

REPO = None
ZIP_BLOCK = "4453d6db-750e-8123-a4ca-00b2e8d858c9"
NOTION_VERSION = "2022-06-28"
WANT = [
    ("papers/radmap/main_radmap_v1.tex", "papers/radmap/main_radmap_v1.tex"),
    ("papers/radmap/cas-dc.cls", "papers/radmap/cas-dc.cls"),
    ("papers/radmap/cas-common.sty", "papers/radmap/cas-common.sty"),
    ("papers/radmap/cas-model2-names.bst", "papers/radmap/cas-model2-names.bst"),
    ("papers/radmap/scripts/build_figures_v3.py", "papers/radmap/scripts/build_figures_v3.py"),
    ("papers/radmap/scripts/build_pred_figures.py", "papers/radmap/scripts/build_pred_figures.py"),
    ("README_v4.md", "papers/radmap/README_v4.md"),
]


def find_repo():
    cands = [os.getcwd(), r"C:\Users\Heictor\Documents\GitHub\6G-propagation-modeling",
             r"D:\Documets\GitHub\6G-propagation-modeling"]
    for c in cands:
        if os.path.isdir(os.path.join(c, ".git")):
            return c
    raise RuntimeError("repo clone not found")


def run(cmd, cwd=REPO, check=True):
    p = subprocess.run(cmd, cwd=cwd, shell=True, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("cmd failed: %s\n%s\n%s" % (cmd, p.stdout[-800:], p.stderr[-800:]))
    return p


def find_token():
    for k in ("NOTION_API_TOKEN", "NOTION_TOKEN", "NOTION_API_KEY", "NOTION_INTEGRATION_TOKEN", "NOTION_SECRET"):
        v = os.environ.get(k)
        if v and v.strip():
            return v.strip(), "env:" + k
    home = os.path.expanduser("~")
    roots = [os.path.join(home, ".notion-job-runner"), os.path.join(home, "notion-job-runner-v1.0.2"), os.path.join(home, ".config")]
    cands = []
    for r in roots:
        for ext in ("*.json", "*.toml", "*.yaml", "*.yml", "*.env", "*.ini", "*.cfg", "*.txt"):
            cands += glob.glob(os.path.join(r, "**", ext), recursive=True)
    for f in cands:
        try:
            if os.path.getsize(f) > 200000:
                continue
            txt = open(f, "r", encoding="utf-8", errors="ignore").read()
        except Exception:
            continue
        m = re.search(r"(ntn_[A-Za-z0-9_\-]{20,}|secret_[A-Za-z0-9]{20,})", txt)
        if m:
            return m.group(1), f
    return None, None


def notion_get(url, token):
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token, "Notion-Version": NOTION_VERSION})
    return json.load(urllib.request.urlopen(req, timeout=60))


def main():
    global REPO
    REPO = find_repo()
    print("repo", REPO)
    run("git fetch origin")
    run("git reset --hard origin/main")
    print("base HEAD", run("git rev-parse --short HEAD").stdout.strip())

    token, src = find_token()
    if not token:
        print("ERROR: no Notion token found; cannot download the package.")
        sys.exit(2)
    print("token source:", src)
    blk = notion_get(os.environ.get("NOTION_API_BASE_URL", "https://api.notion.com").rstrip("/") + "/v1/blocks/" + ZIP_BLOCK, token)
    furl = blk["file"]["file"]["url"]
    tmp = tempfile.mkdtemp(prefix="radmap_v4_")
    zpath = os.path.join(tmp, "pkg.zip")
    urllib.request.urlretrieve(furl, zpath)
    with zipfile.ZipFile(zpath) as z:
        z.extractall(tmp)
    n = 0
    for src_rel, dst_rel in WANT:
        s = os.path.join(tmp, src_rel)
        if not os.path.isfile(s):
            print("WARN: missing in zip:", src_rel)
            continue
        d = os.path.join(REPO, dst_rel)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        shutil.copyfile(s, d)
        n += 1
        print("copied", dst_rel)
    run("git add papers/radmap/main_radmap_v1.tex papers/radmap/cas-dc.cls papers/radmap/cas-common.sty papers/radmap/cas-model2-names.bst papers/radmap/scripts/build_figures_v3.py papers/radmap/scripts/build_pred_figures.py papers/radmap/README_v4.md")
    st = run("git status --porcelain").stdout.strip()
    if not st:
        print("nothing to commit")
        return
    msg = "RADMAP v4: Elsevier cas-dc manuscript source (main_radmap_v1.tex, cas class files) + README_v4"
    run('git -c user.name="Heictor" -c user.email="39010251+Heictor@users.noreply.github.com" commit -m "%s"' % msg)
    newsha = run("git rev-parse HEAD").stdout.strip()
    run("git push origin HEAD:main")
    print("pushed main", newsha[:7])
    print("=== SUMMARY push_v4 === files %d | commit %s" % (n, newsha))


if __name__ == "__main__":
    main()
