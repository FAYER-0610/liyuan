"""Check changed files for deprecated terms, credentials and unit-specific branches."""
from __future__ import annotations

import argparse
import json
import re
import sys
from os import environ
from pathlib import Path, PurePosixPath

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from engine.common import SECRET_ENV, TEAM_HOME, read_json, write_json

DEPRECATED = re.compile(r"水墨|墨气|玄墨|墨色|墨韵|泼墨|ink-wash|ink_wash|inkwash", re.I)
CREDENTIAL = re.compile(
    r"\bsk-[a-z0-9_-]{16,}|\b[A-Z0-9_]*API_KEY\s*=|BEGIN [^\r\n]*PRIVATE KEY",
    re.I,
)
PRIVATE_KEY = re.compile(r"-----BEGIN [^\r\n]*PRIVATE KEY-----.*?(?:-----END [^\r\n]*PRIVATE KEY-----|\Z)", re.S)
SCRIPTS = PurePosixPath("voxel_spike/godot/scripts")


def is_env(path: PurePosixPath) -> bool:
    name = path.name.lower()
    return name == ".env" or name.startswith(".env.")


def redact(text: str) -> str:
    def redact_block(match):
        return "\n".join("<redacted private key>" for _ in match[0].split("\n"))

    text = PRIVATE_KEY.sub(redact_block, text)
    for name in SECRET_ENV:
        value = environ.get(name)
        if value:
            text = text.replace(value, "<redacted>")
    text = re.sub(r'(?i)\bsk-[a-z0-9_-]{16,}', "<redacted>", text)
    return re.sub(r"(?im)(\b[A-Z0-9_]*(?:API_KEY|BASE_URL)\s*=)[^\r\n]*", r"\1<redacted>", text)


def watched_path(root: Path, path: str) -> Path:
    relative = PurePosixPath(path)
    if relative.is_absolute() or not relative.parts or ".." in relative.parts:
        raise ValueError(f"Invalid repository-relative path: {path!r}")
    absolute = root / relative
    if absolute.resolve() != absolute:
        raise ValueError(f"Symlinks are unsupported in watched paths: {path}")
    return absolute


def scan(root: Path, changes: dict, unit_key: str) -> dict:
    if not unit_key:
        raise ValueError("unit_key is required")
    hits = []

    def add(rule: str, filename: str, line: int | None, content: str):
        hits.append({"rule": rule, "file": filename, "line": line, "content": content})

    for change in changes["files"]:
        filename = change["path"]
        path = watched_path(root, filename)
        relative = PurePosixPath(filename)
        if is_env(relative):
            add("secret", filename, None, f"{change['status']} environment file")
            continue
        if change["status"] == "deleted":
            continue
        raw = path.read_bytes()
        if b"\0" in raw:
            continue
        try:
            content = raw.decode("utf-8-sig")
        except UnicodeDecodeError:
            continue
        script_path = relative.relative_to(SCRIPTS) if relative.is_relative_to(SCRIPTS) else None
        shared_script = bool(script_path and script_path.parts and script_path.parts[0] not in {"data", "tests"})
        safe_lines = redact(content).splitlines()
        for index, line in enumerate(content.splitlines(), 1):
            deprecated = DEPRECATED.search(line)
            credential = CREDENTIAL.search(line)
            unit_branch = shared_script and unit_key in line
            if not (deprecated or credential or unit_branch):
                continue
            display = "<redacted>" if credential or index > len(safe_lines) else safe_lines[index - 1]
            if deprecated:
                add("deprecated_ink_wash", filename, index, display)
            if credential:
                add("secret", filename, index, display)
            if unit_branch:
                add("unit_branch", filename, index, display)
    return {"pass": not hits, "hits": hits}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=TEAM_HOME.parent)
    parser.add_argument("--changed-files", type=Path, required=True)
    parser.add_argument("--unit-key", required=True)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        result = scan(args.repo_root.resolve(), read_json(args.changed_files), args.unit_key)
    except (OSError, ValueError, KeyError) as error:
        result = {"pass": False, "hits": [], "error": redact(str(error))}
    if args.output:
        write_json(args.output, result)
    print(json.dumps(result, ensure_ascii=False))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
