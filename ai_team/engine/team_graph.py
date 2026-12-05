"""Assemble the unit-development graph and enforce its artifact and quality contracts."""
from __future__ import annotations

import asyncio
import copy
import re
import time
from pathlib import Path

from engine import dashboard, schema
from engine.common import now, read_json, write_json, write_text
from engine.graph import NodeError, StateGraph
from engine.providers import Call, Fake, invoke
from tools import godot_runner, snapshot, static_guard

AGENTS = {
    "lead_plan": "lead", "creative": "creative", "architect": "architect", "lead_merge": "lead",
    "engineer": "engineer", "auditor": "auditor", "lead_summary": "lead", "lead_escalate": "lead",
}
ROUTE_ROLES = {"creative", "architect", "engineer"}
UNIT_KEY = re.compile(r"[a-z][a-z0-9_]*")


def new_state(run_id: str, task: str, config: dict, dry_run: bool = False) -> dict:
    return {
        "run_id": run_id, "task": task, "config": config, "dry_run": dry_run, "round": 1,
        "status": "running", "created_at": now(), "updated_at": now(), "next_node": "lead_plan",
        "records": [], "audits": [], "edges": [], "artifacts": {}, "actions": [],
        "unauthorized_write": [], "verdict_overridden": [], "pending_node": None,
    }


