# -*- coding: utf-8 -*-
"""武将（玩家）：宽檐斗笠、黑发高马尾、月白长袍到脚踝、靛蓝腰带两条长带垂在身后，右手单刀挂靛色刀穗。
比普通兵大一号。"""
from voxkit import Model, head, face, legs, arms, hair_back, FRONT, TOP
from gear import dao

KEY = "hero"
LABEL = "武将"
PAL = dict(robe="#F2EEE4", robe_d="#D2CBBD", robe_hi="#FFFFFF", sash="#2F4E86", sash_d="#22396A", inner="#2F4E86",
           pants="#3A3A44", boot="#232026", bracer="#2F2A2A", hair="#1E1A1C", hair_hi="#3A3236",
           straw="#D9B97A", straw_d="#B8955A", straw_hi="#EBD29C", strap="#5A3A26", eye="#221E2A",
           mouth="#B8605E", tassel="#2F4E86")


def build():
    c = PAL
    M = Model(KEY, hz=6)
    M.scale = 1.12
    hz = M.hz
    legs(M, c["boot"], c["pants"], h=2)
    B = M.part("body")
    B.box(-3, 3, -2, 3, 0, 3, c["robe"]).chamfer(-3, 3, -2, 3, 0, 3)   # 长袍下摆到脚踝（腿只露出靴尖）
    B.cut(-1, 1, -2, -1, 0, 2)                                          # 前襟开衩，跑起来露腿
    B.slab(-3.07, 3.07, -2.07, 3.07, 0.0, 0.24, c["robe_d"])
    B.faces(-3, 3, -2, 3, 1, 2, FRONT, c["robe_d"])                     # 下摆一道衣褶
    B.box(-2, 2, -1, 2, 3, hz, c["robe"])
    B.faces(-2, 2, -1, 2, hz - 1, hz, TOP, c["robe_hi"])
    B.tint(-2, 2, -1, 2, 3, 4, c["sash"])                               # 靛蓝腰带
    B.face(-1, -1, 5, FRONT, c["inner"]).face(0, -1, 5, FRONT, c["robe_d"])   # 交领，里面一层靛色
    B.face(0, -1, 4, FRONT, c["inner"])
    arms(M, c["robe"], x=2, cuff=c["bracer"])
    for nm, x0 in (("armA", 2), ("armB", -3)):
        M.parts[nm].faces(x0, x0 + 1, 0, 1, hz - 1, hz, TOP, c["robe_hi"])
    T = M.part("tail", (0, 3.5, 3.5))                                   # 腰带的两条长带：挂在袍子后面，会飘
    T.box(-1, 0, 3, 4, 0, 4, c["sash"]).box(0, 1, 3, 4, 1, 4, c["sash"])
    T.put(-1, 3, 0, c["sash_d"]).put(0, 3, 1, c["sash_d"])
    H = head(M, c["hair"], c["hair_hi"], bangs=(-3, -2, 1, 2), bangs2=(-3, 2))
    hair_back(M, c["hair"], -1, 1, z0=2, y0=4, y1=5, shade=c["hair_hi"], shade_rows=1)   # 高马尾
    # 斗笠：一圈宽檐 + 三层往上收的锥顶，草色一圈深一圈浅
    yc = 0.5
    for z, r, col in ((hz + 5, 5.8, c["straw"]), (hz + 6, 4.4, c["straw_d"]), (hz + 7, 3.0, c["straw"]),
                      (hz + 8, 1.5, c["straw_hi"])):
        for x in range(-7, 7):
            for y in range(-7, 8):
                if ((x + 0.5) ** 2 + (y + 0.5 - yc) ** 2) ** 0.5 <= r:
                    H.put(x, y, z, col)
    H.faces(-7, 7, -7, 8, hz + 5, hz + 6, TOP, c["straw_hi"])
    H.slab(-3.1, -2.9, -1.4, -1.0, hz + 0.2, hz + 5.0, c["strap"])      # 系带从斗笠两侧垂到下巴
    H.slab(2.9, 3.1, -1.4, -1.0, hz + 0.2, hz + 5.0, c["strap"])
    face(M, eye=c["eye"], mouth=c["mouth"])
    dao(M, tassel=c["tassel"], length=6.6)
    M.pal = c
    return M
