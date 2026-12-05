"""Calculate the AI team's rolling seven-day metrics."""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from pathlib import Path
from statistics import mean

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from engine.common import ROLES, TEAM_HOME, read_json, write_json, write_text


SEVERITY_RANK = {"blocker": 0, "major": 1, "minor": 2}
SEVERITY_NAMES = {"blocker": "致命", "major": "严重", "minor": "轻微"}


def summarize(runs: Path, *, at: datetime | None = None, include_dry_run: bool = False) -> dict:
    """Dry runs use the fake provider, so they are excluded unless asked for.

    Defect ids such as A1-D4 are only unique inside one run. Defects are keyed by
    (run_id, id); a defect repeated in several audit rounds of the same run counts once,
    keeps its most severe rating and records how many audits listed it.
    """
    at = at or datetime.now(timezone.utc)
    start = at - timedelta(days=7)
    durations, defects = defaultdict(list), defaultdict(list)
    returns, deductions = Counter(), Counter()
    paths, dry_runs = [], []
    rated = accepted = 0
    for path in sorted(runs.glob("*/run.json")):
        run = read_json(path)
        created = datetime.fromisoformat(run["created_at"])
        if not start <= created <= at:
            continue
        if run.get("dry_run") and not include_dry_run:
            dry_runs.append(str(path.resolve()))
            continue
        paths.append(str(path.resolve()))
        audits = [entry["effective"] for entry in run["audits"]]
        if (rating := run.get("user_rating")) is not None:
            rated += 1
            if audits and audits[0]["total"] >= 85 and all(audits[0]["hard_gates"].values()) and rating >= 8:
                accepted += 1
        for edge in run["edges"]:
            if edge["source"] in {"auditor", "lead_summary"} and edge["target"] in {"creative", "architect", "engineer"}:
                returns[edge["target"]] += 1
        for row in run["records"]:
            if row["role"] and row["duration_seconds"] is not None:
                durations[row["role"]].append(row["duration_seconds"])
        unique: dict[str, dict] = {}
        for audit in audits:
            deductions.update({name: 20 - score for name, score in audit["scores"].items() if score < 20})
            for defect in audit["defects"]:
                row = unique.setdefault(defect["id"], {
                    "ref": f"{run.get('run_id', path.parent.name)}/{defect['id']}", "owner": defect["owner"],
                    "severity": defect["severity"], "audits": 0, "evidence": str(defect.get("evidence", ""))[:120],
                })
                row["audits"] += 1
                if SEVERITY_RANK.get(defect["severity"], 9) < SEVERITY_RANK.get(row["severity"], 9):
                    row["severity"] = defect["severity"]
        for row in unique.values():
            defects[row.pop("owner")].append(row)

    def worst(rows: list[dict]) -> list[dict]:
        return sorted(rows, key=lambda row: (SEVERITY_RANK.get(row["severity"], 9), -row["audits"], row["ref"]))[:3]

    return {
        "window_start": start.isoformat(), "window_end": at.isoformat(), "run_files": paths,
        "excluded_dry_runs": dry_runs,
        "first_round_high_score_acceptance": {
            "qualified": accepted, "rated": rated, "rate": accepted / rated if rated else None,
        },
        "roles": {
            role: {
                "average_seconds": round(mean(durations[role]), 3) if durations[role] else None,
                "executions": len(durations[role]), "returned": returns[role],
                "defects_by_severity": {name: sum(row["severity"] == name for row in defects[role])
                                        for name in SEVERITY_RANK},
                "top_defects": worst(defects[role]),
            } for role in ROLES
        },
        "top_score_deductions": dict(deductions.most_common(3)),
    }


def markdown(result: dict) -> str:
    first = result["first_round_high_score_acceptance"]
    rate = "暂无评分" if first["rate"] is None else f"{first['rate']:.1%}"
    lines = [
        "# 七天团队复盘", "", f"{result['window_start']} 至 {result['window_end']}", "",
        f"统计 {len(result['run_files'])} 个 run，已排除 {len(result['excluded_dry_runs'])} 个 dry run。", "",
        f"首轮高分采纳率 **{rate}**（{first['qualified']} / {first['rated']}）。",
        "分子要求首轮总分 ≥85、四项硬门槛全过且用户评分 ≥8。", "",
        "缺陷按 run_id/缺陷 id 去重；同一缺陷跨审计轮次只算一次，取最高严重度，×n 表示被 n 轮审计列出。", "",
        "| 角色 | 平均秒数 | 执行次数 | 被退回 | 致命/严重/轻微 | 最严重缺陷 |",
        "| --- | ---: | ---: | ---: | ---: | --- |",
    ]
    for role, row in result["roles"].items():
        average = "—" if row["average_seconds"] is None else f"{row['average_seconds']:.3f}"
        counts = "/".join(str(row["defects_by_severity"][name]) for name in SEVERITY_RANK)
        defect_text = ", ".join(f"{item['ref']} {SEVERITY_NAMES.get(item['severity'], item['severity'])} ×{item['audits']}"
                                for item in row["top_defects"]) or "—"
        lines.append(f"| {role} | {average} | {row['executions']} | {row['returned']} | {counts} | "
                     f"{defect_text.replace('|', '&#124;')} |")
    lines += ["", "## 扣分项 TOP 3", ""]
    lines.extend((f"- {name} · 累计扣 {points} 分" for name, points in result["top_score_deductions"].items())
                 if result["top_score_deductions"] else ["暂无扣分记录。"])
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs-dir", type=Path, default=TEAM_HOME / "runs")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--markdown", type=Path)
    parser.add_argument("--include-dry-run", action="store_true", help="也统计用 fake provider 跑的 dry run")
    args = parser.parse_args()
    at = datetime.now(timezone.utc)
    result = summarize(args.runs_dir, at=at, include_dry_run=args.include_dry_run)
    destination = args.runs_dir / "retro" / f"{at.date()}.statistics.md"
    write_text(args.markdown or destination, markdown(result))
    if args.output:
        write_json(args.output, result)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
