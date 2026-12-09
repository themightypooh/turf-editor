"""Generates TURF's icon SVGs from isometric boxes (exact geometry, crisp lines).

  python -I tools\\make_brand.py      -> app\\brand.gd (SVG constants) + brand\\turf_icon.svg, turf_icon_small.svg

Dev-time only: the app reads the SVGs from app\\brand.gd; users never run Python.
"""
import math
import os

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
C30, S30 = math.cos(math.radians(30)), 0.5

PINK_A, PINK_B = "#ff7ad1", "#e0288c"
BG_A, BG_B = "#17181e", "#0a0b0e"


class Iso:
    def __init__(self, s, cx, cy):
        self.s, self.cx, self.cy = s, cx, cy

    def p(self, x, y, z):
        return (self.cx + (x - y) * C30 * self.s, self.cy + (x + y) * S30 * self.s - z * self.s)

    def poly(self, pts):
        return "M" + " L".join("%.2f %.2f" % self.p(*q) for q in pts) + " Z"

    def line(self, a, b):
        return "M%.2f %.2f L%.2f %.2f" % (self.p(*a) + self.p(*b))


def box(iso, x0, y0, z0, x1, y1, z1):
    """Visible faces (viewer at +x +y): top, front-left (y=y1), front-right (x=x1), and the outline."""
    top = iso.poly([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)])
    left = iso.poly([(x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)])
    right = iso.poly([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)])
    outline = iso.poly([(x0, y0, z1), (x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y1, z1)])
    edges = iso.line((x1, y1, z0), (x1, y1, z1)) + " " + iso.line((x0, y1, z1), (x1, y1, z1)) + " " + iso.line((x1, y0, z1), (x1, y1, z1))
    return top, left, right, outline, edges


def _stroke(d, w, glow):
    return ['<path d="%s" fill="none" stroke="url(#pink)" stroke-opacity="0.14" stroke-width="%.1f" stroke-linejoin="round" stroke-linecap="round"/>' % (d, glow),
            '<path d="%s" fill="none" stroke="url(#pink)" stroke-opacity="0.30" stroke-width="%.1f" stroke-linejoin="round" stroke-linecap="round"/>' % (d, w * 2.0),
            '<path d="%s" fill="none" stroke="url(#pink)" stroke-width="%.1f" stroke-linejoin="round" stroke-linecap="round"/>' % (d, w)]


def _solid(iso, b, w, glow, extra=()):
    """One box, painted whole (faces, then its lines), so nearer boxes hide what's behind them."""
    top, left, right, outline, edges = b
    out = ['<path d="%s" fill="#2a2b35"/>' % top, '<path d="%s" fill="#14151a"/>' % left,
           '<path d="%s" fill="#1d1e26"/>' % right]
    out += _stroke(" ".join([outline, edges] + list(extra)), w, glow)
    return out


def neighbours(iso):
    """Grey blocks on the next lots, as in the mockup: context, never competing with the pink."""
    out = []
    for (x, y, h) in ((-6.2, 1.5, 1.8), (1.5, -6.2, 2.4), (13.6, 3.0, 1.5), (3.0, 13.6, 1.9)):
        top, left, right, outline, edges = box(iso, x, y, 0, x + 3.2, y + 3.2, h)
        out += ['<path d="%s" fill="#24252c"/>' % top, '<path d="%s" fill="#15161a"/>' % left,
                '<path d="%s" fill="#1b1c21"/>' % right,
                '<path d="%s" fill="none" stroke="#ffffff" stroke-opacity="0.07" stroke-width="1.4" stroke-linejoin="round"/>' % (outline + " " + edges)]
    return out


def scene(iso, small):
    w = 9.0 if small else 3.2
    glow = 9.0 if small else 11.0
    tz = 9.4 if not small else 8.6
    out = []
    # the lot (turf) slab, then what stands on it back to front: tower (depth 8.8), then the low block (13.7)
    out += _solid(iso, box(iso, 0, 0, 0, 10, 10, 1.1), w, glow)
    if not small:
        for (x0, y0) in ((5.6, 6.0), (5.6, 8.0)):
            for k in range(4):
                bx = x0 + k * 0.95
                out.append('<path d="%s" fill="#ff5cb4" fill-opacity="0.5"/>' % iso.poly(
                    [(bx, y0, 1.1), (bx + 0.6, y0, 1.1), (bx + 0.6, y0 + 1.3, 1.1), (bx, y0 + 1.3, 1.1)]))
    n = 6 if not small else 3
    floors = []
    for k in range(1, n + 1):
        z = 1.1 + (tz - 1.1) * k / (n + 1)
        floors.append(iso.line((0.9, 4.4, z), (4.4, 4.4, z)))
        floors.append(iso.line((4.4, 0.9, z), (4.4, 4.4, z)))
    out += _solid(iso, box(iso, 0.9, 0.9, 1.1, 4.4, 4.4, tz), w, glow, floors)
    out.append('<path d="%s" fill="#ffd1ec"/>' % iso.poly([(2.15, 4.4, 1.1), (3.15, 4.4, 1.1), (3.15, 4.4, 2.4), (2.15, 4.4, 2.4)]))
    out += _solid(iso, box(iso, 5.2, 0.9, 1.1, 9.1, 4.6, 3.6), w, glow)
    return out


