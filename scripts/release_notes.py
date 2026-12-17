#!/usr/bin/env python3
"""Prints the release notes for a version: its section of CHANGELOG.md, or
failing that the tag message with commit trailers removed.

usage: release_notes.py VERSION [TAG]
"""
import pathlib
import re
import subprocess
import sys

version = sys.argv[1]
tag = sys.argv[2] if len(sys.argv) > 2 else f"v{version}"
root = pathlib.Path(__file__).resolve().parent.parent

text = ""
log = root / "CHANGELOG.md"
if log.exists():
    m = re.search(rf"^## {re.escape(version)}\s*\n(.*?)(?=^## |\Z)", log.read_text(), re.S | re.M)
    if m:
        text = m.group(1).strip()

if not text:
    msg = subprocess.run(
        ["git", "tag", "-l", "--format=%(contents)", tag],
        capture_output=True, text=True, cwd=root,
    ).stdout
    keep = [
        l for l in msg.splitlines()
        if not re.match(r"(Co-Authored-By|Signed-off-by):", l, re.I) and "Generated with" not in l
    ]
    text = "\n".join(keep).strip()

print(text or f"DishBoard {version}")
