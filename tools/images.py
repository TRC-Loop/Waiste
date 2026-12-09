#!/usr/bin/env python3
"""Converts pictures in images/ to monitor pictures in cc/images/ for the picture frame (code IMAGE).

A CC monitor shows 16 colours (any 16, set per monitor) and draws with 2x3 pixel blocks where each
block holds 2 of them. This builds a master at twice the largest monitor (656x486, an 8x6 monitor at
text scale 0.5 is 328x243); the computer scales it once to its monitor's exact size.

- pictures with up to 16 colours (logos, pixel art) keep their exact colours. They are scaled by
  coverage: each pixel gets the colour covering most of it, with the background counting half, so
  thin lines and text are kept instead of turning into grey halos
- other pictures get their own 16 colour palette and dithering

  python3 tools/images.py

Output: cc/images/<name>.wimg and cc/images/index.json. A .wimg file is text:
  WIMG 2
  <width> <height>
  <16 palette colours as rrggbb, space separated>
  <exact: 1 or 0> <background palette index, hex>
  <height lines, run length encoded: a letter g..v is palette index 0..15, an optional number after
   it repeats it, e.g. "g12h3i" is 12 x 0, 3 x 1, 1 x 2>
"""
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "images"
OUT = ROOT / "cc" / "images"
MAX_W, MAX_H = 656, 486
BACKGROUND_WEIGHT = 0.5
BACKGROUND = (0x0D, 0x11, 0x17)
EXTENSIONS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp"}

sys.path.insert(0, str(ROOT / "tools"))
from manifest import content_hash  # noqa: E402


def slug(path: Path) -> str:
    name = re.sub(r"[^a-z0-9_-]+", "-", path.stem.lower()).strip("-")
    return name or "picture"


def fit(w, h):
    scale = min(MAX_W / w, MAX_H / h)
    return max(1, round(w * scale)), max(1, round(h * scale))


def flatten(path: Path) -> Image.Image:
    img = Image.open(path)
    img.seek(0)
    img = img.convert("RGBA")
    flat = Image.new("RGBA", img.size, BACKGROUND + (255,))
    flat.alpha_composite(img)
    return flat.convert("RGB")


def exact_master(img: Image.Image, colours):
    """Coverage scaling for pictures with few colours: no new in-between colours, thin lines stay.
    One that already fits keeps its size, so a picture made for a monitor's exact pixel size
    (542x285 on a 13x7 at text scale 0.5) is drawn there pixel for pixel."""
    size = img.size if img.width <= MAX_W and img.height <= MAX_H else fit(*img.size)
    rgb = np.asarray(img).reshape(-1, 3)
    keys = (rgb[:, 0].astype(np.int64) << 16) | (rgb[:, 1].astype(np.int64) << 8) | rgb[:, 2]
    keys = keys.reshape(img.height, img.width)
    counts = [int((keys == ((r << 16) | (g << 8) | b)).sum()) for r, g, b in colours]
    background = int(np.argmax(counts))
    cover = []
    for i, (r, g, b) in enumerate(colours):
        mask = Image.fromarray(((keys == ((r << 16) | (g << 8) | b)) * 255).astype(np.uint8), "L")
        weight = BACKGROUND_WEIGHT if i == background else 1.0
        cover.append(np.asarray(mask.resize(size, Image.BOX), dtype=np.float32) * weight)
    pixels = np.argmax(np.stack(cover), axis=0)
    return pixels, background


def photo_master(img: Image.Image):
    """16 colour palette made for this picture, then dithered."""
    img = img.resize(fit(*img.size), Image.LANCZOS)
    quant = img.quantize(colors=16, method=Image.Quantize.MEDIANCUT, kmeans=3, dither=Image.Dither.NONE)
    flat = quant.getpalette()[: 16 * 3]
    flat += [0] * (48 - len(flat))
    colours = [tuple(flat[i * 3: i * 3 + 3]) for i in range(16)]
    pal = Image.new("P", (1, 1))
    pal.putpalette((flat * 16)[:768])   # unused slots repeat the 16, so only those can be picked
    dithered = img.quantize(palette=pal, dither=Image.Dither.FLOYDSTEINBERG)
    pixels = np.asarray(dithered, dtype=np.int64).reshape(dithered.height, dithered.width) % 16
    bg = min(range(16), key=lambda i: sum((a - b) ** 2 for a, b in zip(colours[i], BACKGROUND)))
    return pixels, colours, bg


def rle(row) -> str:
    out, i, n = [], 0, len(row)
    while i < n:
        j = i
        while j < n and row[j] == row[i]:
            j += 1
        run = j - i
        out.append("ghijklmnopqrstuv"[row[i]] + (str(run) if run > 1 else ""))
        i = j
    return "".join(out)


def convert(path: Path) -> str:
    img = flatten(path)
    few = img.getcolors(16)   # None when the picture has more than 16 colours
    if few:
        colours = [c for _, c in few]
        pixels, bg = exact_master(img, colours)
        colours += [colours[bg]] * (16 - len(colours))
        exact = 1
    else:
        pixels, colours, bg = photo_master(img)
        exact = 0
    h, w = pixels.shape
    lines = ["WIMG 2", f"{w} {h}", " ".join(f"{r:02x}{g:02x}{b:02x}" for r, g, b in colours), f"{exact} {bg:x}"]
    lines += [rle(pixels[y].tolist()) for y in range(h)]
    return "\n".join(lines) + "\n"


def build(source: Path = SOURCE, out_dir: Path = OUT) -> None:
    OUT = out_dir
    OUT.mkdir(parents=True, exist_ok=True)
    sources = sorted(p for p in source.glob("*") if p.suffix.lower() in EXTENSIONS) if source.exists() else []
    index, used = [], set()
    for path in sources:
        name = slug(path)
        while name in used:
            name += "-2"
        used.add(name)
        out = OUT / f"{name}.wimg"
        text = convert(path)
        if not out.exists() or out.read_text() != text:
            out.write_text(text)
        w, h = text.split("\n")[1].split()
        index.append({"name": name, "file": out.name, "width": int(w), "height": int(h),
                      "hash": content_hash(text.encode())})
        print(f"{path.name} -> cc/images/{out.name} ({w}x{h})")
    for old in OUT.glob("*.wimg"):
        if old.name not in {e["file"] for e in index}:
            old.unlink()
            print(f"removed cc/images/{old.name}")
    (OUT / "index.json").write_text(json.dumps(index, indent=1) + "\n")


if __name__ == "__main__":
    build()
