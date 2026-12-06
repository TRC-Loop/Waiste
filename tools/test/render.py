"""Renders a monitor (text, fg, bg rows + palette) to a png, teletext characters as pixel blocks."""
from PIL import Image, ImageDraw, ImageFont

CW, CH = 6, 9
FONTS = ["/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", "DejaVuSansMono.ttf"]


def _font():
    for f in FONTS:
        try:
            return ImageFont.truetype(f, 8)
        except OSError:
            pass
    return ImageFont.load_default()


def render_monitor(cells, palette, path, scale=2):
    font = _font()
    h, w = len(cells), len(cells[0][0])
    img = Image.new("RGB", (w * CW, h * CH))
    d = ImageDraw.Draw(img)

    def col(c):
        v = palette[int(c, 16)]
        return ((v >> 16) & 255, (v >> 8) & 255, v & 255)

    for y, (text, fg, bg) in enumerate(cells):
        for x in range(w):
            ch, fc, bc = ord(text[x]), col(fg[x]), col(bg[x])
            x0, y0 = x * CW, y * CH
            d.rectangle([x0, y0, x0 + CW - 1, y0 + CH - 1], fill=bc)
            if 128 <= ch <= 159:
                bits = ch - 128
                for k in range(5):
                    if bits >> k & 1:
                        sx, sy = x0 + (k % 2) * 3, y0 + (k // 2) * 3
                        d.rectangle([sx, sy, sx + 2, sy + 2], fill=fc)
            elif ch == 7:
                d.ellipse([x0 + 1, y0 + 3, x0 + 4, y0 + 6], fill=fc)
            elif ch != 32:
                d.text((x0, y0), chr(ch), font=font, fill=fc)
    img = img.resize((w * CW * scale, h * CH * scale), Image.NEAREST)
    img.save(path)
