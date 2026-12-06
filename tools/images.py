#!/usr/bin/env python3
"""Converts pictures in images/ to monitor pictures in cc/images/ for the picture frame (code IMAGE).

A CC monitor shows 16 colours (any 16, set per monitor) and draws with 2x3 pixel blocks where each
block holds 2 of them. Pictures with up to 16 colours (logos, pixel art) keep their exact colours,
others get their own 16 colour palette and dithering. Then every block is reduced to its 2 most
common colours. The size is the pixel size of an 8x6 monitor at text scale
0.5 (328x243); the computer scales it for other monitors.

  python3 tools/images.py

Output: cc/images/<name>.wimg and cc/images/index.json. Format of a .wimg file (text):
  WIMG 1
  <width> <height>
  <16 palette colours as rrggbb, space separated>
  <height lines of width hex digits, one palette index per pixel>
"""
import json
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "images"
OUT = ROOT / "cc" / "images"
MAX_W, MAX_H = 328, 243
BACKGROUND = (0x0D, 0x11, 0x17)
EXTENSIONS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp"}

sys.path.insert(0, str(ROOT / "tools"))
from manifest import content_hash  # noqa: E402


def slug(path: Path) -> str:
    name = re.sub(r"[^a-z0-9_-]+", "-", path.stem.lower()).strip("-")
    return name or "picture"


def load(path: Path):
    """The picture on the brand background, scaled to fit, plus its colours if it has 16 or fewer."""
    img = Image.open(path)
    img.seek(0)
    img = img.convert("RGBA")
    flat = Image.new("RGBA", img.size, BACKGROUND + (255,))
    flat.alpha_composite(img)
    img = flat.convert("RGB")
    few = img.getcolors(16)   # None when the picture has more than 16 colours
    scale = min(MAX_W / img.width, MAX_H / img.height)
    size = (max(2, round(img.width * scale)), max(3, round(img.height * scale)))
    size = (size[0] - size[0] % 2, size[1] - size[1] % 3)   # whole 2x3 blocks
    return img.resize(size, Image.LANCZOS), [c for _, c in few] if few else None


def quantize(img: Image.Image, exact):
    """Logos and pixel art keep their exact colours without dithering, photos get a palette and dithering."""
    if exact:
        colours = list(exact) + [exact[0]] * (16 - len(exact))
        dither = Image.Dither.NONE
    else:
        palette_img = img.quantize(colors=16, method=Image.Quantize.MEDIANCUT, kmeans=3, dither=Image.Dither.NONE)
        flat = palette_img.getpalette()[: 16 * 3]
        flat += [0] * (48 - len(flat))
        colours = [tuple(flat[i * 3: i * 3 + 3]) for i in range(16)]
        dither = Image.Dither.FLOYDSTEINBERG
    pal = Image.new("P", (1, 1))
    flat = [v for c in colours for v in c]
    # the unused palette slots get copies of the 16, so only those can be picked
    pal.putpalette((flat * 16)[:768])
    return img.quantize(palette=pal, dither=dither), colours


def fix_blocks(pixels, w, h, colours):
    """Each 2x3 block may hold 2 colours: keep its 2 most common, map the rest to the nearer one."""
    def dist(a, b):
        ca, cb = colours[a], colours[b]
        return sum((x - y) ** 2 for x, y in zip(ca, cb))

    for by in range(0, h, 3):
        for bx in range(0, w, 2):
            idx = [(bx + dx) + (by + dy) * w for dy in range(3) for dx in range(2)]
            counts = {}
            for i in idx:
                counts[pixels[i]] = counts.get(pixels[i], 0) + 1
            if len(counts) <= 2:
                continue
            a, b = sorted(counts, key=lambda c: -counts[c])[:2]
            for i in idx:
                p = pixels[i]
                if p != a and p != b:
                    pixels[i] = a if dist(p, a) <= dist(p, b) else b


def convert(path: Path) -> str:
    img, exact = load(path)
    dithered, colours = quantize(img, exact)
    w, h = dithered.size
    pixels = [p % 16 for p in dithered.tobytes()]
    fix_blocks(pixels, w, h, colours)
    lines = ["WIMG 1", f"{w} {h}", " ".join(f"{r:02x}{g:02x}{b:02x}" for r, g, b in colours)]
    for y in range(h):
        lines.append("".join("0123456789abcdef"[p] for p in pixels[y * w:(y + 1) * w]))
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
