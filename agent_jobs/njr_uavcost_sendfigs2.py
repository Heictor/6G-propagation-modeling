#!/usr/bin/env python3
import os, json, uuid, urllib.request

ROOT = os.path.join(r"C:\Users\Heictor\.notion-job-runner\work", "uavcost")
NEED = ["Fig1_Scenarios_2D.png", "Fig2_Scenarios_3D.png",
        "Fig3_SINR_Slice_30m.png", "Fig4_SINR_VolumeField.png",
        "Fig1_power_by_method.png", "Fig2_switches_vs_dft.png", "Fig3_altitude.png"]
found = {}
for d, _, fs in os.walk(ROOT):
    for f in fs:
        if f in NEED:
            p = os.path.join(d, f)
            if f not in found or os.path.getmtime(p) > os.path.getmtime(found[f]):
                found[f] = p

def post_tmpfiles(p):
    boundary = uuid.uuid4().hex
    name = os.path.basename(p)
    payload = b""
    payload += ("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"%s\"\r\nContent-Type: image/png\r\n\r\n" % (boundary, name)).encode()
    payload += open(p, "rb").read() + b"\r\n"
    payload += ("--%s--\r\n" % boundary).encode()
    req = urllib.request.Request("https://tmpfiles.org/api/v1/upload", data=payload, method="POST",
                                 headers={"Content-Type": "multipart/form-data; boundary=" + boundary,
                                          "User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=180) as r:
        body = r.read().decode("utf-8", "replace")
    j = json.loads(body)
    u = j["data"]["url"]
    return u.replace("tmpfiles.org/", "tmpfiles.org/dl/")

for f in NEED:
    p = found.get(f)
    if not p:
        print("MISSING", f)
        continue
    try:
        from PIL import Image
        size = Image.open(p).size
    except Exception:
        size = None
    print("FILE", f, os.path.getsize(p), size)
    for attempt in range(3):
        try:
            url = post_tmpfiles(p)
            print("URL", f, url)
            break
        except Exception as e:
            print("  fail", attempt, repr(e)[:200])
print("=== sendfigs2 done ===")
