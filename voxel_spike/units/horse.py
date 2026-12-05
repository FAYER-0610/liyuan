# -*- coding: utf-8 -*-
"""武将的坐骑：枣骝战马。深枣红毛、黑鬃黑尾、额前一道白星顺鼻梁、四蹄白袜；
靛蓝鞍褥镶金边（和武将腰带同色），黑皮鞍，辔头挂朱红缨，胸前一串朱红踏缨。
Q 版比例：大头、粗短颈、圆桶身、短粗腿，和体素小人放在一起是一对。

部件：body（躯干 + 鞍具）、head（颈 + 头 + 鬃 + 辔头，枢轴在颈根，可以点头）、
      legFL / legFR / legBL / legBR（四条腿，枢轴在肩 / 胯）、tail（马尾，枢轴在尾根，会甩）。
骑乘挂点：M.seat（鞍座正中，骑手的胯落在这里，方块坐标）；M.rein（双手握缰的位置）。
坐标沿用 voxkit：面朝 -Y，Z 向上，+X 是马的左侧。"""
from voxkit import Model, FRONT, BACK, TOP, PX, NX

KEY = "horse"
LABEL = "战马"
PAL = dict(coat="#8E4B2B", coat_d="#6C3720", coat_hi="#AA6038", muzzle="#5A2E1C", nostril="#2A1814",
           mane="#231A18", mane_hi="#41322B", white="#F2EEE4", hoof="#2A2420", eye="#1A1416", ear_in="#C98A6A",
           cloth="#2F4E86", cloth_d="#22396A", gold="#C8A050", saddle="#3A2A22", saddle_hi="#5A4232",
           red="#C9443A", red_d="#9A3028", iron="#8A909A")

BX, BY0, BY1, BZ0, BZ1 = 4, -7, 7, 6, 13       # 躯干：8 宽、14 长、7 高；腿 0..6


