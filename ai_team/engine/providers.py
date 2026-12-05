from __future__ import annotations

import asyncio
import json
import os
import re
import signal
from dataclasses import dataclass, field
from pathlib import Path

from engine.common import cli_environment, write_json, write_text
from tools.static_guard import redact


@dataclass
class Result:
    exit_code: int
    text: str = ""
    usage: dict | None = None
    error: str | None = None
    status: str | None = None


@dataclass
class Call:
    node: str
    round: int
    prompt: str
    repo_root: Path
    prompt_path: Path
    log_path: Path
    outputs: dict[str, Path] = field(default_factory=dict)
    inputs: dict[str, Path] = field(default_factory=dict)
    unit_key: str = "dry_run_unit"


def _command(spec: dict, call: Call, last_message: Path) -> tuple[list[str], bytes | None]:
    model, effort = spec["model"], spec["effort"]
    stdin = call.prompt.encode("utf-8")
    match spec["provider"]:
        case "claude":
            return [
                "claude", "-p", "--model", model, "--effort", effort, "--output-format", "json",
                "--dangerously-skip-permissions",
            ], stdin
        case "codex":
            command = ["codex", "exec", "-m", model, "-c", f"model_reasoning_effort={effort}"]
            if tier := spec.get("service_tier"):
                command += ["-c", f"service_tier={tier}"]
            return command + [
                "--dangerously-bypass-approvals-and-sandbox", "--skip-git-repo-check",
                "-C", str(call.repo_root), "-o", str(last_message), "-",
            ], stdin
        case "agy":
            return [
                "agy", "-p", call.prompt, "--model", model, "--effort", effort, "--output-format",
                "json", "--dangerously-skip-permissions",
            ], None
        case provider:
            raise ValueError(f"Unknown provider: {provider}")


def _parse(provider: str, stdout: str, stderr: str, last_message: Path) -> Result:
    if provider == "codex":
        text = last_message.read_text(encoding="utf-8")
        match = re.search(r"(?im)^tokens used\s*\n\s*([\d,]+)", stderr)
        usage = {"total_tokens": int(match[1].replace(",", ""))} if match else None
        if not text.strip():
            raise ValueError("Codex last-message file is empty")
        return Result(0, redact(text), usage)
    payload = json.loads(stdout)
    if not isinstance(payload, dict):
        raise ValueError("Expected a JSON object from the provider")
    field_name = "result" if provider == "claude" else "response"
    status = payload.get("status")
    failed_status = isinstance(status, str) and status.lower() in {
        "failed", "failure", "error", "cancelled", "canceled", "timeout",
    }
    if payload.get("is_error") or failed_status:
        raise ValueError(f"{provider} reported failure ({status}): {payload.get(field_name) or payload.get('error')}")
    answer = payload.get(field_name)
    if not isinstance(answer, str) or not answer.strip():
        raise ValueError(f"{provider} returned an empty or invalid {field_name}")
    return Result(0, redact(answer), payload.get("usage"), status=status or payload.get("subtype"))


LIVE_TAIL_BYTES = 256 * 1024


async def _drain(stream, sink: list[bytes], live: Path | None) -> None:
    """Collect a pipe and append complete, redacted lines to the live activity file."""
    pending = b""
    while chunk := await stream.read(65536):
        sink.append(chunk)
        if live is None:
            continue
        pending += chunk
        lines, _, pending = pending.rpartition(b"\n")
        if lines:
            _append_live(live, lines + b"\n")
    if live is not None and pending:
        _append_live(live, pending + b"\n")


def _append_live(live: Path, data: bytes) -> None:
    try:
        text = redact(data.decode("utf-8", errors="replace"))
        with live.open("a", encoding="utf-8") as handle:
            handle.write(text)
        if live.stat().st_size > LIVE_TAIL_BYTES * 2:
            keep = live.read_bytes()[-LIVE_TAIL_BYTES:]
            live.write_bytes(keep[keep.find(b"\n") + 1:])
    except OSError:
        pass


async def _feed(process, data: bytes | None) -> None:
    if data is None or process.stdin is None:
        return
    try:
        process.stdin.write(data)
        await process.stdin.drain()
    except (BrokenPipeError, ConnectionResetError):
        pass
    finally:
        process.stdin.close()


async def _communicate(process, data: bytes | None, provider: str, live: Path) -> tuple[bytes, bytes]:
    """Like Process.communicate, but streams progress into ``live`` while the CLI works."""
    output: list[bytes] = []
    errors: list[bytes] = []
    await asyncio.gather(
        _feed(process, data),
        _drain(process.stdout, output, live if provider == "codex" else None),
        _drain(process.stderr, errors, live),
    )
    await process.wait()
    return b"".join(output), b"".join(errors)


