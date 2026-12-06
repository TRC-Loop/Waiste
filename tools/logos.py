# builds the cpg and waiste pixel logos as svg
import re, sys
sys.path.insert(0, "/home/claude/logo")
from cpg import FONT, text_rects, text_width, chip_pixels

C = {"bg": "#0D1117", "text": "#EDEFF2", "accent": "#8BC34A", "dim": "#6E7681"}

def factory_pixels():
    px = {}
    def put(x, y, k): px[(x, y)] = k
    for y in range(5, 18):
        for x in range(2, 5): put(x, y, "text")
    for y in range(11, 18):
        for x in range(5, 19): put(x, y, "text")
    for x0 in (6, 10, 14):
        for k in range(4):
            for y in range(10 - k, 11): put(x0 + k, y, "text")
    for wx in (7, 11, 15):
        for y in (13, 14):
            for x in (wx, wx + 1): put(x, y, "accent")
    for x in range(0, 19): put(x, 18, "dim")
    smoke = {4: [3], 3: [2, 3, 4], 2: [1, 2, 3, 4, 5, 8, 9], 1: [2, 3, 4, 6, 7, 8, 9, 10], 0: [7, 8, 9]}
    for y, xs in smoke.items():
        for x in xs: put(x, y, "dim")
    return px

def chip():
    m = {"ring": "text", "pin": "dim", "core": "text", "core_hi": "accent"}
    return {k: m[v] for k, v in chip_pixels().items()}

def build(symbol, title, title_scale, subtitle=None, lead=None, accent_word=None, sub_scale=2, sub_spacing=1):
    W, H, s = 680, 260, 8
    rects = []
    sym_w = 19 * s
    widths = [text_width(title, title_scale, 1)]
    if subtitle: widths.append(text_width(subtitle, sub_scale, sub_spacing))
    if lead: widths.append(text_width(lead + accent_word, 2, 1) + 2)
    block_w = max(widths)
    total = sym_w + 48 + block_w
    x0 = (W - total) // 2
    sy = (H - sym_w) // 2
    for (x, y), k in symbol.items(): rects.append((x0 + x*s, sy + y*s, s, s, k))
    tx = x0 + sym_w + 48
    block_h = 7*title_scale
    if subtitle: block_h += 14 + 7*sub_scale
    if lead: block_h += 14 + 2 + 12 + 14
    y = (H - block_h) // 2
    rects += [(*r, "text") for r in text_rects(title, tx, y, title_scale, 1)]
    y += 7*title_scale
    if subtitle:
        y += 14
        rects += [(*r, "dim") for r in text_rects(subtitle, tx, y, sub_scale, sub_spacing)]
        y += 7*sub_scale
    if lead:
        y += 14
        rects.append((tx, y, block_w, 2, "dim"))
        y += 2 + 12
        rects += [(*r, "text") for r in text_rects(lead, tx, y, 2, 1)]
        ax = tx + text_width(lead, 2, 1) + 2
        rects += [(*r, "accent") for r in text_rects(accent_word, ax, y, 2, 1)]
    return W, H, rects

def trefoil_pixels():
    import math
    px = {}
    c = 9
    for y in range(19):
        for x in range(19):
            dx, dy = x - c, y - c
            r = math.hypot(dx, dy)
            a = math.degrees(math.atan2(dy, dx)) % 360
            if r <= 2.3:
                px[(x, y)] = "accent"
            elif 3.6 <= r <= 9.4:
                for centre in (90, 210, 330):
                    if abs((a - centre + 180) % 360 - 180) <= 30:
                        px[(x, y)] = "text"
    return px

def to_svg(W, H, rects, label, desc, bg=True, inline=False):
    groups = {}
    for x, y, w, h, k in sorted(rects, key=lambda r: (r[1], r[3], r[0])):
        g = groups.setdefault(k, [])
        if g and g[-1][1] == y and g[-1][3] == h and abs(g[-1][0] + g[-1][2] - x) < 1e-6: g[-1][2] += w
        else: g.append([x, y, w, h])
    size = 'width="100%"' if inline else f'width="{W}" height="{H}"'
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" {size} viewBox="0 0 {W} {H}" role="img" shape-rendering="crispEdges"><title>{label}</title><desc>{desc}</desc>']
    if bg: out.append(f'<rect width="{W}" height="{H}" rx="12" fill="{C["bg"]}"/>')
    for k, rs in groups.items():
        d = "".join(f"M{x:g} {y:g}h{w:g}v{h:g}h-{w:g}z" for x, y, w, h in rs)
        out.append(f'<path fill="{C[k]}" d="{d}"/>')
    out.append("</svg>")
    return "".join(out)

LOGOS = {
    "cpg-logo": (chip(), dict(title="CPG", title_scale=14, subtitle="CENTRAL PROCESSING GROUP", lead="POWERED BY ", accent_word="WAISTE"),
                 "CPG logo", "Pixel chip with a green center core, CPG, Central Processing Group, powered by Waiste"),
    "waiste-logo": (factory_pixels(), dict(title="WAISTE", title_scale=9, subtitle="INDUSTRIES", sub_scale=3, sub_spacing=2),
                    "Waiste Industries logo", "Pixel factory with a smoking chimney and green windows, Waiste Industries"),
    "proton-logo": (trefoil_pixels(), dict(title="PROTON", title_scale=9, lead="POWERED BY ", accent_word="WAISTE"),
                    "Proton logo", "Pixel radiation trefoil with a green core, Proton, powered by Waiste"),
}

if __name__ == "__main__":
    import os
    os.makedirs("export", exist_ok=True)
    for name, (sym, opts, label, desc) in LOGOS.items():
        W, H, rects = build(sym, **opts)
        open(f"export/{name}.svg", "w").write(to_svg(W, H, rects, label, desc))
        open(f"export/{name}-transparent.svg", "w").write(to_svg(W, H, rects, label, desc, bg=False))
        open(f"{name}-inline.svg", "w").write(to_svg(W, H, rects, label, desc, inline=True))
