#!/usr/bin/env bash
set -euo pipefail

spike_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
godot_exe="$spike_dir/../tools/godot/Godot_v4.7.2-stable_win64_console.exe"
evidence_dir="$spike_dir/evidence/mount/r5"
mkdir -p "$evidence_dir"
capture_dir=$(mktemp -d "$evidence_dir/.capture.XXXXXXXX")
trap 'rm -rf -- "$capture_dir"' EXIT

timeout 240 "$godot_exe" --path "$(wslpath -w "$spike_dir/godot")" \
    --audio-driver Dummy --resolution 1280x800 --disable-vsync --fixed-fps 60 \
    --write-movie "$(wslpath -w "$capture_dir/mount_showcase.avi")" --quit-after 2060 \
    -- "--showcase=$(wslpath -w "$capture_dir")" 2>&1 | tee "$evidence_dir/showcase_windows.log"
python3 - "$capture_dir/showcase_events.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as log:
    replay = json.load(log)
counts = replay["counts"]
for event in ("summon", "mounted", "walk", "gallop", "turn", "charge", "slash_left",
              "slash_right", "left_hit", "right_hit", "mounted_combo", "suspension", "q_windup", "q_air",
              "q_hit", "q_landed", "hitstop", "dissolve", "dismounted", "ally_hit",
              "red_hits_ally", "ally_hit_late", "red_hits_ally_late", "foot_combo_3",
              "foot_roll", "foot_hit", "orbit", "zoom_in", "zoom_out", "straight_gallop",
              "left_arc", "right_arc", "uturn_start", "uturn_complete", "sprint_start",
              "sprint_reverse", "stamina_empty", "stamina_recovering", "sprint_restart"):
    if counts.get(event, 0) < 1:
        raise SystemExit(f"Missing replay event: {event}")
timeline = replay["timeline"]
first_sprint = next(entry for entry in timeline if entry["event"] == "sprint_start")
empty = next(entry for entry in timeline if entry["event"] == "stamina_empty")
restart = next(entry for entry in timeline if entry["event"] == "sprint_restart")
turn_start = next(entry for entry in timeline if entry["event"] == "sprint_reverse")
turn_end = next(entry for entry in timeline if entry["event"] == "uturn_complete")
if not 0.8 < turn_end["time"] - turn_start["time"] < 2.0:
    raise SystemExit("The sprint U-turn must complete on the first reversal")
if abs(empty["time"] - first_sprint["time"] - 10.0) > 0.06 or not 0 < restart["stamina"] < 100:
    raise SystemExit("Replay did not exhaust the first sprint and restart from partial stamina")
if counts["summon"] != 2 or counts["dissolve"] != 2 or counts["q_hit"] < 2:
    raise SystemExit("Replay did not complete both riding cycles and the area hit")
if not 25 <= replay["duration"] <= 35 or replay["player_distance"] < 5:
    raise SystemExit("Replay did not meet the duration and movement checks")
if replay["allies_alive_end"] < 4 or counts["red_hits_ally_late"] < 6:
    raise SystemExit("Replay did not keep the late battle active")
if replay["mounted_attackers_peak"] > 3 or replay["charge_forward_speed_mps"] < 4.3:
    raise SystemExit("Replay did not keep the charge moving with the attacker limit")
PY
ffmpeg -hide_banner -loglevel error -y -i "$capture_dir/mount_showcase.avi" -an \
    -vf 'format=yuv420p' -c:v libx264 -preset fast -crf 18 -movflags +faststart \
    "$capture_dir/mount_showcase.mp4"
mv -- "$capture_dir/mount_showcase.mp4" "$capture_dir/showcase_events.json" "$capture_dir/"[0-9][0-9]_*.png "$evidence_dir/"

python3 "$spike_dir/tools/build_mount_evidence.py"
