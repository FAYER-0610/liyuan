#!/usr/bin/env bash
set -euo pipefail

spike_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
godot_dir="$spike_dir/godot"
blender_exe=/mnt/e/Blender/blender-5.2.2-windows-x64/blender.exe
godot_exe="$spike_dir/../tools/godot/Godot_v4.7.2-stable_win64_console.exe"

units=(hero infantry wall_guard commander shield_spear crossbow light_cav fire_archer horse steppe_pony)
mounts=(horse steppe_pony)
if (( $# > 1 )); then
    echo "用法：$0 [兵种或坐骑 key]" >&2
    exit 2
fi
if (( $# == 1 )); then
    valid=0
    for unit in "${units[@]}"; do
        if [[ $1 == "$unit" ]]; then valid=1; fi
    done
    if (( !valid )); then
        echo "未知导出 key：$1" >&2
        exit 2
    fi
    units=("$1")
    if [[ $1 != horse && $1 != steppe_pony ]]; then mounts=(); else mounts=("$1"); fi
fi
unit_list=$(IFS=,; echo "${units[*]}")
mount_list=$(IFS=,; echo "${mounts[*]}")

stage_dir=$(mktemp -d "$spike_dir/.glb-export.XXXXXXXX")
trap 'rm -rf -- "$stage_dir"' EXIT
timeout 600 "$blender_exe" -b --factory-startup -noaudio --python-exit-code 1 --python-expr 'import sys; sys.dont_write_bytecode = True' \
    -P "$(wslpath -w "$spike_dir/tools/export_units.py")" -- "$(wslpath -w "$stage_dir")" "$unit_list" --game-glb
if [[ -n $mount_list ]]; then
    timeout 600 "$blender_exe" -b --factory-startup -noaudio --python-exit-code 1 --python-expr 'import sys; sys.dont_write_bytecode = True' \
        -P "$(wslpath -w "$spike_dir/tools/export_units.py")" -- "$(wslpath -w "$stage_dir")" "$mount_list" --data-only
fi
for unit in "${units[@]}"; do
    test -s "$stage_dir/$unit.glb"
done
for mount in "${mounts[@]}"; do
    test -s "$stage_dir/$mount.json"
done
mkdir -p "$godot_dir/assets"
cp -- "$stage_dir/"* "$godot_dir/assets/"
"$godot_exe" --headless --audio-driver Dummy --path "$(wslpath -w "$godot_dir")" --import
