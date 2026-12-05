# -*- coding: utf-8 -*-
"""《砾垣》体素攻城图 v1 的格子布局：一格 1 米，48 × 68 格。北（第 0 行）是内院，南（最后一行）是营地。
运行：python3 layout.py  -> 写 siege_v1.txt（格子图）和 siege_v1_plan.png（平面配色图）。

三段：
  1. 城外大道（南段）：南营出生，大道直通城门；两道拒马线、几处碎石和树丛做掩体，西侧一口塘，东侧一座木箭塔。
  2. 城门与城墙（中段）：横贯全图的城墙（2 格厚、3 米高），正中 6 米宽城门，两端角楼。
     东段城墙外侧靠一架云梯，可以登墙；城墙内侧东端有台阶下到内院。城门内侧有开闩点。
  3. 内院（北段）：两侧民房夹出街巷，正中一条石板路通到北端的庭院，庭院正中是占领点 A，守将守在 A 点北面。
"""
import os

W, H = 48, 68
LEGEND = {
    ".": ("草地", (126, 178, 86)),
    ",": ("土路", (196, 168, 120)),
    "_": ("石板地", (200, 196, 184)),
    "#": ("城墙（3 米，可走墙顶）", (120, 116, 110)),
    "T": ("角楼 / 城门楼（5 米，不可走）", (90, 86, 82)),
    "G": ("城门（关时挡路，破门或开闩后可过）", (150, 96, 50)),
    "H": ("云梯（城墙外侧，爬上墙顶）", (230, 180, 60)),
    "S": ("台阶（墙顶到内院）", (170, 160, 140)),
    "L": ("门闩（城门内侧，开闩点）", (240, 120, 40)),
    "R": ("民房（挡路）", (190, 80, 60)),
    "W": ("箭塔（挡路，可站守卒）", (140, 100, 60)),
    "x": ("拒马（挡路，可被冲锋撞散）", (110, 70, 40)),
    "o": ("碎石（挡路）", (150, 150, 150)),
    "t": ("树（挡路）", (40, 110, 50)),
    '"': ("高草（可穿过，遮挡视线）", (90, 150, 60)),
    "~": ("水（不可走）", (80, 150, 210)),
    "A": ("占领点 A", (250, 220, 60)),
    "C": ("南营（我方出生 / 回血补员）", (80, 120, 220)),
    "D": ("守卒出生点", (220, 70, 60)),
    "K": ("守将出生点", (160, 30, 30)),
}

g = [["." for _ in range(W)] for _ in range(H)]


def rect(x0, y0, x1, y1, c):
    for y in range(max(0, y0), min(H, y1)):
        for x in range(max(0, x0), min(W, x1)):
            g[y][x] = c


