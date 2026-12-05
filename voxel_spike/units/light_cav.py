# -*- coding: utf-8 -*-
"""U202 牧民轻骑（北疆大漠 · 蓝方兵团）：
褐黄粗毛毡右衽短袍、米白翻毛檐尖顶皮帽（顶缀靛蓝帽结、脑后垂靛蓝防风飘带）、
肩披靛蓝象牙白菱纹游牧护肩斗篷（50° 游戏俯视后视清晰呈现蓝方队色，同时与中原铁盔步兵完全区分）、
束深褐宽皮带挂草原皮水囊，右手持大弧弯月马刀（挂靛蓝短刀穗），左手空手握缰。"""
from voxkit import Model, head, face, legs, arms, FRONT, TOP, BACK, PX, NX
from gear import scimitar

KEY = "light_cav"
LABEL = "牧民轻骑"
PAL = dict(
    felt="#C7944C", felt_d="#9E7134", felt_hi="#DDB06D",
    fur="#ECE3CE", fur_d="#CFC3A8",
    cap="#7C5230", cap_d="#5A391F", cap_hi="#9B6B42",
    blue="#385EA4", blue_d="#254278", blue_hi="#567EC4",
    ivory="#EFE7D4", ivory_d="#CFC5AE",
    leather="#4A3222", leather_d="#332116", pouch="#8B5D36", brass="#CFA44E",
    pants="#4E3B2C", boot="#2D231E", glove="#3C2B20",
    hair="#2A201C", hair_hi="#46362E",
    eye="#242030", mouth="#B8605E",
)


