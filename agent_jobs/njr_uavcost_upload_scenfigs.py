#!/usr/bin/env python3
"""Upload the four standardized scenario/SINR PNGs to Notion as file uploads
and attach them to the manuscript page as image blocks."""
import os, json, uuid, urllib.request, urllib.error

WORK = r"C:\Users\Heictor\.notion-job-runner\work"
SRC = os.path.join(WORK, "uavcost", "fig_scen")
PAGE_ID = "d8b3d6db750e832b82f281eb90fa6ffc"
FILES = ["Fig1_Scenarios_2D.png", "Fig2_Scenarios_3D.png",
         "Fig3_SINR_Slice_30m.png", "Fig4_SINR_VolumeField.png"]
TOKEN = os.environ.get("NOTION_API_TOKEN", "")
print("NOTION_API_TOKEN present:", bool(TOKEN))
if not TOKEN:
    raise SystemExit("no token")
HDR = {"Authorization": "Bearer " + TOKEN, "Notion-Version": "2022-06-28",
       "Content-Type": "application/json"}

def call(url, method="GET", data=None, headers=None):
    req = urllib.request.Request(url, data=data, headers=headers or HDR, method=method)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")

uploads = []
for name in FILES:
    p = os.path.join(SRC, name)
    if not os.path.isfile(p):
        print("MISSING", name)
        continue
    size = os.path.getsize(p)
    st, body = call("https://api.notion.com/v1/file_uploads", "POST",
                    json.dumps({"filename": name, "content_type": "image/png"}).encode())
    print(name, size, "create", st)
    if st != 200:
        print(body[:400]); continue
    uid = json.loads(body)["id"]
    boundary = uuid.uuid4().hex
    data = open(p, "rb").read()
    payload = b""
    payload += ("--%s\r\n" % boundary).encode()
    payload += ('Content-Disposition: form-data; name="file"; filename="%s"\r\n' % name).encode()
    payload += b"Content-Type: image/png\r\n\r\n" + data + b"\r\n"
    payload += ("--%s--\r\n" % boundary).encode()
    h2 = {"Authorization": "Bearer " + TOKEN, "Notion-Version": "2022-06-28",
          "Content-Type": "multipart/form-data; boundary=" + boundary}
    st2, body2 = call("https://api.notion.com/v1/file_uploads/%s/send" % uid, "POST", payload, h2)
    print("  send", st2, body2[:200].replace("\n", " "))
    uploads.append((name, uid))

blocks = [{"object": "block", "type": "heading_2",
           "heading_2": {"rich_text": [{"type": "text", "text": {"content": "Standardized scenario and SINR figures (MATLAB, OSM Carto)"}}]}}]
for name, uid in uploads:
    blocks.append({"object": "block", "type": "image",
                   "image": {"type": "file_upload", "file_upload": {"id": uid},
                             "caption": [{"type": "text", "text": {"content": name}}]}})
if blocks:
    st3, body3 = call("https://api.notion.com/v1/blocks/%s/children" % PAGE_ID, "PATCH",
                      json.dumps({"children": blocks}).encode())
    print("append", st3, body3[:300].replace("\n", " "))
for name, uid in uploads:
    print("UPLOADED", name, uid)
