# -*- coding: utf-8 -*-
"""守将（红方首领）：铁盔高红缨、黑须、铁甲叶配朱红衬袍和护肩，双手竖持偃月刀。比普通兵大两号、更宽。"""
from voxkit import Model, head, face, legs, arms, FRONT, TOP, BACK, PX, NX
from gear import glaive

KEY = "commander"
LABEL = "守将"
PAL = dict(robe="#B8433A", robe_d="#8A2E27", iron="#555A66", iron_d="#3C4049", iron_hi="#7A808E", gold="#C8A050",
           boot="#26221F", pants="#3A2A26", hair="#1C1818", beard="#241C1A", plume="#D8453A", plume_d="#A8322A",
           eye="#1E1A22", mouth="#9A4A48", skin="#F4CFB0")


def build():
    c = PAL
    M = Model(KEY, hz=7)
    M.skin = c["skin"]
    M.scale = 1.22
    M.arm_x = 3
    hz = M.hz
    legs(M, c["boot"], c["pants"], h=2)
    B = M.part("body")
    B.box(-3, 3, -2, 3, 1, 3, c["robe"]).chamfer(-3, 3, -2, 3, 1, 3)    # 朱红衬袍下摆
    B.slab(-3.07, 3.07, -2.07, 3.07, 1.0, 1.24, c["robe_d"])
    B.box(-3, 3, -2, 3, 2, 3, c["iron"]).chamfer(-3, 3, -2, 3, 2, 3)    # 甲裙
    for x in range(-3, 3):
        B.face(x, -2, 2, FRONT, c["iron_d"] if x % 2 else c["iron"])
    B.box(-3, 3, -1, 2, 3, hz, c["iron"])                               # 胸甲，比兵宽一圈
    for z in range(3, hz):                                              # 甲叶：一排深一排浅
        B.faces(-3, 3, -1, 0, z, z + 1, FRONT, c["iron_d"] if z % 2 else c["iron"])
    B.tint(-3, 3, -1, 2, 3, 4, c["robe_d"])                             # 束甲腰带
    B.face(-1, -1, 3, FRONT, c["gold"]).face(0, -1, 3, FRONT, c["gold"])
    B.box(-1, 1, -2, -1, hz - 3, hz - 1, c["iron_hi"])                  # 护心镜
    B.face(-1, -2, hz - 2, FRONT, c["gold"]).face(0, -2, hz - 2, FRONT, c["gold"])
    B.box(-3, 3, 2, 3, 3, hz, c["robe"])                                # 背后的朱红披风
    B.box(-3, 3, 3, 4, 1, hz - 1, c["robe"])
    B.faces(-3, 3, 3, 4, 1, 2, BACK, c["robe_d"])
    arms(M, c["robe"], x=3, cuff=c["iron_d"])
    for nm, x0, d in (("armA", 3, PX), ("armB", -4, NX)):               # 护肩：盖在肩上，往外多出一格
        P = M.parts[nm]
        P.box(x0, x0 + 1, -1, 2, hz - 2, hz, c["iron"])
        xo = x0 + 1 if x0 > 0 else x0 - 1
        P.box(xo, xo + 1, -1, 2, hz - 2, hz, c["iron"])
        P.faces(min(x0, xo), max(x0, xo) + 1, -1, 2, hz - 1, hz, TOP, c["iron_hi"])
        P.faces(xo, xo + 1, -1, 2, hz - 2, hz - 1, d, c["robe_d"])
    H = head(M, c["hair"], None, bangs=(), bangs2=(), side=True)
    H.tint(-4, 4, -3, 4, hz + 3, hz + 7, c["iron"], only=c["hair"])     # 铁盔
    H.faces(-3, 3, -2, 3, hz + 6, hz + 7, TOP, c["iron_hi"])
    H.slab(-4.1, 4.1, -3.1, 4.1, hz + 3.6, hz + 4.0, c["gold"])         # 盔沿金边
    H.box(-1, 1, 0, 2, hz + 7, hz + 8, c["gold"])                       # 盔顶
    H.box(-1, 1, 0, 2, hz + 8, hz + 11, c["plume"])                     # 高红缨，往后甩
    H.box(-1, 1, 2, 3, hz + 9, hz + 11, c["plume_d"]).box(-1, 1, 3, 4, hz + 9, hz + 10, c["plume_d"])
    H.tint(-3, 3, -3, -1, hz, hz + 1, c["beard"])                       # 黑须：下巴一排
    H.box(-2, 2, -4, -3, hz - 1, hz, c["beard"])                        # 胡子尖往下垂
    H.put(-1, -4, hz - 2, c["beard"]).put(0, -4, hz - 2, c["beard"])
    face(M, eye=c["eye"], mouth=c["mouth"])
    for nm in ("face_open", "face_tight", "face_happy"):                # 浓眉
        F = M.parts[nm]
        for cx in (-2, 1):
            F.slab(cx - 0.35, cx + 1.3, -3.12, -2.9, hz + 3.05, hz + 3.45, c["beard"])
    glaive(M, top=hz + 14)
    M.pal = c
    return M
