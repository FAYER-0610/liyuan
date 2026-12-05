"""Annotate the reference frames and chart the Windows riding measurements."""
import json
from pathlib import Path

import matplotlib
import matplotlib.pyplot as plt
from PIL import Image, ImageDraw, ImageFont

matplotlib.use("Agg")

SPIKE = Path(__file__).resolve().parents[1]
EVIDENCE = SPIKE / "evidence" / "mount" / "r5"
REFERENCE = SPIKE.parent / "research" / "zhanyi_ref" / "user_riding"
PANEL_WIDTH = 640
PANEL_HEIGHT = 400
PAD = 14
TITLE = ImageFont.truetype("DejaVuSans.ttf", 19)
LABEL = ImageFont.truetype("DejaVuSans.ttf", 15)
INFO_COLOR = "#f3efdf"
GUIDES = {
    "head_pct": ("HEAD", "#98eeff"),
    "feet_pct": ("FEET", "#aff18a"),
    "reticle_pct": ("RETICLE", "#ffe18d"),
    "horizon_pct": ("HORIZON", "#e4c7ff"),
}


def annotate(source, marks, estimated):
    scale = min(PANEL_WIDTH / source.width, PANEL_HEIGHT / source.height)
    panel = source.convert("RGB").resize(
        (round(source.width * scale), round(source.height * scale)), Image.Resampling.LANCZOS
    )
    draw = ImageDraw.Draw(panel, "RGBA")
    for i in range(1, 8):
        x = round(panel.width * i / 8)
        y = round(panel.height * i / 8)
        draw.line((x, 0, x, panel.height), fill=(218, 237, 245, 94), width=1)
        draw.line((0, y, panel.width, y), fill=(218, 237, 245, 94), width=1)
    for key, (label, color) in GUIDES.items():
        level = round(panel.height * marks[key] / 100.0)
        across = panel.width // 2
        text = f"{label}  {'~' if estimated else ''}{marks[key]:.1f}%"
        for x in range(12, panel.width - 8, 12):
            draw.line((x, level, x + 6, level), fill=color, width=1)
        draw.ellipse((across - 3, level - 3, across + 3, level + 3), fill=color, outline="#15201a")
        width = int(draw.textlength(text, font=LABEL)) + 14
        draw.rectangle((10, level - 22, 10 + width, level - 3), fill=(20, 25, 23, 230))
        draw.text((17, level - 22), text, font=LABEL, fill=color)
    return panel


def compare(filename, frames):
    width = PAD + len(frames) * (PANEL_WIDTH + PAD)
    output = Image.new("RGB", (width, PANEL_HEIGHT + 75), "#19231d")
    draw = ImageDraw.Draw(output)
    for index, (title, frame, marks, estimated) in enumerate(frames):
        panel = annotate(frame, marks, estimated)
        x = PAD + index * (PANEL_WIDTH + PAD)
        output.paste(panel, (x, 38))
        draw.text((x, 10), title, fill=INFO_COLOR, font=TITLE)
        height = marks["feet_pct"] - marks["head_pct"]
        draw.text((x, 444), f"Silhouette height {'~' if estimated else ''}{height:.1f}%  ·  1/8 grid", fill=INFO_COLOR, font=LABEL)
    output.save(EVIDENCE / filename, quality=94, subsampling=0, optimize=True)


def framing():
    with (EVIDENCE / "framing_measurements.json").open(encoding="utf-8") as source:
        measurements = json.load(source)
    # Use only the active viewport from full20.png. The horizon is estimated
    # from the terrain's vanishing level behind the village.
    with Image.open(REFERENCE / "full20.png") as source:
        reference = source.crop((165, 66, 1717, 1035))
    reference_y = {"head_pct": 486, "feet_pct": 828, "reticle_pct": 389, "horizon_pct": 257}
    marks = {key: 100 * (value - 66) / reference.height for key, value in reference_y.items()}
    with Image.open(EVIDENCE / "framing_mounted.png") as our_frame:
        compare("framing_compare.jpg", [
            ("Liyuan · mounted default", our_frame, measurements["mounted"], False),
            ("Riding reference · 0:20 · active viewport", reference, marks, True),
        ])


