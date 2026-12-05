"""Snapshot watched files, report changes or restore a round-one snapshot."""
from __future__ import annotations

import argparse
import difflib
import hashlib
import json
import shutil
import stat
import sys
import tempfile
from pathlib import Path, PurePosixPath

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from engine.common import TEAM_HOME, load_config, read_json, write_json, write_text
from tools.static_guard import is_env, redact, watched_path

MANIFEST = "manifest.json"


def fingerprint(path: Path, *, environment: bool = False, info=None) -> dict:
    info = info if info is not None else path.stat()
    if environment:
        digest = hashlib.sha256(f"{info.st_mtime_ns}:{info.st_ctime_ns}:{info.st_size}:{info.st_ino}".encode())
    else:
        with path.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256")
    return {"sha256": digest.hexdigest(), "mode": stat.S_IMODE(info.st_mode), "metadata_only": environment}


def inventory(root: Path, config: dict) -> dict:
    results = {}

    def raise_walk_error(error: OSError):
        raise error

    def add(path: Path, info=None):
        relative = path.relative_to(root)
        name = relative.as_posix()
        if name not in results:
            results[name] = fingerprint(path, environment=is_env(relative), info=info)

    for name in config["watch_paths"]:
        path = watched_path(root, name)
        if path.is_dir():
            for directory, _, files in path.walk(on_error=raise_walk_error):
                for item in files:
                    entry = directory / item
                    info = entry.lstat()
                    if stat.S_ISLNK(info.st_mode):
                        raise ValueError(f"Symlinks are unsupported in watched paths: {entry}")
                    if stat.S_ISREG(info.st_mode):
                        add(entry, info)
        elif path.is_file():
            add(path)
    for pattern in config.get("watch_globs_extra", []):
        for candidate in root.glob(pattern):
            path = watched_path(root, candidate.relative_to(root).as_posix())
            if path.is_file():
                add(path)
    return dict(sorted(results.items()))


def take(root: Path, directory: Path, config: dict) -> dict:
    if directory.exists():
        raise FileExistsError(f"Snapshot already exists: {directory}")
    directory.mkdir(parents=True)
    try:
        files = inventory(root, config)
        for name, entry in files.items():
            if not entry["metadata_only"]:
                source, target = watched_path(root, name), directory / name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, target)
                if fingerprint(target) != entry:
                    raise RuntimeError(f"Watched file changed during snapshot: {name}")
        manifest = {
            "watch_paths": config["watch_paths"], "watch_globs_extra": config.get("watch_globs_extra", []),
            "files": files,
        }
        write_json(directory / MANIFEST, manifest)
    except Exception:
        shutil.rmtree(directory)
        raise
    return manifest


def compare(before: dict, after: dict) -> list[dict]:
    changes = []
    for name in sorted(before.keys() | after.keys()):
        old, new = before.get(name), after.get(name)
        if old != new:
            status = "modified" if old and new else "added" if new else "deleted"
            changes.append({"path": name, "status": status, "before": old, "after": new})
    return changes


def _text(data: bytes) -> list[str] | None:
    if b"\0" in data:
        return None
    try:
        return redact(data.decode("utf-8")).splitlines(keepends=True)
    except UnicodeDecodeError:
        return None


def _file_diff(root: Path, directory: Path, change: dict) -> str:
    name, old, new = change["path"], change["before"], change["after"]
    before = old["sha256"] if old else "-"
    after = new["sha256"] if new else "-"
    if is_env(PurePosixPath(name)):
        return f"Environment file {name} {change['status']} (metadata fingerprints {before} -> {after})\n"
    left = _text(watched_path(directory, name).read_bytes()) if old else []
    right = _text(watched_path(root, name).read_bytes()) if new else []
    if left is None or right is None:
        return f"Binary file {name} {change['status']} (SHA-256 {before} -> {after})\n"
    diff = [
        line if line.endswith("\n") else line + "\n\\ No newline at end of file\n"
        for line in difflib.unified_diff(
            left, right, fromfile=f"a/{name}" if old else "/dev/null",
            tofile=f"b/{name}" if new else "/dev/null",
        )
    ]
    if old and new and old["mode"] != new["mode"]:
        diff.insert(0, f"diff --git a/{name} b/{name}\nold mode {old['mode']:06o}\nnew mode {new['mode']:06o}\n")
    return "".join(diff)


def diff(root: Path, directory: Path, output_dir: Path) -> dict:
    manifest = read_json(directory / MANIFEST)
    changes = compare(manifest["files"], inventory(root, manifest))
    result = {"snapshot": str(directory / MANIFEST), "files": changes}
    write_json(output_dir / "changed_files.json", result)
    write_text(output_dir / "changes.diff", "".join(_file_diff(root, directory, row) for row in changes))
    return result


def rollback(root: Path, directory: Path, *, apply: bool = False) -> dict:
    manifest = read_json(directory / MANIFEST)
    changes = compare(manifest["files"], inventory(root, manifest))
    actions = {"restore": [], "delete": [], "blocked": []}
    for change in changes:
        name = change["path"]
        kind = "blocked" if is_env(PurePosixPath(name)) else "delete" if change["status"] == "added" else "restore"
        actions[kind].append(name)
    if not apply or actions["blocked"]:
        return {"applied": False, **actions}
    for name in actions["restore"]:
        source = watched_path(directory, name)
        if fingerprint(source) != manifest["files"][name]:
            raise ValueError(f"Snapshot file failed integrity check: {name}")
    for name in actions["delete"]:
        watched_path(root, name).unlink()
    for name in actions["restore"]:
        destination = watched_path(root, name)
        if destination.is_dir():
            for child in sorted(destination.rglob("*"), key=lambda path: -len(path.parts)):
                if child.is_dir():
                    child.rmdir()
            destination.rmdir()
        destination.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as handle:
            temporary = Path(handle.name)
        try:
            shutil.copy2(watched_path(directory, name), temporary)
            temporary.replace(destination)
        finally:
            temporary.unlink(missing_ok=True)
    return {"applied": True, **actions}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config-home", type=Path, default=TEAM_HOME)
    parser.add_argument("--repo-root", type=Path)
    subparsers = parser.add_subparsers(dest="command", required=True)
    for command in ("take", "diff", "rollback"):
        child = subparsers.add_parser(command)
        child.add_argument("snapshot_dir", type=Path)
        if command == "diff":
            child.add_argument("output_dir", type=Path)
        if command == "rollback":
            child.add_argument("--yes", action="store_true")
    args = parser.parse_args()
    config = load_config(args.config_home) if args.command == "take" or args.repo_root is None else {}
    root = (args.repo_root or Path(config["repo_root"])).resolve()
    directory = args.snapshot_dir.resolve()
    try:
        match args.command:
            case "take":
                result = take(root, directory, config)
            case "diff":
                result = diff(root, directory, args.output_dir.resolve())
            case "rollback":
                if args.yes:
                    print(json.dumps(rollback(root, directory), ensure_ascii=False), file=sys.stderr, flush=True)
                result = rollback(root, directory, apply=args.yes)
    except (OSError, ValueError, RuntimeError) as error:
        result = {"error": redact(str(error))}
    print(json.dumps(result, ensure_ascii=False))
    return int("error" in result or bool(result.get("blocked")))


if __name__ == "__main__":
    raise SystemExit(main())
