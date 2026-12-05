# -*- coding: utf-8 -*-
"""火箭手：宽檐漆笠、皮围裙、竖竹箭箱和敞口火箭弓。"""
from gear import hand_center
from voxkit import Model, TOP, arms, face, head, legs

KEY = "fire_archer"
LABEL = "火箭手"
PAL = {
    "navy": "#1E3D59", "navy_d": "#12273B", "navy_hi": "#33628A",
    "apron": "#8C4E27", "apron_d": "#5E3217", "apron_hi": "#B56E3B",
    "bamboo": "#D6B15E", "bamboo_d": "#A48036", "bamboo_hi": "#EDD082",
    "bronze": "#D89A3C", "bronze_hi": "#F7CF6B",
    "pouch_red": "#E8451E", "ember_hot": "#FF9B26", "wood": "#6E4427",
    "charcoal": "#262426", "linen": "#E6DCC4",
}


def _body(model, c):
    body = model.part("body")
    body.box(-3, 3, -2, 3, 1, 3, c["navy"]).chamfer(-3, 3, -2, 3, 1, 3)
    body.tint(-3, 3, -2, 3, 1, 2, c["navy_d"])
    body.box(-2, 2, -1, 2, 3, 6, c["navy"])
    body.faces(-2, 2, -1, 2, 5, 6, TOP, c["navy_hi"])
    body.slab(-2.2, 2.2, -2.16, -1.9, 2.0, 3.85, c["apron"])
    body.slab(-2.2, 2.2, -2.2, -2.07, 2.0, 2.22, c["apron_d"])
    body.slab(-1.65, 1.65, -1.14, -0.97, 3.8, 5.35, c["apron"])
    body.slab(-1.65, 1.65, -1.17, -1.09, 5.12, 5.35, c["apron_hi"])
    body.slab(-0.65, 0.65, -1.08, -0.97, 5.44, 5.84, c["linen"])
    body.slab(-2.2, 2.2, -2.2, -2.11, 3.38, 3.74, c["apron_d"])
    body.slab(-0.36, 0.36, -2.2, -2.13, 3.40, 3.76, c["bronze"])
    for x in (-1.78, -0.68, 0.45, 1.55):
        body.slab(x, x + 0.19, -2.2, -2.13, 2.83, 3.02, c["bronze"])
    for x in (-1.36, -0.65, 0.44, 1.15):
        body.slab(x, x + 0.18, -1.20, -1.12, 4.38, 4.56, c["bronze"])
    for i in range(5):
        x = 0.18 + 0.29 * i
        z = 3.52 + 0.42 * i
        for sign in (-1, 1):
            lo, hi = sorted((sign * (x - 0.28), sign * (x + 0.20)))
            body.slab(lo, hi, 1.96, 2.10, z, z + 0.46, c["apron_d"])
    body.slab(-2.55, -1.65, -0.2, 1.05, 1.85, 2.75, c["apron_hi"])
    body.slab(-2.43, -1.81, 0.04, 0.75, 2.75, 3.10, c["apron_d"])
    body.slab(-2.38, -1.88, 0.13, 0.65, 2.91, 3.10, c["bronze"])


def _hat(model, c):
    hair = head(model, c["charcoal"], bangs=(-3, -2, 2), bangs2=(-3, 2))
    # 头后保留两侧轮廓，中间切出背箱与头部运动所需的间隙。
    hair.cut(-3, 3, 1, 4, 6, 11)
    hair.cut(-4, -3, 2, 4, 6, 10)
    hair.cut(3, 4, 2, 4, 6, 10)
    hair.tint(-4, 4, -3, 4, 11, 13, c["navy"])
    for left, right, front, back in ((-3.9, 3.9, -4.1, 4.0),
                                     (-5.0, -3.9, -2.8, 3.0),
                                     (3.9, 5.0, -2.8, 3.0)):
        hair.slab(left, right, front, back, 10.60, 10.79, c["navy_d"])
        hair.slab(left, right, front, back, 10.79, 11.15, c["navy"])
    hair.slab(-3.5, 3.5, -3.15, 3.50, 11.15, 12.20, c["navy"])
    hair.slab(-2.55, 2.55, -1.95, 2.95, 12.20, 13.50, c["navy"])
    hair.slab(-2.54, 2.54, -1.94, -1.74, 13.37, 13.50, c["navy_hi"])
    hair.slab(-0.95, 0.95, 0.05, 1.95, 13.50, 14.10, c["bronze"])
    hair.slab(-0.32, 0.32, 0.66, 1.34, 14.10, 14.30, c["bronze_hi"])
    hair.slab(-3.07, 3.07, -3.98, -3.79, 10.79, 10.91, c["bamboo_d"])
    hair.slab(2.20, 3.40, -3.85, -3.15, 10.05, 10.55, c["apron_d"])
    hair.slab(3.03, 3.40, -3.85, -3.15, 10.20, 10.55, c["ember_hot"])
    for sign in (-1, 1):
        left, right = sorted((sign * 3.05, sign * 3.75))
        hair.slab(left, right, 1.46, 2.16, 8.60, 10.60, c["navy_d"])
    face(model, eye=c["charcoal"])


