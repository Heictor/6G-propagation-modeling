"""radmap_job.py — dispatcher invoked by the compute runner.

Reads defaults from agent_jobs/radmap_job.json; any CLI flag overrides them:
  --cmd prep|baselines|train|plan|collect|work  --budget_s  --train_budget_s
  --baseline_budget_s  --plan_budget_s  --only_models a,b  --max_runs N  --run_id ID
  --rerun_done (train cmd only: retrain completed runs to collect telemetry)
"""
import os, sys, json, time, subprocess, argparse

HERE = os.path.dirname(os.path.abspath(__file__))
T0 = time.time()


def log(*a):
    print(*a, flush=True)


def run_py(script, args):
    cmd = [sys.executable, os.path.join(HERE, script)] + args
    log(">> %s %s" % (script, " ".join(args)))
    p = subprocess.run(cmd, cwd=HERE)
    log("<< %s exit %d" % (script, p.returncode))
    return p.returncode


def main():
    spec_path = os.path.join(HERE, "radmap_job.json")
    spec = {"cmd": "work", "budget_s": 5400}
    if os.path.isfile(spec_path):
        try:
            spec.update(json.load(open(spec_path, "r", encoding="utf-8")))
        except Exception as e:
            log("bad radmap_job.json:", e)
    ap = argparse.ArgumentParser()
    ap.add_argument("--cmd", default=None)
    ap.add_argument("--budget_s", type=float, default=None)
    ap.add_argument("--train_budget_s", type=float, default=None)
    ap.add_argument("--baseline_budget_s", type=float, default=None)
    ap.add_argument("--plan_budget_s", type=float, default=None)
    ap.add_argument("--only_models", default=None)
    ap.add_argument("--max_runs", type=int, default=None)
    ap.add_argument("--run_id", default=None)
    ap.add_argument("--rerun_done", action="store_true")
    a, _ = ap.parse_known_args()
    for k in ("cmd", "budget_s", "train_budget_s", "baseline_budget_s", "plan_budget_s", "only_models", "max_runs", "run_id"):
        v = getattr(a, k)
        if v is not None:
            spec[k] = v
    if a.rerun_done:
        spec["rerun_done"] = True
    cmd = spec.get("cmd", "work")
    budget = float(spec.get("budget_s", 5400))
    log("=== radmap_job cmd=%s budget=%s spec=%s ===" % (cmd, budget, {k: v for k, v in spec.items() if k != "cmd"}))

    def remaining():
        return budget - (time.time() - T0)

    if cmd in ("prep", "work"):
        sys.path.insert(0, HERE)
        import radmap_common as RC
        missing = []
        for (city, N) in RC.PRIMARY_COMBOS:
            p = os.path.join(RC.radmap_dir("inputs"), "radmap_inputs_v1.0_%s_%d.npz" % (city, N))
            if not os.path.isfile(p):
                missing.append((city, N))
        if missing or cmd == "prep":
            log("prep_inputs: %d missing inputs" % len(missing))
            run_py("radmap_prep_inputs.py", [])
            if cmd == "prep":
                return
    if cmd in ("baselines", "work"):
        if remaining() > 120:
            b = float(spec.get("baseline_budget_s", 1200.0))
            run_py("radmap_baselines.py", ["--budget_s", str(min(b, max(60.0, remaining() - 60)))])
        if cmd == "baselines":
            return
    if cmd in ("train", "work"):
        if remaining() > 120:
            tr = float(spec.get("train_budget_s", max(60.0, remaining() - 60)))
            args = ["--budget_s", str(min(tr, max(60.0, remaining() - 60)))]
            if spec.get("only_models"):
                args += ["--only_models", str(spec["only_models"])]
            if spec.get("max_runs"):
                args += ["--max_runs", str(spec["max_runs"])]
            if spec.get("run_id"):
                args += ["--run_id", str(spec["run_id"])]
            if spec.get("rerun_done"):
                args += ["--rerun_done"]
            run_py("radmap_train.py", args)
        if cmd == "train":
            return
    if cmd in ("plan", "work"):
        if remaining() > 60:
            pl = float(spec.get("plan_budget_s", 600.0))
            run_py("radmap_plan_eval.py", ["--budget_s", str(min(pl, max(30.0, remaining() - 30)))])
        if cmd == "plan":
            return
    if cmd in ("collect", "work"):
        run_py("radmap_collect.py", [])
    log("=== radmap_job done elapsed %.1fs ===" % (time.time() - T0))


if __name__ == "__main__":
    main()
