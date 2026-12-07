#!/usr/bin/env python3
"""Parse every inline JavaScript block and check source/Android asset parity."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "ritm" / "index.html"
ASSET = ROOT / "android" / "app" / "src" / "main" / "assets" / "index.html"

assert SOURCE.read_bytes() == ASSET.read_bytes(), "Android asset is stale; run build.sh to sync it"
node = shutil.which("node")
if not node:
    raise SystemExit("Node.js is required to syntax-check the embedded JavaScript")
html = SOURCE.read_text(encoding="utf-8")
scripts = [s for s in re.findall(r"<script\b[^>]*>(.*?)</script\s*>", html, re.I | re.S) if s.strip()]
with tempfile.TemporaryDirectory(prefix="ritm-js-check-") as temp:
    for index, script in enumerate(scripts):
        path = Path(temp) / f"inline-{index}.js"
        path.write_text(script, encoding="utf-8")
        subprocess.run([node, "--check", str(path)], check=True)
print(f"PASS: {len(scripts)} inline JavaScript blocks parse; Android asset matches canonical source")