def turn_chart():
    with (EVIDENCE / "turn_log.json").open(encoding="utf-8") as source:
        log = json.load(source)
    figure, (heading, path) = plt.subplots(1, 2, figsize=(11, 4.6), layout="constrained")
    for key, color in [("turn_90", "#207981"), ("turn_180", "#bc5c31"),
                       ("sprint_turn_90", "#4f62b2"), ("sprint_turn_180", "#a4498b")]:
        result = log[key]
        time, angles, _, _, x, z = zip(*result["samples"])
        speed_label = "Sprint" if result["sprint"] else "Gallop"
        label = f'{speed_label} {result["requested_deg"]:.0f}° · {result["duration_s"]:.2f} s'
        heading.plot(time, [abs(a) for a in angles], label=label, color=color, linewidth=2.5)
        heading.scatter(time[-1], abs(angles[-1]), color=color, s=22)
        path.plot(x, z, label=f'{label} · {result["radius_m"]:.2f} m radius', color=color, linewidth=2.5)
        path.scatter(x[-1], z[-1], color=color, s=25)
        path.annotate("", xy=(x[-1], z[-1]), xytext=(x[-14], z[-14]),
                      arrowprops={"arrowstyle": "->", "color": color, "linewidth": 1.5})
    heading.set(title="Heading after input", xlabel="Seconds", ylabel="Absolute heading change (°)")
    heading.set_yticks([0, 30, 60, 90, 120, 150, 180])
    path.set(title="Ground track", xlabel="World X (m)", ylabel="World Z (m)")
    path.scatter(0.0, 0.0, color="#23362c", marker="x", label="Input starts here")
    path.set_aspect("equal", adjustable="datalim")
    for axis in (heading, path):
        axis.grid(color="#d6e0da", linewidth=0.65, alpha=0.85)
        axis.legend(loc="best", frameon=True, fontsize=8)
    figure.suptitle("Mounted turning from gallop and sprint · Windows · 60 Hz", fontsize=14)
    figure.savefig(EVIDENCE / "turn_curves.png", dpi=175, facecolor="#ffffff")
    plt.close(figure)


def sprint_chart():
    with (EVIDENCE / "sprint_log.json").open(encoding="utf-8") as source:
        log = json.load(source)
    time, speed, stamina, limit = zip(*(sample[:4] for sample in log["samples"]))
    fig, axes = plt.subplots(3, 1, figsize=(10.0, 7.1), sharex=True, layout="constrained")
    for axis, values, label, color in zip(
        axes, (speed, stamina, limit), ("Speed (m/s)", "Stamina (%)", "Yaw cap (°/s)"),
        ("#285d82", "#387149", "#956139"),
    ):
        axis.plot(time, values, color=color, linewidth=2.1)
        axis.axvspan(0, log["empty_s"], color="#bce7f5", alpha=0.32)
        axis.axvspan(log["empty_s"], log["empty_s"] + log["regen_wait_s"], color="#f3dda2", alpha=0.36)
        axis.set_ylabel(label)
        axis.grid(color="#dfe7df", linewidth=0.65)
    axes[0].text(0.26, 0.2, "Shift · sprint", transform=axes[0].transAxes, color="#285d82")
    axes[1].annotate("Recharge starts", (11.5, 0), xytext=(12.2, 30),
                     arrowprops={"arrowstyle": "->", "color": "#387149"}, color="#387149")
    axes[2].set_xlabel("Seconds after Shift")
    fig.suptitle("Full sprint, exhaustion and recovery · Windows · 60 Hz", fontsize=14)
    fig.savefig(EVIDENCE / "sprint_curves.png", dpi=175, facecolor="#ffffff")
    plt.close(fig)


def gauge_sheet():
    labels = [("full", "Full · 100%"), ("half", "Sprinting · 50%"),
              ("empty", "Exhausted · 0%"), ("cooldown", "Dismount · B cooldown")]
    width, height = 208, 234
    sheet = Image.new("RGB", (PAD + len(labels) * (width + PAD), height), "#19231d")
    draw = ImageDraw.Draw(sheet)
    for i, (name, label) in enumerate(labels):
        x = PAD + i * (width + PAD)
        with Image.open(EVIDENCE / f"gauge_{name}.png") as frame:
            sheet.paste(frame.resize((width, 184), Image.Resampling.NEAREST), (x, PAD))
        draw.text((x + 2, 207), label, font=LABEL, fill=INFO_COLOR)
    sheet.save(EVIDENCE / "stamina_hud.jpg", quality=94, subsampling=0, optimize=True)


if __name__ == "__main__":
    framing()
    turn_chart()
    sprint_chart()
    gauge_sheet()
