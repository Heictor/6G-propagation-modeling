"""njr_lab_status.py
Update the Agent Scientific Lab dashboard (status.json) on the workstation.

Usage: python njr_lab_status.py '<json-actions>'
  json-actions is a list of [command, ...] entries matching the dashboard CLI:
    ["reset"]
    ["set", agent, status, task, pct]
    ["handoff", from, to, msg]
    ["log", agent, msg]
    ["artifact", label, value]
    ["gate", number, msg]
"""
import os, sys, json, glob, subprocess

def find_dash():
    home = os.path.expanduser("~")
    cands = [os.path.join(home, "Documents", "dashboard"),
             os.path.join(home, "dashboard"),
             os.path.join(home, "Documents", "agent_lab_dashboard")]
    for c in cands:
        if os.path.isfile(os.path.join(c, "status.py")):
            return c
    for root in (os.path.join(home, "Documents"), home):
        for p in glob.glob(os.path.join(root, "**", "status.py"), recursive=True):
            return os.path.dirname(p)
    return None

def main():
    dash = find_dash()
    print("dashboard:", dash)
    if not dash:
        print("FAIL: status.py not found")
        return
    sp = os.path.join(dash, "status.py")
    actions = json.loads(sys.argv[1]) if len(sys.argv) > 1 else []
    for a in actions:
        cmd = [sys.executable, sp] + [str(x) for x in a]
        r = subprocess.run(cmd, capture_output=True, text=True, cwd=dash)
        print(">", a, "->", r.returncode, (r.stdout or "").strip()[:200], (r.stderr or "").strip()[:200])
    st = os.path.join(dash, "status.json")
    if os.path.isfile(st):
        d = json.load(open(st, encoding="utf-8"))
        print("--- status.json summary ---")
        for k in ("gate", "updated", "active", "open_items"):
            if k in d:
                print(k, "=", d[k])
        agents = d.get("agents", {})
        if isinstance(agents, dict):
            for name, v in agents.items():
                if isinstance(v, dict):
                    print(" ", name, v.get("status"), v.get("progress"), str(v.get("task"))[:80])

if __name__ == "__main__":
    main()
