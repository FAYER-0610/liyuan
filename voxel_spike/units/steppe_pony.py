# -*- coding: utf-8 -*-
"""草原矮脚马（U202 牧民轻骑坐骑）：
暖沙黄淡骝毛色（Buckskin / Dun）+ 深褐背脊鳗线 + 粗厚蓬松黑褐长鬃尾 + 深褐蹄腕；
北疆游牧风格靛蓝毛毡鞍褥配象牙白菱纹边（蓝方队列识别）、粗鞣矮桥皮鞍（方便挂鞍潜驰）、
鞍后捆一卷象牙白毛毡行囊卷、胸前牛皮带挂蓝白草原毛穗与青铜小铃。
比武将的枣骝战马更低矮紧凑（腿高 5 格、躯干长 12 格、scale=1.02），灵动矫健，一眼区分。

完全兼容 horse.gd 的部件与挂点协议：body / head / mane / tail / legFL / legFR / legBL / legBR，
以及 M.seat / M.rein / M.mane_pivot。坐标沿用 voxkit：面朝 -Y，Z 向上，+X 为马的左侧。"""
from voxkit import Model, FRONT, TOP, PX, NX

KEY = "steppe_pony"
LABEL = "草原矮脚马"
PAL = dict(
    coat="#C6985C", coat_d="#9B713E", coat_hi="#DCB57C", dorsal="#6F4D2A",
    muzzle="#6E4E32", nostril="#2A1B14",
    mane="#2B201A", mane_hi="#4B382C",
    white="#F3EDE0", sock="#765637", hoof="#2A231E",
    eye="#1B1518", ear_in="#D5A680",
    cloth="#355B9E", cloth_d="#244075", ivory="#ECE4D0", ivory_d="#CFC5AE",
    saddle="#4D3524", saddle_hi="#6E4D35",
    brass="#CFA44E", iron="#8D95A0",
)

BX, BY0, BY1, BZ0, BZ1 = 4, -6, 6, 5, 12       # 躯干：8 宽、12 长、7 高；短壮四腿 0..5