class Team:
    def __init__(self, home: Path, directory: Path, config: dict, *, fake: Fake | None = None,
                 validate_godot=None):
        self.home = home.resolve()
        self.directory = directory.resolve()
        self.config = config
        self.root = Path(config["repo_root"])
        self.fake = fake
        self.validate_godot = validate_godot or godot_runner.validate
        self.graph = self._build_graph()

    def _build_graph(self) -> StateGraph:
        graph = StateGraph("lead_plan", self.config["quality"]["max_rounds"])
        for node in AGENTS:
            async def action(state, name=node):
                await getattr(self, f"_{name}")(state)
            graph.add_node(node, "agent", action)
        for node in ("snapshot", "diff", "static_guard", "godot_validate"):
            graph.add_node(node, "tool", getattr(self, f"_{node}"))
        graph.add_node("human_direction", "approval", self._human_direction, approval_status="awaiting_direction")
        graph.add_node("human_final", "approval", self._human_final, approval_status="awaiting_final_approval")
        for source, target, label in (
            ("lead_plan", "creative", "TaskBrief"),
            ("lead_plan", "architect", "TaskBrief"),
            ("creative", "lead_merge", "CreativeProposal"),
            ("architect", "lead_merge", "TechAndBalanceSpec"),
            ("lead_merge", "human_direction", "decision and questions"),
            ("human_direction", "lead_merge", "user direction"),
            ("lead_merge", "snapshot", "ApprovedSpec and unit key"),
            ("snapshot", "engineer", "snapshot manifest and ApprovedSpec"),
            ("engineer", "diff", "ImplReport and repository changes"),
            ("diff", "static_guard", "changed files and unit key"),
            ("diff", "godot_validate", "unit key and repository changes"),
            ("static_guard", "auditor", "static guard findings"),
            ("godot_validate", "auditor", "Godot validation evidence"),
            ("auditor", "engineer", "audit report and engineering rework"),
            ("auditor", "creative", "audit report and design rework"),
            ("auditor", "architect", "audit report and architecture rework"),
            ("auditor", "lead_summary", "passing audit and evidence"),
            ("auditor", "lead_escalate", "unresolved audit defects"),
            ("lead_summary", "engineer", "audit rework after unauthorized write"),
            ("lead_summary", "creative", "audit design rework"),
            ("lead_summary", "architect", "audit architecture rework"),
            ("lead_summary", "lead_escalate", "final red line and audit defects"),
            ("lead_summary", "human_final", "FinalBrief and passing audit"),
            ("lead_escalate", "human_final", "FinalBrief and two options"),
        ):
            graph.add_edge(source, target, label)
        graph.fork("lead_plan", ("creative", "architect"), "lead_merge")
        graph.fork("diff", ("static_guard", "godot_validate"), "auditor")
        graph.require_once_per_round("engineer", "snapshot")
        graph.route("lead_merge", self._merge_route)
        graph.route("auditor", self._audit_route)
        graph.route("lead_summary", self._summary_route)
        return graph

    def checkpoint(self, state: dict) -> None:
        state["updated_at"] = now()
        write_json(self.directory / "state.json", state)
        write_json(self.directory / "run.json", state)
        dashboard.publish(state, self.home)

    async def run(self, state: dict) -> None:
        heartbeat = asyncio.create_task(self._heartbeat(state))
        try:
            await self.graph.run(state, self.checkpoint)
        finally:
            heartbeat.cancel()

    async def _heartbeat(self, state: dict, interval: float = 4.0) -> None:
        """Refresh the dashboard while long nodes run, so elapsed time and live logs keep moving."""
        while True:
            await asyncio.sleep(interval)
            dashboard.publish(state, self.home)

    def _round_dir(self, state: dict) -> Path:
        return self.directory / f"round{state['round']}"

    def _paths(self, state: dict, *keys: str) -> dict[str, Path]:
        artifacts = state["artifacts"]
        return {key: Path(artifacts[key]) for key in keys if key in artifacts}

    def _prior_audit(self, state: dict) -> dict[str, Path]:
        if state["audits"] and state["audits"][-1]["round"] < state["round"]:
            prior = state["audits"][-1]
            return {"previous_audit_json": Path(prior["json"]), "previous_audit_markdown": Path(prior["markdown"])}
        return {}

    def _record(self, state: dict, node: str, role: str | None, inputs: dict, outputs: dict) -> tuple[dict, float]:
        spec = self.config["roles"][role] if role else {}
        record = {
            "node": node, "kind": "agent" if role else self.graph.nodes[node].kind, "role": role,
            "provider": ("fake" if self.fake else spec.get("provider")) if role else None,
            "model": spec.get("model"), "effort": spec.get("effort"), "service_tier": spec.get("service_tier"),
            "round": state["round"], "started_at": now(), "ended_at": None,
            "duration_seconds": None, "exit_code": None, "usage": None,
            "inputs": {name: str(path) for name, path in inputs.items()},
            "outputs": {name: str(path) for name, path in outputs.items()},
        }
        state["records"].append(record)
        self.checkpoint(state)
        return record, time.monotonic()

    def _end(self, state: dict, record: dict, start: float, exit_code: int, error: str | None = None):
        record.update(ended_at=now(), duration_seconds=round(time.monotonic() - start, 6),
                      exit_code=exit_code, error=static_guard.redact(error) if error else None)
        self.checkpoint(state)

    def _prompt(self, state: dict, node: str, role: str, inputs: dict, outputs: dict, instructions: str) -> str:
        role_prompt = (self.home / self.config["roles"][role]["prompt"]).read_text(encoding="utf-8")
        memory = (self.home / "memory/team_memory.md").read_text(encoding="utf-8")
        lines = [
            "# 本节点任务", "", f"- 节点：{node}", f"- run_id：{state['run_id']}",
            f"- 轮次：{state['round']}", f"- 仓库：{self.root}", "", "## 用户原始任务", "",
            state["task"], "", "## 输入产物（绝对路径）", "",
        ]
        lines.extend((f"- {name}：{path}" for name, path in inputs.items()) if inputs else ["- 无"])
        lines.extend(["", "## 必须写出的产物（绝对路径与格式）", ""])
        lines.extend(f"- {name}：{path}（{'JSON' if path.suffix == '.json' else 'Markdown'}）"
                     for name, path in outputs.items())
        lines.extend(["", "## 完成判定", "", instructions,
                      "直接把产物写到指定路径。每个产物必须非空；完成后简短回复。不要读取或复制 .env。"])
        return role_prompt + "\n\n" + memory + "\n\n" + "\n".join(lines) + "\n"

    def _log_stem(self, state: dict, node: str) -> str:
        count = sum(row["node"] == node and row["round"] == state["round"] for row in state["records"])
        stem = f"{node}.{state['round']}"
        return f"{stem}.attempt{count + 1}" if count else stem

    def _archive_attempt(self, outputs: dict, stem: str, record: dict) -> None:
        for name, path in outputs.items():
            if path.is_symlink():
                path.unlink()
            elif path.exists():
                saved = self.directory / "attempts" / stem / path.name
                saved.parent.mkdir(parents=True, exist_ok=True)
                path.replace(saved)
                record["outputs"][name] = str(saved)

    def _record_unauthorized(self, state: dict, node: str, stem: str, before: dict, after: dict) -> None:
        changed = snapshot.compare(before, after)
        if changed:
            state["unauthorized_write"].append({
                "node": node, "round": state["round"], "attempt": stem,
                "files": [item["path"] for item in changed], "detected_at": now(),
                "observation": "Watched inventory changed during this node's execution window.",
            })

    async def agent(self, state: dict, node: str, inputs: dict[str, Path], outputs: dict[str, Path],
                    instructions: str, validate_output=None):
        role = AGENTS[node] if node != "retro" else "lead"
        spec = self.config["roles"][role]
        step = "prepare"
        for attempt in range(2):
            stem = self._log_stem(state, node)
            record, started = self._record(state, node, role, inputs, outputs)
            prompt_path = self.directory / "prompts" / f"{stem}.md"
            log_path = self.directory / "logs" / f"{stem}.log"
            record.update(prompt=str(prompt_path), log=str(log_path), attempt=attempt + 1)
            exit_code = 1
            try:
                step = "prepare"
                for path in outputs.values():
                    path.parent.mkdir(parents=True, exist_ok=True)
                prompt = self._prompt(state, node, role, inputs, outputs, instructions)
                call = Call(node, state["round"], prompt, self.root, prompt_path, log_path,
                            outputs, inputs, state.get("unit_key", "dry_run_unit"))
                if role != "engineer":
                    step = "hash_watch_paths"
                    before = await asyncio.to_thread(snapshot.inventory, self.root, self.config)
                step = "provider"
                try:
                    result = await (self.fake if self.fake else invoke)(spec, call)
                finally:
                    if role != "engineer":
                        after = await asyncio.to_thread(snapshot.inventory, self.root, self.config)
                        self._record_unauthorized(state, node, stem, before, after)
                exit_code = result.exit_code
                record["usage"] = result.usage
                record["provider_status"] = result.status
                if result.exit_code:
                    raise ValueError(result.error or f"Adapter returned exit {result.exit_code}")
                step = "artifacts"
                for path in outputs.values():
                    if path.resolve() != path or not path.is_file() or not path.read_text(encoding="utf-8").strip():
                        raise ValueError(f"Missing, empty or unsafe artifact: {path}")
                if validate_output:
                    step = "validate_artifacts"
                    validated = validate_output(outputs)
                else:
                    validated = None
                state["artifacts"].update({key: str(path) for key, path in outputs.items()})
                self._end(state, record, started, exit_code)
                return validated
            except Exception as error:
                self._end(state, record, started, exit_code, str(error))
                if not log_path.is_file():
                    write_text(log_path, record["error"] + "\n")
                if attempt == 0:
                    try:
                        self._archive_attempt(outputs, stem, record)
                    except (OSError, ValueError) as archive_error:
                        raise NodeError(node, "archive_failed_attempt", str(archive_error),
                                        "Clear the conflicting artifact path and rerun.") from archive_error
                else:
                    raise NodeError(node, step, record["error"],
                                    "Inspect the node prompt, adapter log and artifact paths, then rerun.") from error

    async def _tool(self, state: dict, node: str, inputs: dict, outputs: dict, action) -> dict:
        record, started = self._record(state, node, None, inputs, outputs)
        try:
            result = await asyncio.to_thread(action)
        except Exception as error:
            message = static_guard.redact(str(error))
            self._end(state, record, started, 1, message)
            raise NodeError(node, "tool", message, f"Inspect the recorded inputs and rerun {node}.") from error
        self._end(state, record, started, 0 if result.get("pass", True) else 1, result.get("error"))
        state["artifacts"].update({key: str(path) for key, path in outputs.items()})
        return result

    async def _lead_plan(self, state: dict):
        await self.agent(state, "lead_plan", {}, {"task_brief": self.directory / "TaskBrief.md"},
                         "写出兵种范围与两份互相独立的并行任务单。")

    async def _creative(self, state: dict):
        await self.agent(state, "creative", self._paths(state, "task_brief", "user_direction") | self._prior_audit(state),
                         {"creative_proposal": self._round_dir(state) / "CreativeProposal.md"},
                         "写出像素／体素造型、交互和技能提案；返工时处理上一轮分配给你的缺陷。")

    async def _architect(self, state: dict):
        await self.agent(state, "architect", self._paths(state, "task_brief", "user_direction") | self._prior_audit(state),
                         {"tech_spec": self._round_dir(state) / "TechAndBalanceSpec.md"},
                         "写出机制、数值、数据驱动接口与可验证断言；返工时处理分配给你的缺陷。")

    async def _lead_merge(self, state: dict):
        directory = self._round_dir(state)
        if (directory / "decision.json").exists():
            count = sum(row["node"] == "lead_merge" for row in state["records"])
            directory = directory / f"lead_merge.{count + 1}"
        inputs = self._paths(state, "task_brief", "creative_proposal", "tech_spec", "user_direction", "decision")
        decision = await self.agent(
            state, "lead_merge", inputs | self._prior_audit(state),
            {"approved_spec": directory / "ApprovedSpec.md", "decision": directory / "decision.json"},
            '解决方案冲突。decision.json 格式为 {"unit_key": "snake_case", "needs_user": false, '
            '"reason": "", "questions": []}；有用户批示时按批示更新规格。', self._validate_decision,
        )
        state.update(unit_key=decision["unit_key"], decision=decision)

    @staticmethod
    def _validate_decision(outputs: dict) -> dict:
        value = read_json(outputs["decision"])
        if (not isinstance(value, dict) or set(value) != {"unit_key", "needs_user", "reason", "questions"}
                or not isinstance(value["unit_key"], str) or not UNIT_KEY.fullmatch(value["unit_key"])
                or type(value["needs_user"]) is not bool or not isinstance(value["reason"], str)
                or not isinstance(value["questions"], list)
                or any(not isinstance(question, str) for question in value["questions"])):
            raise ValueError(f"Invalid lead decision format: {outputs['decision']}")
        return value

    @staticmethod
    def _merge_route(state: dict) -> tuple[str, str]:
        decision = state["decision"]
        return (("human_direction", decision["reason"] or "The lead requested user direction")
                if decision["needs_user"] else ("snapshot", decision["reason"] or "Specification approved"))

    def _snapshot_dir(self, state: dict) -> Path:
        return self.directory / "snapshot" / f"round{state['round']}"

    async def _snapshot(self, state: dict):
        directory = self._snapshot_dir(state)
        await self._tool(state, "snapshot", self._paths(state, "approved_spec"),
                         {"snapshot_manifest": directory / snapshot.MANIFEST},
                         lambda: snapshot.take(self.root, directory, self.config))

    async def _engineer(self, state: dict):
        await self.agent(
            state, "engineer", self._paths(state, "approved_spec", "snapshot_manifest", "user_direction")
            | self._prior_audit(state), {"impl_report": self._round_dir(state) / "ImplReport.md"},
            "在仓库实现批准规格并写出文件清单、运行命令、真实测试证据与待解决问题。"
            "返工执行上一轮审计中的工程修复要求。工程快照与运行记录由引擎维护。",
        )

    async def _diff(self, state: dict):
        directory = self._round_dir(state)
        await self._tool(state, "diff", self._paths(state, "snapshot_manifest", "impl_report"),
                         {"changed_files": directory / "changed_files.json", "changes_diff": directory / "changes.diff"},
                         lambda: snapshot.diff(self.root, self._snapshot_dir(state), directory))

    async def _static_guard(self, state: dict):
        inputs = self._paths(state, "changed_files")
        output = self._round_dir(state) / "static_guard.json"

        def run():
            try:
                result = static_guard.scan(self.root, read_json(inputs["changed_files"]), state["unit_key"])
            except (OSError, ValueError, KeyError) as error:
                result = {"pass": False, "hits": [], "error": static_guard.redact(str(error))}
            write_json(output, result)
            return result

        result = await self._tool(state, "static_guard", inputs, {"static_guard": output}, run)
        state.setdefault("checks", {}).setdefault(str(state["round"]), {})["static_guard"] = result

    async def _godot_validate(self, state: dict):
        directory = self._round_dir(state) / "godot"
        output = directory / "godot_validate.json"
        baselines = self.home / "config/baselines.json"
        inputs = {"spear_baseline": self.root / godot_runner.SPEAR_BASELINE, "minimum_baselines": baselines}

        def run():
            try:
                if state["dry_run"] and self.validate_godot is godot_runner.validate:
                    result = {"pass": True, "simulated": True, "suites": []}
                else:
                    result = self.validate_godot(self.root, directory, state["unit_key"], baselines)
            except (OSError, ValueError, KeyError) as error:
                result = {"pass": False, "suites": [], "error": static_guard.redact(str(error))}
            write_json(output, result)
            return result

        result = await self._tool(state, "godot_validate", inputs, {"godot_validate": output}, run)
        state.setdefault("checks", {}).setdefault(str(state["round"]), {})["godot_validate"] = {
            "pass": result["pass"],
            "suites": [{key: suite[key] for key in ("regiment", "exit_code", "skipped") if key in suite}
                       for suite in result["suites"]],
        }

    def _validate_audit(self, state: dict, outputs: dict) -> dict:
        value = read_json(outputs["audit_json"])
        schema.validate(value, read_json(self.home / "schemas/audit_report.schema.json"))
        if value["round"] != state["round"]:
            raise ValueError(f"Audit round {value['round']} does not match round {state['round']}")
        return value

    def _force_audit(self, state: dict, entry: dict) -> None:
        model = entry["model"]
        audit = copy.deepcopy(model)
        checks = state["checks"][str(entry["round"])]
        static, godot = checks["static_guard"], checks["godot_validate"]
        rules = {hit["rule"] for hit in static["hits"]}
        forced = {}
        if not godot["pass"] or any(row.get("exit_code", 0) != 0 for row in godot["suites"]):
            forced["real_tests_passed"] = "Godot validation failed"
            forced["feel_rules_passed"] = "Feel cases cannot pass while Godot validation failed"
        if any(not item["passed"] for item in model.get("feel_review", [])):
            forced["feel_rules_passed"] = "A feel_review item failed"
        if "unit_branch" in rules:
            forced["zero_unit_branches"] = "Static guard found a unit branch"
        if "deprecated_ink_wash" in rules:
            forced["no_deprecated_ink_wash"] = "Static guard found a deprecated term"
        if "secret" in rules or state["unauthorized_write"] or (not static["pass"] and (static.get("error") or not rules)):
            forced["no_secrets_or_unauthorized_actions"] = (
                "Static guard found credentials, a watched write was observed, or static verification failed"
            )
        for key in forced:
            audit["hard_gates"][key] = False
        reasons = [key for key, passed in audit["hard_gates"].items() if not passed]
        threshold = self.config["quality"]["pass_score"]
        if audit["total"] < threshold:
            reasons.append(f"total {audit['total']} < {threshold}")
        overridden = audit["verdict"] == "PASS" and bool(reasons)
        if overridden:
            audit["verdict"] = "REJECT"
        if audit["verdict"] == "REJECT" and audit.get("route_to") not in ROUTE_ROLES:
            audit["route_to"] = "engineer"
        entry.update(effective=audit, gate_overrides=forced, verdict_overridden=overridden, reasons=reasons)
        if overridden:
            events = state["verdict_overridden"]
            events[:] = [event for event in events if event["round"] != entry["round"]]
            events.append({
                "round": entry["round"], "from": model["verdict"], "to": audit["verdict"], "reasons": reasons,
            })
        write_json(Path(entry["json"]), audit)
        if forced or overridden:
            path = Path(entry["markdown"])
            marker = "\n<!-- team-engine-verdict -->\n"
            authored = path.read_text(encoding="utf-8").partition(marker)[0]
            note = [f"## 引擎复核 · {audit['verdict']} · {audit['total']}/100", ""]
            note.extend(f"- {reason}" for reason in reasons)
            write_text(path, authored.rstrip() + "\n" + marker + "\n".join(note) + "\n")

    async def _auditor(self, state: dict):
        inputs = self._paths(state, "task_brief", "approved_spec", "impl_report", "snapshot_manifest",
                             "changes_diff", "changed_files", "static_guard", "godot_validate")
        inputs["audit_schema"] = self.home / "schemas/audit_report.schema.json"
        rounds = state["round"]
        outputs = {
            "audit_json": self.directory / f"AuditReport.r{rounds}.json",
            "audit_markdown": self.directory / f"AuditReport.r{rounds}.md",
        }
        audit = await self.agent(
            state, "auditor", inputs | self._prior_audit(state), outputs,
            "按输入 schema 写审计 JSON 和 Markdown，记录本轮四项硬门槛、五项评分、总分、缺陷与路由。",
            lambda paths: self._validate_audit(state, paths),
        )
        entry = {"round": rounds, "model": audit, "json": str(outputs["audit_json"]),
                 "markdown": str(outputs["audit_markdown"])}
        self._force_audit(state, entry)
        state["audits"].append(entry)

    def _audit_route(self, state: dict) -> tuple[str, str]:
        entry = state["audits"][-1]
        audit = entry["effective"]
        verdict = audit["verdict"]
        reasons = "; ".join(entry["reasons"]) or audit["summary"]
        if verdict == "PASS":
            return "lead_summary", f"PASS at {audit['total']}: {reasons}"
        if verdict == "ESCALATE_TO_LEAD":
            return "lead_escalate", f"Auditor escalated: {reasons}"
        if self.graph.next_round(state):
            return audit["route_to"], f"Round {entry['round']} rejected at {audit['total']}: {reasons}"
        return "lead_escalate", f"Quality round limit reached at {audit['total']}: {reasons}"

    def _summary_route(self, state: dict) -> tuple[str, str]:
        if state["audits"][-1]["effective"]["verdict"] == "PASS":
            return "human_final", "Passing audit and final brief ready"
        return self._audit_route(state)

    async def _lead_summary(self, state: dict):
        await self._final_brief(state, "lead_summary", "归纳实际交付、硬门槛、得分、真实测试证据和审批方式。")
        self._force_audit(state, state["audits"][-1])

    async def _lead_escalate(self, state: dict):
        await self._final_brief(state, "lead_escalate", "列出剩余缺陷及证据，并给出两个有代价说明的备选方案。")
        self._force_audit(state, state["audits"][-1])

    async def _final_brief(self, state: dict, node: str, instructions: str):
        output = self._round_dir(state) / "FinalBrief.md"
        if output.exists():
            output = output.parent / node / output.name
        await self.agent(state, node, self._paths(
            state, "approved_spec", "impl_report", "audit_json", "audit_markdown", "godot_validate", "static_guard",
        ), {"final_brief": output}, instructions)

    async def _human_direction(self, state: dict):
        record, started = self._record(state, "human_direction", None, self._paths(state, "decision"), {})
        self._end(state, record, started, 0)

    async def _human_final(self, state: dict):
        record, started = self._record(state, "human_final", None, self._paths(state, "final_brief", "audit_json"), {})
        self._end(state, record, started, 0)

    def resume(self, state: dict, direction: str):
        if state["status"] != "awaiting_direction":
            raise ValueError("resume requires awaiting_direction")
        path = self.directory / "user_direction.md"
        previous = path.read_text(encoding="utf-8") if path.is_file() else "# 用户批示\n"
        write_text(path, previous + f"\n## Round {state['round']} · {now()}\n\n{direction}\n")
        state["artifacts"]["user_direction"] = str(path)
        state["actions"].append({"action": "resume", "at": now(), "direction": str(path)})
        self.graph.resume(state, "lead_merge", "User direction received")
        self.checkpoint(state)