def disk(cx, cy, r, c):
    for y in range(H):
        for x in range(W):
            if (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2 <= r * r:
                g[y][x] = c


def put(pts, c):
    for x, y in pts:
        g[y][x] = c


WALL = 28                      # 城墙占第 28、29 行
GX0, GX1 = 21, 27              # 城门 6 格宽

# ---------------------------------------------------------------- 3. 内院（第 0–27 行）
rect(0, 0, W, WALL, ".")
rect(22, 4, 26, WALL, "_")                          # 正中石板路
disk(24, 9.5, 6.5, "_")                             # 北端庭院
disk(24, 9.5, 2.6, "A")                             # 占领点 A
put([(23, 2), (24, 2)], "K")                         # 守将守在 A 点北面
for (x0, y0, x1, y1) in ((3, 2, 9, 7), (3, 10, 8, 15), (4, 18, 10, 23), (12, 17, 17, 21),   # 西侧民房
                         (38, 2, 45, 7), (40, 10, 45, 14), (31, 17, 36, 21)):            # 东侧民房
    rect(x0, y0, x1, y1, "R")
disk(41.5, 21.5, 2.4, "~")                          # 东侧水井池
for p in ((1, 9), (10, 9), (14, 3), (33, 3), (35, 11), (46, 16), (11, 25), (2, 25)):
    g[p[1]][p[0]] = "t"
rect(13, 9, 17, 13, '"')
rect(30, 8, 34, 12, '"')
put([(20, 24), (21, 24), (27, 24), (28, 24), (24, 15), (23, 15)], "D")   # 门后两组 + 路中一组守卒
rect(GX0, WALL - 1, GX1, WALL, "_")
put([(23, WALL - 1), (24, WALL - 1)], "L")           # 门闩
rect(36, 24, 39, 28, "S")                           # 东段城墙内侧的台阶（4 格长，下到内院）

# ---------------------------------------------------------------- 2. 城墙（第 28–29 行）
rect(0, WALL, W, WALL + 2, "#")
rect(GX0, WALL, GX1, WALL + 2, "G")
rect(GX0 - 3, WALL - 1, GX0, WALL + 3, "T")         # 城门两侧门楼墩
rect(GX1, WALL - 1, GX1 + 3, WALL + 3, "T")
rect(0, WALL - 1, 3, WALL + 3, "T")                 # 西角楼
rect(W - 3, WALL - 1, W, WALL + 3, "T")             # 东角楼
rect(37, WALL + 2, 39, WALL + 6, "H")               # 东段外侧的云梯（2 格宽，斜靠 4 米）

# ---------------------------------------------------------------- 1. 城外（第 30–67 行）
rect(22, WALL + 2, 26, H - 6, ",")                  # 大道
for y in range(WALL + 2, H - 6):                    # 大道往南略微放宽
    if y > 44:
        g[y][21] = ","
        g[y][26] = ","
disk(24, H - 4.5, 4.6, ",")                         # 营地空场
disk(24, H - 4.5, 2.6, "C")                         # 南营
for x in list(range(8, 19, 2)) + list(range(30, 41, 2)):     # 第一道拒马线：离城门 9 米，道两侧斜着排
    g[WALL + 9 + (x % 4 == 0)][x] = "x"
for x in list(range(4, 16, 3)) + list(range(33, 45, 3)):     # 第二道拒马线：离城门 20 米，留出大道
    g[WALL + 20][x] = "x"
put([(19, WALL + 14), (20, WALL + 14), (27, WALL + 14), (28, WALL + 14)], "x")   # 大道口两组拒马
disk(8, 52, 4.2, "~")                               # 西侧塘
rect(5, 47, 9, 49, '"')
rect(39, 40, 42, 43, "W")                           # 东侧木箭塔（3×3）
for (x, y) in ((13, 36), (14, 36), (33, 47), (34, 47), (34, 48), (17, 55), (30, 58), (31, 58), (10, 42), (43, 54)):
    g[y][x] = "o"
for (x, y) in ((2, 34), (3, 44), (1, 58), (45, 36), (46, 47), (44, 62), (6, 64), (40, 65), (15, 60), (33, 63)):
    g[y][x] = "t"
rect(14, 44, 18, 47, '"')
rect(36, 54, 40, 57, '"')
rect(28, 33, 31, 35, '"')


def write(path):
    with open(path, "w", encoding="utf-8") as f:
        f.write("// 砾垣 体素攻城图 v1（草案）\n// CELL 1.0\n")
        f.write("// 图例：" + "  ".join("%s %s" % (k, v[0]) for k, v in LEGEND.items()) + "\n")
        f.write("GRID %d %d\n" % (W, H))
        for row in g:
            f.write("".join(row) + "\n")


def plan_png(path, s=12):
    from PIL import Image, ImageDraw, ImageFont
    im = Image.new("RGB", (W * s + 330, H * s), (245, 242, 234))
    d = ImageDraw.Draw(im)
    for y in range(H):
        for x in range(W):
            d.rectangle([x * s, y * s, x * s + s - 1, y * s + s - 1], fill=LEGEND[g[y][x]][1])
    try:
        font = ImageFont.truetype("/mnt/c/Windows/Fonts/msyh.ttc", 15)
    except Exception:
        font = ImageFont.load_default()
    yy = 8
    for k, (name, col) in LEGEND.items():
        d.rectangle([W * s + 14, yy, W * s + 32, yy + 18], fill=col, outline=(40, 40, 40))
        d.text((W * s + 40, yy), "%s  %s" % (k, name), fill=(30, 30, 30), font=font)
        yy += 26
    d.text((W * s + 14, yy + 14), "一格 1 米，%d × %d 米\n北：内院  南：营地" % (W, H), fill=(30, 30, 30), font=font)
    im.save(path)


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    write(os.path.join(here, "siege_v1.txt"))
    plan_png(os.path.join(here, "siege_v1_plan.png"))
    print("ok")
