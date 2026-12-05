# -*- coding: utf-8 -*-
"""坐骑预览：马的四视图 + 武将骑在马上的合成图。
    blender -b --factory-startup -noaudio -P tools/render_mount.py -- <输出目录>"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_units as EU  # noqa: E402
import bpy  # noqa: E402
import voxkit as VK  # noqa: E402


def mounted(sc):
    Mh, rh, oh = EU.build_rig("horse", with_outline=True)
    Mr, rr, orr = EU.build_rig("hero", with_outline=True)
    s = Mh.seat
    hip = 1.2                                    # 武将袍摆往下搭一格多
    rr.location = (s[0] * VK.U * Mh.scale, s[1] * VK.U * Mh.scale, s[2] * VK.U * Mh.scale - hip * VK.U * Mr.scale)
    for nm, sg in (("footA", 1), ("footB", -1)):  # 两腿跨开、往前
        orr[nm].rotation_euler = (math.radians(-35), math.radians(-sg * 62), 0)
    orr["armA"].rotation_euler = (math.radians(55), 0, math.radians(-10))   # 左手握缰
    orr["armB"].rotation_euler = (math.radians(30), 0, 0)                   # 右手提刀
    return list(oh.values()) + list(orr.values())


def main():
    out = sys.argv[sys.argv.index("--") + 1:][0]
    os.makedirs(out, exist_ok=True)
    EU.clear()
    sc = EU.scene_setup()
    _, _, obs = EU.build_rig("horse", with_outline=True)
    objs = list(obs.values())
    for nm, yaw, pitch in (("front", 0, 12), ("q45", 45, 14), ("side", 90, 6), ("back", 180, 12), ("q135", 135, 30)):
        EU.shot(sc, objs, yaw, pitch, os.path.join(out, "horse_%s.png" % nm))
    EU.clear()
    sc = EU.scene_setup()
    objs = mounted(sc)
    for nm, yaw, pitch in (("q45", 45, 14), ("side", 90, 6), ("game", 160, 35), ("front", 0, 10)):
        EU.shot(sc, objs, yaw, pitch, os.path.join(out, "mounted_%s.png" % nm))
    print("DONE", flush=True)


main()
