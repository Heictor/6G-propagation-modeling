"""radmap_push_v4b.py — push the v4 (cas-dc) manuscript source files to the repo.

Reads the base64-encoded radmap_v4_source_package.zip from agent_jobs/v4src_b64_*.txt
in the clone (no network access to Notion needed), extracts the v4 source files into
papers/radmap, removes the chunk files, commits and pushes to main.
"""
import base64, glob, io, os, shutil, subprocess, sys, zipfile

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
    for c in [os.getcwd(), r"C:\Users\Heictor\Documents\GitHub\6G-propagation-modeling",
              r"D:\Documets\GitHub\6G-propagation-modeling"]:
        if os.path.isdir(os.path.join(c, ".git")):
            return c
    raise RuntimeError("repo clone not found")


REPO = find_repo()


def run(cmd, check=True):
    p = subprocess.run(cmd, cwd=REPO, shell=True, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise RuntimeError("cmd failed: %s\n%s\n%s" % (cmd, p.stdout[-800:], p.stderr[-800:]))
    return p


def main():
    print("repo", REPO)
    run("git fetch origin")
    run("git reset --hard origin/main")
    print("base HEAD", run("git rev-parse --short HEAD").stdout.strip())
    parts = sorted(glob.glob(os.path.join(REPO, "agent_jobs", "v4src_b64_*.txt")))
    print("chunks", [os.path.basename(p) for p in parts])
    if len(parts) != 2:
        print("ERROR: expected 2 chunk files"); sys.exit(2)
    b64 = "".join(open(p, "r", encoding="utf-8").read().strip() for p in parts)
    raw = base64.b64decode(b64)
    z = zipfile.ZipFile(io.BytesIO(raw))
    print("zip entries", len(z.namelist()))
    n = 0
    for src_rel, dst_rel in WANT:
        try:
            data = z.read(src_rel)
        except KeyError:
            print("WARN: missing in zip:", src_rel); continue
        d = os.path.join(REPO, dst_rel)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        open(d, "wb").write(data)
        n += 1
        print("copied", dst_rel, len(data))
    for p in parts:
        os.remove(p)
    run("git add papers/radmap agent_jobs/v4src_b64_1.txt agent_jobs/v4src_b64_2.txt")
    st = run("git status --porcelain").stdout.strip()
    print(st[:600])
    if not st:
        print("nothing to commit"); return
    msg = "RADMAP v4: Elsevier cas-dc manuscript source (main_radmap_v1.tex, cas-dc.cls, cas-common.sty, cas-model2-names.bst) + README_v4"
    run('git -c user.name="Heictor" -c user.email="39010251+Heictor@users.noreply.github.com" commit -m "%s"' % msg)
    newsha = run("git rev-parse HEAD").stdout.strip()
    run("git push origin HEAD:main")
    print("pushed main", newsha[:7])
    print("=== SUMMARY push_v4b === files %d | commit %s" % (n, newsha))


if __name__ == "__main__":
    main()
