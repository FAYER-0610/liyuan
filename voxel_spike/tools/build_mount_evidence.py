"""Build the mount contact sheet and paired comparisons from Godot captures."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps


EVIDENCE = Path(__file__).resolve().parents[1] / "evidence" / "mount" / "r5"
MOMENTS = [
    ("01_summon", "Summon · halfway"),
    ("02_idle", "Mounted idle"),
    ("03_sprint", "Full sprint · stamina draining"),
    ("04_gallop", "Gallop · suspension"),
    ("05_left_slash", "Left sweep"),
    ("06_right_slash", "Right sweep"),
    ("07_q_windup", "Leap slash · windup"),
    ("08_q_apex", "Leap slash · apex"),
    ("09_q_impact", "Leap slash · impact"),
    ("10_dissolve", "Dissolve · halfway"),
    ("11_dismount", "Left dismount · touchdown"),
]
BACKGROUND = "#18231a"
FOREGROUND = "#fff3d7"
FONT = ImageFont.truetype("DejaVuSans.ttf", 20)


def build(filename, entries, columns, width):
    entries = list(entries)
    pad = 14
    height = round(width / 1.6)
    row_height = height + 37 + pad
    rows = (len(entries) + columns - 1) // columns
    sheet = Image.new("RGB", (pad + columns * (width + pad), pad + rows * row_height), BACKGROUND)
    draw = ImageDraw.Draw(sheet)
    for index, (name, title) in enumerate(entries):
        x = pad + index % columns * (width + pad)
        y = pad + index // columns * row_height
        with Image.open(EVIDENCE / f"{name}.png") as source:
            frame = ImageOps.contain(source.convert("RGB"), (width, height), Image.Resampling.LANCZOS)
        sheet.paste(frame, (x, y))
        draw.text((x, y + height + 8), title, font=FONT, fill=FOREGROUND)
    sheet.save(EVIDENCE / filename, quality=93, optimize=True, subsampling=0)


if __name__ == "__main__":
    build("mount_sheet.jpg", MOMENTS, 3, 640)
