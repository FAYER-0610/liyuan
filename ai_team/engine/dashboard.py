"""Publish run state as JavaScript data files that ai_team/dashboard.html polls.

Browsers refuse fetch() on file:// pages but still run classic <script src> tags, so each
checkpoint writes `window.__LIYUAN__(...)` payloads the page re-injects every few seconds.
"""
from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from pathlib import Path

from engine.common import now, read_json, write_text

LIVE_TAIL_LINES = 40
LIVE_TAIL_BYTES = 24 * 1024
RUN_INDEX_LIMIT = 30


def _relative(path: str | None, home: Path) -> str | None:
    if not path:
        return None
    target = Path(path)
    if not target.exists():
        return None
    try:
        return Path(os.path.relpath(target, home)).as_posix()
    except ValueError:
        return None


def _tail(path: Path) -> list[str]:
    try:
        with path.open("rb") as handle:
            handle.seek(0, os.SEEK_END)
            size = handle.tell()
            handle.seek(max(0, size - LIVE_TAIL_BYTES))
            text = handle.read().decode("utf-8", errors="replace")
    except OSError:
        return []
    lines = [line.rstrip() for line in text.splitlines() if line.strip()]
    return [line[:400] for line in lines[-LIVE_TAIL_LINES:]]


def _record(record: dict, home: Path) -> dict:
    running = record.get("ended_at") is None
    log = record.get("log")
    live_path = Path(log).with_suffix(".live.log") if log else None
    row = {
        key: record.get(key) for key in (
            "node", "kind", "role", "provider", "model", "effort", "service_tier", "round", "started_at",
            "ended_at", "duration_seconds", "exit_code", "attempt", "error",
        )
    }
    row["running"] = running
    row["tokens"] = (record.get("usage") or {}).get("total_tokens") if isinstance(record.get("usage"), dict) else None
    row["outputs"] = [
        {"name": name, "href": href} for name, path in record.get("outputs", {}).items()
        if (href := _relative(path, home))
    ]
    row["inputs"] = [
        {"name": name, "href": href} for name, path in record.get("inputs", {}).items()
        if (href := _relative(path, home))
    ]
    row["prompt"] = _relative(record.get("prompt"), home)
    row["log"] = _relative(log, home)
    row["live"] = _tail(live_path) if running and live_path else []
    return row


NODE_ROLES = {
    "lead_plan": "lead", "creative": "creative", "architect": "architect", "lead_merge": "lead",
    "engineer": "engineer", "auditor": "auditor", "lead_summary": "lead", "lead_escalate": "lead",
}


def _records(state: dict, home: Path) -> list[dict]:
    rows = [_record(record, home) for record in state.get("records", [])]
    node = state.get("next_node")
    if state["status"] == "running" and node and not any(row["running"] for row in rows):
        # Runs started before live checkpoints only persist at node boundaries: show the node in flight.
        role = NODE_ROLES.get(node)
        spec = state["config"]["roles"].get(role, {}) if role else {}
        rows.append({
            "node": node, "kind": "agent" if role else "tool", "role": role, "provider": spec.get("provider"),
            "model": spec.get("model"), "effort": spec.get("effort"), "service_tier": spec.get("service_tier"),
            "round": state["round"], "started_at": state.get("updated_at"), "ended_at": None,
            "duration_seconds": None, "exit_code": None, "attempt": 1, "error": None, "running": True,
            "tokens": None, "outputs": [], "inputs": [], "prompt": None, "log": None, "live": [], "inferred": True,
        })
    return rows


def _audit(entry: dict, home: Path) -> dict:
    audit = entry["effective"]
    return {
        "round": entry["round"], "verdict": audit["verdict"], "total": audit["total"],
        "model_verdict": entry["model"]["verdict"], "overridden": entry.get("verdict_overridden", False),
        "route_to": audit.get("route_to"), "scores": audit["scores"], "hard_gates": audit["hard_gates"],
        "gate_overrides": entry.get("gate_overrides", {}), "feel_review": audit.get("feel_review", []),
        "defects": [
            {key: defect.get(key) for key in ("id", "severity", "owner", "fix_instruction")}
            | {"evidence": str(defect.get("evidence", ""))[:600]}
            for defect in audit.get("defects", [])
        ],
        "summary": audit.get("summary", ""),
        "json": _relative(entry.get("json"), home), "markdown": _relative(entry.get("markdown"), home),
    }


