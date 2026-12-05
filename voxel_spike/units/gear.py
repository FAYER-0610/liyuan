# -*- coding: utf-8 -*-
"""兵器积木：刀、圆盾、偃月刀。都是独立部件，枢轴在握持点，导出时挂到手臂节点下面。

坐标沿用 voxkit：单位 = 一个方块，脚底中心为原点，面朝 -Y，Z 向上，+X 是角色左手边。
标准手臂（arms(x=2, n=3)）：armA 占 x 2..3、y 0..1、z hz-3..hz，最下面一格（z = hz-3）是手。
"""
from voxkit import NX, PX, TOP, FRONT


def hand_center(M, side=1):
    """armA（side=1）或 armB（side=-1）手掌那一格的中心。"""
    ax = getattr(M, "arm_x", 2)
    x0 = ax if side > 0 else -ax - 1
    return (x0 + 0.5, 0.5, M.hz - 3 + 0.5)


def dao(M, blade="#D9DFE7", blade_d="#9EA8B6", edge="#F4F7FA", grip="#3A2A22", guard="#B08A3E",
        tassel=None, length=6.0):
    """单刀：平握在 armB（角色右手）里，刀尖朝前（-Y），刀背在上、刃在下，前段向上微翘。"""
    cx, cy, cz = hand_center(M, -1)
    W = M.part("weapon", (cx, cy, cz))
    t = 0.2                                              # 刀身半厚（x 方向）
    W.slab(cx - 0.32, cx + 0.32, cy - 0.5, cy + 0.9, cz - 0.32, cz + 0.32, grip)        # 刀柄（穿过手）
    W.slab(cx - 0.4, cx + 0.4, cy + 0.9, cy + 1.25, cz - 0.4, cz + 0.4, guard)          # 刀首
    W.slab(cx - 0.55, cx + 0.55, cy - 0.78, cy - 0.5, cz - 0.62, cz + 0.62, guard)      # 护手
    # 刀身：四段，越往前越往上翘、越窄
    segs = ((0.78, 2.4, -0.05, 0.62), (2.4, 4.0, 0.05, 0.66), (4.0, 5.2, 0.2, 0.72), (5.2, length, 0.42, 0.78))
    for (a, b, z0, z1) in segs:
        W.slab(cx - t, cx + t, cy - b, cy - a, cz + z0, cz + z1, blade)
        W.slab(cx - t - 0.02, cx + t + 0.02, cy - b, cy - a, cz + z0, cz + z0 + 0.14, edge)   # 刃口亮线
        W.slab(cx - t - 0.02, cx + t + 0.02, cy - b, cy - a, cz + z1 - 0.1, cz + z1, blade_d)  # 刀背暗线
    W.slab(cx - t, cx + t, cy - length - 0.45, cy - length, cz + 0.6, cz + 0.78, blade)      # 刀尖
    if tassel:
        W.slab(cx - 0.18, cx + 0.18, cy + 1.25, cy + 1.45, cz - 1.5, cz - 0.1, tassel)      # 刀穗
        W.slab(cx - 0.3, cx + 0.3, cy + 1.2, cy + 1.55, cz - 2.1, cz - 1.4, tassel)
    return W


def scimitar(M, blade="#DCE3EC", blade_d="#7E8898", edge="#F8FBFF", grip="#3E2A1E", guard="#C99F4A",
             tassel=None, length=7.5):
    """北疆弯月马刀：平握在 armB（角色右手），刀尖朝前（-Y），宽弧弯月廓形，在游戏机位下辨识度鲜明。"""
    cx, cy, cz = hand_center(M, -1)
    W = M.part("weapon", (cx, cy, cz))
    t = 0.22
    # 握柄 + 铜质弯首 + 宽护手
    W.slab(cx - 0.30, cx + 0.30, cy - 0.45, cy + 0.95, cz - 0.34, cz + 0.30, grip)
    W.slab(cx - 0.38, cx + 0.38, cy + 0.90, cy + 1.40, cz - 0.64, cz + 0.20, guard)
    W.slab(cx - 0.66, cx + 0.66, cy - 0.80, cy - 0.44, cz - 0.82, cz + 0.76, guard)
    # 弯月刀身：六段紧贴递进上翘，中前段宽阔如新月，亮银大弧刃口 + 暗钢刀背
    segs = (
        (0.76, 1.95, -0.08, 0.58),
        (1.85, 3.15, -0.02, 0.78),
        (3.05, 4.35, 0.14, 1.08),
        (4.25, 5.50, 0.40, 1.44),
        (5.40, 6.55, 0.76, 1.82),
        (6.45, length, 1.20, 2.12),
    )
    for (a, b, z0, z1) in segs:
        W.slab(cx - t, cx + t, cy - b, cy - a, cz + z0, cz + z1, blade)
        W.slab(cx - t - 0.025, cx + t + 0.025, cy - b, cy - a, cz + z0, cz + z0 + 0.20, edge)
        W.slab(cx - t - 0.02, cx + t + 0.02, cy - b, cy - a, cz + z1 - 0.13, cz + z1, blade_d)
    # 上挑月牙刀尖
    W.slab(cx - t, cx + t, cy - length - 0.72, cy - length + 0.08, cz + 1.66, cz + 2.26, blade)
    W.slab(cx - t - 0.025, cx + t + 0.025, cy - length - 0.72, cy - length + 0.08, cz + 1.66, cz + 1.86, edge)
    if tassel:
        T = M.part("tassel", (cx, cy + 1.32, cz - 0.52), outline=False)
        T.slab(cx - 0.18, cx + 0.18, cy + 1.18, cy + 1.48, cz - 1.65, cz - 0.52, tassel)
        T.slab(cx - 0.30, cx + 0.30, cy + 1.12, cy + 1.56, cz - 2.25, cz - 1.55, tassel)
        M.parents = dict(getattr(M, "parents", {}), tassel="weapon")
    return W


