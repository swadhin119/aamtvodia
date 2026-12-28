"""Paints the bus atlas: masks for glass, accent, trim, holes, lamps, chrome and panel relief."""
import sys, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from pathlib import Path
OUT = Path(sys.argv[1]); ROOT = Path(__file__).resolve().parent.parent; K = 2; N = 2048
B, SB = (str(ROOT / f"assets/fonts/Rajdhani-{w}.ttf") for w in ("Bold", "SemiBold"))
ZO, KS, Y0, KX, KY = 6.05, 169, 3.55, 240, 236     # Charts of the body being painted; the same numbers as in build_bus.py
def blank(*uv):
    global L, D, ZO, KS, Y0, KX, KY
    ZO, KS, Y0, KX, KY = uv
    L = {k: Image.new("L", (N * K, N * K), v) for k, v in dict(glass=0, accent=0, trim=0, solid=255, white=0, red=0, chrome=0, h=128).items()}; D = {k: ImageDraw.Draw(v) for k, v in L.items()}
blank(ZO, KS, Y0, KX, KY)
def left(z, y): return ((z + ZO) * KS * K, (Y0 - y) * KS * K)
def right(z, y): return ((ZO - z) * KS * K, ((Y0 - y) * KS + 600) * K)
def front(x, y): return ((350 - x * KX) * K, (1200 + (Y0 - y) * KY) * K)
def rear(x, y): return ((1050 + x * KX) * K, (1200 + (Y0 - y) * KY) * K)
def poly(ch, M, pts, v=255): D[ch].polygon([M(*p) for p in pts], fill=v)
def line(ch, M, pts, w, v=255): D[ch].line([M(*p) for p in pts], fill=v, width=max(1, int(w * KS * K)), joint="curve")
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
wr = lambda n, a: Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(OUT / n)
def finish(name):
    A = {k: np.asarray(v.resize((N, N), Image.LANCZOS)) / 255. for k, v in L.items()}
    wr(name + "_mask.png", np.dstack([A["glass"], A["accent"], A["trim"], A["solid"]])); wr(name + "_lamp.png", np.dstack([A["white"], A["red"], A["chrome"]]))
    h = np.asarray(L["h"].resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(1.1))) / 255.; k = 7
    v = np.stack([-(np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k, (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k, np.ones_like(h)], -1); v /= np.linalg.norm(v, axis=-1, keepdims=True)
    low = np.asarray(L["h"].resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(5))) / 255.
    wr(name + "_n.png", np.dstack([v[..., :2] * .5 + .5, np.clip(1 + (h - low) * 2, .25, 1)]))
finish("bus")

def box(M, z0, y0, z1, y1, r, **ch): put(M, rr(z0, y0, z1, y1, r), **ch)
def text(ch, M, z, y, size, t, v=255, font=B):
    D[ch].text(M(z, y), t, font=ImageFont.truetype(font, int(size * KS * K)), fill=v, anchor="mm")
def below(v):
    """Wipes everything under a line of the atlas: wheel arches must not run into the next chart."""
    for k, d in D.items(): d.rectangle([0, v * K, N * K, N * K], fill={"solid": 255, "h": 128}.get(k, 0))
def arches(M, axles, r):
    for z in axles: disc("trim", M, (z, r), r + .18); disc("h", M, (z, r), r + .18, 190); disc("accent", M, (z, r), r + .18, 0)
    for z in axles: disc("solid", M, (z, r), r + .105, 0); poly("solid", M, [(z - r - .105, r), (z + r + .105, r), (z + r + .105, 0), (z - r - .105, 0)], 0)
def pane(M, z0, y0, z1, y1, r=.05, split=None):
    """Window in a rubber seal; `split` is the bar of a sliding pane."""
    box(M, z0 - .035, y0 - .035, z1 + .035, y1 + .035, r + .03, trim=255, h=95, accent=0); box(M, z0, y0, z1, y1, r, glass=255, h=110)
    if split: line("glass", M, [(split, y0), (split, y1)], .035, 0); line("chrome", M, [(split - .02, y0), (split - .02, y1)], .010)

# --- Mini bus: upright, riveted panels, sliding windows, round lamps.
blank(3.9, 215, 3.0, 290, 300)
for M in (left, right):
    if M is right: below(600)
    put(M, [(-4.2, .30), (4.2, .30), (4.2, .98), (1.0, .98)] + curve((1.0, .98), (-.6, .98), (-1.4, 1.02), (-4.2, 1.30)), accent=255)   # Two-tone flanks
    line("accent", M, [(-4.2, 1.42), (-1.4, 1.10), (1.0, 1.06), (4.2, 1.06)], .028); line("accent", M, [(-4.2, 2.56), (4.2, 2.56)], .05)
    line("h", M, [(-3.9, 1.48), (3.9, 1.48)], .02, 90); line("h", M, [(-3.9, .72), (3.9, .72)], .014, 60); line("h", M, [(-3.9, 2.52), (3.9, 2.52)], .012, 60)
    for z in np.arange(-3.0, 3.8, 1.0):   # Panel joints with rivets
        line("h", M, [(z + .38, .36), (z + .38, 1.46)], .010, 50)
        for y in np.arange(.80, 1.44, .09): disc("h", M, (z + .42, y), .009, 200)
    cuts = [-1.12, -.12, .88, 1.88, 2.88, 3.62] if M is right else [-1.16, -.12, .88, 1.88, 2.88, 3.62]
    for q, (a, b) in enumerate(zip(cuts, cuts[1:])): pane(M, a + .06, 1.60, b - .06, 2.38, .05, None if q == 4 else (a + b) / 2)
    if M is left: pane(M, -3.36, 1.52, -2.66, 2.38, .06)
    if M is left:   # Passenger door behind the front wheel
        box(M, -2.14, .46, -1.19, 2.44, .06, trim=0, accent=0); line("h", M, rr(-2.15, .45, -1.18, 2.45, .07) + [(-1.18, 2.3)], .022, 30); put(M, [(-2.14, .46), (-1.19, .46), (-1.19, 1.045), (-2.14, 1.09)], accent=255)
        pane(M, -2.03, 1.30, -1.30, 2.34, .07); line("chrome", M, [(-1.30, .95), (-1.30, 1.22)], .028); box(M, -2.03, .56, -1.30, .72, .02, trim=255, h=90)
    else:           # Driver's door and window
        pane(M, -3.36, 1.50, -2.42, 2.38, .07, -2.90); box(M, -2.24, 1.56, -1.34, 2.38, .06, trim=0); pane(M, -2.22, 1.60, -1.34, 2.38, .06); line("h", M, rr(-2.30, .52, -1.24, 2.46, .08), .016, 40); line("chrome", M, [(-1.44, 1.40), (-1.32, 1.40)], .03)
    box(M, .10, .52, .62, .90, .03, h=128); line("h", M, rr(.10, .50, .62, .92, .03), .012, 40)            # Battery and diesel flaps
    box(M, 2.50, .62, 3.35, 1.02, .03, trim=255, h=70)
    for y in np.arange(.66, 1.0, .055): line("h", M, [(2.52, y), (3.33, y)], .022, 200)
    put(M, [(-4.2, .28), (4.2, .28), (4.2, .40), (-4.2, .40)], trim=255, accent=0); arches(M, (-2.75, 1.55), .42)
    for z in (-3.5, -.55, 1.0, 3.55): box(M, z - .06, 1.22, z + .06, 1.27, .015, red=128, h=170, accent=0)
    text("trim", M, -.05 if M is left else 0, 1.245, .27, "TOURIST"); text("accent", M, 2.2, 2.46, .10, "YATRA", 0)
M = front; below(1200)
put(M, [(-1.3, .30), (1.3, .30), (1.3, .98), (0, 1.10), (-1.3, .98)], accent=255); put(M, rr(-1.04, 1.20, 1.04, 2.50, .16), trim=255, h=95); put(M, rr(-.99, 1.25, .99, 2.46, .13), glass=255, h=110); line("glass", M, [(0, 1.25), (0, 2.46)], .018, 0)
put(M, rr(-.72, 2.55, .72, 2.72, .03), glass=255, trim=255, h=100); line("accent", M, [(-1.3, 2.52), (-.78, 2.52)], .03); line("accent", M, [(1.3, 2.52), (.78, 2.52)], .03)
put(M, rr(-.52, .70, .52, 1.00, .05), trim=255, accent=0, h=80); line("chrome", M, rr(-.53, .69, .53, 1.01, .05) + [(.53, .9)], .018)
for y in np.arange(.745, .98, .05): line("chrome", M, [(-.48, y), (.48, y)], .014, 210); line("h", M, [(-.48, y), (.48, y)], .02, 190)
for s in (-1, 1):
    disc("trim", M, (s * .79, .86), .165); disc("accent", M, (s * .79, .86), .165, 0); disc("chrome", M, (s * .79, .86), .152); disc("trim", M, (s * .79, .86), .128); disc("chrome", M, (s * .79, .86), .128, 150); disc("white", M, (s * .79, .86), .118)
    put(M, rr(min(s * .98, s * 1.12), .78, max(s * .98, s * 1.12), .94, .03), red=128, accent=0); disc("white", M, (s * .70, .52), .055, 200)
disc("chrome", M, (0, 1.10), .062); disc("trim", M, (0, 1.10), .048); put(M, [(-.03, 1.075), (0, 1.14), (.03, 1.075), (0, 1.09)], trim=0, chrome=255)
M = rear
put(M, [(-1.3, .30), (1.3, .30), (1.3, 1.06), (-1.3, 1.06)], accent=255); line("accent", M, [(-1.3, 2.56), (1.3, 2.56)], .05); put(M, rr(-.80, 1.60, .80, 2.38, .10), trim=255, h=95); put(M, rr(-.76, 1.64, .76, 2.34, .08), glass=255, h=110)
line("h", M, rr(-.86, .74, .86, 2.46, .07) + [(.86, 2.3)], .016, 30); line("chrome", M, [(-.12, .84), (.12, .84)], .03)
for s in (-1, 1):
    put(M, rr(min(s * .93, s * 1.07), .72, max(s * .93, s * 1.07), 1.36, .05), trim=255, accent=0, h=160)
    for y0, v in ((.75, 255), (.96, 128), (1.16, 255)): disc("red", M, (s * 1.0, y0 + .08), .062, v)
text("trim", M, -.24, 1.32, .15, "HORN OK PLEASE"); put(M, [(-1.3, .28), (1.3, .28), (1.3, .40), (-1.3, .40)], trim=255, accent=0)
finish("mini")

# --- Sleeper coach: two rows of berth windows, high front, bold sweep.
blank(6.05, 162, 3.95, 240, 228); BAYS = [-3.5 + 1.82 * (i + .5) for i in range(5)]
for M in (left, right):
    if M is right: below(600)
    for i, (w, o) in enumerate(((.30, 0), (.10, .30), (.05, .44))):   # Sweep from the nose to the tail
        line("accent", M, curve((-6.2, .72 + o * .5), (-2.5, .62 + o * .7), (1.6, .80 + o), (4.2, 1.62 + o * .8)), w)
    put(M, curve((3.1, 1.24), (4.4, 1.30), (5.0, 2.2), (5.35, 3.72)) + [(6.2, 3.72), (6.2, .42), (3.9, .42)], accent=255); line("accent", M, curve((2.75, 1.30), (4.1, 1.36), (4.75, 2.3), (5.05, 3.72)), .05)
    line("accent", M, [(-4.3, 2.42), (4.3, 2.42)], .012)
    sweep = curve((-5.0, 1.10), (-4.25, 1.36), (-4.2, 2.7), (-3.62, 3.55))
    put(M, [(-6.2, 1.14), (-5.3, 1.05)] + sweep + [(-6.2, 3.55)], trim=255, accent=0, h=122); line("chrome", M, [(z + .03, y) for z, y in sweep], .018)
    for z in BAYS:
        pane(M, z - .62, 1.50, z + .62, 2.20, .12); pane(M, z - .62, 2.66, z + .62, 3.38, .12)
        for y0 in (1.50, 2.66): line("glass", M, [(z, y0), (z, y0 + .72)], .03, 0); line("trim", M, [(z, y0), (z, y0 + .72)], .03)
    text("trim", M, .2, 2.43, .40, "SLEEPER"); text("trim", M, 2.05 if M is left else -1.65, 2.43, .24, "2 + 1")
    if M is left:
        put(M, rr(-5.62, .52, -4.62, 2.98, .08), trim=255, accent=0, h=116); put(M, rr(-5.52, 1.18, -4.72, 2.88, .07), glass=255, trim=255, h=104); put(M, rr(-5.52, .62, -4.72, 1.06, .04), trim=0, h=140); line("h", M, rr(-5.66, .48, -4.58, 3.02, .1) + [(-4.58, 2.9)], .02, 30); line("chrome", M, [(-4.82, 1.12), (-4.82, 1.70)], .03)
    else: put(M, [(-5.66, 1.55), (-4.86, 1.45), (-4.62, 2.0), (-4.42, 2.80), (-5.66, 2.95)], glass=255, h=108)
    line("h", M, [(-5.0, 1.42), (6.0, 1.42)], .012, 60); line("h", M, [(-2.55, .42), (2.2, .42)], .012, 60); line("h", M, [(-3.6, 3.56), (6.0, 3.56)], .012, 60)
    for z in (-2.55, -1.4, -.25, .9, 2.08): line("h", M, [(z, .42), (z, 1.42)], .014, 30)
    for z in (-1.98, -.82, .32, 1.5): put(M, rr(z - .035, .78, z + .035, 1.02, .02), trim=255, h=80)
    put(M, rr(4.55, .62, 5.78, 1.3, .04), trim=255, accent=0, h=70)
    for y in np.arange(.68, 1.28, .075): line("h", M, [(4.58, y), (5.76, y)], .03, 200)
    put(M, [(-6.2, .3), (6.2, .3), (6.2, .42), (-6.2, .42)], trim=255, accent=0); arches(M, (-3.4, 3.1), .5)
M = front; below(1200)
put(M, [(-1.4, 1.16), (1.4, 1.16), (1.4, 3.40), (-1.4, 3.40)], trim=255, h=122); put(M, rr(-1.17, 1.25, 1.17, 2.98, .13), glass=255, h=112); put(M, rr(-.86, 3.05, .86, 3.32, .05), glass=255, trim=255, h=100)
put(M, [(-1.4, 3.46), (1.4, 3.46), (1.4, 3.62), (-1.4, 3.62)], accent=255); text("trim", M, 0, 3.545, .13, "RAAT RANI")
put(M, [(-1.4, .42), (1.4, .42), (1.4, .60), (.9, .56), (-.9, .56), (-1.4, .60)], accent=255); put(M, [(-.62, 1.02), (.62, 1.02), (.70, .84), (.42, .62), (-.42, .62), (-.70, .84)], trim=255, accent=0, h=80)
for y in (.70, .78, .86, .94): line("h", M, [(-.6, y), (.6, y)], .02, 180); line("chrome", M, [(-.44 - (y - .66) * .7, y), (.44 + (y - .66) * .7, y)], .010, 170)
line("chrome", M, [(-.74, .84), (-.64, 1.05), (.64, 1.05), (.74, .84)], .02)
for s in (-1, 1):   # Tall lamps standing in the corners
    h = [(s * .80, 1.08), (s * 1.38, 1.14), (s * 1.38, .70), (s * 1.02, .66), (s * .84, .80)]; put(M, h, trim=255, accent=0, h=90); line("chrome", M, h + h[:1], .014, 160); line("white", M, [(s * .84, 1.045), (s * 1.36, 1.095)], .026); line("white", M, [(s * .88, .82), (s * .84, 1.03)], .022)
    for cx, cy in ((.98, .925), (1.18, .945)): put(M, rr(min(s * (cx - .075), s * (cx + .075)), cy - .06, max(s * (cx - .075), s * (cx + .075)), cy + .06, .03), chrome=200); put(M, rr(min(s * (cx - .06), s * (cx + .06)), cy - .045, max(s * (cx - .06), s * (cx + .06)), cy + .045, .02), white=255, chrome=0)
    put(M, [(s * 1.0, .72), (s * 1.38, .74), (s * 1.38, .80), (s * 1.0, .79)], red=128); disc("white", M, (s * 1.02, .515), .055, 200)
disc("chrome", M, (0, 1.10), .075); disc("trim", M, (0, 1.10), .06); put(M, [(-.035, 1.065), (0, 1.15), (.035, 1.065), (0, 1.085)], trim=0, chrome=255); put(M, [(-1.4, .3), (1.4, .3), (1.4, .42), (-1.4, .42)], trim=255, accent=0)
M = rear
put(M, [(-1.4, .3), (1.4, .3), (1.4, 3.75), (-1.4, 3.75)], accent=255); put(M, rr(-.95, 2.62, .95, 3.36, .12), trim=255, accent=0, h=95); put(M, rr(-.91, 2.66, .91, 3.32, .10), glass=255, h=110)
text("accent", M, 0, 2.20, .34, "SLEEPER", 0); line("accent", M, [(-.9, 1.96), (.9, 1.96)], .02, 0); line("h", M, rr(-.95, .62, .95, 1.74, .08) + [(.95, 1.6)], .014, 40); put(M, rr(-.72, 1.10, .72, 1.62, .04), trim=255, accent=0, h=80)
for y in np.arange(1.14, 1.60, .06): line("h", M, [(-.70, y), (.70, y)], .025, 200)
for s in (-1, 1):
    put(M, rr(min(s * 1.04, s * 1.24), .80, max(s * 1.04, s * 1.24), 2.30, .06), trim=255, accent=0, h=160)
    for y0, y1, v in ((.84, 1.20, 255), (1.24, 1.60, 128), (1.64, 2.26, 255)): put(M, rr(min(s * 1.065, s * 1.215), y0, max(s * 1.065, s * 1.215), y1, .03), red=v)
    put(M, rr(min(s * .74, s * .98), 3.44, max(s * .74, s * .98), 3.52, .02), red=255, accent=0)
put(M, [(-1.4, .3), (1.4, .3), (1.4, .5), (-1.4, .5)], trim=255, accent=0)
finish("sleeper")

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