def _summary(state: dict) -> dict:
    audits = state.get("audits", [])
    last = audits[-1]["effective"] if audits else None
    return {
        "run_id": state["run_id"], "status": state["status"], "round": state["round"],
        "unit_key": state.get("unit_key"), "title": state["task"].strip().splitlines()[0][:80],
        "created_at": state.get("created_at"), "updated_at": state.get("updated_at"),
        "score": last["total"] if last else None, "verdict": last["verdict"] if last else None,
        "rating": state.get("user_rating"), "dry_run": state.get("dry_run", False),
    }


def payload(state: dict, home: Path, graph=None) -> dict:
    directory = home / "runs" / state["run_id"]
    walked = [
        {key: edge.get(key) for key in ("source", "target", "label", "reason", "round")}
        for edge in state.get("edges", [])
    ]
    artifacts = {
        name: href for name, path in state.get("artifacts", {}).items() if (href := _relative(path, home))
    }
    return {
        "generated_at": now(),
        "run": _summary(state) | {
            "task": state["task"], "next_node": state.get("next_node"),
            "pending_node": state.get("pending_node"), "failure": state.get("failure"),
            "decision": state.get("decision") if state["status"] == "awaiting_direction" else None,
            "actions": state.get("actions", []), "unauthorized_write": state.get("unauthorized_write", []),
            "max_rounds": state["config"]["quality"]["max_rounds"],
            "pass_score": state["config"]["quality"]["pass_score"],
            "report": _relative(str(directory / "report.md"), home),
        },
        "roles": {
            name: {key: spec.get(key) for key in ("provider", "model", "effort", "service_tier", "timeout_min")}
            for name, spec in state["config"]["roles"].items()
        },
        "records": _records(state, home),
        "audits": [_audit(entry, home) for entry in state.get("audits", [])],
        "edges": walked,
        "artifacts": artifacts,
    }


def run_index(home: Path) -> list[dict]:
    rows = []
    for path in (home / "runs").glob("*/run.json"):
        try:
            rows.append(_summary(read_json(path)))
        except (OSError, ValueError, KeyError):
            continue
    rows.sort(key=lambda row: row["run_id"], reverse=True)
    return rows[:RUN_INDEX_LIMIT]


def _script(data: dict) -> str:
    body = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    return f"window.__LIYUAN__&&window.__LIYUAN__({body});\n"


def publish(state: dict, home: Path, graph=None) -> None:
    """Write runs/<id>/status.js and runs/live.js; never let a dashboard error break a run."""
    try:
        home = home.resolve()
        directory = home / "runs" / state["run_id"]
        if not directory.is_dir():
            return
        data = payload(state, home, graph)
        data["index"] = run_index(home)
        write_text(directory / "status.js", _script(data))
        write_text(home / "runs" / "live.js", _script(data | {"live": True}))
    except Exception:  # noqa: BLE001 — the dashboard is advisory
        pass


def rebuild(home: Path) -> int:
    """Regenerate every run's status.js; live.js follows the most recently updated run."""
    home = home.resolve()
    states = []
    for path in (home / "runs").glob("*/run.json"):
        try:
            states.append(read_json(path))
        except (OSError, ValueError):
            continue
    index = run_index(home)
    for state in states:
        data = payload(state, home)
        data["index"] = index
        write_text(home / "runs" / state["run_id"] / "status.js", _script(data))
    if states:
        latest = max(states, key=lambda item: item.get("updated_at") or "")
        data = payload(latest, home)
        data["index"] = index
        write_text(home / "runs" / "live.js", _script(data | {"live": True}))
    return len(states)


def age(stamp: str | None) -> float:
    if not stamp:
        return 0.0
    return (datetime.now(timezone.utc) - datetime.fromisoformat(stamp)).total_seconds()
