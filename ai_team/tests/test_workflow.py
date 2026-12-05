from __future__ import annotations

import io
import shutil
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from datetime import datetime
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run_team
from engine.common import load_config, read_json, write_json, write_text
from engine.providers import Fake, Result
from engine.report import render
from engine.team_graph import Team, new_state
from tools import godot_runner, snapshot, static_guard, weekly_retro

FIXTURES = Path(__file__).resolve().parent / "fixtures"
SHARED = "voxel_spike/godot/scripts/shared.gd"


class WorkflowTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.root = self.home / "repo"
        self.dir = self.home / "runs/test"
        self.fixtures = self.home / "fixtures"
        shutil.copytree(FIXTURES, self.fixtures)
        self.config = load_config(self.fixtures)
        self.config["repo_root"] = str(self.root)
        write_text(self.root / SHARED, "shared mechanics\n")
        write_text(self.root / "docs/style.md", "墨家与墨门\n")
        self.state = new_state("test", "Make a unit", self.config, dry_run=True)

    async def run_fake(self, fake=None, validate_godot=None):
        self.team = Team(self.fixtures, self.dir, self.config, fake=fake or Fake(), validate_godot=validate_godot)
        await self.team.run(self.state)
        self.assertNotEqual(self.state["status"], "failed", self.state.get("failure"))
        return [record["node"] for record in self.state["records"]]

    async def test_normal_pass_and_report(self):
        nodes = await self.run_fake()
        self.assertEqual(self.state["status"], "awaiting_final_approval")
        self.assertEqual(set(nodes), {
            "lead_plan", "creative", "architect", "lead_merge", "snapshot", "engineer", "diff",
            "static_guard", "godot_validate", "auditor", "lead_summary", "human_final",
        })
        self.assertEqual(self.state, read_json(self.dir / "state.json"))
        self.assertEqual(self.state, read_json(self.dir / "run.json"))
        report = render(self.state, self.dir, self.team.graph).read_text(encoding="utf-8")
        for node in nodes:
            self.assertIn(node, report)
        self.assertIn("PASS · 95/100", report)
        self.assertIn("==>|TaskBrief| creative", (self.dir / "graph.mmd").read_text(encoding="utf-8"))
        agent_prompt = (self.dir / "prompts/engineer.1.md").read_text(encoding="utf-8")
        self.assertIn("Fixture role prompt", agent_prompt)
        self.assertIn("Fixture team memory", agent_prompt)
        self.assertIn("Make a unit", agent_prompt)
        self.assertIn(str(self.dir / "round1/ApprovedSpec.md"), agent_prompt)

    async def test_reject_engineer_then_pass(self):
        nodes = await self.run_fake(Fake([{"verdict": "REJECT", "route_to": "engineer", "total": 70}, {}]))
        self.assertEqual(self.state["status"], "awaiting_final_approval")
        self.assertEqual([entry["effective"]["verdict"] for entry in self.state["audits"]], ["REJECT", "PASS"])
        self.assertEqual(nodes.count("engineer"), 2)
        self.assertEqual(nodes.count("lead_merge"), 1)
        self.assertEqual(nodes.count("snapshot"), 2)
        self.assertTrue(any(x["source"] == "auditor" and x["target"] == "engineer" for x in self.state["edges"]))
        self.assertIn(str(self.dir / "AuditReport.r1.json"),
                      (self.dir / "prompts/engineer.2.md").read_text(encoding="utf-8"))

    async def test_two_rejections_escalate(self):
        nodes = await self.run_fake(Fake([{"verdict": "REJECT", "route_to": "engineer", "total": 76}]))
        self.assertEqual(self.state["status"], "awaiting_final_approval")
        self.assertEqual(nodes.count("auditor"), 2)
        self.assertEqual(nodes[-2:], ["lead_escalate", "human_final"])
        self.assertNotIn("lead_summary", nodes)

    async def test_auditor_escalation_skips_rework(self):
        nodes = await self.run_fake(Fake([{"verdict": "ESCALATE_TO_LEAD", "total": 72}]))
        self.assertEqual(self.state["round"], 1)
        self.assertEqual(nodes.count("engineer"), 1)
        self.assertEqual(nodes[-2:], ["lead_escalate", "human_final"])

    async def test_configured_round_cap(self):
        self.config["quality"]["max_rounds"] = 1
        nodes = await self.run_fake(Fake([{"verdict": "REJECT", "total": 72, "route_to": "engineer"}]))
        self.assertEqual(nodes.count("engineer"), 1)
        self.assertEqual(nodes[-2:], ["lead_escalate", "human_final"])

    async def test_reject_creative_remerges_and_reimplements(self):
        nodes = await self.run_fake(Fake([{"verdict": "REJECT", "route_to": "creative", "total": 75}, {}]))
        self.assertEqual(nodes.count("architect"), 1)
        for node in ("creative", "lead_merge", "engineer"):
            self.assertEqual(nodes.count(node), 2)
        audit_link = str(self.dir / "AuditReport.r1.json")
        for node in ("creative", "lead_merge", "engineer"):
            self.assertIn(audit_link, (self.dir / f"prompts/{node}.2.md").read_text(encoding="utf-8"))

    async def test_reject_architect_remerges_and_reimplements(self):
        nodes = await self.run_fake(Fake([{"verdict": "REJECT", "route_to": "architect", "total": 75}, {}]))
        self.assertEqual(nodes.count("creative"), 1)
        for node in ("architect", "lead_merge", "engineer"):
            self.assertEqual(nodes.count(node), 2)

    async def test_direction_interrupt_and_resume_from_disk(self):
        fake = Fake(needs_direction=True)
        nodes = await self.run_fake(fake)
        self.assertEqual(self.state["status"], "awaiting_direction")
        self.assertEqual(nodes[-1], "human_direction")
        self.assertNotIn("snapshot", nodes)
        self.state = read_json(self.dir / "state.json")
        resumed = Team(self.fixtures, self.dir, self.state["config"], fake=fake)
        resumed.resume(self.state, "Use the alternate design")
        await resumed.run(self.state)
        self.assertEqual(self.state["status"], "awaiting_final_approval")
        self.assertIn("Use the alternate design", (self.dir / "user_direction.md").read_text(encoding="utf-8"))
        self.assertIn(str(self.dir / "user_direction.md"),
                      (self.dir / "prompts/lead_merge.1.attempt2.md").read_text(encoding="utf-8"))
        self.assertIn("decision.json", self.state["artifacts"]["decision"])

    async def test_optimistic_pass_below_threshold_is_overridden(self):
        await self.run_fake(Fake([{"total": 82}, {}]))
        first = self.state["audits"][0]
        self.assertEqual(first["model"]["verdict"], "PASS")
        self.assertEqual(first["effective"]["verdict"], "REJECT")
        self.assertEqual(read_json(Path(first["json"]))["verdict"], "REJECT")
        self.assertEqual(self.state["verdict_overridden"][0]["reasons"], ["total 82 < 85"])

    async def test_unauthorized_write_is_detected_and_survives_rounds(self):
        await self.run_fake(Fake(writes={"lead_plan": {SHARED: "unauthorized edit\n"}}))
        self.assertEqual(self.state["unauthorized_write"][0]["node"], "lead_plan")
        self.assertEqual(self.state["unauthorized_write"][0]["files"], [SHARED])
        for audit in self.state["audits"]:
            self.assertFalse(audit["effective"]["hard_gates"]["no_secrets_or_unauthorized_actions"])
        self.assertEqual(self.state["records"][-2]["node"], "lead_escalate")

    async def test_late_unauthorized_write_changes_audit_before_approval(self):
        nodes = await self.run_fake(Fake(writes={"lead_summary": {SHARED: "late edit\n"}}))
        self.assertEqual(self.state["unauthorized_write"][0]["node"], "lead_summary")
        self.assertEqual(self.state["audits"][0]["effective"]["verdict"], "REJECT")
        self.assertEqual(nodes[-2:], ["lead_escalate", "human_final"])

    async def test_creative_and_architect_overlap_and_join(self):
        await self.run_fake(Fake(delays={"creative": 0.12, "architect": 0.12}))
        rows = {row["node"]: row for row in self.state["records"]}
        first, second, merge = (rows[node] for node in ("creative", "architect", "lead_merge"))
        self.assertLess(max(first["started_at"], second["started_at"]), min(first["ended_at"], second["ended_at"]))
        self.assertGreaterEqual(merge["started_at"], max(first["ended_at"], second["ended_at"]))

    async def test_static_and_godot_gates_are_independently_forced(self):
        def failed_godot(*args):
            return {"pass": True, "suites": [{"exit_code": 4}]}

        write_text(self.root / SHARED, "initial\n")
        await self.run_fake(Fake(writes={"engineer": {SHARED: "dry_run_unit 水墨\nAPI_KEY=fixture\n"}}), failed_godot)
        entry = self.state["audits"][0]
        self.assertTrue(all(entry["model"]["hard_gates"].values()))
        self.assertTrue(all(not value for value in entry["effective"]["hard_gates"].values()))
        self.assertEqual(entry["effective"]["verdict"], "REJECT")

    async def test_auditor_cannot_replace_the_engine_gate_result(self):
        class RewritesEvidence(Fake):
            async def __call__(self, spec, call):
                if call.node == "auditor":
                    write_json(call.inputs["godot_validate"], {"pass": True, "suites": []})
                return await super().__call__(spec, call)

        def failed_godot(*args):
            return {"pass": False, "suites": [{"exit_code": 1}]}

        await self.run_fake(RewritesEvidence(), failed_godot)
        self.assertTrue(read_json(self.dir / "round1/godot/godot_validate.json")["pass"])
        self.assertFalse(self.state["checks"]["1"]["godot_validate"]["pass"])
        self.assertFalse(self.state["audits"][0]["effective"]["hard_gates"]["real_tests_passed"])

    async def test_invalid_audit_retried_once(self):
        class InvalidThenValid(Fake):
            async def __call__(self, spec, call):
                result = await super().__call__(spec, call)
                if call.node == "auditor" and call.log_path.name == "auditor.1.log":
                    write_json(call.outputs["audit_json"], {"invalid": True})
                return result

        nodes = await self.run_fake(InvalidThenValid())
        self.assertEqual(nodes.count("auditor"), 2)
        self.assertEqual(read_json(self.dir / "attempts/auditor.1/AuditReport.r1.json"), {"invalid": True})
        self.assertEqual(self.state["audits"][0]["effective"]["verdict"], "PASS")

    async def test_missing_artifact_fails_after_two_attempts(self):
        class NoArtifacts(Fake):
            async def __call__(self, spec, call):
                write_text(call.prompt_path, call.prompt)
                write_text(call.log_path, "no artifacts\n")
                return Result(0, "done")

        team = Team(self.fixtures, self.dir, self.config, fake=NoArtifacts())
        await team.run(self.state)
        self.assertEqual(self.state["status"], "failed")
        self.assertEqual(len(self.state["records"]), 2)
        self.assertEqual(self.state["failure"]["node"], "lead_plan")
        self.assertEqual(self.state["failure"]["step"], "artifacts")
        self.assertIn("TaskBrief.md", self.state["failure"]["error"])

    async def test_cli_actions_and_weekly_metrics(self):
        await self.run_fake()
        with patch.object(run_team, "TEAM_HOME", self.home), redirect_stdout(io.StringIO()):
            with patch.object(sys, "argv", ["run_team.py", "rate", "test", "9"]):
                self.assertEqual(run_team.main(), 0)
            with patch.object(sys, "argv", ["run_team.py", "approve", "test"]):
                self.assertEqual(run_team.main(), 0)
        archived = read_json(self.dir / "run.json")
        self.assertEqual(archived["status"], "archived")
        self.assertIn("| test | dry_run_unit | 95 | 95 | 1 |",
                      (self.home / "memory/run_log.md").read_text(encoding="utf-8"))
        stats = weekly_retro.summarize(self.home / "runs")
        self.assertEqual(stats["run_files"], [])
        self.assertEqual(stats["excluded_dry_runs"], [str((self.dir / "run.json").resolve())])
        self.assertEqual(stats["first_round_high_score_acceptance"], {"qualified": 0, "rated": 0, "rate": None})
        self.assertEqual(stats["roles"]["lead"]["executions"], 0)
        self.assertEqual(stats["top_score_deductions"], {})
        stats = weekly_retro.summarize(self.home / "runs", include_dry_run=True)
        self.assertEqual(stats["excluded_dry_runs"], [])
        self.assertEqual(stats["first_round_high_score_acceptance"], {"qualified": 1, "rated": 1, "rate": 1.0})
        self.assertEqual(stats["roles"]["lead"]["executions"], 3)


class ToolTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)
        self.root = self.dir / "repo"
        self.config = load_config(FIXTURES)
        write_text(self.root / SHARED, "mechanics\n")

    def test_weekly_retro_keys_defects_by_run(self):
        def audit(*defects):
            return {"effective": {"total": 80, "hard_gates": {"real_tests_passed": True},
                                  "scores": {"architecture": 18}, "defects": list(defects)}}

        def defect(identifier, severity, owner="engineer"):
            return {"id": identifier, "severity": severity, "owner": owner, "evidence": "e" * 200,
                    "fix_instruction": "fix"}

        runs = self.dir / "runs"
        write_json(runs / "a/run.json", {
            "run_id": "a", "created_at": "2026-11-27T00:00:00+00:00", "dry_run": False, "edges": [], "records": [],
            "audits": [audit(defect("A1-D4", "minor"), defect("D6", "minor", "architect")),
                       audit(defect("A1-D4", "major"), defect("D6", "minor", "architect"))]})
        write_json(runs / "b/run.json", {
            "run_id": "b", "created_at": "2026-11-28T00:00:00+00:00", "dry_run": False, "edges": [], "records": [],
            "audits": [audit(defect("A1-D4", "blocker"))]})
        stats = weekly_retro.summarize(runs, at=datetime.fromisoformat("2026-11-30T00:00:00+00:00"))
        engineer = stats["roles"]["engineer"]
        self.assertEqual(engineer["defects_by_severity"], {"blocker": 1, "major": 1, "minor": 0})
        self.assertEqual([(row["ref"], row["severity"], row["audits"]) for row in engineer["top_defects"]],
                         [("b/A1-D4", "blocker", 1), ("a/A1-D4", "major", 2)])
        self.assertEqual(len(engineer["top_defects"][0]["evidence"]), 120)
        self.assertEqual(stats["roles"]["architect"]["defects_by_severity"], {"blocker": 0, "major": 0, "minor": 1})
        self.assertEqual(stats["top_score_deductions"], {"architecture": 6})
        text = weekly_retro.markdown(stats)
        self.assertIn("已排除 0 个 dry run", text)
        self.assertIn("| engineer | — | 0 | 0 | 1/1/0 | b/A1-D4 致命 ×1, a/A1-D4 严重 ×2 |", text)

    def test_static_guard_words_and_branch_scope(self):
        write_text(self.root / "docs/notes.md", "墨家 墨门\n水墨 墨气 玄墨 墨色 墨韵 泼墨\nInk-Wash\nINK_wash\nINKWASH\n")
        write_text(self.root / SHARED, "const fixture_unit = 14\n")
        write_text(self.root / "voxel_spike/godot/scripts/data/units.gd", "fixture_unit\n")
        write_text(self.root / "voxel_spike/godot/scripts/tests/unit.gd", "fixture_unit\n")
        write_text(self.root / "docs/unchanged.md", "INKWASH\n")
        names = ["docs/notes.md", SHARED, "voxel_spike/godot/scripts/data/units.gd",
                 "voxel_spike/godot/scripts/tests/unit.gd", "docs/.env"]
        changed = {"files": [{"path": name, "status": "deleted" if name.endswith(".env") else "modified"}
                             for name in names]}
        result = static_guard.scan(self.root, changed, "fixture_unit")
        self.assertFalse(result["pass"])
        self.assertEqual([row["line"] for row in result["hits"] if row["rule"] == "deprecated_ink_wash"], [2, 3, 4, 5])
        self.assertEqual([row["file"] for row in result["hits"] if row["rule"] == "unit_branch"], [SHARED])
        self.assertEqual([row["file"] for row in result["hits"] if row["rule"] == "secret"], ["docs/.env"])
        for word in ("水墨", "墨气", "玄墨", "墨色", "墨韵", "泼墨", "InK-WaSh", "INK_WASH", "inkwash"):
            self.assertIsNotNone(static_guard.DEPRECATED.search(word))
        self.assertIsNone(static_guard.DEPRECATED.search("墨家 墨门"))

    def test_snapshot_diff_rollback_round_trip(self):
        original = self.root / "docs/base.md"
        batch = self.root / "voxel_spike/godot/run_unit.bat"
        write_text(original, "old content")
        write_text(batch, "original batch\n")
        backup = self.dir / "snapshot/round1"
        before = snapshot.take(self.root, backup, self.config)
        self.assertIn("voxel_spike/godot/run_unit.bat", before["files"])
        write_text(original, "new content")
        batch.unlink()
        binary = self.root / "docs/new_asset.bin"
        binary.write_bytes(b"\0\xff")
        output = self.dir / "output"
        changes = snapshot.diff(self.root, backup, output)
        self.assertEqual({row["status"] for row in changes["files"]}, {"added", "modified", "deleted"})
        diff = (output / "changes.diff").read_text(encoding="utf-8")
        self.assertIn("--- a/docs/base.md", diff)
        self.assertIn("\\ No newline at end of file", diff)
        self.assertIn("Binary file docs/new_asset.bin added (SHA-256", diff)
        preview = snapshot.rollback(self.root, backup)
        self.assertFalse(preview["applied"])
        self.assertTrue(binary.is_file())
        self.assertTrue(snapshot.rollback(self.root, backup, apply=True)["applied"])
        self.assertEqual(snapshot.inventory(self.root, self.config), before["files"])

    def test_env_change_is_detected_without_copy_or_diff_content(self):
        env = self.root / "docs/.env"
        write_text(env, "SAMPLED_VALUE=placeholder_one")
        directory = self.dir / "snapshot/round1"
        manifest = snapshot.take(self.root, directory, self.config)
        self.assertTrue(manifest["files"]["docs/.env"]["metadata_only"])
        self.assertFalse((directory / "docs/.env").exists())
        write_text(env, "SAMPLED_VALUE=placeholder_two")
        snapshot.diff(self.root, directory, self.dir)
        diff_text = (self.dir / "changes.diff").read_text(encoding="utf-8")
        self.assertIn("Environment file docs/.env modified", diff_text)
        self.assertNotIn("placeholder", diff_text)
        self.assertEqual(snapshot.rollback(self.root, directory, apply=True)["blocked"], ["docs/.env"])

    def test_regiment_registry_ignores_nested_and_other_dictionaries(self):
        write_text(self.root / godot_runner.UNITS, '''const UNITS := {
    "not_regiment": {}
}
const REGIMENTS := {
    "first": {
        "nested": {}
    },
    "new_regiment": {},
}
const OTHER := {
    "not_regiment": {}
}
''')
        self.assertTrue(godot_runner.registered(self.root, "new_regiment"))
        self.assertFalse(godot_runner.registered(self.root, "nested"))
        self.assertFalse(godot_runner.registered(self.root, "not_regiment"))


if __name__ == "__main__":
    unittest.main()
