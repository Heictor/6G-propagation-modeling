"""radmap_job.py — dispatcher invoked by the compute runner (reads agent_jobs/radmap_job.json)."""
import os, sys, json, time, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
T0 = time.time()


def log(*a):
    print(*a, flush=True)


def run_py(script, args, budget_note=""):
    cmd = [sys.executable, os.path.join(HERE, script)] + args
    log(">> %s %s %s" % (script, " ".join(args), budget_note))
    p = subprocess.run(cmd, cwd=HERE)
    log("<< %s exit %d" % (script, p.returncode))
    return p.returncode


def main():
    spec_path = os.path.join(HERE, "radmap_job.json")
    spec = {"cmd": "work", "budget_s": 5400}
    if os.path.isfile(spec_path):
        try:
            spec = json.load(open(spec_path, "r", encoding="utf-8"))
        except Exception as e:
            log("bad radmap_job.json:", e)
    cmd = spec.get("cmd", "work")
    budget = float(spec.get("budget_s", 5400))
    log("=== radmap_job cmd=%s budget=%s ===" % (cmd, budget))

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
        b = float(spec.get("baseline_budget_s", min(1200.0, max(60.0, remaining() - 60))))
        if remaining() > 120:
            run_py("radmap_baselines.py", ["--budget_s", str(min(b, max(60.0, remaining() - 60)))])
        if cmd == "baselines":
            return
    if cmd in ("train", "work"):
        tr = float(spec.get("train_budget_s", max(60.0, remaining() - 60)))
        if remaining() > 120:
            args = ["--budget_s", str(min(tr, max(60.0, remaining() - 60)))]
            if spec.get("only_models"):
                args += ["--only_models", spec["only_models"]]
            if spec.get("max_runs"):
                args += ["--max_runs", str(spec["max_runs"])]
            run_py("radmap_train.py", args)
        if cmd == "train":
            return
    if cmd in ("plan", "work"):
        pl = float(spec.get("plan_budget_s", min(900.0, max(60.0, remaining() - 30))))
        if remaining() > 60:
            run_py("radmap_plan_eval.py", ["--budget_s", str(min(pl, max(30.0, remaining() - 30)))])
        if cmd == "plan":
            return
    if cmd in ("collect", "work"):
        run_py("radmap_collect.py", [])
    log("=== radmap_job done elapsed %.1fs ===" % (time.time() - T0))


if __name__ == "__main__":
    main()
