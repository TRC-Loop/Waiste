# builds the cpg logo svg from pixel data
import re
lua = open("/home/claude/out2/startup.lua").read()
FONT = {}
for k, rows in re.findall(r'(?:\["(.)"\]|(\w)) = \{ ((?:"[01]+",? ?)+) \}', lua) and [] or []:
    pass
for m in re.finditer(r'^\s*(?:\["(.)"\]|([A-Z])) = \{ (.*?) \},$', lua, re.M):
    key = m.group(1) or m.group(2)
    FONT[key] = re.findall(r'"([01]+)"', m.group(3))

def text_rects(s, x, y, scale, spacing):
    out = []
    for ch in s:
        g = FONT.get(ch, FONT[" "])
        for gy, row in enumerate(g):
            gx = 0
            while gx < len(row):
                if row[gx] == "1":
                    start = gx
                    while gx < len(row) and row[gx] == "1": gx += 1
                    out.append((x + start*scale, y + gy*scale, (gx-start)*scale, scale))
                else: gx += 1
        x += (len(g[0]) + spacing) * scale
    return out

def text_width(s, scale, spacing):
    return (sum(len(FONT.get(c, FONT[" "])[0]) for c in s) + (len(s)-1)*spacing) * scale

# 15x15 chip: pins, body ring, 3x3 cores, center core is the accent
CHIP = [
 "...P.P.P.P.P...",
 "...P.P.P.P.P...",
 "..BBBBBBBBBBB..",
 "PPB.........BPP",
 "..B.WW.WW.WW.B.",
 "PPB.WW.WW.WW.BPP"[:15],
 "..B.........B..",
 "PPB.WW.GG.WW.BPP"[:15],
 "..B.WW.GG.WW.B..",
 "PPB.........BPP",
 "..B.WW.WW.WW.B..",
 "PPB.WW.WW.WW.BPP"[:15],
 "..BBBBBBBBBBB..",
 "...P.P.P.P.P...",
 "...P.P.P.P.P...",
]

def chip_pixels():
    n = 19
    px = {}
    for i in range(2, 17):
        for j in (2, 16):
            px[(i, j)] = "ring"; px[(j, i)] = "ring"
    for p in range(4, 15, 2):
        for d in (0, 1, 17, 18):
            px[(p, d)] = "pin"; px[(d, p)] = "pin"
    for cy in (4, 8, 12):
        for cx in (4, 8, 12):
            kind = "core_hi" if (cx, cy) == (8, 8) else "core"
            for dy in range(3):
                for dx in range(3):
                    px[(cx+dx, cy+dy)] = kind
    return px

COLORS = {"bg": "#0D1117", "text": "#EDEFF2", "accent": "#8BC34A", "dim": "#6E7681",
          "ring": "#EDEFF2", "pin": "#6E7681", "core": "#EDEFF2", "core_hi": "#8BC34A"}

def rect(x, y, w, h, fill):
    return f'<rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}" fill="{fill}"/>'

def build(width=680, bg=True, title_tag=True):
    parts = []
    H = 260
    if bg: parts.append(rect(0, 0, width, H, COLORS["bg"]).replace("/>", ' rx="12"/>'))
    s = 8   # chip pixel size
    chip_size = 19 * s
    cx0, cy0 = 101, (H - chip_size) / 2
    for (x, y), k in chip_pixels().items():
        parts.append(rect(cx0 + x*s, cy0 + y*s, s, s, COLORS[k]))
    tx = cx0 + chip_size + 48
    big = 14
    top = cy0 + 4
    for r in text_rects("CPG", tx, top, big, 1): parts.append(rect(*r, COLORS["text"]))
    cpg_w = text_width("CPG", big, 1)
    y = top + 7*big + 14
    sub = "CENTRAL PROCESSING GROUP"
    ss = 2
    sw = text_width(sub, ss, 1)
    for r in text_rects(sub, tx, y, ss, 1): parts.append(rect(*r, COLORS["dim"]))
    y += 7*ss + 14
    parts.append(rect(tx, y, max(cpg_w, sw), 2, COLORS["dim"]))
    y += 2 + 12
    pw = "POWERED BY "
    x2 = tx
    for r in text_rects(pw, x2, y, ss, 1): parts.append(rect(*r, COLORS["text"]))
    x2 += text_width(pw, ss, 1) + ss
    for r in text_rects("WAISTE", x2, y, ss, 1): parts.append(rect(*r, COLORS["accent"]))
    return width, H, parts, tx + max(cpg_w, sw)

if __name__ == "__main__":
    w, h, parts, right = build()
    print("right edge", right)
    svg = f'<svg width="100%" viewBox="0 0 {w} {h}" role="img" shape-rendering="crispEdges"><title>CPG logo concept</title><desc>Pixel chip symbol with a green center core next to the CPG wordmark, Central Processing Group, powered by Waiste</desc>' + "".join(parts) + "</svg>"
    open("cpg_concept.svg", "w").write(svg)
    print(len(svg))