def build():
    c = PAL
    M = Model(KEY, hz=BZ1)
    M.scale = 1.12
    # ---------------------------------------------------------------- 躯干：圆桶
    B = M.part("body", (0, 0, BZ0))
    B.box(-BX, BX, BY0, BY1, BZ0, BZ1, c["coat"]).chamfer(-BX, BX, BY0, BY1, BZ0, BZ1)
    B.cut(-BX, BX, BY0, BY0 + 1, BZ0, BZ0 + 1).cut(-BX, BX, BY1 - 1, BY1, BZ0, BZ0 + 1)      # 胸下、臀下收
    B.cut(-BX, -BX + 1, BY0, BY1, BZ0, BZ0 + 1).cut(BX - 1, BX, BY0, BY1, BZ0, BZ0 + 1)      # 肚皮两侧收圆
    B.cut(-BX, -BX + 1, BY0, BY1, BZ1 - 1, BZ1).cut(BX - 1, BX, BY0, BY1, BZ1 - 1, BZ1)      # 背脊两侧收圆
    B.box(-3, 3, BY0 - 1, BY0, BZ0 + 2, BZ1 - 1, c["coat"])                                  # 胸口往前鼓
    B.box(-3, 3, BY1, BY1 + 1, BZ0 + 2, BZ1 - 1, c["coat"])                                  # 臀部往后鼓
    B.faces(-BX, BX, BY0 - 1, BY1 + 1, BZ1 - 1, BZ1, TOP, c["coat_hi"])
    B.tint(-BX, BX, BY0, BY1, BZ0, BZ0 + 1, c["coat_d"])                                     # 肚皮暗一号
    # 鞍褥：靛蓝，搭在两侧，下沿一道金边，四角金色回纹
    for sx in (-1, 1):
        x0, x1 = (BX - 0.88, BX + 0.12) if sx > 0 else (-BX - 0.12, -BX + 0.88)
        B.slab(x0, x1, -2.6, 3.6, BZ0 + 1.6, BZ1 - 0.9, c["cloth"])
        B.slab(x0 - 0.04 * (sx < 0), x1 + 0.04 * (sx > 0), -2.65, 3.65, BZ0 + 1.6, BZ0 + 1.95, c["gold"])
        xe = BX + 0.13 if sx > 0 else -BX - 0.16
        B.slab(xe, xe + 0.03, -2.2, -1.4, BZ0 + 2.3, BZ0 + 2.6, c["gold"])
        B.slab(xe, xe + 0.03, -2.2, -1.9, BZ0 + 2.3, BZ0 + 3.3, c["gold"])
        B.slab(xe, xe + 0.03, 2.4, 3.2, BZ0 + 2.3, BZ0 + 2.6, c["gold"])
        B.slab(xe, xe + 0.03, 2.9, 3.2, BZ0 + 2.3, BZ0 + 3.3, c["gold"])
    B.tint(-3, 3, -2, 3, BZ1 - 1, BZ1, c["cloth"])                                            # 背上那段鞍褥
    # 黑皮鞍：前后鞍桥高起，前鞍桥顶一道金
    B.box(-2, 2, -2, 3, BZ1, BZ1 + 1, c["saddle"])
    B.faces(-2, 2, -2, 3, BZ1, BZ1 + 1, TOP, c["saddle_hi"])
    B.box(-2, 2, -3, -2, BZ1, BZ1 + 2, c["saddle"])
    B.box(-2, 2, 3, 4, BZ1, BZ1 + 2, c["saddle"])
    B.faces(-2, 2, -3, -2, BZ1 + 1, BZ1 + 2, TOP, c["gold"])
    # 马镫：皮带 + 铁镫
    for sx in (-1, 1):
        x0 = BX + 0.1 if sx > 0 else -BX - 0.4
        B.slab(x0, x0 + 0.3, 0.2, 0.6, BZ0 - 0.2, BZ1, c["saddle"])
        B.slab(x0 - 0.1, x0 + 0.4, -0.2, 1.0, BZ0 - 0.55, BZ0 - 0.2, c["iron"])
    # 胸前踏缨：皮带一道，下面挂一串朱红
    B.slab(-3.1, 3.1, BY0 - 1.15, BY0 - 0.9, BZ1 - 3.0, BZ1 - 2.6, c["saddle"])
    for x in (-3, -2, -1, 0, 1, 2):
        B.slab(x + 0.2, x + 0.8, BY0 - 1.3, BY0 - 1.0, BZ1 - 4.2 + 0.25 * (x % 2), BZ1 - 2.9, c["red"])
    # ---------------------------------------------------------------- 四条腿：3×3 短粗柱，白袜黑蹄
    for nm, x0, y0 in (("legFL", 1, BY0 + 1), ("legFR", -4, BY0 + 1), ("legBL", 1, BY1 - 4), ("legBR", -4, BY1 - 4)):
        L = M.part(nm, (x0 + 1.5, y0 + 1.5, BZ0))
        L.box(x0, x0 + 3, y0, y0 + 3, 1, BZ0, c["coat"])
        L.tint(x0, x0 + 3, y0, y0 + 3, 1, 2, c["white"])
        L.box(x0, x0 + 3, y0, y0 + 3, 0, 1, c["hoof"])
        L.faces(x0, x0 + 3, y0, y0 + 1, 2, BZ0, FRONT, c["coat_hi"])
    # ---------------------------------------------------------------- 颈和头：粗颈前倾，大方头
    H = M.part("head", (0, BY0 + 1, BZ1 - 1))
    H.box(-2, 2, BY0 - 2, BY0 + 2, BZ1 - 2, BZ1 + 2, c["coat"])                               # 颈根
    H.box(-2, 2, BY0 - 3, BY0 + 1, BZ1 + 2, BZ1 + 4, c["coat"])                               # 颈中段往前探
    S0, S1, Z0, Z1 = BY0 - 7, BY0 - 1, BZ1 + 4, BZ1 + 9                                        # 头骨
    H.box(-3, 3, S0, S1, Z0, Z1, c["coat"]).chamfer(-3, 3, S0, S1, Z0, Z1)
    H.cut(-3, 3, S0, S0 + 1, Z1 - 1, Z1)                                                       # 额头前沿收一格
    H.box(-2, 2, S0 - 3, S0, Z0, Z0 + 3, c["coat"])                                           # 口鼻往前伸
    H.cut(-2, 2, S0 - 3, S0 - 2, Z0 + 2, Z0 + 3)
    H.tint(-2, 2, S0 - 3, S0 - 1, Z0, Z0 + 3, c["muzzle"])
    H.face(-2, S0 - 3, Z0 + 1, FRONT, c["nostril"]).face(1, S0 - 3, Z0 + 1, FRONT, c["nostril"])
    # 白星：额头正中一块，顺鼻梁一道到鼻尖
    H.faces(-1, 1, S0, S0 + 1, Z0 + 3, Z1 - 1, FRONT, c["white"])
    H.faces(-1, 1, S0 - 2, S0, Z0 + 2, Z0 + 3, TOP, c["white"])
    H.faces(-1, 1, S0 + 1, S0 + 3, Z1 - 1, Z1, TOP, c["white"])
    # 眼睛：头侧偏前，深色 2 格 + 一点高光
    for sx, d in ((1, PX), (-1, NX)):
        x = 2 if sx > 0 else -3
        for y in (S0 + 1, S0 + 2):
            H.face(x, y, Z0 + 2, d, c["eye"]).face(x, y, Z0 + 3, d, c["eye"])
        xs = 3.0 if sx > 0 else -3.03
        H.slab(xs, xs + 0.03, S0 + 1.15, S0 + 1.55, Z0 + 3.35, Z0 + 3.75, "#FFFFFF")
    # 耳朵：竖起来，内侧浅色
    for x in (-3, 2):
        H.box(x, x + 1, S1 - 2, S1 - 1, Z1, Z1 + 2, c["coat"]).put(x, S1 - 2, Z1 + 2, c["coat_d"])
        H.face(x, S1 - 2, Z1, FRONT, c["ear_in"]).face(x, S1 - 2, Z1 + 1, FRONT, c["ear_in"])
    # 黑鬃：额前一绺刘海，顺颈背一道厚鬃，往左侧（+X）翻出几缕
    H.box(-1, 1, S0 + 1, S1 - 2, Z1, Z1 + 1, c["mane"]).box(-1, 1, S0, S0 + 1, Z1 - 1, Z1, c["mane"])
    H.box(-1, 1, S1 - 2, S1, Z1 - 1, Z1 + 1, c["mane"])
    H.box(-1, 2, S1, S1 + 2, Z0 - 1, Z1, c["mane"])
    H.box(-1, 2, S1 + 2, S1 + 3, BZ1, Z0 + 1, c["mane"])
    H.box(-1, 2, S1 + 3, S1 + 4, BZ1 - 2, BZ1 + 1, c["mane"])
    for (y, z) in ((S1, Z0 - 2), (S1 + 1, Z0 - 3), (S1 + 2, BZ1 - 1), (S1 + 3, BZ1 - 3)):
        H.box(2, 3, y, y + 1, z, z + 2, c["mane"])
    H.faces(-1, 2, S1, S1 + 4, BZ1 - 2, Z1 + 1, TOP, c["mane_hi"])
    # 辔头：鼻带、颊带深皮，嚼环铁色；额前、颔下挂朱红缨
    H.slab(-2.1, 2.1, S0 - 1.6, S0 - 1.1, Z0 - 0.05, Z0 + 2.6, c["saddle"])
    H.slab(-3.08, 3.08, S0 + 3.3, S0 + 3.8, Z0 - 0.05, Z1 - 0.3, c["saddle"])
    for sx in (-1, 1):
        H.slab(sx * 2.05 - 0.25, sx * 2.05 + 0.25, S0 - 1.6, S0 - 1.0, Z0 + 0.2, Z0 + 0.8, c["iron"])
    H.slab(-0.5, 0.5, S0 + 2.6, S0 + 3.6, Z1 + 0.9, Z1 + 2.2, c["red"])                     # 额前红缨
    H.slab(-0.6, 0.6, S0 + 1.6, S0 + 2.6, Z0 - 1.4, Z0 + 0.05, c["red"])                    # 颔下红缨
    H.slab(-0.7, 0.7, S0 + 1.5, S0 + 2.7, Z0 - 1.7, Z0 - 1.3, c["red_d"])
    for sx in (-1, 1):                                                                         # 缰绳：嚼环到前鞍桥
        x0 = sx * 2.12
        H.slab(x0 - 0.06, x0 + 0.06, S0 - 1.2, S1 + 1.0, Z0 + 0.5, Z0 + 0.65, c["saddle"])
    # ---------------------------------------------------------------- 马尾：根部上翘，往下散开
    T = M.part("tail", (0, BY1 + 0.5, BZ1 - 1))
    T.box(-1, 1, BY1, BY1 + 2, BZ1 - 2, BZ1, c["mane"])
    T.box(-1, 1, BY1 + 1, BY1 + 3, BZ1 - 4, BZ1 - 2, c["mane"])
    T.box(-2, 2, BY1 + 2, BY1 + 4, BZ1 - 7, BZ1 - 4, c["mane"])
    T.box(-2, 2, BY1 + 3, BY1 + 4, BZ1 - 9, BZ1 - 7, c["mane"]).put(-2, BY1 + 3, BZ1 - 9, c["mane_hi"])
    T.faces(-1, 1, BY1, BY1 + 2, BZ1 - 1, BZ1, TOP, c["mane_hi"])
    T.slab(-0.65, 0.65, BY1 + 0.6, BY1 + 1.4, BZ1 - 2.3, BZ1 + 0.1, c["red"])                 # 尾根扎一道红绳
    M.parents = {"head": "body", "tail": "body", "legFL": "body", "legFR": "body", "legBL": "body", "legBR": "body"}
    M.seat = (0.0, 0.5, BZ1 + 1.0)            # 鞍座上沿正中
    M.rein = (0.0, -2.5, BZ1 + 2.5)           # 前鞍桥上方，握缰的位置
    M.pal = c
    return M
