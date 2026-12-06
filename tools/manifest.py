#!/usr/bin/env python3
"""Builds cc/manifest.json from cc/roles.json and the file hashes.

The computers compare these hashes with what they have installed and download what changed.
CI runs this after the tests pass, so only tested code reaches the computers.

  python3 tools/manifest.py           write cc/manifest.json
  python3 tools/manifest.py --check   fail if cc/manifest.json is out of date
"""
import json
import re
import sys
from pathlib import Path

CC = Path(__file__).resolve().parent.parent / "cc"
CODE = re.compile(r"^[A-Z]{5}$")


def content_hash(data: bytes) -> str:
    """Same as cc/waiste/lib/hash.lua."""
    h = 0
    for b in data:
        h = (h * 257 + b) % 2147483647
    return f"{h:08x}-{len(data)}"


def build() -> str:
    roles = json.loads((CC / "roles.json").read_text())
    paths = list(roles["core"])
    for code, role in roles["roles"].items():
        if not CODE.match(code):
            sys.exit(f"role code {code!r} must be 5 capital letters")
        for key in ("name", "title", "main"):
            if key not in role:
                sys.exit(f"role {code} has no {key}")
        paths += role.get("files", []) + [role["main"]]

    files = {}
    for path in sorted(set(paths)):
        f = CC / path
        if not f.is_file():
            sys.exit(f"missing file: cc/{path}")
        files[path] = content_hash(f.read_bytes())

    unused = sorted(
        str(p.relative_to(CC)) for p in (CC / "waiste").rglob("*.lua") if str(p.relative_to(CC)) not in files
    )
    if unused:
        sys.exit("files not used by any role: " + ", ".join(unused))

    version = content_hash("\n".join(f"{p}={h}" for p, h in files.items()).encode()).split("-")[0]
    manifest = {"version": version, "core": roles["core"], "roles": roles["roles"], "files": files}
    return json.dumps(manifest, indent=1, sort_keys=True) + "\n"


def main() -> None:
    out = CC / "manifest.json"
    text = build()
    if "--check" in sys.argv:
        if not out.exists() or out.read_text() != text:
            sys.exit("cc/manifest.json is out of date, run python3 tools/manifest.py")
        print("manifest up to date")
        return
    out.write_text(text)
    print(f"wrote cc/manifest.json, version {json.loads(text)['version']}")


if __name__ == "__main__":
    main()