def round_shield(M, wood="#A0703F", wood_d="#80552E", rim="#4A4E58", boss="#C4CAD2", paint=None, r=3.4):
    """圆盾：挂在 armA（角色左手）外侧，盾面朝外（+X）；导出时整块绕手转 45°，盾面朝向左前方。7×7 格的圆，外圈铁箍、木板纹、中间凸起的盾钉。"""
    cx, cy, cz = hand_center(M, 1)
    piv = (cx, cy, cz + 1.0)
    S = M.part("shield", piv)
    xs = int(cx - 0.5) + 1
    zc = cz + 1.0
    for y in range(-3, 4):
        for z in range(int(zc) - 4, int(zc) + 4):
            d = ((y + 0.5 - 0.5) ** 2 + (z + 0.5 - zc) ** 2) ** 0.5
            if d <= r:
                c = rim if d > r - 1.0 else (wood if (z % 2 == 0) else wood_d)
                S.put(xs, y, z, c)
                if paint and r - 2.2 < d <= r - 1.0:
                    S.face(xs, y, z, PX, paint)
    S.put(xs + 1, 0, int(zc), boss)                       # 盾钉
    S.face(xs + 1, 0, int(zc), PX, "#E6EAF0")
    S.slab(xs - 0.25, xs, cy - 0.3, cy + 0.3, cz - 1.0, cz + 2.0, "#5A3A26")   # 背面握把
    return S


def glaive(M, pole="#5A3A26", pole_d="#3E2718", blade="#AEB6C2", blade_d="#7E8796", edge="#E8EDF2",
           ring="#B08A3E", tassel="#C9443A", top=None):
    """偃月刀：竖握在 armB（角色右手）里，杆子穿过手，刀头在上、刃口朝前（-Y）。"""
    cx, cy, cz = hand_center(M, -1)
    hz = M.hz
    top = top if top is not None else hz + 9
    W = M.part("weapon", (cx, cy, cz))
    W.slab(cx - 0.3, cx + 0.3, cy - 0.3, cy + 0.3, -0.6, top, pole)                     # 长杆
    for z in (1.0, cz + 2.0, top - 3.0):
        W.slab(cx - 0.38, cx + 0.38, cy - 0.38, cy + 0.38, z, z + 0.3, pole_d)          # 杆箍
    W.slab(cx - 0.42, cx + 0.42, cy - 0.42, cy + 0.42, top - 0.4, top + 0.1, ring)      # 吞口
    W.slab(cx - 0.25, cx + 0.25, cy - 0.1, cy + 0.6, top - 2.4, top - 0.4, tassel)      # 红缨
    W.slab(cx - 0.35, cx + 0.35, cy - 0.2, cy + 0.9, top - 3.0, top - 2.3, tassel)
    # 刀头：一块向前鼓出的月牙，用格子摆（x 方向只有一格厚）
    x = int(cx - 0.5)
    rows = {  # z 相对 top 的偏移 -> 刀身占的 y 范围（含）；前端一格是刃口。整体是向前上方弯出去的月牙
        0: (-1, 0), 1: (-2, -1), 2: (-3, -2), 3: (-3, -2), 4: (-4, -3), 5: (-3, -3), 6: (-2, -2)}
    for dz, (y0, y1) in rows.items():
        for y in range(y0, y1 + 1):
            W.put(x, y, int(top) + dz, edge if y == y0 else blade)
    for dz in (1, 2, 3):                                                            # 刀背贴着杆子的一条
        W.put(x, 0, int(top) + dz, blade_d)
    W.put(x, -1, int(top) + 2, blade_d)
    W.put(x, 1, int(top) + 2, blade_d).put(x, 1, int(top) + 3, blade_d)             # 背后的回钩
    return W


