# -*- coding: utf-8 -*-
"""连弩营（蓝方兵团）：圆顶铁钵盔配窄檐、盔下靛蓝顿项（护颈布）、象牙白围巾、皮札短甲罩靛蓝长袍，
双手平端木质连弩（弩身上一个可拆的高箭匣，刷一道蓝漆），腰后挂两只备用箭匣。
俯视看是灰色圆盔 + 蓝白盔顶，背后看是一大片蓝顿项 + 白色纹章 + 两只箭匣，和盾矛卫的平顶桶盔、刀盾手的铁帽都分得开。"""
from voxkit import Model, head, face, legs, arms, FRONT, TOP, BACK, PX, NX
from gear import hand_center

KEY = "crossbow"
LABEL = "连弩营"
PAL = dict(robe="#3D62A8", robe_d="#2A467C", robe_hi="#5A80C4", ivory="#E8E0CA", ivory_d="#C9C0A8",
           vest="#5E4130", vest_d="#46301F", stud="#C8A050", belt="#3A2A22", buckle="#C8A050",
           wrap="#D8CAA8", wrap_d="#B8A884", boot="#2B2522", hair="#2A2220",
           helm="#8E96A2", helm_hi="#B2B9C3", helm_d="#646C78", rivet="#D8DDE4",
           eye="#2B2B3A", mouth="#B8605E",
           wood="#8A5A34", wood_d="#64401F", lacquer="#A23A28", lacquer_hi="#D9744E", string="#E6DCC4",
           steel="#AEB6C2", bolt="#E8E0CA", fletch="#3D62A8", case="#C08A52", case_d="#8A5E34")


def crossbow(M, c):
    """连弩：右手（armB）握住弩托，弩身朝前（-Y）。弩托后端顶在手后 1.2 格，前端伸到手前 4.6 格，
    最前面横着一张漆黑弩臂，弦拉到弩身中段；弩身顶上坐着可拆的箭匣（单独部件 magazine，挂在 weapon 下面，
    换匣动画直接把它拔起来）。左手托在弩身前段：weapon 局部坐标 (cx, cy-3.0, cz) 一带，见 M.grips。"""
    cx, cy, cz = hand_center(M, -1)
    W = M.part("weapon", (cx, cy, cz))
    w = 0.34
    W.slab(cx - w, cx + w, cy - 4.6, cy + 1.2, cz - 0.36, cz + 0.3, c["wood"])          # 弩身
    W.slab(cx - w - 0.02, cx + w + 0.02, cy - 4.6, cy + 1.2, cz + 0.3, cz + 0.42, c["wood_d"])   # 顶上的箭槽
    W.slab(cx - 0.42, cx + 0.42, cy + 0.6, cy + 1.5, cz - 0.9, cz + 0.2, c["wood_d"])   # 弩托尾端加厚
    W.slab(cx - 0.3, cx + 0.3, cy - 0.5, cy + 0.4, cz - 1.0, cz - 0.36, c["wood_d"])    # 握把
    W.slab(cx - 0.44, cx + 0.44, cy - 4.75, cy - 3.85, cz - 0.46, cz + 0.46, c["steel"])  # 弩头铁箍
    # 弩臂：朱漆，横跨 ±3.3 格，两端往后弯一格，前沿一道亮边；背后机位远看要能认出一道红横杠
    for (a, b, y0, y1) in ((-1.0, 1.0, -4.55, -4.0), (1.0, 2.2, -4.4, -3.85), (2.2, 3.3, -4.1, -3.5)):
        for s in (1, -1):
            lo, hi = (cx + a, cx + b) if s > 0 else (cx - b, cx - a)
            W.slab(lo, hi, cy + y0, cy + y1, cz - 0.24, cz + 0.28, c["lacquer"])
            W.slab(lo, hi, cy + y0 - 0.02, cy + y0 + 0.1, cz - 0.24, cz + 0.3, c["lacquer_hi"])
    for s in (1, -1):                                                                     # 弩臂两端的骨质弓弭
        x = cx + 3.3 * s
        W.slab(min(x, x - 0.36 * s), max(x, x - 0.36 * s), cy - 3.6, cy - 3.25, cz - 0.26, cz + 0.32, c["ivory"])
    # 弦：从两端斜拉到弩身中段（扳机前），三段直线近似
    for (x0, x1, y0, y1) in ((3.1, 1.9, -3.4, -2.75), (1.9, 0.4, -2.75, -2.1)):
        for s in (1, -1):
            lo, hi = sorted((cx + x0 * s, cx + x1 * s))
            W.slab(lo, hi, cy + min(y0, y1), cy + max(y0, y1), cz + 0.0, cz + 0.08, c["string"])
    # 侧面摇杆：弩身右侧（-X）一根铁杆连到箭匣，扳一下上一支箭
    W.slab(cx - w - 0.16, cx - w, cy - 2.2, cy - 0.4, cz + 0.2, cz + 0.4, c["steel"])
    W.slab(cx - w - 0.18, cx - w, cy - 0.6, cy - 0.3, cz + 0.2, cz + 1.5, c["steel"])
    # 箭匣：一个立着的高木盒，前面露出一排箭头，正中一道蓝漆（远看就知道这是“匣”）
    G = M.part("magazine", (cx, cy - 2.2, cz + 0.42))
    G.slab(cx - 0.5, cx + 0.5, cy - 3.6, cy - 0.9, cz + 0.42, cz + 2.5, c["case"])
    G.slab(cx - 0.52, cx + 0.52, cy - 3.62, cy - 0.88, cz + 1.1, cz + 1.75, c["robe"])      # 蓝漆一道
    G.slab(cx - 0.52, cx + 0.52, cy - 3.62, cy - 0.88, cz + 2.35, cz + 2.55, c["case_d"])   # 匣盖
    for i in range(3):                                                                      # 匣顶露出的三支箭尾羽
        x = cx - 0.3 + i * 0.3
        G.slab(x - 0.09, x + 0.09, cy - 1.6, cy - 1.2, cz + 2.55, cz + 2.95, c["fletch"] if i == 1 else c["bolt"])
    for z in (0.7, 1.0):                                                                    # 匣前端出箭口露出的箭头
        G.slab(cx - 0.22, cx + 0.22, cy - 3.75, cy - 3.6, cz + z, cz + z + 0.18, c["steel"])
    M.grips = {"fore": (cx, cy - 3.0, cz - 0.4), "magazine_lift": (0.0, 0.0, 1.6)}
    return W


