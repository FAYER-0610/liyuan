# -*- coding: utf-8 -*-
"""U202 牧民轻骑 + 草原矮脚马视觉审核图（快速高清版）"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_units as EU  # noqa: E402
import bpy  # noqa: E402
import voxkit as VK  # noqa: E402


def fast_scene(res=640):
    sc = EU.scene_setup(res=res)
    sc.eevee.taa_render_samples = 16
    return sc


def spawn_mounted(mount_key, rider_key, offset=(0.0, 0.0, 0.0), slash=False, side_hide=False):
    Mh, rh, oh = EU.build_rig(mount_key, with_outline=True)
    Mr, rr, orr = EU.build_rig(rider_key, with_outline=True)
    rh.location = offset
    s = Mh.seat
    hip = 1.2
    sx = offset[0] + s[0] * VK.U * Mh.scale
    sy = offset[1] + s[1] * VK.U * Mh.scale
    sz = offset[2] + s[2] * VK.U * Mh.scale - hip * VK.U * Mr.scale
    if side_hide:
        rr.location = (sx + 0.34, sy + 0.04, sz - 0.14)
        rr.rotation_euler = (math.radians(8), math.radians(66), math.radians(-8))
        orr["footA"].rotation_euler = (math.radians(-18), math.radians(-22), 0)
        orr["footB"].rotation_euler = (math.radians(-28), math.radians(38), 0)
        orr["armA"].rotation_euler = (math.radians(88), math.radians(24), math.radians(-30))
        orr["armB"].rotation_euler = (math.radians(40), math.radians(-18), math.radians(-18))
    else:
        rr.location = (sx, sy, sz)
        for nm, sg in (("footA", 1), ("footB", -1)):
            orr[nm].rotation_euler = (math.radians(-35), math.radians(-sg * 62), 0)
        orr["armA"].rotation_euler = (math.radians(55), 0, math.radians(-10))
        if slash:
            orr["armB"].rotation_euler = (math.radians(78), math.radians(-28), math.radians(58))
        else:
            orr["armB"].rotation_euler = (math.radians(26), math.radians(-12), math.radians(-8))
    return list(oh.values()) + list(orr.values())


def main():
    out = sys.argv[sys.argv.index("--") + 1:][0]
    os.makedirs(out, exist_ok=True)
    print("OUT:", out, flush=True)

    # 1. 轻骑兵单兵：正面 + 45° + 背面
    EU.clear()
    sc = fast_scene(640)
    _, _, obs = EU.build_rig("light_cav", with_outline=True)
    objs = list(obs.values())
    for nm, yaw, pitch in (("front", 0, 12), ("q45", 45, 14), ("back", 180, 12)):
        p = os.path.join(out, f"rider_{nm}.png")
        EU.shot(sc, objs, yaw, pitch, p)
        print("SHOT", p, flush=True)

    # 2. 骑乘合体（正斜 45°、持刀侧 -45°、正侧、游戏后视 46°）
    EU.clear()
    sc = fast_scene(768)
    objs = spawn_mounted("steppe_pony", "light_cav")
    for nm, yaw, pitch in (("q45", 45, 15), ("blade_q45", -42, 15), ("side", 90, 8), ("game", 160, 46)):
        p = os.path.join(out, f"mounted_{nm}.png")
        EU.shot(sc, objs, yaw, pitch, p)
        print("SHOT", p, flush=True)

    # 3. 挂鞍潜驰视觉预览
    EU.clear()
    sc = fast_scene(640)
    objs = spawn_mounted("steppe_pony", "light_cav", side_hide=True)
    p = os.path.join(out, "saddle_hide_q45.png")
    EU.shot(sc, objs, 45, 18, p)
    print("SHOT", p, flush=True)

    # 4. 阵容对比（游戏后视 50° & 前斜 30°）：主角战马 vs 牧民轻骑 vs 盾矛卫 vs 连弩营 vs 守卫
    EU.clear()
    sc = fast_scene(1280)
    sc.render.resolution_y = 720
    sc.render.film_transparent = False
    allobs = []
    allobs += spawn_mounted("horse", "hero", offset=(-2.4, 0.0, 0.0))
    allobs += spawn_mounted("steppe_pony", "light_cav", offset=(-0.9, 0.0, 0.0))
    allobs += spawn_mounted("steppe_pony", "light_cav", offset=(0.45, 0.0, 0.0), slash=True)
    for i, key in enumerate(("shield_spear", "crossbow", "wall_guard")):
        _, root, obs = EU.build_rig(key, with_outline=True)
        root.location = (1.65 + i * 0.95, 0.0, 0.0)
        allobs += list(obs.values())
    for nm, yaw, pitch in (("lineup_game_back", 160.0, 48.0), ("lineup_game_front", 30.0, 32.0)):
        p = os.path.join(out, f"{nm}.png")
        EU.shot(sc, allobs, yaw, pitch, p, pad=-1.04)
        print("SHOT", p, flush=True)
    print("DONE U202 RENDER", flush=True)


if __name__ == "__main__":
    main()