def spear(M, shaft="#6E4A32", shaft_d="#4C3122", steel="#B9C1CC", steel_d="#7F8896", edge="#EEF2F6",
          ring="#5F6672", ahead=15.0, behind=7.0):
    """单手长矛：平握在 armB（角色右手）里，矛尖朝前（-Y），和刀一样的静止朝向，攻击动作可以直接复用。
    握点在矛杆后三分之一；矛头是一片菱形叶刃，后接铁箍；矛尾有铁镦。"""
    cx, cy, cz = hand_center(M, -1)
    W = M.part("weapon", (cx, cy, cz))
    r = 0.26
    W.slab(cx - r, cx + r, cy - ahead, cy + behind, cz - r, cz + r, shaft)                       # 矛杆
    for y0 in (cy - ahead + 4.0, cy - 1.2, cy + 0.9):                                             # 杆上的皮缠
        W.slab(cx - r - 0.04, cx + r + 0.04, y0, y0 + 0.5, cz - r - 0.04, cz + r + 0.04, shaft_d)
    W.slab(cx - 0.34, cx + 0.34, cy + behind - 0.05, cy + behind + 0.6, cz - 0.34, cz + 0.34, ring)   # 矛镦
    W.slab(cx - 0.36, cx + 0.36, cy - ahead - 0.9, cy - ahead + 0.1, cz - 0.36, cz + 0.36, ring)    # 矛头铁箍
    # 叶形矛头：竖着的一片（x 方向薄），从箍往前 3.4 格，中段最宽。
    t = 0.12
    tip0 = cy - ahead - 0.9
    for (a, b, w) in ((0.0, 0.8, 0.30), (0.8, 1.7, 0.52), (1.7, 2.5, 0.42), (2.5, 3.1, 0.26), (3.1, 3.6, 0.12)):
        W.slab(cx - t, cx + t, tip0 - b, tip0 - a, cz - w, cz + w, steel)
        W.slab(cx - t - 0.02, cx + t + 0.02, tip0 - b, tip0 - a, cz - w, cz - w + 0.1, edge)
        W.slab(cx - t - 0.02, cx + t + 0.02, tip0 - b, tip0 - a, cz + w - 0.1, cz + w, edge)
    W.slab(cx - t - 0.05, cx + t + 0.05, tip0 - 2.9, tip0, cz - 0.07, cz + 0.07, steel_d)      # 矛脊
    return W


def kite_shield(M, field="#2C4C88", field_d="#22396A", charge="#E8E0CA", rim="#59606B", rim_hi="#8A929D",
                boss="#B9C1CC", back="#6E4A32"):
    """鸢形盾：挂在 armA（角色左手）外侧，盾面朝外（+X），比圆盾再往外让一格；兵种用 rest_rot 把它转到身体左前方。
    上缘圆、下端尖，几乎从肩盖到小腿；两侧边缘往后收一格，形成弧面。盾面是蓝底、象牙白的倒 V 条纹（人字纹），
    外圈一道深色皮边，上半部有一颗铁盾钉。"""
    cx, cy, cz = hand_center(M, 1)
    piv = (cx, cy, cz + 1.0)
    S = M.part("shield", piv)
    xs = int(cx - 0.5) + 3
    hz = M.hz
    # z -> 半宽（格），盾面 y 范围 [-w, w)，中心在 y = 0 与 -1 之间
    rows = {hz + 2: 2, hz + 1: 3, hz: 3, hz - 1: 3, hz - 2: 3, hz - 3: 3, hz - 4: 3, hz - 5: 2, hz - 6: 2, hz - 7: 1}
    zmin = min(rows)
    for z, w in rows.items():
        for y in range(-w + 2, w + 2):
            edge = y in (-w + 2, w + 1) or z == hz + 2 or z == zmin or (w == 3 and z == hz + 1 and y in (-1, 4))
            x = xs - 1 if (y in (-w + 2, w + 1) and w >= 3) else xs                    # 两侧往后收：弧面
            if edge:
                S.put(x, y, z, rim)
                S.face(x, y, z, PX, rim_hi if z > hz else rim)
                continue
            S.put(x, y, z, field)
            v = z - abs(y - 1.5) + 0.5                                             # 倒 V：顶点朝下
            band = (hz - 2.5 <= v < hz - 0.5) or (hz - 6.5 <= v < hz - 4.5)          # 两道粗人字，远看也成形
            S.face(x, y, z, PX, charge if band else field)
    S.faces(xs, xs + 1, -1, 5, hz + 1, hz + 2, PX, rim_hi)
    by, bz = 1, hz - 1
    S.slab(xs + 1.0, xs + 1.45, by + 0.15, by + 1.85, bz + 0.15, bz + 1.85, boss)                # 盾钉
    S.slab(xs + 1.4, xs + 1.6, by + 0.6, by + 1.4, bz + 0.6, bz + 1.4, "#E6EAF0")
    S.slab(cx + 0.5, xs, cy - 0.3, cy + 0.3, cz - 1.0, cz + 2.0, back)                           # 背面握把，连到手上
    S.slab(xs - 0.2, xs, -0.6, 4.6, hz - 0.4, hz + 0.0, back)                                    # 背面挎带
    return S