def build():
    c = PAL
    M = Model(KEY, hz=6)
    hz = M.hz

    # 腿：深棕皮裤 + 软皮马靴
    legs(M, c["boot"], c["pants"], h=2)
    for nm in ("footA", "footB"):
        P = M.parts[nm]
        x0 = min(k[0] for k in P.vox)
        P.face(x0, 0, 1, FRONT, c["leather"])

    B = M.part("body")
    # 褐黄毛毡袍摆（到膝，前后开衩利落跨马，下沿贴合八角切角滚一道米白羊皮翻毛边）
    B.box(-3, 3, -2, 3, 1, 3, c["felt"]).chamfer(-3, 3, -2, 3, 1, 3)
    B.slab(-3.08, 3.08, -1.04, 2.04, 1.0, 1.32, c["fur"])
    B.slab(-2.04, 2.04, -2.08, 3.08, 1.0, 1.32, c["fur"])
    B.slab(-3.10, 3.10, -1.06, 2.06, 0.96, 1.06, c["fur_d"])
    B.slab(-2.06, 2.06, -2.10, 3.10, 0.96, 1.06, c["fur_d"])
    B.faces(-1, 1, -2, -1, 1, 3, FRONT, c["felt_d"])                       # 前骑马开衩
    B.faces(-1, 1, 2, 3, 1, 3, BACK, c["felt_d"])                          # 后开衩

    # 上身：褐黄毡袍 + 右衽斜襟羊皮滚边
    B.box(-2, 2, -1, 2, 3, hz, c["felt"])
    B.faces(-2, 2, -1, 2, hz - 1, hz, TOP, c["blue_hi"])
    # 右衽斜襟（正面斜向交领）
    B.face(1, -1, 5, FRONT, c["fur"]).face(0, -1, 5, FRONT, c["felt_hi"])
    B.face(0, -1, 4, FRONT, c["fur"]).face(-1, -1, 4, FRONT, c["felt_d"])
    B.slab(-1.1, 1.25, -1.08, -1.00, 4.05, 5.85, c["fur"])                 # 交领毛边细条
    B.slab(-0.2, 0.45, -1.10, -1.02, 4.2, 5.5, c["felt_d"])

    # 靛蓝草原肩披（披在双肩与上背，后背下沿 V 形带象牙白菱边——50° 后视清楚认出蓝方！）
    B.slab(-2.22, 2.22, -1.14, 2.24, hz - 0.85, hz + 0.14, c["blue"])
    B.slab(-2.24, 2.24, 2.02, 2.48, 3.15, hz - 0.1, c["blue"])             # 背后短披肩主体
    B.slab(-2.26, 2.26, 2.04, 2.52, 3.15, 3.48, c["ivory"])                # 象牙白底边
    B.slab(-1.35, 1.35, 2.06, 2.54, 2.72, 3.18, c["blue_d"])               # 下垂 V 尖
    B.slab(-0.55, 0.55, 2.08, 2.58, 2.42, 2.82, c["ivory"])                # V 尖亮白菱饰
    # 披肩背心象牙白游牧菱纹
    for (x0, x1, z0, z1) in ((-0.45, 0.45, 4.25, 4.75), (-0.85, 0.85, 4.42, 4.58), (-0.18, 0.18, 4.0, 5.0)):
        B.slab(x0, x1, 2.48, 2.56, z0, z1, c["ivory"])

    # 宽皮腰带 + 铜扣 + 背后右侧草原皮水囊
    B.tint(-2, 2, -1, 2, 3, 4, c["leather"])
    B.slab(-2.12, 2.12, -1.14, 2.16, 3.05, 3.78, c["leather"])
    B.slab(-0.55, 0.55, -1.20, -1.08, 3.12, 3.72, c["brass"])              # 铜腰扣
    B.slab(-2.35, -1.05, 2.25, 3.15, 1.75, 3.15, c["pouch"])               # 皮水囊/毡袋
    B.slab(-1.90, -1.50, 2.45, 2.95, 3.15, 3.50, c["leather_d"])           # 水囊塞

    # 手臂：褐黄毡袖 + 深皮护腕，左手露手握缰，右手皮手套握弯刀
    arms(M, c["felt"], hand=M.skin, x=2, cuff=c["leather"])
    M.parts["armB"].tint(-3, -2, 0, 1, hz - 3, hz - 2, c["glove"])         # 右手皮手套
    for nm, x0 in (("armA", 2), ("armB", -3)):
        P = M.parts[nm]
        P.faces(x0, x0 + 1, 0, 1, hz - 1, hz, TOP, c["blue_hi"])           # 肩披盖住肩顶
        P.slab(x0 - 0.08, x0 + 1.08, -0.08, 1.08, hz - 0.88, hz + 0.06, c["blue"])

    # 头：标准脸 + 深褐鬓发
    H = head(M, c["hair"], c["hair_hi"], bangs=(-3, -2, 1, 2), bangs2=(-3, 2))

    # 尖顶翻毛皮帽（北疆游牧最高辨识度剪影：厚白羊皮毛圈 + 护耳瓣 + 暖棕尖锥皮顶 + 蓝帽尖/蓝飘带）
    # 1. 下圈翻毛羊皮檐（包住额头与后脑两排，略微外扩半格蓬松感）
    H.tint(-4, 4, -3, 4, hz + 4, hz + 6, c["cap"], only=c["hair"])
    H.slab(-4.52, 4.52, -3.48, 4.48, hz + 3.95, hz + 5.25, c["fur"])
    H.slab(-4.56, 4.56, -3.52, 4.52, hz + 3.85, hz + 4.18, c["fur_d"])     # 毛檐下暗边
    H.slab(-1.2, 1.2, -3.56, -3.38, hz + 4.25, hz + 5.15, c["blue"])       # 额前靛蓝帽徽
    H.slab(-0.45, 0.45, -3.60, -3.42, hz + 4.50, hz + 4.92, c["brass"])    # 铜扣点睛
    # 两侧垂下毛皮护耳瓣（贴在脑侧后半，不挡元气大眼与腮红）
    for sx in (-1, 1):
        x0, x1 = (3.95, 4.55) if sx > 0 else (-4.55, -3.95)
        H.slab(x0, x1, 0.2, 2.7, hz + 1.4, hz + 4.1, c["cap"])
        H.slab(x0 - 0.05 * (sx < 0), x1 + 0.05 * (sx > 0), 0.12, 2.78, hz + 1.25, hz + 2.05, c["fur"])

    # 2. 尖锥皮帽顶（三层逐级收尖，清晰圆锥剪影；阶梯式靛蓝滚条紧贴帽身无悬空）
    H.box(-3, 3, -2, 3, hz + 6, hz + 7, c["cap"])                          # 底部 6×5
    H.faces(-3, 3, -2, 3, hz + 6, hz + 7, TOP, c["cap_hi"])
    for x in (-3, 2):
        for y in (-2, 2):
            H.cut(x, x + 1, y, y + 1, hz + 6, hz + 7)
    H.box(-2, 2, -1, 2, hz + 7, hz + 8, c["cap"])                          # 中段 4×3
    H.faces(-2, 2, -1, 2, hz + 7, hz + 8, TOP, c["cap_hi"])
    H.box(-1, 1, 0, 2, hz + 8, hz + 10, c["blue"])                         # 尖顶靛蓝帽尖（俯视最抢眼）
    H.faces(-1, 1, 0, 2, hz + 9, hz + 10, TOP, c["blue_hi"])
    H.slab(-0.55, 0.55, 0.45, 1.55, hz + 10.0, hz + 10.65, c["ivory"])     # 帽顶象牙白结饰
    # 紧贴两级帽身的阶梯靛蓝压条（贴合每一层的真实外表面）
    H.slab(-0.36, 0.36, -2.06, 3.06, hz + 6.02, hz + 7.04, c["blue"])
    H.slab(-0.36, 0.36, -1.06, 2.06, hz + 7.02, hz + 8.04, c["blue"])

    # 3. 脑后防风靛蓝飘带（独立部件 head_tie，挂在 head 下，unit.gd 自动驱动疾驰飘摆！）
    T = M.part("head_tie", (0, 4.2, hz + 4.4), outline=False)
    T.slab(-1.45, -0.35, 4.05, 4.42, hz + 1.35, hz + 4.45, c["blue"])
    T.slab(-1.47, -0.33, 4.03, 4.44, hz + 1.25, hz + 1.62, c["ivory"])
    T.slab(0.35, 1.45, 4.05, 4.42, hz + 1.85, hz + 4.45, c["blue_d"])
    T.slab(0.33, 1.47, 4.03, 4.44, hz + 1.75, hz + 2.12, c["ivory"])

    face(M, eye=c["eye"], mouth=c["mouth"])
    scimitar(M, tassel=c["blue"])
    M.parents = dict(getattr(M, "parents", {}), head_tie="head")
    M.pal = c
    return M
