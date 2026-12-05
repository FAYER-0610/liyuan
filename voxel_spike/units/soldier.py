# -*- coding: utf-8 -*-
"""普通兵的共用身体：交领短袍到膝、腰带、绑腿、黑靴，配刀和圆盾。刀盾手和城头守卒只换颜色和头盔。"""
from voxkit import Model, head, face, legs, arms, FRONT, TOP, BACK
from gear import dao, round_shield


def build_soldier(key, c, helmet="cap"):
    M = Model(key, hz=6)
    M.skin = c.get("skin", M.skin)
    hz = M.hz
    legs(M, c["boot"], c["wrap"], h=2)
    for nm in ("footA", "footB"):                                    # 绑腿的斜纹
        P = M.parts[nm]
        x0 = min(k[0] for k in P.vox)
        P.face(x0, 0, 1, FRONT, c["wrap_d"])
    B = M.part("body")
    B.box(-3, 3, -2, 3, 1, 3, c["robe"]).chamfer(-3, 3, -2, 3, 1, 3)  # 袍子下摆到膝
    B.slab(-3.07, 3.07, -2.07, 3.07, 1.0, 1.26, c["robe_d"])          # 下摆深色边
    B.faces(0, 1, -2, -1, 1, 3, FRONT, c["robe_d"])                   # 前襟开衩
    B.box(-2, 2, -1, 2, 3, hz, c["robe"])                             # 上身
    B.faces(-2, 2, -1, 2, hz - 1, hz, TOP, c["robe_hi"])              # 肩头受光
    B.tint(-2, 2, -1, 2, 3, 4, c["belt"])                             # 腰带
    B.face(-1, -1, 3, FRONT, c["buckle"])
    B.face(-1, -1, 5, FRONT, c["inner"]).face(0, -1, 5, FRONT, c["inner"])   # 交领：右压左，露出白色中衣
    B.face(0, -1, 4, FRONT, c["inner"])
    B.slab(-0.2, 0.8, 2.0, 2.25, 1.6, 3.0, c["belt"])                 # 腰后垂下的一截带子
    arms(M, c["robe"], x=2, cuff=c["bracer"])
    for nm, x0 in (("armA", 2), ("armB", -3)):
        M.parts[nm].faces(x0, x0 + 1, 0, 1, hz - 1, hz, TOP, c["robe_hi"])
    H = head(M, c["hair"], None, bangs=(-3, -2, -1, 0, 1, 2), bangs2=(-3, 2))
    if helmet == "cap":                                               # 刀盾手：铁帽 + 靛色抹额 + 顶上小髻
        H.tint(-4, 4, -3, 4, hz + 5, hz + 7, c["cap"], only=c["hair"])  # 铁帽只扣住头顶两排，露出发际
        H.faces(-3, 3, -2, 3, hz + 6, hz + 7, TOP, c["cap_hi"])
        H.slab(-4.08, 4.08, -3.08, 4.08, hz + 4.7, hz + 5.2, c["band"])
        H.box(-1, 1, 0, 2, hz + 7, hz + 8, c["hair"])                    # 帽顶露出的小髻
        H.slab(-0.9, -0.35, 4.0, 4.25, hz + 2.6, hz + 5.0, c["band"])  # 抹额在脑后垂下的两条短带
        H.slab(0.35, 0.9, 4.0, 4.25, hz + 2.9, hz + 5.0, c["band"])
    else:                                                             # 守卒：朱漆圆盔 + 一圈窄平檐 + 金盔顶 + 红缨
        H.tint(-4, 4, -3, 4, hz + 4, hz + 7, c["cap"], only=c["hair"])  # 俯视时整片盔顶是红的，和蓝方一眼分开
        H.faces(-3, 3, -2, 3, hz + 6, hz + 7, TOP, c["cap_hi"])
        H.faces(-4, 4, -3, 4, hz + 4, hz + 5, FRONT, c["cap_d"])
        H.slab(-4.75, 4.75, -3.75, 4.75, hz + 3.7, hz + 4.15, c["brim"])    # 窄平檐，深色皮
        H.slab(-4.8, 4.8, -3.8, 4.8, hz + 3.62, hz + 3.72, c["buckle"])     # 檐口一道金
        H.box(-1, 1, 0, 2, hz + 7, hz + 8, c["buckle"])
        H.slab(-0.45, 0.45, 0.55, 1.45, hz + 8.0, hz + 9.1, c["plume"])
    face(M, eye=c["eye"], mouth=c["mouth"])
    dao(M, tassel=c.get("tassel"))
    round_shield(M, paint=c.get("shield_paint"))
    M.pal = c
    return M
