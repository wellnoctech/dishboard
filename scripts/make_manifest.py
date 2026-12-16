#!/usr/bin/env python3
"""Writes latest.json for a counter release.

usage: make_manifest.py VERSION INSTALLER URL OUT [NOTES_FILE] [MIN_SUPPORTED]
"""
import datetime
import hashlib
import json
import pathlib
import sys

version, installer, url, out = sys.argv[1:5]
notes = pathlib.Path(sys.argv[5]).read_text().strip() if len(sys.argv) > 5 else ""
min_supported = sys.argv[6] if len(sys.argv) > 6 else ""

h = hashlib.sha256()
with open(installer, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)

manifest = {
    "version": version,
    "url": url,
    "sha256": h.hexdigest(),
    "notes": notes,
    "published": datetime.date.today().isoformat(),
}
if min_supported:
    manifest["minSupported"] = min_supported
pathlib.Path(out).write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
