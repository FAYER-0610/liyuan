# -*- coding: utf-8 -*-
"""把 siege_v1.txt 搭成方块白模，放几组兵种看比例，渲染鸟瞰和游戏机位效果图（Blender 里跑）。
    blender -b --factory-startup -noaudio -P render_blockout.py -- <输出目录>"""
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "tools"))

import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402

import export_units as EU  # noqa: E402  （复用兵种装配和描边）

rng = random.Random(7)


def hexc(h):
    h = h.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return out + [1.0]


def jitter(col, a=0.06):
    k = 1.0 + rng.uniform(-a, a)
    return [min(1.0, col[0] * k), min(1.0, col[1] * k), min(1.0, col[2] * k), 1.0]


class Boxes:
    def __init__(self):
        self.V, self.F, self.C = [], [], []

    def box(self, x0, x1, y0, y1, z0, z1, col):
        b = len(self.V)
        for z in (z0, z1):
            for (x, y) in ((x0, y0), (x1, y0), (x1, y1), (x0, y1)):
                self.V.append((x, y, z))
        self.C += [col] * 8
        self.F += [(b, b + 3, b + 2, b + 1), (b + 4, b + 5, b + 6, b + 7), (b, b + 1, b + 5, b + 4),
                   (b + 1, b + 2, b + 6, b + 5), (b + 2, b + 3, b + 7, b + 6), (b + 3, b, b + 4, b + 7)]

    def build(self, name, mat):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.V, [], self.F)
        me.update()
        ca = me.color_attributes.new("col", 'FLOAT_COLOR', 'POINT')
        ca.data.foreach_set("color", np.asarray(self.C, dtype=np.float32).ravel())
        me.materials.append(mat)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def load_grid(path):
    rows = []
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("//") or line.startswith("GRID") or not line:
            continue
        rows.append(line)
    return rows


