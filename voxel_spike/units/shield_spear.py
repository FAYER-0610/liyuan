# -*- coding: utf-8 -*-
"""盾矛卫（蓝方兵团）：平顶桶盔（十字视缝 + 透气孔）、锁子甲、蓝色长罩袍配象牙白人字纹、双皮带，
左臂鸢形盾、右手单手长矛。整团 24 人，能结盾墙、圆阵、冲锋。"""
from voxkit import Model, legs, arms, FRONT, TOP, BACK, PX, NX
from gear import spear, kite_shield

KEY = "shield_spear"
LABEL = "盾矛卫"
PAL = dict(coat="#3D62A8", coat_d="#2A467C", coat_hi="#5A80C4", charge="#E8E0CA", charge_d="#C9C0A8",
           mail="#7C838E", mail_d="#5D636D", mail_hi="#9AA1AB", belt="#4A3326", belt_d="#33231A", buckle="#C8A050",
           helm="#A0A8B3", helm_hi="#BCC3CC", helm_d="#6E7682", slit="#16181D", glove="#3A2C24", boot="#2A2420")


def build():
    c = PAL
    M = Model(KEY, hz=6)
    hz = M.hz
    # 腿：锁子护腿 + 黑靴
    legs(M, c["boot"], c["mail"], h=2)
    for nm in ("footA", "footB"):
        P = M.parts[nm]
        x0 = min(k[0] for k in P.vox)
        P.face(x0, 0, 1, FRONT, c["mail_d"])
    B = M.part("body")
    # 长罩袍：下摆到膝，比普通兵长一格，前后开衩露出锁甲
    B.box(-3, 3, -2, 3, 1, 3, c["coat"]).chamfer(-3, 3, -2, 3, 1, 3)
    B.slab(-3.07, 3.07, -2.07, 3.07, 1.0, 1.24, c["coat_d"])
    B.faces(-1, 1, -2, -1, 1, 2, FRONT, c["mail_d"])                   # 前开衩
    B.faces(-1, 1, 2, 3, 1, 2, BACK, c["mail_d"])                      # 后开衩
    B.box(-2, 2, -1, 2, 3, hz, c["coat"])                              # 上身
    B.faces(-2, 2, -1, 2, hz - 1, hz, TOP, c["mail_hi"])               # 肩头露出锁甲
    B.tint(-2, 2, -1, 2, hz - 1, hz, c["mail"])
    B.box(-1, 1, 0, 1, hz, hz + 1, c["mail_d"])                        # 锁子护颈（被盔遮住大半）
    # 象牙白人字纹：胸前一个倒 V，下摆正中一道竖条；背后同样
    for (x, z) in ((-2, hz - 2), (1, hz - 2), (-1, hz - 3), (0, hz - 3)):
        B.face(x, -1, z, FRONT, c["charge"])
        B.face(x, 2, z, BACK, c["charge"])
    for z in (1, 2):
        for x in (-2, 1):
            B.face(x, -2, z, FRONT, c["charge"])
            B.face(x, 3, z, BACK, c["charge"])
    # 双皮带：一条束腰，一条斜挎在胯上
    B.tint(-2, 2, -1, 2, 3, 4, c["belt"])
    B.face(-1, -1, 3, FRONT, c["buckle"])
    B.slab(-3.1, 3.1, -2.12, 3.12, 2.55, 2.8, c["belt_d"])
    B.slab(1.2, 1.7, -2.16, -2.08, 2.5, 2.85, c["buckle"])
    # 手臂：锁子袖 + 皮手套 + 铁护肩
    arms(M, c["mail"], hand=c["glove"], x=2, cuff=c["glove"])
    for nm, x0, d in (("armA", 2, PX), ("armB", -3, NX)):
        P = M.parts[nm]
        P.faces(x0, x0 + 1, 0, 1, hz - 1, hz, TOP, c["helm_hi"])
        xo = x0 + 1 if x0 > 0 else x0 - 1
        P.box(xo, xo + 1, -1, 2, hz - 2, hz, c["helm"])                # 护肩往外多一格
        P.box(x0, x0 + 1, -1, 0, hz - 2, hz, c["helm"])
        P.box(x0, x0 + 1, 1, 2, hz - 2, hz, c["helm"])
        P.faces(min(x0, xo), max(x0, xo) + 1, -1, 2, hz - 1, hz, TOP, c["helm_hi"])
        P.faces(xo, xo + 1, -1, 2, hz - 2, hz - 1, d, c["helm_d"])
    # 平顶桶盔：整颗头都是铁，四条竖棱削角，顶面一块亮铁
    H = M.part("head", (0, 0.5, hz))
    H.box(-4, 4, -3, 4, hz, hz + 7, c["helm"])
    for x in (-4, 3):
        for y in (-3, 3):
            H.cut(x, x + 1, y, y + 1, hz, hz + 7)
    H.faces(-3, 3, -2, 3, hz + 6, hz + 7, TOP, c["helm_hi"])
    for (x, y) in ((-4, -2), (3, -2), (-4, 2), (3, 2)):
        H.face(x, y, hz + 6, TOP, c["helm_hi"])
    for x in range(-3, 3):                                                # 盔顶漆一道蓝十字：俯视时认得出是蓝方
        for y in (0, 1):
            H.face(x, y, hz + 6, TOP, c["coat"])
    for y in range(-2, 3):
        for x in (-1, 0):
            H.face(x, y, hz + 6, TOP, c["coat"])
    H.box(-3, 3, 4, 5, hz + 1, hz + 6, c["coat"])                         # 盔后垂下的蓝色披巾，从背后看是一大片队伍色
    H.faces(-3, 3, 4, 5, hz + 5, hz + 6, TOP, c["coat_hi"])
    H.faces(-3, 3, 4, 5, hz + 1, hz + 2, BACK, c["coat_d"])
    H.face(-1, 4, hz + 3, BACK, c["charge"]).face(0, 4, hz + 3, BACK, c["charge"])
    H.slab(-4.06, 4.06, -3.06, 4.06, hz + 0.0, hz + 0.45, c["helm_d"])    # 盔口一圈深铁
    H.slab(-4.08, 4.08, -3.08, 4.08, hz + 5.55, hz + 5.85, c["helm_d"])   # 盔顶下一道箍
    # 十字视缝：一道横缝被正中的竖条分开
    H.slab(-3.0, -0.45, -3.12, -3.02, hz + 3.55, hz + 4.05, c["slit"])
    H.slab(0.45, 3.0, -3.12, -3.02, hz + 3.55, hz + 4.05, c["slit"])
    H.slab(-0.42, 0.42, -3.2, -3.0, hz + 0.45, hz + 5.55, c["helm_hi"])   # 正中竖条，略凸
    for (x, z) in ((1.3, 1.2), (2.1, 1.2), (1.3, 2.0), (2.1, 2.0), (1.7, 2.8)):  # 右下透气孔
        H.slab(x - 0.16, x + 0.16, -3.1, -3.02, hz + z - 0.16, hz + z + 0.16, c["slit"])
    for x in (-3.4, 3.1):                                                 # 两侧铆钉
        H.slab(x, x + 0.3, -1.3, -0.7, hz + 3.7, hz + 4.3, c["buckle"])
    # 表情部件：游戏按名字切换，桶盔下看不见，放一片藏在盔里的薄片
    for nm in ("face_open", "face_tight", "face_happy"):
        F = M.part(nm, (0, 0.5, hz), outline=False)
        F.slab(-0.2, 0.2, 0.0, 0.2, hz + 3.0, hz + 3.2, c["slit"])
    spear(M)
    kite_shield(M, charge=c["charge"])
    M.rest_rot = {"shield": (0.0, 0.0, -65.0)}                         # 盾面转到身体左前方，护住半边身子
    M.pal = c
    return M
