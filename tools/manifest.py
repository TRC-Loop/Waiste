#!/usr/bin/env python3
"""Builds cc/manifest.json from cc/roles.json and the file hashes.

The computers compare these hashes with what they have installed and download what changed.
CI runs this after the tests pass, so only tested code reaches the computers.

  python3 tools/manifest.py           write cc/manifest.json
  python3 tools/manifest.py --check   fail if cc/manifest.json is out of date
  python3 tools/manifest.py --commit SHA
      CI: the computers download the files from this commit instead of the branch. A commit's
      files never change, so a computer can't get new files next to an old manifest (or the
      other way round) while GitHub's cache catches up after a push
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


def build(commit: str | None = None) -> str:
    roles = json.loads((CC / "roles.json").read_text())
    paths = list(roles["core"])
    for code, role in roles["roles"].items():
        if not CODE.match(code):
            sys.exit(f"role code {code!r} must be 5 capital letters")
        for key in ("name", "title", "main"):
            if key not in role:
                sys.exit(f"role {code} has no {key}")
        paths += role.get("files", []) + [role["main"]]
    apps = roles.get("apps", {})
    for name, app in apps.items():
        if not re.fullmatch(r"[a-z][a-z0-9]{1,15}", name):
            sys.exit(f"app name {name!r} must be 2-16 lowercase letters/digits")
        for key in ("title", "main"):
            if key not in app:
                sys.exit(f"app {name} has no {key}")
        paths.append(app["main"])

    files = {}
    for path in sorted(set(paths)):
        f = CC / path
        if not f.is_file():
            sys.exit(f"missing file: cc/{path}")
        files[path] = content_hash(f.read_bytes())

    unused = sorted(
        str(p.relative_to(CC)) for folder in ("waiste", "apps") for p in (CC / folder).rglob("*.lua") if str(p.relative_to(CC)) not in files
    )
    if unused:
        sys.exit("files not used by any role: " + ", ".join(unused))

    version = content_hash("\n".join(f"{p}={h}" for p, h in files.items()).encode()).split("-")[0]
    manifest = {"version": version, "core": roles["core"], "roles": roles["roles"], "apps": apps, "files": files}
    if commit:
        if not re.fullmatch(r"[0-9a-f]{40}", commit):
            sys.exit(f"--commit needs a full commit id, got {commit!r}")
        manifest["commit"] = commit
    return json.dumps(manifest, indent=1, sort_keys=True) + "\n"


def main() -> None:
    out = CC / "manifest.json"
    commit = sys.argv[sys.argv.index("--commit") + 1] if "--commit" in sys.argv else None
    text = build(commit)
    if "--check" in sys.argv:
        current = json.loads(out.read_text()) if out.exists() else {}
        current.pop("commit", None)
        if current != json.loads(text):
            sys.exit("cc/manifest.json is out of date, run python3 tools/manifest.py")
        print("manifest up to date")
        return
    out.write_text(text)
    print(f"wrote cc/manifest.json, version {json.loads(text)['version']}")


if __name__ == "__main__":
    main()
