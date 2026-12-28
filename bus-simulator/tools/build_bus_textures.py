"""Paints the bus atlas: masks for glass, accent, trim, holes, lamps, chrome and panel relief."""
import sys, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from pathlib import Path
OUT = Path(sys.argv[1]); ROOT = Path(__file__).resolve().parent.parent; K = 2; N = 2048
B, SB = (str(ROOT / f"assets/fonts/Rajdhani-{w}.ttf") for w in ("Bold", "SemiBold"))
L = {k: Image.new("L", (N * K, N * K), v) for k, v in dict(glass=0, accent=0, trim=0, solid=255, white=0, red=0, chrome=0, h=128).items()}
D = {k: ImageDraw.Draw(v) for k, v in L.items()}
def left(z, y): return ((z + 6.05) * 169 * K, (3.55 - y) * 169 * K)
def right(z, y): return ((6.05 - z) * 169 * K, ((3.55 - y) * 169 + 600) * K)
def front(x, y): return ((350 - x * 240) * K, (1200 + (3.55 - y) * 236) * K)
def rear(x, y): return ((1050 + x * 240) * K, (1200 + (3.55 - y) * 236) * K)
def poly(ch, M, pts, v=255): D[ch].polygon([M(*p) for p in pts], fill=v)
def line(ch, M, pts, w, v=255): D[ch].line([M(*p) for p in pts], fill=v, width=max(1, int(w * 169 * K)), joint="curve")
def disc(ch, M, c, r, v=255, ry=None):
    p = [M(c[0] + r * np.cos(a), c[1] + (ry or r) * np.sin(a)) for a in np.linspace(0, 2 * np.pi, 72)]; D[ch].polygon(p, fill=v)
def put(M, pts, **ch):
    for k, v in ch.items(): poly(k, M, pts, v)
def rr(x0, y0, x1, y1, r=.05):
    out = []
    for cx, cy, a in ((x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180), (x1 - r, y0 + r, 270)):
        out += [(cx + r * np.cos(np.radians(a + t)), cy + r * np.sin(np.radians(a + t))) for t in range(0, 91, 15)]
    return out
def curve(p0, p1, p2, p3, n=40): 
    t = np.linspace(0, 1, n)[:, None]; P = [np.array(p, float) for p in (p0, p1, p2, p3)]
    return [tuple(q) for q in (1 - t) ** 3 * P[0] + 3 * (1 - t) ** 2 * t * P[1] + 3 * (1 - t) * t * t * P[2] + t ** 3 * P[3]]
