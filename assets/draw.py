#!/usr/bin/env python3
"""Draws icon.svg and banner.svg: blue paint, a paper-white hand and crayon stars. The same picture every time."""
import math, random, re, pathlib
here = pathlib.Path(__file__).parent
BLUES = ["#0F2BB8", "#1636CF", "#1D42E0", "#2A55EE", "#3F6DF6", "#0B2299", "#1B3BD6"]
PAPER = "#F7F6F0"

def paint(r, w, h, n, swirl):
    """Long dry brush strokes that bend around a point."""
    cx, cy = swirl; out = []
    for i in range(n):
        d = 40 + (i / n) ** 0.8 * max(w, h) * 0.95 + r.uniform(-20, 20); a = r.uniform(0, 2 * math.pi); span = r.uniform(0.6, 1.9)
        p = [(cx + d * math.cos(a + span * k / 30) * 1.15, cy + d * math.sin(a + span * k / 30) * (0.8 + 0.05 * math.sin(k / 3.75))) for k in range(31)]
        out.append(f'<path d="M{p[0][0]:.0f} {p[0][1]:.0f} ' + " ".join(f"L{x:.0f} {y:.0f}" for x, y in p[1:]) + f'" stroke="{r.choice(BLUES)}" stroke-width="{r.uniform(5, 34):.0f}" opacity="{r.uniform(0.25, 0.7):.2f}"/>')
    for i in range(n // 4):   # a few pale hairs of the brush
        d = 60 + r.random() * max(w, h) * 0.8; a = r.uniform(0, 2 * math.pi); span = r.uniform(0.3, 1.1)
        p = [(cx + d * math.cos(a + span * k / 30) * 1.15, cy + d * math.sin(a + span * k / 30) * 0.8) for k in range(31)]
        out.append(f'<path d="M{p[0][0]:.0f} {p[0][1]:.0f} ' + " ".join(f"L{x:.0f} {y:.0f}" for x, y in p[1:]) + f'" stroke="#9DB8FF" stroke-width="{r.uniform(1.5, 4):.1f}" opacity="{r.uniform(0.15, 0.4):.2f}"/>')
    return f'<g fill="none" stroke-linecap="round" stroke-linejoin="round">{"".join(out)}</g>'

def star(r, x, y, s, tilt, colour=PAPER, gap="#1D42E0"):
    """A four pointed crayon star, with wobbly edges and bits the crayon missed."""
    pts = []
    for k in range(64):
        t = k / 64 * 2 * math.pi; reach = (abs(math.cos(t)) ** 0.62 + abs(math.sin(t)) ** 0.62) ** (-1 / 0.62)
        q = s * reach * r.uniform(0.94, 1.06) + s * 0.05; tall = 1.25
        px, py = q * math.cos(t), q * math.sin(t) * tall
        pts.append((x + px * math.cos(tilt) - py * math.sin(tilt), y + px * math.sin(tilt) + py * math.cos(tilt)))
    out = f'<path d="M' + " L".join(f"{a:.1f} {b:.1f}" for a, b in pts) + f' Z" fill="{colour}" stroke="{colour}" stroke-width="{s * 0.09:.1f}" stroke-linejoin="round"/>'
    for _ in range(int(s / 3)):
        a, d = r.uniform(0, 2 * math.pi), r.random() * s * 0.42
        out += f'<circle cx="{x + d * math.cos(a):.1f}" cy="{y + d * math.sin(a) * 1.2:.1f}" r="{r.uniform(0.008, 0.03) * s:.1f}" fill="{gap}" opacity="0.7"/>'
    return out

def hand():
    fingers = "".join(f'<rect x="{x}" y="{y}" width="{w}" height="{640 - y}" rx="{w / 2}"/>' for x, y, w in [(306, 352, 96), (420, 292, 100), (534, 304, 98), (646, 372, 90)])
    palm = '<path d="M306 560 Q306 512 354 512 H691 Q736 512 736 560 V650 Q736 822 521 822 Q306 822 306 650 Z"/><path d="M196 566 Q176 510 224 492 Q264 480 290 522 L352 616 L400 790 Q300 760 262 690 Z"/>'
    return fingers + palm
def character():
    return f'''<g transform="translate(8 16)" fill="#07166E" opacity="0.38">{hand()}</g><g fill="{PAPER}">{hand()}</g>
<g fill="none" stroke="#1230C4" stroke-width="18" stroke-linecap="round"><path d="M420 630 q30 32 60 0"/><path d="M562 630 q30 32 60 0"/><path d="M497 688 q24 26 48 0"/></g>
<ellipse cx="398" cy="694" rx="34" ry="21" fill="#A9C0FF"/><ellipse cx="644" cy="694" rx="34" ry="21" fill="#A9C0FF"/>'''

r = random.Random(7)
(here / "icon.svg").write_text(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
<defs><clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="190"/></clipPath></defs>
<g clip-path="url(#tile)"><rect width="1024" height="1024" fill="#1A3BD6"/>{paint(r, 824, 824, 260, (560, 470))}
{star(r, 806, 262, 74, 0.2)}{star(r, 246, 330, 44, -0.25)}{star(r, 822, 742, 40, 0.3)}</g>
{character()}
</svg>
''')
r = random.Random(21)
(here / "banner.svg").write_text(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 520" width="1600" height="520">
<defs><clipPath id="tile"><rect width="1600" height="520" rx="56"/></clipPath></defs>
<g clip-path="url(#tile)"><rect width="1600" height="520" fill="#1A3BD6"/>{paint(r, 1600, 900, 420, (420, 270))}
{star(r, 1430, 120, 70, 0.2)}{star(r, 1310, 220, 34, -0.2)}{star(r, 1500, 350, 48, -0.3)}{star(r, 96, 110, 40, 0.25)}{star(r, 575, 420, 30, 0.1)}
<g transform="translate(40 -60) scale(0.62)">{character()}</g></g>
<text x="640" y="280" font-family="Helvetica Neue" font-weight="bold" font-size="190" letter-spacing="-9" fill="{PAPER}">holdup</text>
<text x="652" y="364" font-family="Helvetica Neue" font-weight="500" font-size="50" letter-spacing="-1" fill="#D3DEFF">ask before you open it</text>
</svg>
''')
