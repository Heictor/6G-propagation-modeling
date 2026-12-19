#!/usr/bin/env python3
"""Install and verify the Python stack the figure rebuild needs."""
import subprocess
import sys

PKGS = ["numpy", "pandas", "matplotlib", "scipy", "h5py"]

print("interpreter: %s" % sys.executable)
print("version:     %s" % sys.version.split()[0])

for mod in PKGS:
    try:
        m = __import__(mod)
        print("  before  %-11s %s" % (mod, getattr(m, "__version__", "?")))
    except Exception:
        print("  before  %-11s MISSING" % mod)

cmd = [sys.executable, "-m", "pip", "install", "--disable-pip-version-check"] + PKGS
print("running: %s" % " ".join(cmd))
p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
print("pip exit %d" % p.returncode)
tail = (p.stdout or "").strip().splitlines()
for line in tail[-12:]:
    print("  | %s" % line)

print("after:")
ok = True
for mod in PKGS:
    try:
        m = __import__(mod)
        print("  %-11s %s" % (mod, getattr(m, "__version__", "?")))
    except Exception as exc:
        ok = False
        print("  %-11s STILL MISSING (%s)" % (mod, exc))
print("READY" if ok else "NOT READY")