AX = (-3.4, 2.95, 4.2)
for M in (left, right):
    # Livery ribbons sweep up over the rear axles.
    for i in range(7):
        o = i * .11; c = curve((-2.4 + o * 3, .55), (0.6 + o * 2, .7 + o * .5), (2.6 + o, 1.05 + o), (6.1, 1.72 - o * .9)); line("accent", M, c, .035 + .022 * (i % 3))
    # Tinted window band under a black surround, and the swept front pillar.
    sweep = curve((-5.2, 1.0), (-4.4, 1.28), (-4.3, 2.6), (-3.1, 3.13))
    band = sweep + [(5.72, 3.13), (5.86, 2.95), (5.86, 1.86)] + curve((5.8, 1.78), (3, 1.72), (-1, 1.72), (-3.75, 1.72))
    put(M, band, trim=255, h=122); inner = [(max(z, -4.02 + (y - 1.8) * .55) if z < -2.5 else min(z, 5.66), min(max(y, 1.84), 3.05)) for z, y in band]; put(M, inner, glass=255, h=112)
    for z in np.arange(-2.55, 5.4, 1.42): line("glass", M, [(z, 1.8), (z, 3.08)], .05, 0); line("h", M, [(z, 1.8), (z, 3.08)], .012, 60)
    nose = [(-6.1, 1.16), (-5.3, 1.05)] + [(z - .09, y) for z, y in sweep] + [(-6.1, 3.13)]; put(M, nose, trim=255, h=122)
    if M is left:   # Passenger door
        put(M, rr(-5.62, .52, -4.62, 2.98, .08), trim=255, h=116); put(M, rr(-5.52, .68, -4.72, 2.88, .07), glass=255, trim=255, h=104)
        line("h", M, rr(-5.66, .48, -4.58, 3.02, .1) + [(-4.58, 2.9)], .02, 30); line("chrome", M, [(-4.84, 1.2), (-4.84, 1.75)], .03)
    else:           # Driver window
        put(M, [(-5.66, 1.55), (-4.86, 1.45), (-4.62, 2.0), (-4.36, 2.86), (-5.66, 2.95)], glass=255, h=108)
    line("accent", M, sweep, .13); line("trim", M, sweep, .13, 0); line("glass", M, sweep, .13, 0); line("chrome", M, [(z + .075, y) for z, y in sweep], .018)
    # Luggage hatches, fuel flap, engine grille.
    line("h", M, [(-5.0, 1.42), (6.0, 1.42)], .012, 60); line("h", M, [(-2.55, .42), (2.1, .42)], .012, 60)
    for z in (-2.55, -1.4, -.25, .9, 2.08): line("h", M, [(z, .42), (z, 1.42)], .014, 30)
    for z in (-1.98, -.82, .32, 1.5): put(M, rr(z - .035, .78, z + .035, 1.02, .02), trim=255, h=80)
    put(M, rr(4.98, .62, 5.78, 1.3, .04), trim=255, h=70)
    for y in np.arange(.68, 1.28, .075): line("h", M, [(5.0, y), (5.76, y)], .03, 200); line("chrome", M, [(5.02, y), (5.74, y)], .008, 120)
    put(M, [(-6.1, .3), (6.1, .3), (6.1, .42), (-6.1, .42)], trim=255)
    for z in (-4.35, -.6, 2.1, 5.3): put(M, rr(z - .07, 1.5 if z > -4 else .92, z + .07, 1.56 if z > -4 else .98, .02), red=128, h=170)
    for z in AX[:1] + AX[1:]: disc("trim", M, (z, .5), .70); disc("h", M, (z, .5), .70, 190); disc("accent", M, (z, .5), .70, 0)
    for z in AX: disc("solid", M, (z, .5), .615, 0); poly("solid", M, [(z - .615, .5), (z + .615, .5), (z + .615, 0), (z - .615, 0)], 0)
# Front mask.
M = front
put(M, [(-1.4, 1.16), (1.4, 1.16), (1.4, 3.42), (-1.4, 3.42)], trim=255, h=122); put(M, rr(-1.17, 1.25, 1.17, 2.98, .13), glass=255, h=112)
put(M, rr(-.86, 3.05, .86, 3.32, .05), glass=255, trim=255, h=100)
put(M, [(-.72, .98), (.72, .98), (.52, .60), (-.52, .60)], trim=255, h=80); line("chrome", M, [(-1.0, 1.08), (-.62, .93), (0, .86), (.62, .93), (1.0, 1.08)], .035)
for y in np.arange(.64, .86, .055): line("chrome", M, [(-.5, y), (.5, y)], .012, 200); line("h", M, [(-.5, y), (.5, y)], .02, 180)
for s in (-1, 1):
    h = [(s * .66, .84), (s * .80, 1.0), (s * 1.38, 1.13), (s * 1.38, .80), (s * .92, .70)]; put(M, h, trim=255, h=90, glass=0); line("chrome", M, h + h[:1], .016, 160)
    line("white", M, [(s * .74, .86), (s * .84, .955), (s * 1.36, 1.075)], .028)
    for cx in (.90, 1.10): disc("chrome", M, (s * cx, .865), .082, 200); disc("trim", M, (s * cx, .865), .07); disc("white", M, (s * cx, .865), .058)
    put(M, [(s * 1.22, .84), (s * 1.38, .86), (s * 1.38, .94), (s * 1.22, .92)], red=128)
    put(M, [(s * .72, .62), (s * 1.30, .68), (s * 1.24, .44), (s * .80, .42)], trim=255, h=90); disc("white", M, (s * 1.0, .54), .06, 200)
    line("accent", M, [(s * .6, .5), (s * .74, .66), (s * 1.36, .73)], .03)
