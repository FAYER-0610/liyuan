"""藤甲兵的体素骨架、圆藤盾和苗刀。"""
from math import atan2, pi

from gear import hand_center
from voxkit import BACK, FRONT, Model, TOP, arms, face, head

COLORS = {
    "outline": "#1B120E", "weave_dark": "#68281D", "weave_light": "#8E3B26",
    "bamboo": "#B88A44", "bamboo_dark": "#875F27", "green": "#264D36",
    "lime": "#6FD452", "lime_light": "#B5F279", "belt": "#43281A",
    "copper": "#C8923B", "copper_light": "#F2CF6B", "linen": "#D3BB8B",
    "sandal": "#584528", "blade": "#E8EEF5", "spine": "#6D7684",
    "tassel": "#E8C547",
}


def _feet(model):
    for name, left in (("footA", 0.58), ("footB", -2.53)):
        right = left + 1.95
        part = model.part(name, ((left + right) / 2, 0, 2.8))
        part.slab(left, right, -1.8, 1.2, 0, 0.36, COLORS["outline"])
        part.slab(left + 0.12, right - 0.12, -1.72, 1.08, 0.36, 0.86, COLORS["sandal"])
        part.slab(left + 0.32, right - 0.32, -0.55, 0.8, 0.86, 2.8, model.skin)
        for row in range(5):
            z = 0.9 + row * 0.34
            step = row if row <= 2 else 4 - row
            for x in (left + 0.35 + step * 0.29, right - 0.67 - step * 0.29):
                part.slab(x, x + 0.32, -0.60, -0.52, z, z + 0.34, COLORS["linen"])


def _body(model):
    part = model.part("body")
    part.box(-2, 2, -1, 2, 2, 4, COLORS["green"])
    part.box(-2, 2, -1, 2, 4, 7, COLORS["weave_dark"])
    for x in range(-2, 2):
        for z in range(4, 7):
            if (x + z) % 2 == 0:
                part.face(x, -1, z, FRONT, COLORS["weave_light"])
                part.face(x, 1, z, BACK, COLORS["weave_light"])
    part.slab(-2.22, 2.22, -1.20, 2.14, 3.32, 3.68, COLORS["belt"])
    part.slab(-0.27, 0.27, -1.30, -1.18, 3.31, 3.70, COLORS["copper"])
    for z in range(6):
        x = -1.52 + z * 0.53
        for y in (-1.07, 1.99):
            part.slab(x, x + 0.61, y, y + 0.085, 3.92 + z * 0.48,
                      4.4 + z * 0.48, COLORS["lime"])


def _hat(model):
    # 每层按方位铺交错藤条。背缘略收，避免低姿时插入背部。
    cap = head(model, COLORS["outline"], h=5, shine=False)
    cap.cut(-4, -3, -3, 4, 7, 12)
    cap.cut(3, 4, -3, 4, 7, 12)
    for row, radius in enumerate((3.58, 2.70, 1.54)):
        lower = 11.1 + 0.82 * row
        for x in range(-4, 4):
            for y in range(-4, 4):
                angle = atan2(y + 0.5, x + 0.5)
                if (x + 0.5) ** 2 + (y + 0.5) ** 2 > (radius + 0.25) ** 2:
                    continue
                front = max(-radius, float(y)) - 0.43
                back = min(radius, y + 1.0) - 0.43
                color = COLORS["bamboo"] if int((angle + pi) * 8 / pi) % 2 else COLORS["bamboo_dark"]
                part_left = max(-radius, float(x))
                part_right = min(radius, x + 1.0)
                cap.slab(part_left, part_right, front, back, lower, lower + 0.77, color)
                if row == 0 and (x + 0.5) ** 2 + (y + 0.5) ** 2 >= 7.0:
                    cap.slab(part_left, part_right, front, back, lower, lower + 0.19, COLORS["lime"])
    plume = model.part("plume", (0.0, 0.0, 13.50))
    for i in range(4):
        plume.slab(0.20 + i * 0.20, 0.84 + i * 0.20, -0.18, 0.35,
                   13.5 + i * 0.70, 14.2 + i * 0.70,
                   COLORS["lime_light"] if i == 3 else COLORS["lime"])
    for i in range(3):
        plume.slab(-0.75 - i * 0.19, -0.24 - i * 0.19, 0.08, 0.57,
                   13.5 + i * 0.60, 14.10 + i * 0.60,
                   COLORS["lime_light"] if i == 2 else COLORS["lime"])


def _shield(model):
    x, y, z = hand_center(model, 1)
    shield = model.part("shield", (x, y, z))
    # 八级阶梯圆，基座正面坐标从握点朝前。中央漆脐不改变外径。
    for row in range(-4, 5):
        for column in range(-4, 5):
            radius = (row * row + column * column) ** 0.5
            if radius > 4.33:
                continue
            left, base = x + 0.91 * (column - 0.5), z + 0.91 * (row - 0.5)
            color = (COLORS["lime"] if (row + column) % 2 else COLORS["green"]) if radius >= 3.48 else (
                COLORS["weave_light"] if (row + column) % 2 else COLORS["bamboo"])
            shield.slab(left, left + 0.91, y - 1.05, y - 0.15, base, base + 0.91, color)
    shield.slab(x - 0.46, x + 0.46, y - 1.42, y - 1.02, z - 0.46, z + 0.46, COLORS["copper"])
    shield.slab(x - 0.36, x + 0.04, y - 1.43, y - 1.41, z + 0.11, z + 0.36, COLORS["copper_light"])


def _weapon(model):
    x, y, z = hand_center(model, -1)
    blade = model.part("weapon", (x, y, z))
    blade.slab(x - 0.27, x + 0.27, y - 1.60, y + 2.0, z - 0.26, z + 0.24, COLORS["belt"])
    for step in range(7):
        offset = -1.53 + step * 0.48
        blade.slab(x - 0.30, x + 0.30, y + offset, y + offset + 0.16,
                   z - 0.28, z + 0.27, COLORS["green"])
    blade.slab(x - 0.71, x + 0.69, y - 1.78, y - 1.50, z - 0.27, z + 0.28, COLORS["copper"])
    for step in range(11):
        front = y - 2.0 - step
        rise = 0.046 * step
        blade.slab(x - 0.25, x + 0.50, front, front + 1.0,
                   z - 0.42 + rise, z + 0.50, COLORS["blade"])
        blade.slab(x - 0.28, x - 0.23, front, front + 1.0,
                   z - 0.44 + rise, z + 0.52, COLORS["spine"])
    blade.slab(x + 0.15, x + 0.50, y - 13.0, y - 12.0, z + 0.15, z + 0.50, COLORS["blade"])
    tassel = model.part("tassel", (x, y + 1.75, z - 0.15))
    tassel.slab(x - 0.25, x + 0.26, y + 1.65, y + 2.12, z - 1.34, z - 0.10, COLORS["tassel"])


def build() -> Model:
    model = Model("rattan_infantry", hz=7)
    model.parents = {"head": "body", "plume": "head", "tassel": "weapon"}
    model.rest_rot = {"shield": (0.0, 0.0, 0.0)}
    model.pal = COLORS
    _feet(model)
    _body(model)
    arms(model, COLORS["weave_dark"], hand=model.skin, x=2, cuff=COLORS["bamboo_dark"])
    _hat(model)
    face(model)
    _shield(model)
    _weapon(model)
    return model