def main():
    out = sys.argv[sys.argv.index("--") + 1]
    os.makedirs(out, exist_ok=True)
    EU.clear()
    sc = EU.scene_setup(res=1920)
    sc.render.resolution_y = 1080
    sc.render.film_transparent = False
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.72, 0.95, 1)
    grid = load_grid(os.path.join(HERE, "siege_v1.txt"))
    H, W = len(grid), len(grid[0])
    mat = EU.node_mat("M_map")
    B = Boxes()
    P = {k: hexc(v) for k, v in dict(
        grass="#86B856", grass2="#7AAE4E", dirt="#C9A86E", stone="#C9C4B6", wall="#9A948A", wall_top="#B4AEA2",
        wall_d="#7C766E", tower="#827C74", roof="#B84A3A", roof_d="#963A2E", house="#E8DCC4", wood="#8A5A34",
        wood_d="#6A4226", ladder="#D8A84A", rock="#A6A6A2", trunk="#7A5230", leaf="#4E9A44", leaf2="#3E8238",
        tall="#6FA848", water="#5AA6E0", gold="#F2CF48", camp="#5A86D8", red="#D04A3A", cliff="#8A6A4A",
        cliff_d="#6E5238", gate="#9A5E30").items()}

    def X(x):
        return x - W / 2

    def Y(y):
        return H / 2 - y

    # 沙盘底座：一圈崖壁
    B.box(X(0) - 0.3, X(W) + 0.3, Y(H) - 0.3, Y(0) + 0.3, -3.5, -0.5, P["cliff"])
    B.box(X(0) - 0.2, X(W) + 0.2, Y(H) - 0.2, Y(0) + 0.2, -0.5, -0.42, P["cliff_d"])
    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            x0, x1, y1, y0 = X(x), X(x + 1), Y(y), Y(y + 1)
            base = {".": "grass", ",": "dirt", "_": "stone", "A": "gold", "C": "dirt", '"': "grass", "x": "grass",
                    "o": "grass", "t": "grass", "D": "stone", "K": "stone", "L": "stone", "H": "dirt",
                    "S": "stone", "~": None}.get(ch, "grass")
            if base:
                col = P[base] if base != "grass" else (P["grass"] if (x * 7 + y * 3) % 5 else P["grass2"])
                B.box(x0, x1, y0, y1, -0.1, 0.0, jitter(col, 0.04))
            if ch == "~":
                B.box(x0, x1, y0, y1, -0.42, -0.07, P["water"])
            elif ch == "#":
                B.box(x0, x1, y0, y1, 0.0, 3.0, jitter(P["wall"], 0.05))
                B.box(x0, x1, y0, y1, 3.0, 3.05, P["wall_top"])
                if y == 29 or y == 28:                            # 垛口：外侧（南）一排、内侧矮墙
                    if x % 2 == 0:
                        yy = (Y(y + 1), Y(y + 1) + 0.35) if y == 29 else (Y(y) - 0.25, Y(y))
                        B.box(x0, x1, yy[0], yy[1], 3.0, 3.6, P["wall_d"])
            elif ch == "T":
                B.box(x0, x1, y0, y1, 0.0, 5.0, jitter(P["tower"], 0.05))
                B.box(x0 - 0.05, x1 + 0.05, y0 - 0.05, y1 + 0.05, 5.0, 5.25, P["roof_d"])
            elif ch == "G":
                B.box(x0, x1, y0, y1, 2.4, 3.0, P["wall"])         # 门洞上方的过梁
                B.box(x0, x1, y0, y1, 3.0, 3.05, P["wall_top"])
                if y == 29:
                    B.box(x0, x1, y0 + 0.3, y0 + 0.6, 0.0, 2.4, P["gate"])   # 门板
            elif ch == "H":
                t = (Y(y) - Y(33)) / (Y(30) - Y(33))               # 云梯从南往北升高
                z = 0.6 + 2.4 * max(0.0, min(1.0, (31 + 4 - y) / 4.0))
                B.box(x0 + 0.1, x0 + 0.25, y0, y1, 0.0, z, P["ladder"])
                B.box(x1 - 0.25, x1 - 0.1, y0, y1, 0.0, z, P["ladder"])
                B.box(x0 + 0.1, x1 - 0.1, y0 + 0.45, y0 + 0.55, z - 0.3, z - 0.2, P["ladder"])
            elif ch == "S":
                z = 3.0 * (y - 23) / 5.0                           # 台阶：北低南高，贴着城墙
                B.box(x0, x1, y0, y1, 0.0, z, P["stone"])
            elif ch == "R":
                B.box(x0, x1, y0, y1, 0.0, 2.4, jitter(P["house"], 0.03))
            elif ch == "W":
                B.box(x0 + 0.1, x1 - 0.1, y0 + 0.1, y1 - 0.1, 0.0, 3.2, P["wood"])
            elif ch == "x":
                for k in range(3):                                 # 拒马：交叉的尖木
                    B.box(x0 + 0.05, x1 - 0.05, y0 + 0.3 * k + 0.1, y0 + 0.3 * k + 0.25, 0.3 + 0.1 * k, 0.9, P["wood_d"])
                B.box(x0, x1, y0 + 0.4, y0 + 0.6, 0.25, 0.45, P["wood"])
            elif ch == "o":
                B.box(x0 + 0.1, x1 - 0.15, y0 + 0.15, y1 - 0.1, 0.0, rng.uniform(0.5, 0.9), jitter(P["rock"], 0.08))
            elif ch == "t":
                B.box(x0 + 0.35, x1 - 0.35, y0 + 0.35, y1 - 0.35, 0.0, 1.6, P["trunk"])
                B.box(x0 - 0.4, x1 + 0.4, y0 - 0.4, y1 + 0.4, 1.4, 2.8, jitter(P["leaf"], 0.06))
                B.box(x0 - 0.1, x1 + 0.1, y0 - 0.1, y1 + 0.1, 2.8, 3.5, jitter(P["leaf2"], 0.06))
            elif ch == '"':
                for k in range(3):
                    cx, cy = x0 + rng.uniform(0.15, 0.75), y0 + rng.uniform(0.15, 0.75)
                    B.box(cx, cx + 0.16, cy, cy + 0.16, 0.0, rng.uniform(0.45, 0.8), jitter(P["tall"], 0.1))
            elif ch == "A":
                pass
            elif ch in "DK":
                B.box(x0 + 0.35, x1 - 0.35, y0 + 0.35, y1 - 0.35, 0.0, 0.08, P["red"])
            elif ch == "L":
                B.box(x0 + 0.1, x1 - 0.1, y1 - 0.2, y1, 0.9, 1.15, P["wood_d"])
            elif ch == "." and (x * 13 + y * 7) % 11 == 0:          # 草地上零星的小草和花
                cx, cy = x0 + 0.4, y0 + 0.4
                B.box(cx, cx + 0.12, cy, cy + 0.12, 0.0, 0.3, P["tall"])
                if (x + y) % 3 == 0:
                    B.box(cx + 0.25, cx + 0.37, cy + 0.2, cy + 0.32, 0.0, 0.22, hexc("#F2E8A0"))
    # 民房的坡顶：按连通块各做一个
    seen = set()
    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            if ch != "R" or (x, y) in seen:
                continue
            x1 = x
            while x1 < W and grid[y][x1] == "R":
                x1 += 1
            y1 = y
            while y1 < H and grid[y1][x] == "R":
                y1 += 1
            for yy in range(y, y1):
                for xx in range(x, x1):
                    seen.add((xx, yy))
            n = 4
            for k in range(n):                                     # 阶梯状的坡顶（体素风）
                inset = k * (y1 - y) / (2 * n + 0.5)
                B.box(X(x) - 0.25, X(x1) + 0.25, Y(y1) + inset - 0.25 * (k == 0), Y(y) - inset + 0.25 * (k == 0),
                      2.4 + 0.35 * k, 2.75 + 0.35 * k, P["roof"] if k % 2 == 0 else P["roof_d"])
            # 门和窗：朝南那面开一扇门、两扇窗
            mx = (X(x) + X(x1)) / 2
            B.box(mx - 0.45, mx + 0.45, Y(y1) - 0.06, Y(y1), 0.0, 1.5, P["wood_d"])
            for wx in (X(x) + 0.7, X(x1) - 1.3):
                B.box(wx, wx + 0.6, Y(y1) - 0.06, Y(y1), 1.0, 1.6, hexc("#5A4A3A"))
    # 南营：四顶蓝白帐篷 + 一根大旗
    cx0, cy0 = X(24), Y(63.5)
    for (dx, dy) in ((-4.2, 1.5), (4.2, 1.5), (-3.2, -2.6), (3.2, -2.6)):
        for k in range(4):
            r = 1.3 - 0.3 * k
            B.box(cx0 + dx - r, cx0 + dx + r, cy0 + dy - r, cy0 + dy + r, 0.45 * k, 0.45 * k + 0.45,
                  hexc("#F2EEE4") if k % 2 == 0 else hexc("#3F63A6"))
    B.box(cx0 - 0.08, cx0 + 0.08, cy0 - 0.08, cy0 + 0.08, 0.0, 4.5, P["wood_d"])
    B.box(cx0 + 0.08, cx0 + 1.6, cy0 - 0.04, cy0 + 0.04, 3.3, 4.4, hexc("#3F63A6"))
    # 占领点 A：一圈石墩
    for k in range(12):
        a = 2 * math.pi * k / 12
        px, py = X(24) + 3.1 * math.cos(a), Y(9.5) + 3.1 * math.sin(a)
        B.box(px - 0.2, px + 0.2, py - 0.2, py + 0.2, 0.0, 0.5, P["rock"])
    # 箭塔顶的平台和小屋顶
    B.box(X(39) - 0.2, X(42) + 0.2, Y(43) - 0.2, Y(40) + 0.2, 3.2, 3.45, P["wood_d"])
    B.box(X(39) + 0.3, X(42) - 0.3, Y(43) + 0.3, Y(40) - 0.3, 4.9, 5.2, P["roof"])
    for (px, py) in ((39.2, 42.8), (41.8, 42.8), (39.2, 40.2), (41.8, 40.2)):
        B.box(X(px), X(px) + 0.15, Y(py), Y(py) + 0.15, 3.45, 4.9, P["wood"])
    B.build("map", mat)

    # ---- 兵种：营地出发的武将 + 大道上的刀盾手队 + 城头守卒 + 门后守卒 + A 点守将
    objs = []

    def place(key, gx, gy, face_north=False, z=0.0):
        _, root, obs = EU.build_rig(key, with_outline=True)
        root.location = (X(gx), Y(gy), z)
        root.rotation_euler = (0, 0, math.pi if face_north else 0)
        objs.extend(obs.values())

    place("hero", 24.0, 46.0, True)
    for i in range(10):
        place("infantry", 22.0 + (i % 5) * 1.0, 48.5 + (i // 5) * 1.3, True)
    for gx in (8, 12, 16, 33, 37, 41):
        place("wall_guard", gx + 0.5, 28.6, False, z=3.05)
    for gx, gy in ((20.5, 24.5), (27.5, 24.5), (23.5, 15.5), (24.5, 15.5)):
        place("wall_guard", gx, gy)
    place("commander", 24.0, 3.0)

    def cam(name, loc, look, lens=35.0, ortho=None):
        cd = bpy.data.cameras.new(name)
        if ortho:
            cd.type = 'ORTHO'
            cd.ortho_scale = ortho
        else:
            cd.lens = lens
        ob = bpy.data.objects.new(name, cd)
        sc.collection.objects.link(ob)
        ob.location = loc
        d = Vector(look) - Vector(loc)
        ob.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        return ob

    shots = [
        ("blockout_overview.png", cam("c1", (30, -62, 48), (0, 0, 0), lens=30)),
        ("blockout_gate.png", cam("c2", (6, -36, 16), (0, -6, 1.5), lens=32)),
        ("blockout_court.png", cam("c3", (-14, -6, 18), (0, 22, 0), lens=30)),
        ("blockout_top.png", cam("c4", (0, 0, 80), (0, 0.001, 0), ortho=72)),
    ]
    for fn, c in shots:
        sc.camera = c
        sc.render.filepath = os.path.join(out, fn)
        bpy.ops.render.render(write_still=True)
        print("SHOT", fn, flush=True)


if __name__ == "__main__":
    main()
