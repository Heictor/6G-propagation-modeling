#!/usr/bin/env python3
"""List the files inside one or more Zenodo records.

The two records behind the UAV-corridor cost paper are queried by default.
Read-only: prints the listing and writes nothing.

Usage:
    python njr_zenodo_list.py [record_id ...]
"""
import json
import sys
import urllib.request

DEFAULT_IDS = ["24943181", "24943239"]


def show(rid):
    url = "https://zenodo.org/api/records/%s" % rid
    print("=== record %s ===" % rid)
    try:
        with urllib.request.urlopen(url, timeout=40) as resp:
            data = json.load(resp)
    except Exception as exc:  # noqa: BLE001
        print("  fetch failed: %s" % exc)
        return
    meta = data.get("metadata", {})
    print("  title:   %s" % meta.get("title", ""))
    print("  version: %s" % meta.get("version", ""))
    files = data.get("files", [])
    print("  files:   %d" % len(files))
    for item in files:
        name = item.get("key") or item.get("filename") or "?"
        size = item.get("size") or 0
        chk = item.get("checksum") or ""
        print("    %-58s %9.1f MB  %s" % (name, size / 1e6, chk))
    print()


def main(argv):
    for rid in (argv or DEFAULT_IDS):
        show(rid)


if __name__ == "__main__":
    main(sys.argv[1:])
