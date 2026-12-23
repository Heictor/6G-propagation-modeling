#!/usr/bin/env python3
"""Upload the four generated scenario PNGs to a temporary public host so the
Notion agent sandbox can download them."""
import os, json, uuid, urllib.request, urllib.error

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
FILES = [found[f] for f in NEED if f in found]

def multipart(fields, filepath):
    boundary = uuid.uuid4().hex
    payload = b""
    for k, v in fields.items():
        payload += ("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % (boundary, k, v)).encode()
    name = os.path.basename(filepath)
    payload += ("--%s\r\nContent-Disposition: form-data; name=\"fileToUpload\"; filename=\"%s\"\r\nContent-Type: image/png\r\n\r\n" % (boundary, name)).encode()
    payload += open(filepath, "rb").read() + b"\r\n"
    payload += ("--%s--\r\n" % boundary).encode()
    return payload, "multipart/form-data; boundary=" + boundary

def post(url, data, ctype, timeout=180):
    req = urllib.request.Request(url, data=data, method="POST",
                                 headers={"Content-Type": ctype, "User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, r.read().decode("utf-8", "replace")

def send_litterbox(p):
    data, ct = multipart({"reqtype": "fileupload", "time": "1h"}, p)
    st, body = post("https://litterbox.catbox.moe/resources/internals/api.php", data, ct)
    if st == 200 and body.strip().startswith("http"):
        return body.strip()
    raise RuntimeError("litterbox %s %s" % (st, body[:200]))

def send_tmpfiles(p):
    data, ct = multipart({}, p)
    st, body = post("https://tmpfiles.org/api/v1/upload", data, ct)
    j = json.loads(body)
    u = j["data"]["url"]
    return u.replace("tmpfiles.org/", "tmpfiles.org/dl/")

for p in FILES:
    name = os.path.basename(p)
    if not os.path.isfile(p):
        print("MISSING", name)
        continue
    print("FILE", name, os.path.getsize(p))
    try:
        from PIL import Image
        print("SIZE", name, Image.open(p).size)
    except Exception:
        pass
    for fn in (send_litterbox, send_tmpfiles):
        try:
            url = fn(p)
            print("URL", name, url)
            break
        except Exception as e:
            print("  fail", fn.__name__, repr(e)[:200])
print("=== sendfigs done ===")
