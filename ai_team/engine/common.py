from __future__ import annotations

import json
import os
import tempfile
from datetime import datetime, timezone
from pathlib import Path

import yaml

TEAM_HOME = Path(__file__).resolve().parents[1]
ROLES = ("lead", "creative", "architect", "engineer", "auditor")
SECRET_ENV = {
    "ANTHROPIC_API_KEY", "OPENAI_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY",
    "ANTHROPIC_BASE_URL", "OPENAI_BASE_URL", "GOOGLE_GEMINI_BASE_URL",
}


def now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def read_json(path: Path):
    def invalid_constant(value):
        raise ValueError(f"Invalid JSON value: {value}")

    return json.loads(path.read_text(encoding="utf-8"), parse_constant=invalid_constant)


def write_text(path: Path, value: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as handle:
        temporary = Path(handle.name)
        try:
            handle.write(value)
            handle.close()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def write_json(path: Path, value) -> None:
    write_text(path, json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n")


def load_config(home: Path = TEAM_HOME) -> dict:
    with (home / "config/team.yaml").open(encoding="utf-8") as handle:
        config = yaml.safe_load(handle)
    config["repo_root"] = str(Path(config["repo_root"]).resolve(strict=True))
    for role in ROLES:
        spec = config["roles"][role]
        for key in ("provider", "model", "effort", "timeout_min", "prompt"):
            if not spec.get(key):
                raise ValueError(f"roles.{role}.{key} is required")
        if spec["provider"] not in {"claude", "codex", "agy"} or spec["timeout_min"] <= 0:
            raise ValueError(f"Invalid provider or timeout for {role}")
    quality = config["quality"]
    if type(quality["max_rounds"]) is not int or quality["max_rounds"] < 1:
        raise ValueError("quality.max_rounds must be a positive integer")
    if not 0 <= quality["pass_score"] <= 100:
        raise ValueError("quality.pass_score must be between 0 and 100")
    return config


def cli_environment() -> dict[str, str]:
    return {key: value for key, value in os.environ.items() if key not in SECRET_ENV}
