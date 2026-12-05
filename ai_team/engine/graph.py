"""An explicit asynchronous graph with labelled edges and approval checkpoints."""
from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any

State = dict[str, Any]
Action = Callable[[State], Awaitable[None]]
Router = Callable[[State], tuple[str, str]]
Checkpoint = Callable[[State], None]


class NodeError(Exception):
    def __init__(self, node: str, step: str, error: str, suggested_fix: str):
        super().__init__(error)
        self.details = {"node": node, "step": step, "error": error, "suggested_fix": suggested_fix}


@dataclass(frozen=True)
class Node:
    name: str
    kind: str
    action: Action
    approval_status: str | None = None


@dataclass(frozen=True)
class Edge:
    source: str
    target: str
    label: str


class StateGraph:
    def __init__(self, entry: str, max_rounds: int):
        if max_rounds < 1:
            raise ValueError("max_rounds must be positive")
        self.entry = entry
        self.max_rounds = max_rounds
        self.nodes: dict[str, Node] = {}
        self.edges: dict[tuple[str, str], Edge] = {}
        self.routes: dict[str, Router] = {}
        self.forks: dict[str, tuple[tuple[str, ...], str]] = {}
        self.prerequisites: dict[str, str] = {}

    def add_node(self, name: str, kind: str, action: Action, *, approval_status: str | None = None):
        if name in self.nodes or kind not in {"agent", "tool", "approval"}:
            raise ValueError(f"Duplicate node or invalid kind: {name}, {kind}")
        if (kind == "approval") != bool(approval_status):
            raise ValueError(f"Approval status is required only for approval nodes: {name}")
        self.nodes[name] = Node(name, kind, action, approval_status)

    def add_edge(self, source: str, target: str, label: str):
        key = (source, target)
        if source not in self.nodes or target not in self.nodes or not label or key in self.edges:
            raise ValueError(f"Invalid or duplicate labelled edge: {key}")
        self.edges[key] = Edge(source, target, label)

    def route(self, source: str, router: Router):
        self.routes[source] = router

    def fork(self, source: str, branches: tuple[str, ...], join: str):
        if (len(set(branches)) < 2 or len(set(branches)) != len(branches)
                or any((source, branch) not in self.edges or (branch, join) not in self.edges
                       or self.nodes[branch].kind == "approval" for branch in branches)):
            raise ValueError(f"Fork requires distinct branches with labelled edges to the join: {source}")
        self.forks[source] = branches, join

    def require_once_per_round(self, node: str, prerequisite: str):
        if (prerequisite, node) not in self.edges or self.nodes[prerequisite].kind != "tool":
            raise ValueError(f"Tool prerequisite needs a labelled edge into {node}")
        self.prerequisites[node] = prerequisite

    def next_round(self, state: State) -> bool:
        if state["round"] >= self.max_rounds:
            return False
        state["round"] += 1
        return True

    def _record_edge(self, state: State, source: str, target: str, reason: str):
        edge = self.edges[(source, target)]
        state.setdefault("edges", []).append({
            "source": source, "target": target, "label": edge.label,
            "reason": reason, "round": state["round"],
        })

    def resume(self, state: State, target: str, reason: str):
        source = state.get("pending_node")
        if not source or state["status"] != self.nodes[source].approval_status:
            raise ValueError("This run is not paused at an approval node")
        self._record_edge(state, source, target, reason)
        state.update(status="running", next_node=target, pending_node=None)

    async def _execute(self, name: str, state: State) -> None:
        node = self.nodes[name]
        try:
            await node.action(state)
        except NodeError:
            raise
        except Exception as error:
            raise NodeError(name, "execute", str(error), f"Inspect the {name} inputs and logs.") from error
        state.setdefault("completed_rounds", {})[name] = state["round"]

    async def run(self, state: State, checkpoint: Checkpoint):
        if state["status"] != "running":
            raise ValueError("The graph requires a running state")
        node = state.get("next_node", self.entry)
        try:
            while node:
                state["next_node"] = node
                checkpoint(state)
                prerequisite = self.prerequisites.get(node)
                if prerequisite and state.get("completed_rounds", {}).get(prerequisite) != state["round"]:
                    await self._execute(prerequisite, state)
                    self._record_edge(state, prerequisite, node, "Round prerequisite completed")
                await self._execute(node, state)
                if self.nodes[node].kind == "approval":
                    state.update(status=self.nodes[node].approval_status, pending_node=node)
                    break
                if node in self.forks:
                    branches, join = self.forks[node]
                    for branch in branches:
                        self._record_edge(state, node, branch, "Parallel dispatch")
                    results = await asyncio.gather(
                        *(self._execute(branch, state) for branch in branches), return_exceptions=True,
                    )
                    for result in results:
                        if isinstance(result, BaseException):
                            raise result
                    for branch in branches:
                        self._record_edge(state, branch, join, "Parallel branches completed")
                    node = join
                    continue
                if node in self.routes:
                    target, reason = self.routes[node](state)
                else:
                    targets = [edge.target for edge in self.edges.values() if edge.source == node]
                    if len(targets) > 1:
                        raise ValueError(f"Node {node} needs a conditional router")
                    target, reason = (targets[0], "Node completed") if targets else (None, "")
                if target:
                    self._record_edge(state, node, target, reason)
                node = target
            if node is None:
                state.update(status="completed", next_node=None)
        except NodeError as error:
            state.update(status="failed", failure=error.details)
        except Exception as error:
            state.update(status="failed", failure=NodeError(
                node, "route", str(error), "Check the node route and its input artifacts.",
            ).details)
        finally:
            checkpoint(state)

    def mermaid(self, state: State) -> str:
        walked = {(edge["source"], edge["target"]) for edge in state.get("edges", [])}
        lines = ["flowchart TD"]
        for key, edge in self.edges.items():
            arrow = "==>" if key in walked else "-->"
            lines.append(f"    {edge.source} {arrow}|{edge.label}| {edge.target}")
        return "\n".join(lines) + "\n"
