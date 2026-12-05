#!/usr/bin/env python3
"""Run and review the unit-development team."""
from __future__ import annotations

import argparse
import asyncio
import fcntl
import json
import re
import secrets
import sys
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path

from engine.common import TEAM_HOME, load_config, now, read_json, write_json, write_text
from engine.graph import NodeError
from engine.providers import Fake
from engine import dashboard
from engine.report import render
from engine.team_graph import Team, new_state
from tools import snapshot, weekly_retro
from tools.static_guard import redact


def run_directory(run_id: str) -> Path:
    if not re.fullmatch(r"[a-z0-9_-]+", run_id):
        raise ValueError("Invalid run ID")
    return TEAM_HOME / "runs" / run_id


@contextmanager
def lock_runs():
    directory = TEAM_HOME / "runs"
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / ".workflow.lock").open("a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def open_run(run_id: str) -> tuple[Team, dict]:
    directory = run_directory(run_id)
    state = read_json(directory / "state.json")
    return Team(TEAM_HOME, directory, state["config"], fake=Fake() if state["dry_run"] else None), state


def display(team: Team, state: dict) -> int:
    path = render(state, team.directory, team.graph)
    print(f"{state['run_id']}  {state['status']}  {path}")
    if state.get("failure"):
        failure = state["failure"]
        print(f"{failure['node']} / {failure['step']}: {failure['error']}", file=sys.stderr)
    return int(state["status"] == "failed")


def execute(team: Team, state: dict) -> int:
    try:
        asyncio.run(team.run(state))
    except KeyboardInterrupt:
        close_open_records(state, "Interrupted by user")
        state.update(status="failed", failure={
            "node": state["next_node"], "step": "interrupted", "error": "Interrupted by user",
            "suggested_fix": "Review the artifacts and round-one snapshot before starting again.",
        })
        team.checkpoint(state)
        display(team, state)
        return 130
    return display(team, state)


def close_open_records(state: dict, reason: str) -> None:
    for record in state["records"]:
        if record.get("ended_at") is None:
            record.update(ended_at=now(), exit_code=130, error=reason)
            started = datetime.fromisoformat(record["started_at"])
            record["duration_seconds"] = round((datetime.now(timezone.utc) - started).total_seconds(), 3)


def continue_run(team: Team, state: dict, note: str | None) -> int:
    """Re-enter the graph at the node that was running when the run stopped; snapshots are kept."""
    if state["status"] != "failed":
        raise ValueError("continue requires a failed or interrupted run")
    close_open_records(state, "Superseded by continue")
    failure = state.pop("failure", None) or {}
    text = note or "上次在这个节点中途停止。仓库里保留着上次的半成品改动，先核对实盘文件再接着做，不要从头重写，也不要回滚它们。"
    state["task"] += f"\n\n## 续跑说明（{now()}，从 {state['next_node']} 继续）\n\n{text}\n"
    state["actions"].append({"action": "continue", "at": now(), "from": state["next_node"],
                             "previous_failure": failure.get("step")})
    state["status"] = "running"
    team.checkpoint(state)
    return execute(team, state)


def archive(team: Team, state: dict) -> None:
    if state["status"] != "awaiting_final_approval":
        raise ValueError("approve requires awaiting_final_approval")
    date = now()[:10]
    unit = state["unit_key"]
    first, final = state["audits"][0]["effective"]["total"], state["audits"][-1]["effective"]["total"]
    path = TEAM_HOME / "memory/run_log.md"
    existing = path.read_text(encoding="utf-8") if path.is_file() else ""
    marker = f"| {state['run_id']} |"
    if not any(marker in line for line in existing.splitlines()):
        if not existing:
            existing = "| 日期（UTC） | Run ID | 兵种 | 首轮分 | 最终分 | 轮数 |\n| --- | --- | --- | ---: | ---: | ---: |\n"
        row = f"| {date} | {state['run_id']} | {unit} | {first} | {final} | {state['round']} |"
        write_text(path, existing.rstrip("\n") + "\n" + row + "\n")
    state.update(status="archived", pending_node=None, next_node=None)
    state["actions"].append({"action": "approve", "at": now()})


def reject(team: Team, state: dict, notes: str) -> None:
    if state["status"] != "awaiting_final_approval":
        raise ValueError("reject requires awaiting_final_approval")
    path = team.directory / "user_rejection.md"
    write_text(path, "# 用户驳回意见\n\n" + notes + "\n")
    state["artifacts"]["user_rejection"] = str(path)
    state.update(status="rejected", pending_node=None, next_node=None)
    state["actions"].append({"action": "reject", "at": now(), "notes": str(path)})


def rollback(team: Team, state: dict, confirmed: bool) -> int:
    directory = team.directory / "snapshot/round1"
    preview = snapshot.rollback(team.root, directory)
    print(json.dumps(preview, ensure_ascii=False, indent=2), flush=True)
    if preview["blocked"]:
        print("环境文件有变化。回滚已停止，环境文件内容不在快照中。", file=sys.stderr)
        return 1
    if not confirmed:
        print(f"执行回滚：python3 ai_team/run_team.py rollback {state['run_id']} --yes")
        return 0
    result = snapshot.rollback(team.root, directory, apply=True)
    if not result["applied"]:
        raise ValueError("Rollback did not apply")
    state.update(status="rolled_back", pending_node=None, next_node=None)
    state["actions"].append({"action": "rollback", "at": now(), "result": result})
    team.checkpoint(state)
    return display(team, state)


def retro() -> int:
    config = load_config()
    at = datetime.now(timezone.utc)
    runs = TEAM_HOME / "runs"
    parent = runs / "retro"
    date = str(at.date())
    directory = parent / f"{date}-{secrets.token_hex(3)}"
    stats = weekly_retro.summarize(runs, at=at)
    statistics = {"statistics_json": parent / f"{date}.statistics.json",
                  "statistics_markdown": parent / f"{date}.statistics.md"}
    write_json(statistics["statistics_json"], stats)
    write_text(statistics["statistics_markdown"], weekly_retro.markdown(stats))
    inputs = statistics | {f"run_{Path(path).parent.name}": Path(path) for path in stats["run_files"]}
    team = Team(TEAM_HOME, directory, config)
    state = new_state(f"retro/{directory.name}", "根据近七天运行产物复盘，写一处提示词改词提案。", config)
    proposal = parent / f"{date}.md"
    draft = directory / proposal.name
    try:
        asyncio.run(team.agent(state, "retro", inputs, {"proposal": draft},
                               "引用评分与缺陷证据，写出原文、替换文本、预期收益与团队记忆草案。"))
        if state["unauthorized_write"]:
            raise NodeError("retro", "watch_paths", "Watched files changed during the retro node",
                            "Review unauthorized_write in run.json before running the retro again.")
        write_text(proposal, draft.read_text(encoding="utf-8"))
        state.update(status="completed", next_node=None)
    except NodeError as error:
        state.update(status="failed", failure=error.details)
    team.checkpoint(state)
    print(proposal if state["status"] == "completed" else state["failure"]["error"])
    return display(team, state)


NODE_NAMES = {
    "lead_plan": "拆解任务", "creative": "创意方案", "architect": "架构与数值", "lead_merge": "裁决合稿",
    "human_direction": "你定方向", "snapshot": "仓库快照", "engineer": "工程实现", "diff": "改动对账",
    "static_guard": "静态扫描", "godot_validate": "Godot 验证", "auditor": "质量审计",
    "lead_summary": "交付简报", "lead_escalate": "升级裁决", "human_final": "你来审批",
}
ROLE_NAMES = {"lead": "负责人", "creative": "创意策划", "architect": "架构数值", "engineer": "工程实现", "auditor": "检查员"}


def _clock(seconds: float) -> str:
    seconds = max(0, int(seconds))
    return f"{seconds // 3600}:{seconds % 3600 // 60:02d}:{seconds % 60:02d}"


def watch(run_id: str | None, once: bool) -> int:
    """Redraw a compact live view from run.json and the streaming CLI logs."""
    import time

    while True:
        if run_id:
            path = run_directory(run_id) / "run.json"
        else:
            candidates = sorted((TEAM_HOME / "runs").glob("*/run.json"), key=lambda item: item.stat().st_mtime)
            if not candidates:
                print("还没有运行记录")
                return 1
            path = candidates[-1]
        state = read_json(path)
        lines = [f"《砾垣》团队 · {state['run_id']} · {state['status']} · 第 {state['round']} 轮 · "
                 f"{state.get('unit_key', '—')}", ""]
        live_tail: list[str] = []
        for record in state["records"]:
            name = NODE_NAMES.get(record["node"], record["node"])
            who = ROLE_NAMES.get(record.get("role") or "", "工具")
            if record.get("ended_at") is None:
                mark, spent = "▶", _clock(dashboard.age(record["started_at"]))
                if record.get("log"):
                    live_tail = dashboard._tail(Path(record["log"]).with_suffix(".live.log"))[-8:] or live_tail
            else:
                mark = "✓" if record["exit_code"] == 0 else "✗"
                spent = _clock(record.get("duration_seconds") or 0)
            lines.append(f" {mark} R{record['round']} {name:<10} {who:<6} {spent:>9}  {record.get('model') or ''}")
        for audit in state.get("audits", []):
            effective = audit["effective"]
            lines.append(f"\n 审计 R{audit['round']}：{effective['verdict']} {effective['total']}/100")
        if live_tail:
            lines += ["", " ── 实时输出 ──"] + [f"   {line[:140]}" for line in live_tail]
        lines += ["", f" 看板：{TEAM_HOME / 'dashboard.html'}   Ctrl+C 退出"]
        if once:
            print("\n".join(lines))
            return 0
        print("\033[2J\033[H" + "\n".join(lines), flush=True)
        if state["status"] != "running":
            return 0
        try:
            time.sleep(3)
        except KeyboardInterrupt:
            return 0


def parser() -> argparse.ArgumentParser:
    arg = argparse.ArgumentParser(description=__doc__)
    commands = arg.add_subparsers(dest="command", required=True)
    run = commands.add_parser("run")
    run.add_argument("task")
    run.add_argument("--dry-run", action="store_true")
    for name in ("resume", "continue", "approve", "reject", "rollback", "rate", "show"):
        command = commands.add_parser(name)
        command.add_argument("run_id")
        if name == "continue":
            command.add_argument("--note", help="给续跑节点的补充说明")
        if name == "resume":
            command.add_argument("--direction", required=True)
        if name == "reject":
            command.add_argument("--notes", required=True)
        if name == "rollback":
            command.add_argument("--yes", action="store_true")
        if name == "rate":
            command.add_argument("score", type=float, choices=[step / 2 for step in range(2, 21)], metavar="SCORE",
                                 help="1–10，可用半分，如 7.5")
    commands.add_parser("list")
    commands.add_parser("retro")
    commands.add_parser("dashboard", help="重建看板数据并打印 dashboard.html 路径")
    watch = commands.add_parser("watch", help="在终端里实时看团队谁在干活")
    watch.add_argument("run_id", nargs="?")
    watch.add_argument("--once", action="store_true")
    return arg


def main() -> int:
    args = parser().parse_args()
    try:
        if args.command == "list":
            for path in sorted((TEAM_HOME / "runs").glob("*/run.json"), reverse=True):
                row = read_json(path)
                print(f"{row['run_id']}  {row['status']}  R{row['round']}  {row.get('unit_key', '—')}  {row['task']}")
            return 0
        if args.command == "show":
            return display(*open_run(args.run_id))
        if args.command == "dashboard":
            count = dashboard.rebuild(TEAM_HOME)
            print(f"已更新 {count} 次运行的看板数据")
            print(f"浏览器打开：{TEAM_HOME / 'dashboard.html'}")
            return 0
        if args.command == "watch":
            return watch(args.run_id, args.once)
        with lock_runs():
            if args.command == "retro":
                return retro()
            if args.command == "run":
                if not args.task.strip():
                    raise ValueError("Task is empty")
                config = load_config()
                run_id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ").lower() + "-" + secrets.token_hex(4)
                directory = run_directory(run_id)
                directory.mkdir()
                team = Team(TEAM_HOME, directory, config, fake=Fake() if args.dry_run else None)
                return execute(team, new_state(run_id, args.task, config, args.dry_run))
            team, state = open_run(args.run_id)
            if args.command == "resume":
                if not args.direction.strip():
                    raise ValueError("Direction is empty")
                team.resume(state, args.direction)
                return execute(team, state)
            if args.command == "continue":
                return continue_run(team, state, args.note)
            if args.command == "rollback":
                return rollback(team, state, args.yes)
            if args.command == "approve":
                archive(team, state)
            elif args.command == "reject":
                if not args.notes.strip():
                    raise ValueError("Notes are empty")
                reject(team, state, args.notes)
            elif args.command == "rate":
                state["user_rating"] = args.score
                state["actions"].append({"action": "rate", "at": now(), "score": args.score})
            team.checkpoint(state)
            return display(team, state)
    except (OSError, ValueError, KeyError) as error:
        print(redact(str(error)), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