def _case(model, c):
    case = model.part("rocket_case", (0, 3.0, 5.0))
    case.slab(-1.72, 1.72, 2.13, 3.83, 2.3, 6.0, c["bamboo"])
    case.slab(-1.72, 1.72, 2.70, 4.34, 6.0, 8.58, c["bamboo"])
    for z in (3.10, 4.65, 7.06):
        back = 4.40 if z > 6 else 3.90
        case.slab(-1.72, 1.72, back - 0.10, back - 0.03, z, z + 0.12, c["bamboo_d"])
    for front, back, z in ((2.1, 3.9, 3.65), (2.68, 4.4, 7.76)):
        case.slab(-1.8, 1.8, front, back - 0.05, z, z + 0.36, c["navy"])
        case.slab(-0.26, 0.26, back - 0.09, back, z + 0.06, z + 0.29, c["bronze"])
    case.slab(-1.8, 1.8, 2.68, 4.4, 8.36, 8.60, c["bamboo_hi"])
    for i, x in enumerate((-1.20, -0.40, 0.40, 1.20)):
        top = 9.45 if i % 2 else 9.60
        case.slab(x - 0.11, x + 0.11, 3.25, 3.68, 8.6, top, c["bamboo_hi"])
        case.slab(x - 0.25, x + 0.25, 3.14, 3.86, top - 0.55, top - 0.16, c["pouch_red"])
        case.slab(x - 0.13, x + 0.13, 3.31, 3.62, top - 0.16, top, c["ember_hot"])


def _launcher(model, c):
    cx, cy, cz = hand_center(model, -1)
    bow = model.part("weapon", (cx, cy, cz))
    rocket = model.part("magazine", (cx, cy - 2.2, cz + 0.42))

    def slab(part, x0, x1, y0, y1, z0, z1, color):
        part.slab(cx + x0, cx + x1, cy + y0, cy + y1, cz + z0, cz + z1, c[color])

    slab(bow, -0.38, 0.38, -5.12, 1.10, -0.43, 0.26, "wood")
    slab(bow, -0.28, 0.28, -0.44, 0.56, -0.83, -0.38, "apron_d")
    for sign in (-1, 1):
        for x0, x1, y0, y1, z0, z1, color in (
            (0.22, 0.40, -5.18, 0.98, 0.26, 0.57, "apron_d"),
            (0.64, 1.18, -5.33, -4.39, -0.35, 0.66, "bronze"),
            (0.65, 1.17, -5.40, -5.28, 0.48, 0.68, "bronze_hi"),
            (0.38, 1.16, -4.60, -4.02, -0.13, 0.26, "bamboo"),
            (1.16, 2.05, -4.45, -3.86, -0.14, 0.25, "bamboo"),
            (2.05, 2.82, -4.17, -3.58, -0.14, 0.25, "bamboo"),
            (2.82, 3.50, -3.77, -3.28, -0.13, 0.24, "bamboo"),
            (3.22, 3.50, -3.55, -3.18, -0.18, 0.29, "bronze"),
        ):
            lo, hi = sorted((x0 * sign, x1 * sign))
            slab(bow, lo, hi, y0, y1, z0, z1, color)
        for i in range(13):
            x0 = 0.21 + i * 0.235
            y0 = -1.82 - i * 0.115
            lo, hi = sorted((x0 * sign, (x0 + 0.25) * sign))
            slab(bow, lo, hi, y0 - 0.16, y0, 0.09, 0.15, "linen")
    slab(rocket, -0.11, 0.11, -5.30, -0.95, 0.36, 0.54, "bamboo_hi")
    slab(rocket, -0.42, 0.42, -5.15, -4.35, 0.24, 0.87, "pouch_red")
    slab(rocket, -0.15, 0.15, -5.30, -5.15, 0.40, 0.60, "ember_hot")
    slab(rocket, -0.38, 0.38, -1.60, -0.95, 0.43, 0.63, "linen")
    model.grips = {"fore": (cx, cy - 3.0, cz - 0.4), "magazine_lift": (0, 0, 1.6)}


def build():
    c = PAL
    model = Model(KEY, hz=6)
    legs(model, c["charcoal"], c["navy_d"], h=2, x=1)
    _body(model, c)
    arms(model, c["navy"], c["charcoal"], x=2, n=3, cuff=c["apron"])
    for name, x in (("armA", 2), ("armB", -3)):
        model.parts[name].face(x, 0, 5, TOP, c["navy_hi"])
    _hat(model, c)
    _case(model, c)
    _launcher(model, c)
    model.parents = {"magazine": "weapon", "rocket_case": "body"}
    model.pal = c
    return model
