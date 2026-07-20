#!/usr/bin/env python3
"""Normalize shell scripts to LF line endings."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FILES = [
    "bin/ipabox",
    "scripts/artifact-naming.sh",
    "scripts/build-ios-local.sh",
    "scripts/build-android.sh",
    "scripts/build-cache-wsl.sh",
    "scripts/provision-android.sh",
    "scripts/common.sh",
    "scripts/sync-app.sh",
    "scripts/sync-groovy.sh",
    "scripts/ipabox/lib.sh",
    "scripts/guest/build-cache.sh",
    "scripts/guest/build-groove.sh",
    "scripts/guest/fix-xcode-components.sh",
    "scripts/guest/provision-toolchain.sh",
    "recipes/expo/ios.sh",
    "recipes/expo/android.sh",
]

for rel in FILES:
    p = ROOT / rel
    if not p.exists():
        print(f"missing: {rel}")
        continue
    data = p.read_bytes().replace(b"\r\n", b"\n").replace(b"\r", b"\n")
    p.write_bytes(data)
    print(f"fixed: {rel}")