def build():
    c = PAL
    M = Model(KEY, hz=6)
    hz = M.hz
    legs(M, c["boot"], c["wrap"], h=2)
    for nm in ("footA", "footB"):
        P = M.parts[nm]
        x0 = min(k[0] for k in P.vox)
        P.face(x0, 0, 1, FRONT, c["wrap_d"])
    B = M.part("body")
    # 靛蓝长袍：下摆到膝，前襟一道象牙白
    B.box(-3, 3, -2, 3, 1, 3, c["robe"]).chamfer(-3, 3, -2, 3, 1, 3)
    B.slab(-3.07, 3.07, -2.07, 3.07, 1.0, 1.24, c["robe_d"])
    B.faces(-1, 1, -2, -1, 1, 3, FRONT, c["ivory"])
    B.faces(-1, 1, 2, 3, 1, 3, BACK, c["robe_d"])                      # 后开衩
    # 上身：皮札短甲，正反面各一排铜钉
    B.box(-2, 2, -1, 2, 3, hz, c["vest"])
    B.faces(-2, 2, -1, 2, hz - 1, hz, TOP, c["robe_hi"])               # 肩头露出袍子
    B.tint(-2, 2, -1, 2, hz - 1, hz, c["robe"])
    for x in (-2, -1, 0, 1):
        for z in (4, 5):
            B.face(x, -1, z, FRONT, c["vest_d"] if (x + z) % 2 else c["vest"])
            B.face(x, 2, z, BACK, c["vest_d"] if (x + z) % 2 else c["vest"])
    for x in (-1.75, -0.25, 0.85):
        B.slab(x, x + 0.3, -1.1, -1.02, 4.6, 4.9, c["stud"])
        B.slab(x, x + 0.3, 2.02, 2.1, 4.6, 4.9, c["stud"])
    B.tint(-2, 2, -1, 2, 3, 4, c["belt"])                              # 腰带
    B.face(-1, -1, 3, FRONT, c["buckle"])
    # 象牙白围巾：脖子一圈，胸前垂一角
    B.slab(-2.12, 2.12, -1.12, 2.12, hz - 0.45, hz + 0.25, c["ivory"])
    B.slab(-0.9, 0.3, -1.2, -1.05, hz - 1.4, hz - 0.45, c["ivory"])
    B.slab(-0.9, 0.3, -1.22, -1.1, hz - 1.4, hz - 1.25, c["ivory_d"])
    # 腰后两只备用箭匣（从镜头后方看最显眼）：木盒 + 蓝漆 + 顶上露出箭羽
    for x0 in (-2.0, 0.6):
        B.slab(x0, x0 + 1.4, 3.0, 3.75, 2.0, 3.9, c["case"])
        B.slab(x0 - 0.02, x0 + 1.42, 2.98, 3.77, 2.8, 3.1, c["robe"])
        B.slab(x0 - 0.02, x0 + 1.42, 2.98, 3.77, 3.75, 3.95, c["case_d"])
        for i in range(3):
            x = x0 + 0.3 + i * 0.4
            B.slab(x - 0.1, x + 0.1, 3.2, 3.55, 3.95, 4.4, c["fletch"] if i == 1 else c["bolt"])
    B.slab(-2.1, 2.1, 2.0, 3.0, 3.35, 3.65, c["belt"])                 # 挂箭匣的皮带襻
    # 手臂：蓝袖 + 象牙白袖口，露手
    arms(M, c["robe"], x=2, cuff=c["ivory"])
    for nm, x0 in (("armA", 2), ("armB", -3)):
        M.parts[nm].faces(x0, x0 + 1, 0, 1, hz - 1, hz, TOP, c["robe_hi"])
    # 头：黑发 + 标准脸
    H = head(M, c["hair"], None, bangs=(-3, -2, -1, 0, 1, 2), bangs2=(-3, 2))
    # 圆顶铁钵盔：扣住头顶两排，往上鼓两层圆顶，四周一圈窄檐
    H.tint(-4, 4, -3, 4, hz + 5, hz + 7, c["helm"], only=c["hair"])
    H.box(-3, 3, -2, 3, hz + 7, hz + 8, c["helm"])                     # 只鼓一层，四角削掉，看起来是圆顶
    for x in (-3, 2):
        for y in (-2, 2):
            H.cut(x, x + 1, y, y + 1, hz + 7, hz + 8)
    H.faces(-3, 3, -2, 3, hz + 7, hz + 8, TOP, c["helm_hi"])
    H.faces(-4, 4, -3, 4, hz + 5, hz + 6, FRONT, c["helm_d"])
    H.slab(-4.6, 4.6, -3.6, 4.6, hz + 4.7, hz + 5.1, c["helm"])        # 窄檐，四周多出半格
    H.slab(-4.64, 4.64, -3.64, 4.64, hz + 4.62, hz + 4.74, c["helm_d"])
    for x in (-2.8, -0.15, 2.5):                                        # 盔身一圈铆钉
        H.slab(x, x + 0.3, -3.12, -3.02, hz + 5.85, hz + 6.15, c["rivet"])
        H.slab(x, x + 0.3, 4.02, 4.12, hz + 5.85, hz + 6.15, c["rivet"])
    for y in (-1.8, 0.85, 2.9):
        H.slab(-4.12, -4.02, y, y + 0.3, hz + 5.85, hz + 6.15, c["rivet"])
        H.slab(4.02, 4.12, y, y + 0.3, hz + 5.85, hz + 6.15, c["rivet"])
    H.box(-1, 1, 0, 2, hz + 8, hz + 9, c["robe"])                      # 盔顶：蓝座 + 象牙白顶珠，俯视认得出蓝方
    H.slab(-0.55, 0.55, 0.45, 1.55, hz + 9.0, hz + 9.5, c["ivory"])
    # 靛蓝顿项：短款，只从檐下垂到后脑中段，露出后颈；下沿一道象牙白，背后正中一枚白色菱环纹章
    H.slab(-3.7, 3.7, 4.0, 4.4, hz + 1.8, hz + 4.62, c["robe"])
    H.slab(-4.4, -4.0, 1.8, 4.4, hz + 2.3, hz + 4.62, c["robe"])      # 两侧只包后半边，脸侧不挡
    H.slab(4.0, 4.4, 1.8, 4.4, hz + 2.3, hz + 4.62, c["robe"])
    H.slab(-3.72, 3.72, 4.0, 4.42, hz + 1.8, hz + 2.12, c["ivory"])
    H.slab(-4.42, -3.98, 1.78, 4.42, hz + 2.3, hz + 2.62, c["ivory"])
    H.slab(3.98, 4.42, 1.78, 4.42, hz + 2.3, hz + 2.62, c["ivory"])
    for (x, z, s) in ((-0.25, 3.7, 0.5), (-0.85, 3.15, 0.5), (0.35, 3.15, 0.5), (-0.25, 2.6, 0.5)):
        H.slab(x, x + s, 4.4, 4.47, hz + z, hz + z + s, c["ivory"])
    face(M, eye=c["eye"], mouth=c["mouth"])
    crossbow(M, c)
    M.parents = {"magazine": "weapon"}
    M.pal = c
    return M
