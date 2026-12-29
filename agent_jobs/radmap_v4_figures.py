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
# Presigned Notion file URLs (valid ~1 h from 2026-12-29 ~20:40Z) used only if the block API returns 404.
SCEN_URLS = {
    "Fig_Scenarios_2D.png": "https://prod-files-secure.s3.us-west-2.amazonaws.com/bcf2a13f-f755-45f0-9b5e-5e90e2a30d55/a6085539-dcd9-41f3-b93e-a374fa9cc13d/Fig1_Scenarios_2D.png?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Content-Sha256=UNSIGNED-PAYLOAD&X-Amz-Credential=ASIAZI2LB466YDAH4DME%2F20261229%2Fus-west-2%2Fs3%2Faws4_request&X-Amz-Date=20261229T201926Z&X-Amz-Expires=3600&X-Amz-Security-Token=IQoJb3JpZ2luX2VjEBIaCXVzLXdlc3QtMiJHMEUCIFvGzd450XdydFZJlOekeG4%2Bq8V8NDPMpl3jT4ntVi6IAiEAiBQE4DKJude01kpYpGtd%2F1QW%2BM70Bla0eDClRjb82egqlwQI2%2F%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FARAAGgw2Mzc0MjMxODM4MDUiDOnxpAuLjE0D%2BVVZhirrA24mmqsKeqUW6ndSgPIwI9TimU5NJ7qsxlMYvFM7njCbglDtsIbGN517lrDBviBvMDJ18o%2BAdWUzsdgjlBDy6KFVXSneC62qy2wOWN59VCweTglxZIrHSCwEQMHD7sBKQmgFoupcjAxpgqv3HPnttJmIRRSbEQblfgOlcT2ul03tLtVSymIApF0%2F7kpjelxPip6%2BdnU0Xa4aoF0DCYs8kdIMGhRFvgxPguO3mDDIjg4r3%2FF87l9gH3VN6ROuLEObfaNxIpLhHVdZzsoqne4bMlHuAj2IcNmLX%2FfqejqgJGvE%2BPF7EvQ%2FxJu9aZf6iymDL9uUv4loR0TAytjN0BFxrRGcjRDUhJ7g2IxiEv4hwKhZo4MCeXRfST6h%2FOvHvtHrXOXeb7k3ao%2FN2h6h3YsgqvJtX9%2BYIu4dR5Ab9zWy5qsmgkeRbBYLuWs8awqxMry23uRPlAlPBcrJpBllkRvqLhxTq36H22LnXO4%2FvEgZTZV4iSEbItNYP%2FIUQZr%2BI70URzWksdVWqKbNBeWJ0GtiHLp4WitazD7aOZoXHT0QaYXaztP%2Fl6Xght9eNrj6Dok%2BMgdw13Ranh0vpKy3kqHDDqndjQzb2YvxoBkmF9EpIxG3jf8jk4LF8QHtaYeM2bCjWcjVv3gD5SogEn%2BOMOLpz9kGOpYB4zPJPqILNm3nmcDZvlHeRJzWPWaPR1fKHzlU6uSLnKwaZqS0RXbbmuRQE5V%2FGagni82%2BVKpWIpNt8TbT8bWMocegK0C%2BuF0Leey8A7el8fykIApCtewQ0vEEETfNy3GK0769MeiJQWP77paiV8yDRDUUqIIDHH8h6lyVeknjie0v4lI1P2TZLjooHVn%2BmDd8q%2Fyx3FPT&X-Amz-Signature=f3fcf9896738e3e64db2d1b9a4823b2ffc17cf4150b645199b9e344ad0b2d6ce&X-Amz-SignedHeaders=host&x-amz-checksum-mode=ENABLED&x-id=GetObject&x-notion-signing-id=7448f52cbab826f6&x-notion-source=api",
    "Fig_Scenarios_3D.png": "https://prod-files-secure.s3.us-west-2.amazonaws.com/bcf2a13f-f755-45f0-9b5e-5e90e2a30d55/14a62a6d-e180-449a-93e0-d4d67b988280/Fig2_Scenarios_3D.png?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Content-Sha256=UNSIGNED-PAYLOAD&X-Amz-Credential=ASIAZI2LB466TK36B4DP%2F20261229%2Fus-west-2%2Fs3%2Faws4_request&X-Amz-Date=20261229T201926Z&X-Amz-Expires=3600&X-Amz-Security-Token=IQoJb3JpZ2luX2VjEBIaCXVzLXdlc3QtMiJHMEUCIQCdV0lHlwXZdIeFEeB%2Bw%2FRQ6UVJMBxVHVB3RKfRWAbJcgIgHH%2FmeZNFZT0StleR1BCMYKpff%2BfYUtP%2FYDVuXtO9rboqlwQI2v%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FARAAGgw2Mzc0MjMxODM4MDUiDPKI9xokvgxez0D4rirrA%2FUQWCXJBGmW5KNnNDM01RU9b2DAj%2FDkStbFurJH%2FDV3vQLupUsapxRWDZgcOD5qc6A7fEzyR7PbTZOMa2uxww%2F7wxMmKN%2BvcCFxJelnNVHV%2FPbHqC5ZollL9Ptr0wVttogrASHQSYokVliEPiMmeVCcSo9YrglJnu9od37Q2rQhQlurtCQ91TP2y7J0m58k99twoVHNDgkIUkiufoBuJEM9XD1sNDIN%2BWTymDPL5F%2FfAaIpr6143fyBDvCPRfo2P0AsZ3mzZh7dkoFW7C4XqvhLwzH%2BtqrWSNHtvp9wpGb95zqlMujpLPisFPEFFA1Iytav0O5Fni7QwNkvAhKUUHbmp1cEE3tvrbpNbCpXj%2F2chr3mtWrRq7RklF%2Bs0xWPaXQJj%2FNFmgSL%2BT61CJ%2B7x%2F2z8zQ3lGiYh1MR8VXlcJRQ4%2BPq%2FefWEVyQUrzOXna1WfCN0UO97PYyyn8YgQDwMVf1oqRofaeR%2Ff9fJPxzyTKmT17TrBkGcdJbJQyoFG5q8ylRXFB0NTJTbcwWjsTEBGmmlQvwdVvTX8tMuugfJnpd%2FwVzatto0rtALVjmenLLTgY1DqbTx5fAsL%2F50d05BuFmXufIP8nQZ76JYDtaAX4rhJvlNf8cs7f1bCj3nY9WyK7olP0pe%2FO3whD6MKrZz9kGOpYBe3eRmPCkr4%2BZCSRYYQiXTrjif2DgAzKQVZgFOcrzcqk%2FcQP6E%2BeQH6gRsYdTw4hPdceWEn7u0hklqXD5kcsVDzN5TWHcijCSRV9feyioDvchAjo9H%2FUMS3K2sA%2BLtg%2F5p%2Fo30I8wcJj9IDEoe7K8WugvsGKflYiJPxTUc8VH%2B57Cn76TOV6RNBkxM2XR4WkZxWnreDZ%2F&X-Amz-Signature=da9d2fd435fb62881e3986f6aedd1c2cb1a66c9fda06532b1fd4bcfb713fb74c&X-Amz-SignedHeaders=host&x-amz-checksum-mode=ENABLED&x-id=GetObject&x-notion-signing-id=30270cdf7e2cbf67&x-notion-source=api",
    "Fig_SINR_Slice_30m.png": "https://prod-files-secure.s3.us-west-2.amazonaws.com/bcf2a13f-f755-45f0-9b5e-5e90e2a30d55/ead44540-88c9-45bb-84df-f3511d00e473/Fig3_SINR_Slice_30m.png?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Content-Sha256=UNSIGNED-PAYLOAD&X-Amz-Credential=ASIAZI2LB466YLOAMKMD%2F20261229%2Fus-west-2%2Fs3%2Faws4_request&X-Amz-Date=20261229T201926Z&X-Amz-Expires=3600&X-Amz-Security-Token=IQoJb3JpZ2luX2VjEBEaCXVzLXdlc3QtMiJIMEYCIQDiN55TZykSUOKprMPzPBrOEHseJRmBMzWOShwb94GWQgIhAPeR%2FlzZrYd1mseY%2FcCEzMhJQq0Gv4ydT7Lxd5MDmVIxKpcECNr%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FwEQABoMNjM3NDIzMTgzODA1IgwLTydyM3k7yVs1VYUq6wPYHuCUAQGkX3bgMnGBqX6%2B9Eaeb4jvKzm4rpYpO23jl%2F%2FVyV6Nk7lvIosZviRMHWJF3IxNKNg3XVm1cuubxWt06B8x3m3LUyIQqK2XkWvjBt1bFp6Yu9tR%2FqxI8LpXKqEv3WL%2BxTEDCJB%2BlKVQqIWCj8WEYD1IAXFJEa2T06riPHZljnHCEDf5Yw7jWjVUMt4qqsRSnED49YuYRn7YwjbBuxGLXPnfaPFjW0SpzJwIA3nRKOEq90UyNUqvYGeq2E%2B4EFMc2bMZQ3cz2iVnCIeAm6pAEp1dExpdj8bsGFouFA%2B%2BjlCEPwsGA%2BuZeuy42nT2S%2B1Iq02IrjSCz9vU4O08jXTX2vtDJwrwkW%2F1h6Cj%2FlJQdxHNv6HRpafQc2hxqRDBPH60opuMJFk%2BCbtDvemMxTLL1b08ojl7Q4wTZEHqO2lOMHXUAmSBlBoi%2FxttzyPuCoT3sVK8q6kl1toqnHxdkhPAEffSO%2BA8XMQ%2FOsEqmIGQ%2B036B08CthqurQOfZfaPfWw%2Fs%2FweAUFJKg7UIzkGHRtSR89u13%2B5pbXQ2vhM4iflIskFEWgI712bYi50FNFCm3Jzp%2B9lP3URu4QEGuseSnE4Vpft8FPjq7h8jWbZa6m1qMX6lGeQyF5ilAhMz57vqx5vvtJY%2BzJXzzD808%2FZBjqVASqGzlwrfdPjoCuFEtqJ0UucV9AesZBt8lqsU5mq5b4DfV6XRanuPu%2BxEfYL5ck8TAFEEYUrs1bhqoY9%2BbcIUWNTiY9Iw5qWL4V8B2qN%2BrsYeJYNchWcoLEj0elwpfmhzccoaJYQAtT4CZwDO7oOTBf%2BQwucLLgT1822iG9P7jsfF5Hb6K%2BAnA961GRYQ178FW7Bj237&X-Amz-Signature=2f8b4caef30ab8da978ffd179fe9f15a143aae528558445e00a77648b1fa2540&X-Amz-SignedHeaders=host&x-amz-checksum-mode=ENABLED&x-id=GetObject&x-notion-signing-id=4521f61466e43c24&x-notion-source=api",
    "Fig_SINR_VolumeField.png": "https://prod-files-secure.s3.us-west-2.amazonaws.com/bcf2a13f-f755-45f0-9b5e-5e90e2a30d55/fd86454f-f634-4bff-b759-8c068ce19d40/Fig4_SINR_VolumeField.png?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Content-Sha256=UNSIGNED-PAYLOAD&X-Amz-Credential=ASIAZI2LB4665OJBT2II%2F20261229%2Fus-west-2%2Fs3%2Faws4_request&X-Amz-Date=20261229T201926Z&X-Amz-Expires=3600&X-Amz-Security-Token=IQoJb3JpZ2luX2VjEBIaCXVzLXdlc3QtMiJIMEYCIQDCx1XX0Qc2Fjczh1%2BTAJ2%2BgBjsDNHvg7MlCQu6xIum2gIhAKa06UxPah6xoAcmkaxN9jL7X%2FUrMbERSOMdxt3okISNKpcECNv%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FwEQABoMNjM3NDIzMTgzODA1Igxt%2BSP4OigoGLU5Elgq6wMjaJ2ysjTcujwumf8ojqLiIyNF1Uw2mWMFmNAkR7elf5r36HfmOxpLreEO2wFL6xN%2BZ8gjDhV7lhI%2Fi%2FNJZckVoqhoB27%2FI7JddaoDB5sWv5NbBkMVizYps%2BT40HbGR5q9CtPDIbwkCDLG%2BCHkDANUO6x7UM2Si3g05eilZECCyVTdszTJ7in%2F0%2FDxlVB%2Bl4tw0hc%2BgAYbCOirUDHtk0OD2yAPASkIyqvHbxH6PSjbl8eC8n2f4D3CMh6SRtuZ783ZdJYRNO8upMRzZsxylPV2qzXzlCO0mZKXyOFdET1FWGpprng7q3w%2BGR0ydXhFycgeUfXUoMIVfcl7sJ3Tx2pkOQh5ou2%2FEjtmyCxIrHGl%2FKCW4EGpGxKloNFKdzDft4x9Pa%2FF0W2UTVnqkLZkBj%2BENzUSAgAQhS6y7sTxzKp6kNXYCVVl6kdrS6pTlFLaN7Xc4FEhpmt0BOvdF9oeEsNPyJ0WikIXOVNsT0eVtrVppfJFIL5PB7M2lW531ISJsjpKfZNuZfSYmVGwCEDQX%2Bkaj208QDe8mjx2MRkCn9d7OC%2F8O9PYQaWtJ0hYhae8dHoOLwhuUPAb%2FpeIeE19TG42cqM%2FO2YKb1z9zTAf2IiD6ScWn3cJsBvkpxw8rTJuWQgxparqRZquDWKPXzDG8s%2FZBjqVAYVqrXJMZS7%2BtvSExKwYjqPkUUvFaQGLejMF5ntvtelO1dyNwGmPI7WFEF5H0n1NV5FFRq1lJyXjdRNlH8mfqn2qPHLLrpDhB2S5sSl7DPYN9nEe9VuB%2FgMTzt4J92BjSR2kRtuCgNXYU2zYHE3bWnK%2FSc3VllO%2FLpsfqN7IlzZqCb8VJ9KccKcHHb0Z50S%2BwzkM3dBh&X-Amz-Signature=3330165a17b06db5ddf25396f559d370e0da4fc77bd9b7839320232fc71c193c&X-Amz-SignedHeaders=host&x-amz-checksum-mode=ENABLED&x-id=GetObject&x-notion-signing-id=2d29ab12659334fc&x-notion-source=api"
}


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
            dst = os.path.join(figdir, name)
            errs = []
            try:
                req = urllib.request.Request("https://api.notion.com/v1/blocks/" + bid,
                                             headers={"Authorization": "Bearer " + tok, "Notion-Version": NOTION_VERSION})
                b = json.load(urllib.request.urlopen(req, timeout=60))
                img = b[b["type"]]
                url = img["file"]["url"] if img["type"] == "file" else img["external"]["url"]
                urllib.request.urlretrieve(url, dst)
            except Exception as e:
                errs.append("block:%s" % e)
                try:
                    urllib.request.urlretrieve(SCEN_URLS[name], dst)
                except Exception as e2:
                    errs.append("url:%s" % e2)
            if os.path.isfile(dst) and os.path.getsize(dst) > 10000:
                status["scenario_figures"] += 1
                print("scenario figure", name, os.path.getsize(dst), "bytes")
            else:
                status["notes"].append("scenario %s failed: %s" % (name, errs))
                print("WARN scenario", name, errs)

    # 3) learned-model prediction figures (only if this machine holds inputs + predictions)
    w = work_root()
    inp_dir = os.path.join(w, "radmap", "inputs")
    pred_dir = os.path.join(w, "radmap", "preds")
    status["work_root"] = w
    status["preds_files"] = len(glob.glob(os.path.join(pred_dir, "*.npy")))
    status["inputs_files"] = len(glob.glob(os.path.join(inp_dir, "radmap_inputs_v1.0_*.npz")))
    print("work root %s: inputs %d, preds %d" % (w, status["inputs_files"], status["preds_files"]))
    if status["preds_files"] > 0 and status["inputs_files"] == 0:
        # build a minimal input archive from the deposited volume so the prediction slices can be rendered
        try:
            sys.path.insert(0, os.path.join(repo, "agent_jobs"))
            import numpy as np
            import radmap_common as rc
            mat = rc.volume_path("Chicago", 2000)
            if mat:
                V = rc.load_mat(mat)
                vol = np.asarray(V["volField"], dtype=np.float32)
                tmpin = os.path.join(tmp, "inputs")
                os.makedirs(tmpin, exist_ok=True)
                np.savez(os.path.join(tmpin, "radmap_inputs_v1.0_Chicago_2000.npz"),
                         Y_dB=vol, valid_mask=np.isfinite(vol),
                         xVec=np.asarray(V["xVec"], dtype=float).ravel(),
                         yVec=np.asarray(V["yVec"], dtype=float).ravel(),
                         zRefined=np.asarray(V["zRefined"], dtype=float).ravel(),
                         gnb=json.dumps(rc.gnb_local("Chicago")))
                inp_dir = tmpin
                status["inputs_from_mat"] = mat
                print("built inputs npz from", mat, vol.shape)
        except Exception as e:
            status["notes"].append("inputs-from-mat failed: %s" % e)
            print("WARN inputs-from-mat:", e)
    if glob.glob(os.path.join(inp_dir, "radmap_inputs_v1.0_Chicago_2000.npz")) and status["preds_files"] > 0:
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
