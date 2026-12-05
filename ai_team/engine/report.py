"""Render the recorded timeline, artifacts and workflow decisions."""
from __future__ import annotations

import os
from pathlib import Path
from urllib.parse import quote

from engine.common import write_text


def cell(value) -> str:
    return ("—" if value is None else str(value)).replace("|", "&#124;").replace("\n", "<br>")


def artifact_link(link: str, directory: Path, label: str | None = None) -> str:
    target = Path(link)
    return f"[{label or target.name}]({quote(os.path.relpath(target, directory))})"


def next_commands(state: dict) -> list[str]:
    run_id = state["run_id"]
    prefix = "python3 ai_team/run_team.py"
    if run_id.startswith("retro/"):
        return [f"{prefix} retro"] if state["status"] == "failed" else []
    match state["status"]:
        case "awaiting_direction":
            return [f'{prefix} resume {run_id} --direction "你的批示"']
        case "awaiting_final_approval":
            return [f"{prefix} approve {run_id}", f'{prefix} reject {run_id} --notes "你的意见"',
                    f"{prefix} rollback {run_id}"]
        case "failed":
            return [f"{prefix} show {run_id}", f"{prefix} rollback {run_id}"] if state["artifacts"].get(
                "snapshot_manifest") else [f"{prefix} show {run_id}"]
        case "archived" | "rejected":
            return [f"{prefix} rate {run_id} <1-10>", f"{prefix} rollback {run_id}"]
        case "rolled_back":
            return [f"{prefix} rate {run_id} <1-10>"]
        case _:
            return [f"{prefix} show {run_id}"]


def render(state: dict, directory: Path, graph) -> Path:
    lines = [
        f"# 《砾垣》团队运行 {state['run_id']}", "", f"- 状态 **{state['status']}**",
        f"- 轮次 {state['round']}", f"- 兵种 {state.get('unit_key', '—')}",
        f"- 任务 {state['task']}", f"- [状态图](graph.mmd) · [运行记录](run.json)",
    ]
    if state["dry_run"]:
        lines.append("- Dry run。模型输出及 Godot 验证结果为模拟数据。")
    if state.get("user_rating") is not None:
        lines.append(f"- 用户评分 {state['user_rating']}/10")
    if state.get("failure"):
        error = state["failure"]
        lines += ["", "## 失败", "", f"- {error['node']} / {error['step']}",
                  f"- {error['error']}", f"- 修法 {error['suggested_fix']}"]
    if state["status"] == "awaiting_direction":
        decision = state["decision"]
        lines.extend(["", "## 待批示", "", decision["reason"], ""])
        lines.extend(f"- {question}" for question in decision["questions"])
    if commands := next_commands(state):
        lines += ["", "## 下一步", ""]
        lines.extend(f"- `{command}`" for command in commands)
    lines += [
        "", "## 节点时间线", "",
        "| 轮次 | 节点 | 角色 / Provider / Model / Effort | 开始 UTC | 结束 UTC | 秒 | 退出码 | 产物与日志 |",
        "| ---: | --- | --- | --- | --- | ---: | ---: | --- |",
    ]
    for record in state["records"]:
        model = " / ".join(str(record[key]) for key in ("role", "provider", "model", "effort") if record[key])
        paths = [artifact_link(path, directory) for path in record["outputs"].values() if Path(path).is_file()]
        paths += [artifact_link(record[key], directory, key) for key in ("prompt", "log") if record.get(key)
                  and Path(record[key]).is_file()]
        fields = [record["round"], record["node"], model or record["kind"], record["started_at"],
                  record["ended_at"], record["duration_seconds"], record["exit_code"], ", ".join(paths) or "—"]
        lines.append("| " + " | ".join(cell(value) for value in fields) + " |")
    for entry in state["audits"]:
        audit = entry["effective"]
        filelinks = " · ".join(artifact_link(entry[key], directory) for key in ("json", "markdown"))
        lines += ["", f"## 第 {entry['round']} 轮审计", "",
                  f"**{audit['verdict']} · {audit['total']}/100** · {filelinks}", ""]
        if entry["verdict_overridden"]:
            lines += [f"引擎改判 {entry['model']['verdict']} → {audit['verdict']}。"]
        lines.extend(f"- {name} · {score}/20" for name, score in audit["scores"].items())
        for name, passed in audit["hard_gates"].items():
            reason = entry["gate_overrides"].get(name)
            lines.append(f"- {name} · {'PASS' if passed else 'FAIL'}" + (f" · {reason}" if reason else ""))
        feel = audit.get("feel_review", [])
        if feel:
            passed_count = sum(1 for item in feel if item["passed"])
            lines += ["", f"手感逐条验收 {passed_count}/{len(feel)} 通过：", ""]
            lines.extend(f"- {'✓' if item['passed'] else '✗'} {cell(item['rule'])} · {cell(item['evidence'])}" for item in feel)
    if state["unauthorized_write"]:
        lines += ["", "## 节点执行期间的非授权写入", ""]
        for entry in state["unauthorized_write"]:
            lines.append(f"- R{entry['round']} {entry['node']} · " + ", ".join(entry["files"]))
    lines += ["", "## 路由", ""]
    for edge in state["edges"]:
        lines.append(f"- R{edge['round']} `{edge['source']}` → `{edge['target']}` · {edge['label']} · {edge['reason']}")
    if state["actions"]:
        lines += ["", "## 用户操作", ""]
        for action in state["actions"]:
            files = [artifact_link(action[key], directory) for key in ("direction", "notes") if action.get(key)]
            lines.append(f"- {action['at']} · {action['action']}" + (" · " + " · ".join(files) if files else ""))
    write_text(directory / "graph.mmd", graph.mermaid(state))
    destination = directory / "report.md"
    write_text(destination, "\n".join(lines) + "\n")
    return destination