disc("chrome", M, (0, 1.06), .085); disc("trim", M, (0, 1.06), .068); put(M, [(-.04, 1.02), (0, 1.115), (.04, 1.02), (0, 1.045)], trim=0, chrome=255)
put(M, [(-1.4, .3), (1.4, .3), (1.4, .42), (-1.4, .42)], trim=255)
# Rear.
M = rear
put(M, [(-1.4, 1.86), (1.4, 1.86), (1.4, 3.13), (-1.4, 3.13)], trim=255, h=122); put(M, rr(-1.0, 1.98, 1.0, 3.04, .12), glass=255, h=112)
line("h", M, rr(-.95, .62, .95, 1.74, .08) + [(.95, 1.6)], .014, 40)
put(M, rr(-.7, 1.24, .7, 1.6, .04), trim=255, h=80)
for y in np.arange(1.28, 1.58, .06): line("h", M, [(-.68, y), (.68, y)], .025, 200)
for s in (-1, 1):
    put(M, rr(min(s * 1.04, s * 1.24), .78, max(s * 1.04, s * 1.24), 1.72, .05), trim=255, h=160)
    for y0, v in ((.82, 255), (1.05, 255), (1.28, 128), (1.5, 255)): put(M, rr(min(s * 1.065, s * 1.215), y0, max(s * 1.065, s * 1.215), y0 + .18, .035), red=v)
for i in range(4): line("accent", M, curve((-1.4, 1.62 - i * .12), (-.5, 1.4 - i * .16), (.5, .9 - i * .06), (1.4, 1.62 - i * .12)), .03)
put(M, [(-1.4, .3), (1.4, .3), (1.4, .5), (-1.4, .5)], trim=255)
A = {k: np.asarray(v.resize((N, N), Image.LANCZOS)) / 255. for k, v in L.items()}
wr = lambda n, a: Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(OUT / n)
wr("bus_mask.png", np.dstack([A["glass"], A["accent"], A["trim"], A["solid"]]))
wr("bus_lamp.png", np.dstack([A["white"], A["red"], A["chrome"]]))
h = np.asarray(L["h"].resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(1.1))) / 255.; k = 7
v = np.stack([-(np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k, (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k, np.ones_like(h)], -1); v /= np.linalg.norm(v, axis=-1, keepdims=True)
low = np.asarray(L["h"].resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(5))) / 255.
wr("bus_n.png", np.dstack([v[..., :2] * .5 + .5, np.clip(1 + (h - low) * 2, .25, 1)]))
# Instrument cluster 1024x512, dashboard icons, plate.
im = Image.new("RGB", (1024, 512), (9, 10, 12)); d = ImageDraw.Draw(im)
def dial(cx, cy, r, top, step, label, red):
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(16, 17, 20), outline=(150, 155, 160), width=5)
    n = top // step * 2
    for i in range(n + 1):
        a = np.radians(225 - 270 * i / n); big = i % 2 == 0; c = (255, 70, 50) if i / n > red else (225, 232, 240)
        d.line([cx + np.cos(a) * r * .93, cy - np.sin(a) * r * .93, cx + np.cos(a) * r * (.8 if big else .87), cy - np.sin(a) * r * (.8 if big else .87)], fill=c, width=6 if big else 3)
        if big: d.text((cx + np.cos(a) * r * .64, cy - np.sin(a) * r * .64), str(i // 2 * step), font=ImageFont.truetype(B, 34), fill=c, anchor="mm")
    d.text((cx, cy + r * .42), label, font=ImageFont.truetype(SB, 28), fill=(150, 200, 170), anchor="mm")
dial(230, 262, 215, 120, 20, "km/h", .84); dial(794, 262, 215, 30, 5, "x100 rpm", .8)
d.rounded_rectangle([432, 90, 592, 420], 12, fill=(18, 34, 52), outline=(60, 80, 100), width=3)
for i, (t, c) in enumerate((("DOOR", (90, 220, 130)), ("AIR 8.2", (190, 215, 240)), ("OIL OK", (190, 215, 240)), ("24.6 V", (190, 215, 240)))): d.text((512, 235 + i * 46), t, font=ImageFont.truetype(SB, 34), fill=c, anchor="mm")
im.save(OUT / "gauges.png")
im = Image.new("RGB", (512, 128), (235, 235, 228)); d = ImageDraw.Draw(im); d.rounded_rectangle([6, 6, 505, 121], 12, outline=(20, 20, 20), width=6); d.text((256, 66), "UBS 2026", font=ImageFont.truetype(B, 108), fill=(20, 20, 22), anchor="mm"); im.save(OUT / "plate.png")
