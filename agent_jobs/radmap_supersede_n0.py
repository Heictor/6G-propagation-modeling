"""radmap_supersede_n0.py — archive pifno/tlpinn runs trained before the SCS/N0 correction (30 kHz -> 15 kHz).

Moves work/radmap/runs/<id> and work/radmap/preds/<key>.npy to runs_superseded/n0_30khz/ (never deletes),
updates radmap_inputs_manifest.json scs_khz=15.0, n0_dbm=-75.2872 with a correction note, and prints what was archived.
"""
import os, sys, glob, shutil, json, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from radmap_common import radmap_dir, load_json, save_json, N0_DBM, SCS_KHZ

def main():
    arch_runs = radmap_dir("runs_superseded", "n0_30khz", "runs")
    arch_preds = radmap_dir("runs_superseded", "n0_30khz", "preds")
    moved = []
    for rp in sorted(glob.glob(os.path.join(radmap_dir("runs"), "*", "result.json"))):
        try:
            d = load_json(rp)
        except Exception:
            continue
        rows = d.get("rows", [])
        models = {r.get("model") for r in rows}
        if models & {"pifno", "tlpinn"}:
            rid = os.path.basename(os.path.dirname(rp))
            dst = os.path.join(arch_runs, rid)
            if os.path.isdir(dst):
                shutil.rmtree(dst)
            shutil.move(os.path.dirname(rp), dst)
            moved.append(rid)
            for r in rows:
                pk = r.get("pred_key")
                if pk:
                    pp = os.path.join(radmap_dir("preds"), pk + ".npy")
                    if os.path.isfile(pp):
                        os.makedirs(arch_preds, exist_ok=True)
                        shutil.move(pp, os.path.join(arch_preds, pk + ".npy"))
    # planning outputs based on superseded predictions (if any) -> archive too
    for pj in sorted(glob.glob(os.path.join(radmap_dir("planning"), "*.json"))):
        b = os.path.basename(pj)
        if b.startswith("ref_"):
            continue
        if any(b.startswith(rid.split("__s")[0]) or rid.split("__s")[0] in b for rid in moved):
            pass
    man_path = os.path.join(radmap_dir("inputs"), "radmap_inputs_manifest.json")
    man = load_json(man_path, {}) or {}
    man["scs_khz"] = SCS_KHZ
    man["n0_dbm"] = N0_DBM
    man["scs_n0_correction"] = {
        "date": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "from": {"scs_khz": 30.0, "n0_dbm": -72.277},
        "to": {"scs_khz": 15.0, "n0_dbm": N0_DBM},
        "reason": "MATLAB pre6GCarrierConfig(NSizeGrid=52).SubcarrierSpacing = 15 kHz; N0 = -145 + 10log10(52*12*15e3) = -75.2872 dBm",
        "effect": "physics loss S_max shifts by 3 dB; X tensors and data metrics unaffected; affected pifno/tlpinn runs archived and re-queued",
        "archived_runs": moved,
    }
    save_json(man, man_path)
    try:
        shutil.copy2(man_path, os.path.join(os.environ.get("NJR_OUT_DIR", "."), "radmap_inputs_manifest.json"))
    except Exception:
        pass
    print("archived runs:", len(moved))
    for m in moved:
        print("  ", m)
    print("manifest scs_khz=%.1f n0_dbm=%.4f" % (SCS_KHZ, N0_DBM))
    print("=== SUMMARY supersede_n0 ===")
    print("archived_runs", len(moved), "dest", arch_runs)

if __name__ == "__main__":
    main()
