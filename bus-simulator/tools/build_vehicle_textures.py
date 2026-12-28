"""Atlas for the cars: glass, trim, chrome and cut-outs; lamps; panel relief. python build_vehicle_textures.py <tex dir>"""
import sys, numpy as np; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from vehicle_specs import *; from PIL import Image, ImageDraw, ImageFilter
OUT = sys.argv[1]; K = 2; N = 2048
L = {k: Image.new("L", (N * K, N * K), v) for k, v in dict(glass=0, trim=0, chrome=0, solid=255, white=0, red=0, amber=0, h=128).items()}; D = {k: ImageDraw.Draw(v) for k, v in L.items()}
class Chart:
    def __init__(s, spec, f): s.o = np.array(spec["slot"]) * SLOT; s.f = f
    def p(s, pts): return [tuple((np.array(s.f(*q)) + s.o) * K) for q in pts]
    def poly(s, pts, **ch): 
        for k, v in ch.items(): D[k].polygon(s.p(pts), fill=v)
    def line(s, pts, w, **ch):
        for k, v in ch.items(): D[k].line(s.p(pts), fill=v, width=max(2, int(w * PX * K)), joint="curve")
    def disc(s, c, r, **ch): s.poly([(c[0] + r * np.cos(a), c[1] + r * np.sin(a)) for a in np.linspace(0, 6.283, 64)], **ch)
def soft(pts, r=.04, n=6):
    """Rounds polygon corners."""
    P = np.array(pts, float); out = []
    for i in range(len(P)):
        a, b, c = P[i - 1], P[i], P[(i + 1) % len(P)]; u, v = a - b, c - b; lu, lv = np.hypot(*u), np.hypot(*v); q = min(r, lu * .45, lv * .45); p0, p1 = b + u / lu * q, b + v / lv * q
        out += [tuple((1 - t) ** 2 * p0 + 2 * (1 - t) * t * b + t * t * p1) for t in np.linspace(0, 1, n)]
    return out
def shrink(pts, d): P = np.array(pts, float); c = P.mean(0); return [tuple(c + (p - c) * (1 - d / max(.05, np.hypot(*(p - c))))) for p in P]

