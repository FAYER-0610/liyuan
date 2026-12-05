"""从 Godot 原始截图制作动作、表情和同兵种画风对照图。"""
import argparse
from pathlib import Path
import subprocess

from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "evidence"
POSES = EVIDENCE / "poses"
REFERENCE = ROOT.parent / "lookdev_xieyi/characters/troops_v2_review02/infantry_perspective_poses.jpg"
UNITS = (
    ("hero", "武将"),
    ("infantry", "刀盾手"),
    ("wall_guard", "守卒"),
    ("commander", "守将"),
)
ACTIONS = (
    ("idle", "待机"), ("walk", "走"), ("run", "跑"),
    ("slash1", "连斩一"), ("slash2", "连斩二"), ("slash3", "连斩三"),
    ("guard", "格挡"), ("hit", "受击"), ("death", "倒地"), ("roll", "翻滚"),
)
GLAIVE_PHASES = {"slash1": "预备", "slash2": "横扫", "slash3": "收势"}
PAPER = "#f5f0e0"
INK = "#253123"
MUTED = "#56614b"
STROKE = "#d6d8bc"


def font(path, size):
    return ImageFont.truetype(path, size)


def plate(width, height, title, note, typeface):
    image = Image.new("RGB", (width, height), PAPER)
    pen = ImageDraw.Draw(image)
    pen.rectangle((0, 0, width, 8), fill="#4d643c")
    pen.text((30, 29), title, fill=INK, font=font(typeface, 43))
    pen.text((33, 88), note, fill=MUTED, font=font(typeface, 21))
    return image, pen


def detail(unit, pose, size, zoom):
    with Image.open(POSES / f"{unit}_{pose}.png") as frame:
        width, height = frame.size
        dx = round(width * (1.0 - zoom) / 2.0)
        dy = round(height * (1.0 - zoom) / 2.0)
        return ImageOps.fit(frame.crop((dx, dy, width - dx, height - dy)), size, Image.Resampling.LANCZOS)


def action_sheet(typeface):
    tile = (252, 222)
    gap = 7
    stride = tile[0] + gap
    left = 130
    width = left + stride * len(ACTIONS) + 27
    image, pen = plate(
        width, 1236, "砾垣　／　体素兵种动作",
        "Godot 4.7.2 实时画面 · 单刀三段连斩 · 偃月刀横扫的预备、出手与收势", typeface,
    )
    for row, (unit, name) in enumerate(UNITS):
        top = 135 + row * 270
        pen.line((30, top - 8, width - 29, top - 8), fill=STROKE, width=1)
        pen.text((30, top + 99), name, fill=INK, font=font(typeface, 27))
        for col, (pose, label) in enumerate(ACTIONS):
            x = left + col * stride
            zoom = 0.98 if unit == "commander" else (0.73 if pose == "death" else 0.70)
            image.paste(detail(unit, pose, tile, zoom), (x, top))
            if unit == "commander":
                label = GLAIVE_PHASES.get(pose, label)
            pen.text((x + tile[0] // 2, top + 240), label, fill=INK, font=font(typeface, 20), anchor="mm")
    image.save(EVIDENCE / "action_sheet.jpg", quality=94, subsampling=0)


def face_sheet(typeface):
    tile = (226, 178)
    image, pen = plate(860, 1008, "砾垣　／　表情切换", "同一导入模型切换三组面部节点", typeface)
    expressions = (("face_open", "睁眼"), ("face_tight", "紧闭"), ("face_happy", "开心"))
    for row, (unit, name) in enumerate(UNITS):
        top = 132 + 214 * row
        pen.text((26, top + 75), name, fill=INK, font=font(typeface, 25))
        for col, (pose, label) in enumerate(expressions):
            x = 120 + col * 238
            image.paste(detail(unit, pose, tile, 0.69), (x, top))
            pen.text((x + tile[0] // 2, top + 193), label, fill=INK, font=font(typeface, 19), anchor="mm")
    image.save(EVIDENCE / "face_sheet.jpg", quality=92, subsampling=0)


def style_comparison(typeface):
    width = 1444
    image, pen = plate(
        width, 778, "砾垣　／　同兵种画风对照",
        "刀盾手　·　待机、跑步、出刀、格挡", typeface,
    )
    tile = (328, 245)
    lefts = (32, 735)
    headings = ("现有写意 · Tripo", "体素 · Godot 实时")
    for x, heading in zip(lefts, headings):
        pen.text((x, 128), heading, fill=INK, font=font(typeface, 28))
    image_width, image_height = Image.open(REFERENCE).size
    rows = ((0.066, 0.267), (0.289, 0.492), (0.510, 0.719), (0.741, 0.954))
    names = (("idle", "待机"), ("run", "跑步"), ("slash1", "出刀"), ("guard", "格挡"))
    with Image.open(REFERENCE) as reference:
        for i, ((pose, label), (y0, y1)) in enumerate(zip(names, rows)):
            rect = (round(image_width * 0.602), round(image_height * y0),
                    round(image_width * 0.695), round(image_height * y1))
            crop = reference.crop(rect)
            fitted = ImageOps.contain(crop, (236, 218), Image.Resampling.LANCZOS)
            old = Image.new("RGB", tile, crop.getpixel((0, 0)))
            old.paste(fitted, ((tile[0] - fitted.width) // 2, (tile[1] - fitted.height) // 2))
            y = 173 + (i // 2) * 279
            for x, frame in zip(lefts, (old, detail("infantry", pose, tile, 0.70))):
                x += (i % 2) * 343
                image.paste(frame, (x, y))
                pen.text((x + tile[0] // 2, y + 260), label, fill=INK, font=font(typeface, 19), anchor="mm")
    pen.text((32, 743), "写意取自现有动作表的 45° 方位 / 35° 俯角一列。右侧取自 Windows Godot 的定格画面。",
             fill=MUTED, font=font(typeface, 17))
    image.save(EVIDENCE / "style_comparison.jpg", quality=95, subsampling=0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--font", help="有中文字符的 TrueType 字体路径")
    font_path = parser.parse_args().font
    if not font_path:
        font_path = subprocess.check_output(
            ["fc-match", "-f", "%{file}", "sans:lang=zh-cn"], text=True,
        )
    action_sheet(font_path)
    face_sheet(font_path)
    style_comparison(font_path)


if __name__ == "__main__":
    main()
