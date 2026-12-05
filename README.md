# LIYUAN (砾垣)

**An open-source voxel siege-warfare game where every 3D model, combat mechanic, and balance rule is generated from code — built by a solo director leading a self-improving, five-agent AI studio.**

[English](README.md) | [简体中文](README_CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Engine: Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2%20Vulkan%20Forward%2B-478CBF?logo=godotengine&logoColor=white)](voxel_spike/godot/project.godot)
[![Pipeline: Python 3.12](https://img.shields.io/badge/AI%20Studio-Python%203.12%20%7C%2022%20Tests-3776AB?logo=python&logoColor=white)](ai_team/)
[![Assets: 100% Procedural](https://img.shields.io/badge/3D%20Assets-100%25%20Code--Generated-2EA44F)](voxel_spike/units/)
[![Status: Playable Pre-Alpha](https://img.shields.io/badge/Status-Playable%20Pre--Alpha-orange)](voxel_spike/README.md)

![200 procedural voxel soldiers battling on screen](media/crowd_200.png)

> **Current Status: Playable Pre-Alpha.** Everything under **[What Runs Today](#what-runs-today-verified-in-this-repo)** is live, runnable, and verifiable directly in this repository. Larger systems (eagle-eye RTS command, full siege maps, grand strategy sandbox) are explicitly tracked under **[Roadmap](#roadmap-planned-not-yet-implemented)**.

---

## The Vision: A Solo-Directed AI Game Studio at Mid-Size Scale

**LIYUAN (*INKWALL: Silk & Siege*)** aims to fuse three genres that are notoriously expensive to build even for mid-size commercial teams:

1. **Grand Strategy Sandbox**: Recruit permanent regiments across five distinct geographical regions, discover 15 legendary generals, forge regional equipment, and craft tightly balanced armies under a **fixed 100-leadership cap** so early low-tier units stay tactically relevant into the endgame.
2. **Eagle-Eye Slow-Motion RTS Command**: Tap `Tab` to soar above the battlefield in extreme slow motion, issuing multi-flank movement, formation, and skill orders to 1–5 commander squads simultaneously.
3. **Seamless Third-Person Action Siege Warfare**: Double-click any general to swoop directly into their body — riding into the breach, unleashing ink-wash martial arts (`Q / E / R / T`), and fighting shoulder-to-shoulder with 200+ voxel soldiers to take walls, gates, and strongholds.

Building a game of this breadth normally takes a multi-disciplinary studio. **LIYUAN is equally a live open-source engineering experiment:** proving that **one human director + an auditable, rollback-safe, self-improving five-agent AI studio** can ship real, high-craft 3D game systems — without slop, silent regressions, or unmaintainable spaghetti code.

---

## What Runs Today (Verified in This Repo)

### By the Numbers

| Metric | Verified Value | Source in Repo |
| --- | --- | --- |
| Game Codebase | **77 GDScript files (~33,390 LOC)** + **6 custom shaders** | [`voxel_spike/godot/`](voxel_spike/godot/) |
| Procedural 3D Art | **14 Python generators (~1,296 LOC)** → **11 `.glb` voxel models** (0 hand-drawn / third-party assets) | [`voxel_spike/units/`](voxel_spike/units/) |
| Multi-Agent Studio | **~2,600 LOC Python orchestrator** + live dashboard + **22 passing unit tests** | [`ai_team/`](ai_team/) |
| World & Unit Design | **36 structured design docs** (5 regions, 6 weapon schools, 15 heroes, 27 unit lines) | [`docs/`](docs/) |
| Performance (200 units) | **120.3 FPS avg** / **11.3 ms p95** / **253 draw calls** (2560×1600, Vulkan Forward+, RTX 4060 Laptop) | `--benchmark=200` |
| Performance (500 units) | **46.4 FPS avg** / **28.3 ms p95** / **309 draw calls** (2560×1600, Vulkan Forward+, RTX 4060 Laptop) | `--benchmark=500` |

### Playable Godot 4.7.2 Action & Formation Prototype (`voxel_spike/`)

<p>
<img src="media/crossbow_volley.png" width="49%" alt="Repeater Crossbow kneeling volley">
<img src="media/fire_archer_ignition.png" width="49%" alt="Fire Archer igniting oil strip">
</p>
<p>
<img src="media/fire_archer_detonate.png" width="100%" alt="Fire Archer targeted detonation">
</p>

- **Responsive Third-Person Hero Combat**: 3-hit melee combos, directional blocking, dodge roll, jump physics, sprint cleave; full skill timelines for `Q / E / T` with super-armor windows, recovery cancels, and input buffering.
- **Mounted Warfare**: Summon mount, directional mounted sweeps, leaping horse-slash, stamina management, and dismount knockdowns from heavy enemy commander strikes.
- **Tactical Squad Command**: Lead 22–26 voxel soldiers per regiment with dynamic formations (line, skirmish, echelon), follow/free-engage toggles, and autonomous melee/ranged engagement.
- **Distinct Unit Lines (3 Completed + 2 In Active Production)**:
  - **Completed**: *Shield-Spear Guard* (shield wall & over-shoulder thrust), *Repeater Crossbow* (kneeling sustained volley & suppression), *Steppe Light Cavalry* (flank harassment & momentum charges).
  - **In Production**: *Fire Archer* (guard-breaking volleys, ignitable oil strips, targeted detonation) and *Rattan Armor Infantry* (impact deflection & shockwave counter).
  - Every unit ships with two active skills differentiated across five design axes: *purpose, timing, interaction, target, and counterplay*.
- **Interactive Ground-Target Aiming**: Skill activation smoothly elevates the camera, projects a ground AoE indicator, supports continuous `A/D` rotation, and confirms on click.
- **Zero-Branch Generic Architecture**: Projectiles, status effects, AoE aiming, and skill execution are fully data-driven generic systems. **Zero unit-specific `if/match` branches are allowed in shared engine files** (documented in [`ARCHITECTURE.md`](voxel_spike/godot/ARCHITECTURE.md) and enforced automatically by `static_guard.py`).
- **In-Engine Automated Feel & Balance Validator**: Running Godot with `--validate=1` executes live battlefield assertions per unit (e.g., separating direct hits vs. shield-blocked hits, verifying damage reduction under defensive skills) and diffs against baselines to catch silent regressions.

<video src="media/showcase.mp4" controls width="100%"></video>

> **Demo Video**: Watch [`media/showcase.mp4`](media/showcase.mp4) (960p gameplay capture of combat, mounted warfare, and formation battles).

---

## The Five-Agent Self-Improving AI Studio (`ai_team/`)

Rather than relying on ad-hoc chat prompts, LIYUAN is built by a deterministic, auditable Python orchestration pipeline ([`ai_team/run_team.py`](ai_team/run_team.py)) that routes each specialty to its best-fit model through a pluggable provider layer ([`ai_team/engine/providers.py`](ai_team/engine/providers.py)):

```mermaid
flowchart LR
    H1["Human Director (Task and Direction)"] --> L1["Lead (Task Split and Brief)"]
    L1 --> C["Creative Director (Identity and Game Feel)"]
    L1 --> A["Architect and Balance (Schema, Math and Probes)"]
    C --> L2["Lead (Spec Merge)"]
    A --> L2
    L2 --> H2{"Human Approval Gate"}
    H2 --> S["Repo Snapshot"]
    S --> E["Engineer (Code, Assets and --validate=1)"]
    E --> AU["Auditor (100-pt Rubric and 4 Hard Gates)"]
    AU -->|"Score below 85 or Redline"| E
    AU -->|"Pass 85+ and 0 Redlines"| H3["Human Playtest and Rating"]
    H3 --> R["Weekly Retro (1 Prompt Mutation / Week)"]
```

| Agent Role | Responsibility |
| --- | --- |
| **Lead** (`lead`) | Breaks down features, reconciles creative vs. technical specs, writes delivery briefs, and escalates to the human director if a task fails 2 audit rounds. |
| **Creative** (`creative`) | Defines unit identity, silhouette readability, skill differentiation across 5 tactical axes, and game-feel specification. |
| **Architect** (`architect`) | Designs generic system boundaries, balance math, and runs live isolated Godot probes (`/tmp`) to verify core numerical assumptions before engineering begins. |
| **Engineer** (`engineer`) | Implements GDScript, shaders, procedural Python/Blender voxel rigs, and executes real Godot validation runs. |
| **Auditor** (`auditor`) | Scores every delivery on a 100-point rubric + 4 non-negotiable hard gates and fills out item-by-item visual/feel verification. |

### Engineering Safeguards Built Into the Pipeline

- **4 Non-Negotiable Hard Gates**: Real in-engine tests must pass, shared engine files must have **0 unit-specific branches** (`static_guard.py`), zero out-of-scope edits or secret exposure, and core feel/balance assertions must hold. Any failure auto-rejects the build.
- **Automatic Repo Snapshots & One-Command Rollback**: Every engineering round takes a clean file-level snapshot ([`ai_team/tools/snapshot.py`](ai_team/tools/snapshot.py)) with full diff reconciliation and instant rollback.
- **Weekly Self-Improvement Loop (`run_team.py retro`)**: Aggregates the past 7 days of runs — tracking *First-Round High-Score Acceptance Rate* (round-1 audit ≥ 85, 0 redlines, human playtest ≥ 8/10), per-agent latency, rejection counts, and root-cause defect severity — then proposes **at most one surgical prompt edit per week**, written only after human approval.
- **Live Observability & Self-Tests**: Includes a real-time browser dashboard ([`ai_team/dashboard.html`](ai_team/dashboard.html)) and **22 unit tests** (`ai_team/tests/`) covering the orchestration engine, guards, snapshots, and weekly retro analytics.

---

## Building with Grok (xAI Integration Plan)

LIYUAN's multi-agent architecture was designed from day one around a provider-agnostic backend ([`ai_team/engine/providers.py`](ai_team/engine/providers.py) + [`ai_team/config/team.yaml`](ai_team/config/team.yaml)). Joining **Grok for Builders** will directly accelerate both the game and its reusable open-source AI studio:

1. **First-Class `grok` Provider in `ai_team/`**: Add native **Grok Build** (coding agent CLI) and **Grok API** adapters into `ai_team/engine/providers.py`, enabling head-to-head benchmarking of Grok models across the Engineer, Architect, and Auditor roles on real Godot 3D codebases and in-engine validation suites.
2. **High-Throughput Production of All 27 Unit Lines**: Use Grok's fast coding and reasoning throughput to systematically ship the remaining 22 regional unit lines from [`docs/04_units/`](docs/04_units/) — each backed by procedural Blender models, zero-branch systems, automated `--validate=1` combat probes, and weekly retrospective telemetry.
3. **Multimodal Asset, Lore & Visual QA Prototyping**: Leverage **Grok API / Imagine / Voice** to prototype visual silhouette studies before Python voxelization, generate regional battle cries / commander voiceovers, and run automated visual readability checks on battlefield screenshots.
4. **Open-Source Studio Harness & Build-in-Public**: Extract `ai_team/` into a clean, reusable MIT-licensed multi-agent harness for solo and indie game developers building with Grok, sharing real benchmarks, failure postmortems, and gameplay demos openly on X ([@Fayer0610](https://x.com/Fayer0610)).

---

## Roadmap (Planned, Not Yet Implemented)

1. **Full 27-Unit Roster**: Ship all five regional unit trees ([`docs/04_units/`](docs/04_units/)), each verified by in-engine validators and human playtests.
2. **Grok Provider Integration**: Add `grok` CLI & API support to `ai_team/engine/providers.py` and publish open multi-agent benchmark telemetry.
3. **Eagle-Eye Slow-Motion RTS Command**: Seamless `Tab` camera elevation to command 1–5 commander squads in slow motion, then swoop into any general for third-person action combat.
4. **Siege Warfare Maps**: Destructible/scalable walls, gates, siege engines, and multi-stage stronghold capture.
5. **Grand Strategy Sandbox**: Overworld recruiting, legendary hero quests, regional resource forging, and territory economy.
6. **Standalone Open-Source AI Studio**: Package `ai_team/` as a general-purpose, auditable multi-agent engineering pipeline for indie game teams.

---

## Quick Start

### 1. Run the Playable Game Prototype (Godot 4.7.2)

1. Download [Godot 4.7.2](https://godotengine.org/download/archive/) and place it under `tools/godot/` at the repo root — or open [`voxel_spike/godot/project.godot`](voxel_spike/godot/project.godot) directly in the Godot editor and press **F5**.
2. On Windows, you can double-click `voxel_spike/godot/run_windows.bat` (or `run_<unit>.bat` for individual unit showcases).
3. Full controls and combat mechanics are documented in [`voxel_spike/README.md`](voxel_spike/README.md).

### 2. Run the Multi-Agent AI Studio Pipeline (Python 3.12)

```bash
# Run all 22 pipeline unit tests (static guards, snapshots, workflow graph, weekly retro)
python3 -m pytest ai_team/tests

# Execute a complete end-to-end simulated studio run (no external API keys required)
python3 ai_team/run_team.py run --dry-run "Design and validate a new unit prototype"
```

> Note: Raw video/screenshot captures referenced in `voxel_spike/README.md` (`evidence/`, ~1 GB) are excluded from Git to keep the repository lightweight; curated captures live in [`media/`](media/).

---

## License

Released under the [MIT License](LICENSE).
