# -*- coding: utf-8 -*-
"""Generate voxel unit concept sheets from a style reference via the image edits API.
    python3 tools/gen_unit_concepts.py <unit_dir> [variant ...] [--jobs N] [--force]
<unit_dir>/style_ref.png is the style reference; prompts come from <unit_dir>/prompts.json
({"variant": "prompt"}); results go to <unit_dir>/concepts/<variant>.png.
Credentials are read from ~/.env at run time and never printed or written."""
import argparse
import base64
import io
import json
import shlex
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

STYLE = (
    "Use the input image strictly as the ART STYLE reference: chunky chibi voxel figures built from "
    "visible cubes, about two heads tall with an oversized head, flat matte shading, thin dark "
    "purple-grey outline around every block, small black rectangle eyes and pink cheek blocks when "
    "the face is visible, limited palette, soft studio light on a plain warm off-white background. "
    "Do NOT copy the reference characters. Draw ONE new original character as a model sheet: exactly "
    "three views of the same character left to right — front, three-quarter front, back — same scale, "
    "standing on nothing, generous spacing, no text, no labels, no ground, no frame. "
    "Team colour is the blue side: cobalt blue with ivory accents. "
)


def config():
    accepted = {"OPENAI_API_KEY", "OPENAI_BASE_URL", "OPENAI_IMAGE_MODEL"}
    values = {}
    for line in (Path.home() / ".env").read_text().splitlines():
        key, sep, value = line.strip().removeprefix("export ").partition("=")
        if sep and key in accepted:
            values[key] = shlex.split(value, comments=True)[0]
    return values


def request(unit_dir, name, prompt, values):
    boundary = uuid.uuid4().hex
    fields = {"model": values["OPENAI_IMAGE_MODEL"], "prompt": STYLE + prompt, "size": "1536x1024"}
    body = io.BytesIO()
    for k, v in fields.items():
        body.write(f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode())
    body.write(f'--{boundary}\r\nContent-Disposition: form-data; name="image"; filename="style.png"\r\n'
               'Content-Type: image/png\r\n\r\n'.encode())
    body.write((unit_dir / "style_ref.png").read_bytes())
    body.write(f'\r\n--{boundary}--\r\n'.encode())
    req = urllib.request.Request(values["OPENAI_BASE_URL"].rstrip("/") + "/images/edits",
                                 data=body.getvalue(), headers={
                                     "Authorization": "Bearer " + values["OPENAI_API_KEY"],
                                     "Content-Type": "multipart/form-data; boundary=" + boundary})
    with urllib.request.urlopen(req, timeout=350) as resp:
        result = json.load(resp)["data"][0]
    if "b64_json" in result:
        data = base64.b64decode(result["b64_json"])
    else:
        with urllib.request.urlopen(result["url"], timeout=90) as resp:
            data = resp.read()
    out = unit_dir / "concepts" / (name + ".png")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(data)
    print(name + " saved", flush=True)


def safe(unit_dir, name, prompt, values):
    try:
        request(unit_dir, name, prompt, values)
        return True
    except urllib.error.HTTPError as e:
        print(f"{name} failed with HTTP {e.code}", flush=True)
    except Exception as e:  # noqa: BLE001
        print(f"{name} failed ({type(e).__name__})", flush=True)
    return False


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("unit_dir")
    ap.add_argument("variants", nargs="*")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--force", action="store_true")
    o = ap.parse_args()
    unit_dir = Path(o.unit_dir).resolve()
    prompts = json.loads((unit_dir / "prompts.json").read_text(encoding="utf-8"))
    names = o.variants or list(prompts)
    try:
        values = config()
        values["OPENAI_IMAGE_MODEL"]
    except Exception as e:  # noqa: BLE001
        raise SystemExit(f"Image configuration unavailable ({type(e).__name__})") from None
    todo = [n for n in names if o.force or not (unit_dir / "concepts" / (n + ".png")).exists()]
    with ThreadPoolExecutor(max_workers=o.jobs) as pool:
        ok = list(pool.map(lambda n: safe(unit_dir, n, prompts[n], values), todo))
    raise SystemExit(0 if all(ok) else 1)