def build():
    c = PAL
    M = Model(KEY, hz=BZ1)
    M.scale = 1.02
    # ---------------------------------------------------------------- 躯干：紧凑矮壮圆桶
    B = M.part("body", (0, 0, BZ0))
    B.box(-BX, BX, BY0, BY1, BZ0, BZ1, c["coat"]).chamfer(-BX, BX, BY0, BY1, BZ0, BZ1)
    B.cut(-BX, BX, BY0, BY0 + 1, BZ0, BZ0 + 1).cut(-BX, BX, BY1 - 1, BY1, BZ0, BZ0 + 1)
    B.cut(-BX, -BX + 1, BY0, BY1, BZ0, BZ0 + 1).cut(BX - 1, BX, BY0, BY1, BZ0, BZ0 + 1)
    B.cut(-BX, -BX + 1, BY0, BY1, BZ1 - 1, BZ1).cut(BX - 1, BX, BY0, BY1, BZ1 - 1, BZ1)
    B.box(-3, 3, BY0 - 1, BY0, BZ0 + 2, BZ1 - 1, c["coat"])                      # 胸口前鼓
    B.box(-3, 3, BY1, BY1 + 1, BZ0 + 2, BZ1 - 1, c["coat"])                      # 臀部浑圆
    B.faces(-BX, BX, BY0 - 1, BY1 + 1, BZ1 - 1, BZ1, TOP, c["coat_hi"])
    B.tint(-BX, BX, BY0, BY1, BZ0, BZ0 + 1, c["coat_d"])                         # 肚皮暗一号
    # 草原蒙古马标志：臀脊深褐鳗线（露出在鞍褥之后）
    B.faces(-1, 1, 3, BY1 + 1, BZ1 - 1, BZ1, TOP, c["dorsal"])

    # 靛蓝毛毡鞍褥（大块蓝方识别，两侧下缘象牙白游牧菱齿纹）
    for sx in (-1, 1):
        x0, x1 = (BX - 0.88, BX + 0.14) if sx > 0 else (-BX - 0.14, -BX + 0.88)
        B.slab(x0, x1, -2.8, 3.2, BZ0 + 1.5, BZ1 - 0.85, c["cloth"])
        # 下沿象牙白宽边 + 深蓝压边
        B.slab(x0 - 0.04 * (sx < 0), x1 + 0.04 * (sx > 0), -2.84, 3.24, BZ0 + 1.5, BZ0 + 1.92, c["ivory"])
        B.slab(x0 - 0.03 * (sx < 0), x1 + 0.03 * (sx > 0), -2.82, 3.22, BZ0 + 1.92, BZ0 + 2.15, c["cloth_d"])
        # 三枚游牧象牙白菱纹
        xe = BX + 0.14 if sx > 0 else -BX - 0.18
        for yc in (-1.6, 0.2, 2.0):
            B.slab(xe, xe + 0.04, yc - 0.42, yc + 0.42, BZ0 + 2.85, BZ0 + 3.25, c["ivory"])
            B.slab(xe, xe + 0.04, yc - 0.22, yc + 0.22, BZ0 + 2.65, BZ0 + 3.45, c["ivory"])
    B.tint(-3, 3, -3, 3, BZ1 - 1, BZ1, c["cloth"])                               # 马背蓝毡

    # 粗鞣矮桥皮鞍（前后桥低平利落，便于骑手侧挂）
    B.box(-2, 2, -2, 2, BZ1, BZ1 + 1, c["saddle"])
    B.faces(-2, 2, -2, 2, BZ1, BZ1 + 1, TOP, c["saddle_hi"])
    B.slab(-2.0, 2.0, -2.75, -1.85, BZ1, BZ1 + 1.65, c["saddle"])                # 矮前鞍桥
    B.slab(-1.85, 1.85, -2.78, -1.88, BZ1 + 1.48, BZ1 + 1.72, c["brass"])        # 铜边饰
    B.slab(-2.0, 2.0, 1.85, 2.65, BZ1, BZ1 + 1.45, c["saddle"])                  # 矮后鞍桥

    # 鞍后象牙白毛毡行囊卷（略后置，和骑手后背留出舒展空间，50° 后视辨识度极高）
    B.slab(-2.55, 2.55, 3.15, 4.45, BZ1 - 0.15, BZ1 + 1.10, c["ivory"])
    B.slab(-2.58, 2.58, 3.12, 4.48, BZ1 - 0.18, BZ1 + 0.22, c["ivory_d"])
    for xb in (-1.55, 1.25):
        B.slab(xb, xb + 0.32, 3.08, 4.52, BZ1 - 0.22, BZ1 + 1.18, c["saddle"])   # 两道捆扎皮带

    # 肚带 + 马镫（短皮带 + 铁镫）
    B.slab(-BX - 0.08, BX + 0.08, -0.55, 0.15, BZ0 - 0.06, BZ0 + 1.6, c["saddle"])
    for sx in (-1, 1):
        x0 = BX + 0.12 if sx > 0 else -BX - 0.42
        B.slab(x0, x0 + 0.3, 0.0, 0.4, BZ0 - 0.15, BZ1 - 0.1, c["saddle"])
        B.slab(x0 - 0.1, x0 + 0.4, -0.4, 0.8, BZ0 - 0.5, BZ0 - 0.15, c["iron"])

    # 胸前牛皮带 + 蓝白草原穗 + 青铜小铃（区隔主角战马的朱红踏缨）
    B.slab(-3.1, 3.1, BY0 - 1.16, BY0 - 0.88, BZ1 - 3.0, BZ1 - 2.6, c["saddle"])
    for i, x in enumerate((-2.5, -1.3, 0.0, 1.3, 2.5)):
        col = c["cloth"] if i % 2 == 0 else c["ivory"]
        B.slab(x - 0.30, x + 0.30, BY0 - 1.30, BY0 - 0.98, BZ1 - 4.05, BZ1 - 2.90, col)
    B.slab(-0.42, 0.42, BY0 - 1.38, BY0 - 0.94, BZ1 - 3.65, BZ1 - 2.95, c["brass"])  # 正中铜铃

    # ---------------------------------------------------------------- 四条短壮腿：3×3 柱，深褐蹄腕 + 黑蹄
    for nm, x0, y0 in (("legFL", 1, BY0 + 1), ("legFR", -4, BY0 + 1), ("legBL", 1, BY1 - 4), ("legBR", -4, BY1 - 4)):
        L = M.part(nm, (x0 + 1.5, y0 + 1.5, BZ0))
        L.box(x0, x0 + 3, y0, y0 + 3, 1, BZ0, c["coat"])
        L.tint(x0, x0 + 3, y0, y0 + 3, 1, 2, c["sock"])                          # 草原深褐蹄腕
        L.box(x0, x0 + 3, y0, y0 + 3, 0, 1, c["hoof"])
        L.faces(x0, x0 + 3, y0, y0 + 1, 2, BZ0, FRONT, c["coat_hi"])

    # ---------------------------------------------------------------- 粗短颈 + 大方头 + 蓬松黑褐鬃
    H = M.part("head", (0, BY0 + 1, BZ1 - 1))
    H.box(-2, 2, BY0 - 2, BY0 + 2, BZ1 - 2, BZ1 + 2, c["coat"])                  # 粗颈根
    H.box(-2, 2, BY0 - 3, BY0 + 1, BZ1 + 2, BZ1 + 4, c["coat"])                  # 颈中段
    S0, S1, Z0, Z1 = BY0 - 7, BY0 - 1, BZ1 + 4, BZ1 + 9
    H.box(-3, 3, S0, S1, Z0, Z1, c["coat"]).chamfer(-3, 3, S0, S1, Z0, Z1)
    H.cut(-3, 3, S0, S0 + 1, Z1 - 1, Z1)
    H.box(-2, 2, S0 - 3, S0, Z0, Z0 + 3, c["coat"])                              # 口鼻
    H.cut(-2, 2, S0 - 3, S0 - 2, Z0 + 2, Z0 + 3)
    H.tint(-2, 2, S0 - 3, S0 - 1, Z0, Z0 + 3, c["muzzle"])
    H.face(-2, S0 - 3, Z0 + 1, FRONT, c["nostril"]).face(1, S0 - 3, Z0 + 1, FRONT, c["nostril"])
    # 额前白星
    H.faces(-1, 1, S0, S0 + 1, Z0 + 3, Z1 - 1, FRONT, c["white"])
    H.faces(-1, 1, S0 - 1, S0, Z0 + 2, Z0 + 3, TOP, c["white"])
    # 灵动大眼
    for sx, d in ((1, PX), (-1, NX)):
        x = 2 if sx > 0 else -3
        for y in (S0 + 1, S0 + 2):
            H.face(x, y, Z0 + 2, d, c["eye"]).face(x, y, Z0 + 3, d, c["eye"])
        xs = 3.0 if sx > 0 else -3.03
        H.slab(xs, xs + 0.03, S0 + 1.15, S0 + 1.55, Z0 + 3.35, Z0 + 3.75, "#FFFFFF")
    # 竖耳
    for x in (-3, 2):
        H.box(x, x + 1, S1 - 2, S1 - 1, Z1, Z1 + 2, c["coat"]).put(x, S1 - 2, Z1 + 2, c["coat_d"])
        H.face(x, S1 - 2, Z1, FRONT, c["ear_in"]).face(x, S1 - 2, Z1 + 1, FRONT, c["ear_in"])
    # 浓密草原黑褐长鬃（更野性蓬松，向两侧翻出几缕）
    H.box(-1, 1, S0 + 1, S1 - 2, Z1, Z1 + 1, c["mane"]).box(-1, 1, S0, S0 + 1, Z1 - 1, Z1, c["mane"])
    H.box(-1, 1, S1 - 2, S1, Z1 - 1, Z1 + 1, c["mane"])
    H.box(-2, 2, S1, S1 + 2, Z0 - 1, Z1, c["mane"])
    H.box(-2, 2, S1 + 2, S1 + 3, BZ1, Z0 + 1, c["mane"])
    H.box(-1, 2, S1 + 3, S1 + 4, BZ1 - 2, BZ1 + 1, c["mane"])
    for (y, z) in ((S1, Z0 - 2), (S1 + 1, Z0 - 3), (S1 + 2, BZ1 - 1), (S1 + 3, BZ1 - 3)):
        H.box(2, 3, y, y + 1, z, z + 2, c["mane"])
    H.faces(-2, 2, S1, S1 + 4, BZ1 - 2, Z1 + 1, TOP, c["mane_hi"])

    # 游牧皮笼头 + 靛蓝额饰结（区隔红缨）
    H.slab(-2.1, 2.1, S0 - 1.6, S0 - 1.1, Z0 - 0.05, Z0 + 2.6, c["saddle"])
    H.slab(-3.08, 3.08, S0 + 3.3, S0 + 3.8, Z0 - 0.05, Z1 - 0.3, c["saddle"])
    for sx in (-1, 1):
        H.slab(sx * 2.05 - 0.24, sx * 2.05 + 0.24, S0 - 1.6, S0 - 1.0, Z0 + 0.2, Z0 + 0.8, c["brass"])
        x0 = sx * 2.12
        H.slab(x0 - 0.06, x0 + 0.06, S0 - 1.2, S1 + 1.0, Z0 + 0.5, Z0 + 0.65, c["saddle"])
    H.slab(-0.55, 0.55, S0 + 2.5, S0 + 3.5, Z1 + 0.9, Z1 + 2.0, c["cloth"])      # 额前靛蓝结
    H.slab(-0.35, 0.35, S0 + 2.65, S0 + 3.35, Z1 + 2.0, Z1 + 2.35, c["ivory"])
    H.slab(-0.5, 0.5, S0 + 1.6, S0 + 2.4, Z0 - 1.25, Z0 + 0.05, c["cloth"])      # 颔下蓝穗

    # ---------------------------------------------------------------- 蓬松草原马尾：尾根扎靛蓝布带
    T = M.part("tail", (0, BY1 + 0.5, BZ1 - 1))
    T.box(-1, 1, BY1, BY1 + 2, BZ1 - 2, BZ1, c["mane"])
    T.box(-1, 1, BY1 + 1, BY1 + 3, BZ1 - 4, BZ1 - 2, c["mane"])
    T.box(-2, 2, BY1 + 2, BY1 + 4, BZ1 - 7, BZ1 - 4, c["mane"])
    T.box(-2, 2, BY1 + 3, BY1 + 4, BZ1 - 9, BZ1 - 7, c["mane"]).put(-2, BY1 + 3, BZ1 - 9, c["mane_hi"])
    T.faces(-1, 1, BY1, BY1 + 2, BZ1 - 1, BZ1, TOP, c["mane_hi"])
    T.slab(-0.7, 0.7, BY1 + 0.55, BY1 + 1.45, BZ1 - 2.2, BZ1 + 0.1, c["cloth"])  # 靛蓝扎尾带

    M.parents = {"head": "body", "tail": "body", "legFL": "body", "legFR": "body", "legBL": "body", "legBR": "body"}
    M.mane_pivot = (0, BY0 - 1, BZ1 + 5)
    M.seat = (0.0, 0.2, BZ1 + 1.0)
    M.rein = (0.0, -2.3, BZ1 + 2.3)
    M.pal = c
    return M
