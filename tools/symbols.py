# exports just the pixel symbols as svg and png
import sys
sys.path.insert(0, "/home/claude/logo")
from logos import chip, factory_pixels, trefoil_pixels, C

GRID, PAD = 19, 2

def symbol_svg(px, bg):
    n = GRID + PAD * 2
    groups = {}
    for (x, y), k in sorted(px.items(), key=lambda i: (i[0][1], i[0][0])):
        g = groups.setdefault(k, [])
        gx, gy = x + PAD, y + PAD
        if g and g[-1][1] == gy and g[-1][0] + g[-1][2] == gx: g[-1][2] += 1
        else: g.append([gx, gy, 1])
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{n*8}" height="{n*8}" viewBox="0 0 {n} {n}" shape-rendering="crispEdges">']
    if bg: out.append(f'<rect width="{n}" height="{n}" rx="2" fill="{C["bg"]}"/>')
    for k, rs in groups.items():
        out.append(f'<path fill="{C[k]}" d="' + "".join(f"M{x} {y}h{w}v1h-{w}z" for x, y, w in rs) + '"/>')
    out.append("</svg>")
    return "".join(out)

for name, px in {"cpg-symbol": chip(), "waiste-symbol": factory_pixels(), "proton-symbol": trefoil_pixels()}.items():
    for suffix, bg in (("", True), ("-transparent", False)):
        open(f"export/{name}{suffix}.svg", "w").write(symbol_svg(px, bg))