for name, sp in CARS.items():
    suv, hat = name == "car_suv", name == "car_hatch"; f = Chart(sp, front_px); b = Chart(sp, rear_px); s = Chart(sp, side_px); R = np.array(sp["rows"]); wr = sp["wr"]; a0, a1 = sp["axles"]; zf, zr = R[:, 3].min(), R[:, 4].max(); belt0, belt1 = sp["belt"]; top = sp["top"]
    G = sp["glass"]; outline = [(G[0][0], belt0), G[1], G[2], G[3], (G[4][0], belt1)]
    # Flank: glasshouse with black surround, doors, handles, cladding, wheel openings.
    s.poly(soft(outline, .06), trim=255, h=112); s.poly(soft(shrink(outline, .045), .05), glass=255, h=100)
    p0, p1 = sp["pillars"]
    for z, w in ((p0, .075), (p1, .06)): s.line([(z, belt0 - .02), (z - .05, top)], w, glass=0, h=112)
    s.line([(outline[0][0], belt0 - .008), (p0, belt0 - .004), (outline[-1][0], belt1 - .008)], .014, chrome=0 if hat else 210)
    ys = .30 if not suv else .40; door0 = a0 + wr + .20
    for pts in ([(door0 + .06, belt0 - .05), (door0, .72), (door0 + .05, ys), (p0 - .02, ys), (p0 - .01, belt0 - .02)], [(p0, belt0), (p0, ys), (a1 - wr - .16, ys), (a1 - wr * .72, .62), (p1 + .08, belt1 - .10), (p1 + .02, belt1)]): s.line(pts, .011, h=20)
    for z in (p0 - .19, p1 - .20 if p1 > .6 else p1 - .2): s.poly(soft([(z - .10, belt0 - .115), (z + .10, belt0 - .115), (z + .10, belt0 - .15), (z - .10, belt0 - .15)], .015), h=185, chrome=0 if hat else 160); s.disc((z - .02, belt0 - .135), .045, h=95)
    s.line([(zf + .5, .66 if not suv else .84), (0, .70 if not suv else .90), (zr - .35, .76 if not suv else .95)], .02, h=165)
    s.poly([(zf, .10), (zr, .10), (zr, ys - .06), (zf, ys - .06)], trim=255)
    if suv: s.line([(a0, ys + .04), (a1, ys + .04)], .16, trim=255, h=150); s.line([(a0 + .6, ys + .06), (a1 - .6, ys + .06)], .02, chrome=180)
    s.line([(zr - .42, .34), (zr - .40, .80)], .010, h=20); s.line([(zf + .34, .34), (zf + .42, .66)], .010, h=20)
    if not hat: s.poly(soft([(a1 + .1, .78 + suv * .16), (a1 + .28, .78 + suv * .16), (a1 + .28, .95 + suv * .12), (a1 + .1, .95 + suv * .12)], .03), h=122); s.line(soft([(a1 + .1, .78 + suv * .16), (a1 + .28, .78 + suv * .16), (a1 + .28, .95 + suv * .12), (a1 + .1, .95 + suv * .12)], .03), .008, h=30)
    s.poly(soft([(a0 + wr + .06, .60 + suv * .2), (a0 + wr + .13, .60 + suv * .2), (a0 + wr + .13, .63 + suv * .2), (a0 + wr + .06, .63 + suv * .2)], .01), amber=255)
    for z in (a0, a1): s.disc((z, wr), wr * 1.30, h=160, **({"trim": 255} if suv else {})); s.disc((z, wr), wr * 1.17, solid=0, trim=255); s.poly([(z - wr * 1.17, wr), (z + wr * 1.17, wr), (z + wr * 1.17, .0), (z - wr * 1.17, .0)], solid=0)
    # Nose, laid out along the centre-line arc from sill to roof.
    A = lambda t: arc(sp, "F", t); hood0, cowl = A(5.05), A(8.6); g0, g1 = A(sp["ws"][0]), A(sp["ws"][1] - .75); hw = R[3, 5]; m = hw + .1
    f.poly([(-m, 0), (m, 0), (m, A(1.1)), (-m, A(1.1))], trim=255); lo, hi = A(1.35), A(2.35)
    f.poly(soft([(-.62, lo), (.62, lo), (.50, hi), (-.50, hi)], .05), trim=255, h=70)
    for q in np.linspace(lo + .03, hi - .03, 5): f.line([(-.55, q), (.55, q)], .012, h=190)
    gl, gh = A(3.0), A(4.35); gr = soft([(-.42 - suv * .1, gh), (.42 + suv * .1, gh), (.34 + suv * .08, gl), (-.34 - suv * .08, gl)], .05); f.poly(gr, trim=255, h=60); f.line(gr + gr[:2], .022, chrome=235, h=190)
    for q in np.linspace(gl + .035, gh - .035, 3 + suv): f.line([(-.36, q), (.36, q)], .016, chrome=0 if hat else 190, h=200)
    f.disc((0, (gl + gh) / 2), .055, chrome=255, trim=0, h=200)
    f.poly([(-.26, A(2.45)), (.26, A(2.45)), (.26, A(2.45) + .11), (-.26, A(2.45) + .11)], white=0, chrome=90, h=170)
    for e in (-1, 1):
        l0, l1 = A(3.35), A(4.75); lamp = soft([(e * .47, l0 + .03), (e * .52, l1 - .03), (e * (hw + .12), l1 + .05), (e * (hw + .12), l0 + .06)], .04); f.poly(lamp, trim=255, h=96, chrome=0); f.line(lamp + lamp[:2], .010, h=30)
        c = (l0 + l1) / 2 + .01
        for x, r in ((.60, .052), (.725, .048)): f.disc((e * x, c), r, chrome=255); f.disc((e * x, c), r * .72, white=255)
        f.line([(e * .50, l0 + .045), (e * (hw + .08), l0 + .085)], .017, white=200); f.poly([(e * .79, c - .03), (e * (hw + .1), c - .02), (e * (hw + .1), c + .035), (e * .79, c + .03)], amber=255)
        f.poly(soft([(e * .60, lo + .02), (e * .80, lo + .05), (e * .78, hi - .02), (e * .60, hi - .04)], .03), trim=255, h=90); f.disc((e * .69, (lo + hi) / 2 + .01), .042, white=170, chrome=255)
        f.line([(e * .60, hood0 + .02), (e * .66, (hood0 + cowl) / 2), (e * .69, cowl)], .010, h=20); f.line([(e * .34, hood0 + .05), (e * .42, cowl - .05)], .035, h=160)
        s.poly([(zf - .05, float(np.interp(3.35, range(15), R[:, 0])) + .03), (zf + .46, float(np.interp(4.75, range(15), R[:, 0])) + .03), (zf + .40, float(np.interp(3.6, range(15), R[:, 0])) + .06), (zf - .05, float(np.interp(3.0, range(15), R[:, 0])) + .06)], trim=255, h=100) if e == 1 else None
    f.line([(-.62, hood0), (.62, hood0)], .010, h=20)
    w = [(-.70, g0 - .10), (.70, g0 - .10), (.72, g0), (.60, g1 + .06), (-.60, g1 + .06), (-.72, g0)]; f.poly(soft(w, .05), trim=255, h=112); f.poly(soft([(-.67, g0 + .03), (.67, g0 + .03), (.56, g1), (-.56, g1)], .07), glass=255, h=104)
    for x0, x1 in ((-.55, -.02), (.02, .52)): f.line([(x0, g0 - .02), (x1, g0 + .035)], .016, glass=0, trim=255, h=190)
    # Tail.
    A = lambda t: arc(sp, "B", t); g0, g1 = A(sp["rw"][0]), A(sp["rw"][1]); m = R[3, 5] + .1; lid = A(7.6)
    b.poly([(-m, 0), (m, 0), (m, A(1.3)), (-m, A(1.3))], trim=255); b.poly(soft([(-.5, A(1.3)), (.5, A(1.3)), (.44, A(1.9)), (-.44, A(1.9))], .04), trim=255, h=90)
    gg = [(-.62, g0), (.62, g0), (.54, g1), (-.54, g1)]; b.poly(soft(shrink(gg, -.05), .06), trim=255, h=112); b.poly(soft(gg, .06), glass=255, h=104)
    y0, y1 = A(2.5), A(3.1); b.poly([(-.28, y0), (.28, y0), (.28, y0 + .15), (-.28, y0 + .15)], h=90); b.poly([(-.26, y0 + .02), (.26, y0 + .02), (.26, y0 + .13), (-.26, y0 + .13)], chrome=90)
    b.line([(-.68, A(2.3)), (-.66, A(5.5)), (.66, A(5.5)), (.68, A(2.3)), (-.68, A(2.3))], .011, h=20); b.line([(-.32, y0 + .20), (.32, y0 + .20)], .028, chrome=230, h=180)
    for e in (-1, 1):
        l0, l1 = A(3.3), A(4.9 if not (suv or hat) else 5.8); x0 = .46 if not hat else .58; lamp = soft([(e * x0, l0 + .03), (e * x0, l1 - .02), (e * (m + .04), l1 + .02), (e * (m + .04), l0)], .035); b.poly(lamp, red=255, h=150, chrome=0, trim=0); b.line(lamp + lamp[:2], .010, h=30, red=0, trim=255)
        c = l0 + (l1 - l0) * .30; b.poly([(e * (x0 + .04), c - .025), (e * (m - .12), c - .025), (e * (m - .12), c + .03), (e * (x0 + .04), c + .03)], amber=255, red=0); c = l0 + (l1 - l0) * .62; b.poly([(e * (x0 + .04), c - .018), (e * (m - .2), c - .018), (e * (m - .2), c + .018), (e * (x0 + .04), c + .018)], white=90, red=0)
        b.poly(soft([(e * .52, A(1.55)), (e * .74, A(1.62)), (e * .74, A(1.85)), (e * .52, A(1.78))], .02), red=110)
    zt = R[4, 4]; ya, yb = np.interp((3.3, 4.9 if not (suv or hat) else 5.8), range(15), R[:, 2]); s.poly(soft([(zt - .24, yb + .01), (zt + .08, yb + .02), (zt + .08, ya), (zt - .17, ya + .02)], .03), red=255, h=150)
A = {k: np.asarray(v.resize((N, N), Image.LANCZOS)) / 255. for k, v in L.items()}
wr_ = lambda n, a: Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(f"{OUT}/{n}")
wr_("veh_mask.png", np.dstack([A["glass"], A["trim"], A["chrome"], A["solid"]])); h = np.asarray(L["h"].resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(.9))) / 255.
wr_("veh_lamp.png", np.dstack([A["white"], A["red"], A["amber"]])); k = 6; v = np.stack([-(np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k, (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k, np.ones_like(h)], -1); v /= np.linalg.norm(v, axis=-1, keepdims=True)
low = np.asarray(L["h"].resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(5))) / 255.; wr_("veh_n.png", np.dstack([v[..., :2] * .5 + .5, np.clip(1 + (h - low) * 2.2, .25, 1)]))