def icon(small):
    S = 256
    iso = Iso(10.6 if not small else 11.6, 128, 0)
    # fit vertically: tallest point (tower top back) to lowest (lot front bottom)
    top_y = iso.p(0.9, 0.9, 9.4 if not small else 8.6)[1]
    bot_y = iso.p(10, 10, 0)[1]
    iso.cy = 128 - (top_y + bot_y) / 2 + 2
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (S, S, S, S),
             '<defs>',
             '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>' % (BG_A, BG_B),
             '<linearGradient id="pink" gradientUnits="userSpaceOnUse" x1="40" y1="30" x2="216" y2="230"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>' % (PINK_A, PINK_B),
             '<radialGradient id="halo" cx="0.5" cy="0.62" r="0.5"><stop offset="0" stop-color="#ff3ea5" stop-opacity="0.22"/><stop offset="1" stop-color="#ff3ea5" stop-opacity="0"/></radialGradient>',
             '<clipPath id="clip"><rect x="8" y="8" width="240" height="240" rx="56"/></clipPath>',
             '</defs>',
             '<rect x="8" y="8" width="240" height="240" rx="56" fill="url(#bg)"/>',
             '<g clip-path="url(#clip)">']
    if not small:
        # streets: two iso bands crossing under the lot, and a faint block grid
        g = Iso(iso.s, iso.cx, iso.cy)
        for a, b in (((-14, -1.6, 0), (24, -1.6, 0)), ((-14, 11.8, 0), (24, 11.8, 0)),
                     ((-1.6, -14, 0), (-1.6, 24, 0)), ((11.8, -14, 0), (11.8, 24, 0))):
            parts.append('<path d="%s" stroke="#202128" stroke-width="%.1f" stroke-linecap="butt"/>' % (g.line(a, b), iso.s * 1.5))
        grid = []
        for k in range(-10, 22, 3):
            grid.append(g.line((k, -12, 0), (k, 22, 0)))
            grid.append(g.line((-12, k, 0), (22, k, 0)))
        parts.append('<path d="%s" stroke="#ffffff" stroke-opacity="0.03" stroke-width="1.2"/>' % " ".join(grid))
        parts += neighbours(g)
    parts.append('<rect x="8" y="8" width="240" height="240" fill="url(#halo)"/>')
    parts += scene(iso, small)
    parts.append('</g>')
    parts.append('<rect x="8.75" y="8.75" width="238.5" height="238.5" rx="55.25" fill="none" stroke="#ffffff" stroke-opacity="0.08" stroke-width="1.5"/>')
    parts.append('</svg>')
    return "".join(parts)


def main():
    big, small = icon(False), icon(True)
    os.makedirs(os.path.join(HERE, "brand"), exist_ok=True)
    for name, s in (("turf_icon.svg", big), ("turf_icon_small.svg", small)):
        with open(os.path.join(HERE, "brand", name), "w", encoding="utf-8", newline="\n") as f:
            f.write(s + "\n")
    gd = ('## TURF branding: the app icon as SVG (generated by tools\\make_brand.py; edit that, not this).\n'
          'class_name Brand\nextends RefCounted\n\n'
          'const NAME := "TURF"\n'
          'const TAGLINE := "Build places of your own and walk into them in the game."\n\n'
          'const ICON_SVG := \'%s\'\n\n'
          '## Simpler drawing for 32 px and below (no streets, thicker lines).\n'
          'const ICON_SMALL_SVG := \'%s\'\n\n'
          'static var _cache := {}\n\n\n'
          '## The icon as a texture, size px square. shown = the size it appears at on screen: below 64 px\n'
          '## it uses the simple drawing, so a logo can be rendered at 2x and stay sharp and readable.\n'
          'static func logo(size := 28, shown := 0) -> Texture2D:\n'
          '\tvar small := (shown if shown > 0 else size) < 64\n'
          '\tvar key := str(size) + ("s" if small else "")\n'
          '\tif _cache.has(key):\n\t\treturn _cache[key]\n'
          '\tvar img := Image.new()\n'
          '\timg.load_svg_from_string(ICON_SMALL_SVG if small else ICON_SVG, float(size) / 256.0)\n'
          '\tvar t := ImageTexture.create_from_image(img)\n'
          '\t_cache[key] = t\n\treturn t\n') % (big, small)
    with open(os.path.join(HERE, "app", "brand.gd"), "w", encoding="utf-8", newline="\n") as f:
        f.write(gd)
    print("ok", len(big), len(small))


if __name__ == "__main__":
    main()
