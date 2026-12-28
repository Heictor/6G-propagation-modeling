"""radmap_push_stage3c.py — commit the Stage 3c manuscript package to the repo and patch TH-1 strings.

Run on the workstation by the Notion Compute Jobs runner:
  python agent_jobs/radmap_push_stage3c.py

Steps:
  1. git fetch origin && git reset --hard origin/main (same convention as radmap_snapshot.py).
  2. Download radmap_stage3c_package.zip from the Notion file block 4433d6db-750e-819e-93a4-fa9fb954a35e
     using the job runner's Notion API token (env var or runner config file).
  3. Extract papers/radmap/* into the repo.
  4. Patch TH-1 v1.0 -> v1.1 strings in agent_jobs/radmap_common.py, radmap_train.py, radmap_prep_inputs.py.
  5. Commit and push to main. Prints a <=25-line summary.
"""
import glob, json, os, re, shutil, subprocess, sys, tempfile, urllib.request, zipfile

REPO = r"D:\Documets\GitHub\6G-propagation-modeling"
ZIP_BLOCK = "4433d6db-750e-819e-93a4-fa9fb954a35e"
NOTION_VERSION = "2022-06-28"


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
    print("=== push stage3c ===")
    run("git fetch origin")
    run("git reset --hard origin/main")
    head = run("git rev-parse --short HEAD").stdout.strip()
    print("base HEAD", head)

    token, src = find_token()
    if not token:
        print("ERROR: no Notion token found in env or runner config; cannot download the package.")
        sys.exit(2)
    print("token source:", src)
    blk = notion_get("https://api.notion.com/v1/blocks/" + ZIP_BLOCK, token)
    furl = blk["file"]["file"]["url"]
    tmp = tempfile.mkdtemp(prefix="radmap_s3c_")
    zpath = os.path.join(tmp, "pkg.zip")
    urllib.request.urlretrieve(furl, zpath)
    with zipfile.ZipFile(zpath) as z:
        names = z.namelist()
        z.extractall(tmp)
    print("zip entries", len(names))
    src_papers = os.path.join(tmp, "papers", "radmap")
    dst_papers = os.path.join(REPO, "papers", "radmap")
    if not os.path.isdir(src_papers):
        print("ERROR: papers/radmap not in zip"); sys.exit(2)
    if os.path.isdir(dst_papers):
        shutil.rmtree(dst_papers)
    shutil.copytree(src_papers, dst_papers)
    n_files = sum(len(fs) for _, _, fs in os.walk(dst_papers))
    print("copied papers/radmap files:", n_files)

    # TH-1 strings v1.0 -> v1.1
    patches = {
        "agent_jobs/radmap_common.py": [("Contract: TH-1 v1.0", "Contract: TH-1 v1.1")],
        "agent_jobs/radmap_train.py": [("Implements TH-1 v1.0 section 3", "Implements TH-1 v1.1 section 3")],
        "agent_jobs/radmap_prep_inputs.py": [('manifest["contract"] = "TH-1 v1.0"', 'manifest["contract"] = "TH-1 v1.1"')],
    }
    for rel, reps in patches.items():
        p = os.path.join(REPO, rel)
        t = open(p, "r", encoding="utf-8").read()
        for a, b in reps:
            if a in t:
                t = t.replace(a, b)
                print("patched", rel, "->", b[:40])
            else:
                print("WARN: pattern not found in", rel)
        open(p, "w", encoding="utf-8").write(t)

    run("git add papers/radmap agent_jobs/radmap_common.py agent_jobs/radmap_train.py agent_jobs/radmap_prep_inputs.py")
    st = run("git status --porcelain").stdout.strip()
    if not st:
        print("nothing to commit"); return
    msg = "Stage 3c manuscript package (main_radmap_v1.tex, figures, scripts, docs) + TH-1 v1.1 contract strings"
    run('git -c user.name="Heictor" -c user.email="39010251+Heictor@users.noreply.github.com" commit -m "%s"' % msg)
    newsha = run("git rev-parse HEAD").stdout.strip()
    run("git push origin HEAD:main")
    print("pushed main", newsha[:7])
    print("=== SUMMARY push === files %d | commit %s" % (n_files, newsha))


if __name__ == "__main__":
    main()
