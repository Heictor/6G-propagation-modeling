"""njr_lab_status.py
Update the Agent Scientific Lab dashboard (status.json) on the workstation.

Usage: python njr_lab_status.py "<cmd>" "<cmd>" ...
Each cmd is pipe-delimited:
  reset
  set|agent|status|task|pct
  handoff|from|to|msg
  log|agent|msg
  artifact|label|value
  gate|number|msg
Commands are executed through the dashboard's own status.py.
"""
import os, sys, glob, subprocess

def find_dash():
    home = os.path.expanduser("~")
    for c in [os.path.join(home, "Documents", "dashboard"),
              os.path.join(home, "dashboard"),
              os.path.join(home, "Documents", "agent_lab_dashboard")]:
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
    for raw in sys.argv[1:]:
        parts = [p for p in raw.split("|")]
        cmd = [sys.executable, sp] + parts
        r = subprocess.run(cmd, capture_output=True, text=True, cwd=dash)
        print(">", parts[:3], "->", r.returncode, (r.stdout or "").strip()[:160], (r.stderr or "").strip()[:160])
    st = os.path.join(dash, "status.json")
    if os.path.isfile(st):
        import json
        d = json.load(open(st, encoding="utf-8"))
        print("--- status.json ---")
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