async def invoke(spec: dict, call: Call) -> Result:
    write_text(call.prompt_path, redact(call.prompt))
    call.log_path.parent.mkdir(parents=True, exist_ok=True)
    last_message = call.log_path.with_suffix(".last-message.txt")
    last_message.unlink(missing_ok=True)
    live = call.log_path.with_suffix(".live.log")
    live.unlink(missing_ok=True)
    stdout = stderr = ""
    result = Result(127)
    try:
        command, stdin = _command(spec, call, last_message)
        process = await asyncio.create_subprocess_exec(
            *command, cwd=call.repo_root, env=cli_environment(), start_new_session=True,
            stdin=asyncio.subprocess.PIPE if stdin is not None else asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
        )
        communication = asyncio.create_task(_communicate(process, stdin, spec["provider"], live))
        timeout = float(spec["timeout_min"]) * 60
        timed_out = False
        cancelled = False
        try:
            output, errors = await asyncio.wait_for(asyncio.shield(communication), timeout)
        except (TimeoutError, asyncio.CancelledError) as error:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            output, errors = await communication
            cancelled = isinstance(error, asyncio.CancelledError)
            timed_out = not cancelled
        stdout = output.decode("utf-8", errors="replace")
        stderr = errors.decode("utf-8", errors="replace")
        if cancelled:
            raise asyncio.CancelledError
        if timed_out:
            result = Result(124, error=f"Timed out after {spec['timeout_min']} minutes")
        elif process.returncode:
            tail = stderr.strip() or stdout.strip()
            result = Result(process.returncode, error=f"CLI exit {process.returncode}: {tail[-2000:]}")
        else:
            try:
                result = _parse(spec["provider"], stdout, stderr, last_message)
            except (OSError, ValueError, TypeError) as error:
                result = Result(1, error=f"Could not parse {spec['provider']} response: {error}")
    except (OSError, ValueError) as error:
        result.error = str(error)
    finally:
        if last_message.is_file():
            write_text(last_message, redact(last_message.read_text(encoding="utf-8", errors="replace")))
        if result.error:
            result.error = redact(result.error)
        write_text(call.log_path, redact(
            f"--- stdout ---\n{stdout}\n--- stderr ---\n{stderr}\n"
            + (f"--- adapter error ---\n{result.error}\n" if result.error else "")
        ))
    return result


class Fake:
    """Scripted audit outcomes and optional writes for deterministic local tests."""

    def __init__(
        self, audits: list[dict] | None = None, *, needs_direction: bool = False,
        delays: dict[str, float] | None = None, writes: dict[str, dict[str, str]] | None = None,
    ):
        self.audits = audits or [{}]
        self.needs_direction = needs_direction
        self.delays = delays or {}
        self.writes = writes or {}

    async def __call__(self, spec: dict, call: Call) -> Result:
        write_text(call.prompt_path, call.prompt)
        await asyncio.sleep(self.delays.get(call.node, 0))
        for name, text in self.writes.get(call.node, {}).items():
            write_text(call.repo_root / name, text)
        for kind, path in call.outputs.items():
            if kind == "decision":
                needs_user = self.needs_direction and "user_direction" not in call.inputs
                write_json(path, {
                    "unit_key": call.unit_key, "needs_user": needs_user,
                    "reason": "Fake direction required" if needs_user else "",
                    "questions": ["Choose a direction"] if needs_user else [],
                })
            elif kind == "audit_json":
                scenario = self.audits[min(call.round - 1, len(self.audits) - 1)]
                gates = dict.fromkeys((
                    "zero_unit_branches", "real_tests_passed", "no_deprecated_ink_wash",
                    "no_secrets_or_unauthorized_actions", "feel_rules_passed",
                ), True)
                scores = dict.fromkeys((
                    "architecture", "rules_and_balance", "tests_and_evidence",
                    "tactical_fun", "pixel_readability",
                ), 19)
                scores.update(scenario.get("scores", {}))
                audit = {
                    "round": call.round, "hard_gates": gates, "scores": scores,
                    "total": sum(scores.values()), "verdict": "PASS", "route_to": None,
                    "defects": [], "summary": "Scripted fake audit",
                    "feel_review": [{"rule": f"fake rule {index}", "method": "fake", "evidence": "fake",
                                     "passed": True} for index in range(8)],
                }
                audit.update(scenario)
                write_json(path, audit)
            else:
                write_text(path, f"# {path.stem}\n\nScripted output from {call.node}, round {call.round}.\n")
        write_text(call.log_path, f"--- stdout ---\nfake: {call.node}\n--- stderr ---\n")
        return Result(0, f"fake: {call.node}", {"input_tokens": 0, "output_tokens": 0})
