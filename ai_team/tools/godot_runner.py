"""Run the rendered Windows Godot validation suites from WSL."""
from __future__ import annotations

import argparse
import difflib
import json
import re
import subprocess
import sys
import time
from pathlib import Path

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from engine.common import TEAM_HOME, read_json, write_json

CONSOLE = "tools/godot/Godot_v4.7.2-stable_win64_console.exe"
SPEAR_BASELINE = "voxel_spike/evidence/baselines/spear_validated_20261125.txt"
# 已知波动的计数：比较时排除，原始值仍记录。回放友军误伤计数已在 run 20261127t110741z-627fd71c
# 修成确定性（6 次运行全为 187/19/28/16，用户于 2026-11-28 批准），所以现在为空，盾矛卫逐字比较。
NOISY_COUNTS: dict[str, tuple[str, ...]] = {}


def normalize_spear(lines: list[str]) -> list[str]:
    out = []
    for line in lines:
        for prefix, keys in NOISY_COUNTS.items():
            if line.startswith("VALIDATED " + prefix):
                for key in keys:
                    line = re.sub(r'"%s":\d+' % key, '"%s":<noisy>' % key, line)
        out.append(line)
    return out
UNITS = "voxel_spike/godot/scripts/data/units.gd"
BASE_SUITES = ("shield_spear", "crossbow", "light_cav")
DICTIONARY_TOKEN = re.compile(r'''"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|#[^\r\n]*|[{}]''')


def registered(root: Path, unit_key: str) -> bool:
    text = (root / UNITS).read_text(encoding="utf-8")
    section = re.split(r"(?m)^const REGIMENTS\s*:?=\s*\{", text, maxsplit=1)
    if len(section) != 2:
        raise ValueError(f"No REGIMENTS dictionary in {UNITS}")
    entries = section[1]
    depth = 1
    for token in DICTIONARY_TOKEN.finditer(entries):
        value = token[0]
        if value == "{":
            depth += 1
        elif value == "}":
            depth -= 1
            if depth == 0:
                break
        elif depth == 1 and value in {f'"{unit_key}"', f"'{unit_key}'"}:
            if entries[token.end():].lstrip().startswith(":"):
                return True
    return False


def windows_path(root: Path, path: Path) -> str:
    return subprocess.check_output(["wslpath", "-w", str(path)], cwd=root, text=True).strip()


def validated_lines(text: str) -> list[str]:
    return [line for line in text.splitlines() if line.startswith("VALIDATED ")]


def run_suite(root: Path, output_dir: Path, key: str, timeout: float) -> dict:
    output = output_dir / f"{key}.json"
    log = output_dir / f"{key}.log"
    started = time.monotonic()
    command = []
    with log.open("wb") as stream:
        try:
            command = [
                str(root / CONSOLE), "--path", windows_path(root, root / "voxel_spike/godot"),
                "--audio-driver", "Dummy", "--", "--validate=1",
                f"--output={windows_path(root, output)}",
            ]
            if key != "shield_spear":
                command.append(f"--regiment={key}")
            exit_code = subprocess.run(
                command, cwd=root, stdout=stream, stderr=subprocess.STDOUT, timeout=timeout,
            ).returncode
        except subprocess.TimeoutExpired:
            stream.write(f"\nValidation timed out after {timeout:g} seconds\n".encode())
            exit_code = 124
        except (OSError, subprocess.CalledProcessError) as error:
            stream.write(f"\n{error}\n".encode())
            exit_code = 127
    lines = validated_lines(log.read_text(encoding="utf-8", errors="replace"))
    return {
        "regiment": key, "command": command, "exit_code": exit_code, "skipped": False,
        "validated_count": len(lines), "validated_lines": lines, "log": str(log),
        "output": str(output), "duration_seconds": round(time.monotonic() - started, 3),
    }


def validate(
    root: Path, output_dir: Path, unit_key: str, baselines_path: Path, *,
    record_baselines: bool = False, timeout: float = 600,
) -> dict:
    root, output_dir = root.resolve(), output_dir.resolve()
    output_dir.mkdir(parents=True, exist_ok=True)
    if not re.fullmatch(r"[a-z][a-z0-9_]*", unit_key):
        raise ValueError(f"Invalid regiment key: {unit_key}")
    extra_registered = unit_key in BASE_SUITES or registered(root, unit_key)
    baseline = (root / SPEAR_BASELINE).read_text(encoding="utf-8").splitlines()
    if not baseline or any(not line.startswith("VALIDATED ") for line in baseline):
        raise ValueError(f"Invalid shield spear baseline: {SPEAR_BASELINE}")
    minimums = read_json(baselines_path)["minimum_validated_lines"] if baselines_path.is_file() else {}
    results = [run_suite(root, output_dir, key, timeout) for key in BASE_SUITES]
    spear = results[0]
    spear["identical"] = normalize_spear(spear["validated_lines"]) == normalize_spear(baseline)
    spear["noisy_counts_excluded"] = {k: list(v) for k, v in NOISY_COUNTS.items()}
    spear["differences"] = list(difflib.unified_diff(
        normalize_spear(baseline), normalize_spear(spear["validated_lines"]), fromfile=SPEAR_BASELINE, tofile=spear["log"], lineterm="",
    ))
    observed = {}
    for result in results[1:]:
        key = result["regiment"]
        if record_baselines and result["exit_code"] == 0 and result["validated_count"] > 0:
            observed[key] = result["validated_count"]
        minimum = observed.get(key, minimums.get(key))
        result["minimum_validated_lines"] = minimum
        result["count_pass"] = minimum is not None and result["validated_count"] >= minimum > 0
    if unit_key not in BASE_SUITES:
        if extra_registered:
            results.append(run_suite(root, output_dir, unit_key, timeout))
        else:
            results.append({"regiment": unit_key, "skipped": True, "reason": "Not registered in units.gd"})
    if observed:
        write_json(baselines_path, {"minimum_validated_lines": minimums | observed})
    for row in results:
        if not row["skipped"]:
            row["pass"] = row["exit_code"] == 0 and row["validated_count"] > 0 and (
                row.get("identical", True) and row.get("count_pass", True)
            )
    return {"pass": all(row.get("pass", row["skipped"]) for row in results), "suites": results}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=TEAM_HOME.parent)
    parser.add_argument("--unit-key", required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--baselines", type=Path, default=TEAM_HOME / "config/baselines.json")
    parser.add_argument("--record-baselines", action="store_true")
    parser.add_argument("--timeout", type=float, default=600)
    args = parser.parse_args()
    try:
        result = validate(args.repo_root, args.output_dir, args.unit_key, args.baselines,
                          record_baselines=args.record_baselines, timeout=args.timeout)
    except (OSError, ValueError, KeyError) as error:
        result = {"pass": False, "error": str(error), "suites": []}
    write_json(args.output_dir / "godot_validate.json", result)
    print(json.dumps(result, ensure_ascii=False))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
