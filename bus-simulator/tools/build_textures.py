"""Generates the drawn textures in assets/tex. Usage: python build_textures.py <out> <group>...
With UBS_PHOTOS=<dir from fetch_textures.py> the walls take their surface from scanned plaster, concrete and stone.
Ground, bark, broad leaves, grass and the day, sunset and rain skies come from build_photo_textures.py instead."""
import os, glob, sys, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter
from pathlib import Path

OUT = Path(sys.argv[1]); ROOT = Path(__file__).resolve().parent.parent
FONT = str(ROOT / "assets/fonts/Rajdhani-Bold.ttf")

def noise(n, beta, seed, lo=1, hi=1e9, h=None):
    """Tileable spectral noise normalised to 0..1."""
    r = np.random.default_rng(seed); m = h or n
    fy = np.fft.fftfreq(m)[:, None] * m; fx = np.fft.rfftfreq(n)[None] * n
    f = np.hypot(fx, fy); f[0, 0] = 1
    s = np.fft.rfft2(r.standard_normal((m, n))) * f ** (-beta) * ((f >= lo) & (f <= hi))
    a = np.fft.irfft2(s, (m, n)); a -= a.mean(); a /= a.std() * 5
    return np.clip(a + .5, 0, 1)

def worley(n, count, seed, warp=0):
    r = np.random.default_rng(seed); t = cKDTree(r.random((count, 2)) * n, boxsize=n)
    y, x = np.mgrid[0:n, 0:n].astype(float)
    if warp:
        x = x + (noise(n, 1.6, seed + 1, 2) - .5) * warp; y = y + (noise(n, 1.6, seed + 2, 2) - .5) * warp
    d, _ = t.query(np.stack([x % n, y % n], -1), k=2)
    return d[..., 0], d[..., 1]

def normal(h, k):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k
    v = np.stack([-dx, dy, np.ones_like(h)], -1); v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return v * .5 + .5

def save(name, a):
    Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(OUT / f"{name}.png")

def mix(a, b, t):
    return a + (b - a) * t
def col(c): return np.array(c, float)
def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def ground():
    n = 1024
    # Asphalt: aggregate speckle, worn patches, crack network, sealed repairs. Alpha = roughness.
    grit = noise(n, 0, 1); fine = noise(n, .6, 2, 40); big = noise(n, 1.8, 3)
    d1, d2 = worley(n, 34, 4, 170); crack = (1 - ss(.5, 2.2, d2 - d1)) * ss(.60, .72, noise(n, 1.8, 5))
    e1, e2 = worley(n, 420, 6, 60); crack = np.maximum(crack, (1 - ss(.6, 2, e2 - e1)) * ss(.80, .88, noise(n, 1.9, 7)))
    base = .20 + .09 * (big - .5) + .13 * (grit - .5) + .05 * (fine - .5)
    patch = ss(.70, .715, noise(n, 2.4, 9)); base = mix(base, base * .88, patch) * (1 - .45 * crack)
    alb = base[..., None] * col([1.02, 1.0, .97])
    save("asphalt", np.dstack([alb, .80 + .16 * (grit - .5) + .12 * (big - .5) + .1 * crack]))
    save("asphalt_n", normal(.55 * grit + .5 * fine - 2.2 * crack + .6 * patch, 1.1))
    # Paving slabs with joints.
    y, x = np.mgrid[0:n, 0:n]; s = 128
    joint = np.minimum.reduce([x % s, s - x % s, (y + (x // s % 2) * 64) % s, s - (y + (x // s % 2) * 64) % s])
    tone = np.random.default_rng(3).random((9, 9))[(y + (x // s % 2) * 64) // s % 8, x // s]
    b = .47 + .10 * (tone - .5) + .16 * (noise(n, 1.4, 11) - .5) + .06 * (noise(n, 0, 12) - .5)
    b *= mix(.55, 1, ss(1, 4, joint)); save("paving", b[..., None] * col([1.03, 1, .94]))
    save("paving_n", normal(ss(0, 6, joint) * 3 + .7 * noise(n, .6, 13), 1))
    # Grass: directional blades built from high-frequency noise over clumps.
    g = noise(n, .35, 20, 12); c = noise(n, 1.5, 21); dry = ss(.5, .8, noise(n, 1.7, 22))
    a = mix(col([.10, .17, .045]), col([.31, .39, .13]), (g * .75 + c * .3)[..., None])
    a = mix(a, col([.42, .36, .19]) * (.6 + .7 * g[..., None]), (dry * .45)[..., None]); save("grass", a)
    save("grass_n", normal(g * 2 + c, 1.6))
    # Rock: ridged layers.
    r = sum(np.abs(noise(n, 1.7, 30 + i, 2 ** i) - .5) * 2 for i in range(3)) / 3; w1, w2 = worley(n, 60, 35, 120)
    h = 1 - r + .4 * ss(0, 60, w2 - w1); g = noise(n, .8, 36, 8)
    save("rock", (.20 + .22 * h + .16 * (g - .5))[..., None] * col([1.05, 1, .92])); save("rock_n", normal(h * 7 + g * 1.5, 1.2))
    # Sand / dirt shoulder.
    g = noise(n, .4, 40, 6); c = noise(n, 1.6, 41)
    save("dirt", mix(col([.33, .26, .18]), col([.55, .46, .34]), (g * .6 + c * .5)[..., None]))
    # Bark.
    v = noise(512, 1.2, 50); st = np.abs(((np.mgrid[0:512, 0:512][1] / 512 * 9 + (noise(512, 1.6, 51) - .5) * 5) % 1) - .5) * 2
    save("bark", (.13 + .22 * st * (.5 + v))[..., None] * col([1.1, .92, .74]))
    # Shared fine noise for shaders.
    save("noise", np.dstack([noise(512, 1.5, 60), noise(512, .2, 61), noise(512, 2.2, 62)]))

class Facade:
    """Four bays by four floors, 3.2 m each. Layers: albedo, glass mask (alpha), height."""
    N = 1024; C = 256
    def __init__(s, wall, seed, rough=.16, photo=None, rep=2, k=1.):
        s.r = np.random.default_rng(seed); n = noise(s.N, 1.5, seed); g = noise(s.N, .3, seed + 1)
        w = col(wall) * (1 + rough * (n - .5) * 2 + .08 * (g - .5))[..., None]
        if photo and os.environ.get("UBS_PHOTOS"):
            q = -(-s.N // rep); p = np.asarray(Image.open(glob.glob(f"{os.environ['UBS_PHOTOS']}/{photo}/Diffuse.*")[0]).convert("RGB").resize((q, q), Image.LANCZOS)) / 255.; p = np.tile(p, (rep, rep, 1))[:s.N, :s.N]; w = w * (p / p.mean((0, 1))) ** k
        s.a = Image.fromarray((np.clip(w, 0, 1) * 255).astype(np.uint8)); s.g = Image.new("L", (s.N, s.N), 0)
        s.h = Image.new("L", (s.N, s.N), 128); s.da, s.dg, s.dh = map(ImageDraw.Draw, (s.a, s.g, s.h)); s.seed = seed
    def rect(s, x, y, w, h, c, z=None, glass=None):
        b = [x, y, x + w - 1, y + h - 1]
        if c is not None: s.da.rectangle(b, fill=tuple(int(v * 255) for v in c))
        if z is not None: s.dh.rectangle(b, fill=int(z))
        if glass is not None: s.dg.rectangle(b, fill=glass)
    def window(s, x, y, w, h, frame, fw=7, mull=2, sill=True, sash=False):
        s.rect(x - fw, y - fw, w + 2 * fw, h + 2 * fw, frame, 165, 0)
        s.rect(x, y, w, h, None, 60, 255)
        # Rooms behind the glass: dark gradient plus curtains or blinds.
        t = s.r.random(); base = .035 + .05 * s.r.random()
        for i in range(h): s.da.line([x, y + i, x + w - 1, y + i], fill=tuple(int(255 * base * k * (1.5 - i / h)) for k in (1, 1.12, 1.25)))
        if t < .35:
            cw = int(w * s.r.uniform(.15, .38)); c = s.r.uniform(.3, .55) * np.array([1, .95, .85])
            for cx in (x, x + w - cw):
                for i in range(cw): s.da.line([cx + i, y, cx + i, y + h - 1], fill=tuple(int(255 * v * (.75 + .25 * np.sin(i * .9))) for v in c))
        elif t < .55:
            for i in range(0, int(h * s.r.uniform(.25, .8)), 6): s.da.line([x, y + i, x + w, y + i], fill=(120, 116, 106), width=4)
        for i in range(1, mull): s.rect(x + w * i // mull - 3, y, 6, h, frame, 150, 0)
        if sash: s.rect(x, y + h // 3, w, 6, frame, 150, 0)
        if sill:
            s.rect(x - fw - 6, y + h + fw, w + 2 * fw + 12, 9, [min(1, v * 1.15) for v in frame], 215)
            for i in range(26): s.stain(x - fw, y + h + fw + 9, w + 2 * fw)
    def stain(s, x, y, w):
        px = int(x + s.r.random() * w); l = int(s.r.integers(8, 60)); y1 = min(s.N - 1, y + l)
        if y < s.N: s.streaks = getattr(s, "streaks", []); s.streaks.append((px, y, y1))
    def done(s, name, k=1.5):
        if getattr(s, "streaks", None):
            m = Image.new("L", (s.N, s.N), 0); d = ImageDraw.Draw(m)
            for x, y, y1 in s.streaks: d.line([x, y, x, y1], fill=70, width=2)
            m = np.asarray(m.filter(ImageFilter.GaussianBlur(1.5))) / 255. * (1 - np.asarray(s.g) / 255.)
        else: m = 0
        a = np.asarray(s.a) / 255. * (1 - np.dstack([m] * 3) if s.__dict__.get("streaks") else 1)
        h = np.asarray(s.h.filter(ImageFilter.GaussianBlur(.8))) / 255.
        ao = np.clip(1 + (h - np.asarray(s.h.filter(ImageFilter.GaussianBlur(9))) / 255.) * 1.3, .5, 1.08)
        g = np.asarray(s.g) / 255.; a = a * np.where(g > .5, 1, ao)[..., None]
        save(name, np.dstack([a, g])); save(name + "_n", normal(h * 12 + noise(s.N, .4, s.seed + 9) * .25 * (1 - g), k * .5))

def facades():
    C = 256
    # Curtain-wall glass tower.
    f = Facade([.17, .2, .23], 100)
    for i in range(8):
        for j in range(4):
            x, y = i * 128, j * C; b = f.r.uniform(.04, .12)
            f.rect(x + 4, y + 4, 120, 182, [b * .75, b * 1.0, b * 1.2], 110, 255)
            f.rect(x + 4, y + 192, 120, 58, [b * .6 + .05, b * .8 + .07, b + .09], 110, 170)
            f.rect(x, y, 4, C, [.4, .42, .44], 190, 0); f.rect(x, y + 186, 128, 6, [.4, .42, .44], 180, 0)
    f.done("f_glass")
    # Concrete office: ribbon windows and fins.
    f = Facade([.52, .50, .46], 110, .16, "concrete_wall_001", 3, 1.6)
    for j in range(4):
        y = j * C
        for i in range(4): f.window(i * C + 26, y + 52, 204, 124, [.16, .17, .18], 6, 3)
        f.rect(0, y + 226, 1024, 22, [.62, .60, .56], 200, 0); f.rect(0, y + 248, 1024, 5, [.25, .24, .22], 70, 0)
        for i in range(4): f.rect(i * C - 9, y, 18, 226, [.64, .62, .58], 230, 0)
    f.rect(1015, 0, 9, 1024, [.64, .62, .58], 230, 0); f.done("f_office")
    # Indian apartment: painted plaster (tinted in shader), grille balconies, AC units.
    f = Facade([.74, .72, .67], 120, .22, "worn_plaster_wall", 2, .55)
    for j in range(4):
        y = j * C; f.rect(0, y + 238, 1024, 12, [.88, .86, .82], 205, 0); f.rect(0, y + 250, 1024, 6, [.42, .40, .37], 80, 0)
        for i in range(4):
            x = i * C
            if (i + j) % 2 == 0 or i == 1:
                f.window(x + 52, y + 44, 152, 178, [.30, .22, .15], 7, 2, False)
                f.rect(x + 26, y + 140, 204, 7, [.18, .19, .2], 245, 0); f.rect(x + 22, y + 226, 212, 14, [.74, .72, .68], 250, 0)
                for k in range(15): f.rect(x + 28 + k * 14, y + 147, 4, 80, [.2, .21, .22], 235, 0)
            else:
                f.window(x + 66, y + 66, 124, 108, [.80, .78, .72], 8, 2, True, True)
                f.rect(x + 50, y + 40, 156, 11, [.70, .68, .64], 245, 0)
                if f.r.random() < .6:
                    f.rect(x + 146, y + 198, 62, 34, [.78, .78, .76], 250, 0); f.da.ellipse([x + 152, y + 201, x + 180, y + 229], fill=(70, 72, 74))
    f.done("f_apart")
    # Sandstone with jharokha arches.
    f = Facade([.56, .37, .27], 130, .2, "red_sandstone_wall", 3, .9)
    for j in range(4):
        y = j * C; f.rect(0, y + 232, 1024, 9, [.72, .45, .31], 230, 0); f.rect(0, y + 241, 1024, 15, [.50, .27, .17], 170, 0)
        for k in range(64): f.rect(k * 16 + 3, y + 243, 9, 11, [.68, .41, .28], 225, 0)
        for i in range(4):
            x = i * C
            f.rect(x + 34, y + 24, 188, 200, [.66, .39, .26], 175, 0); f.rect(x + 28, y + 16, 200, 10, [.74, .47, .33], 240, 0)
            for q in (0, 1):
                ax = x + 48 + q * 84; aw = 76; pts = []
                for t in np.linspace(0, 1, 25):
                    u = t * 2 - 1; pts.append((ax + t * aw, y + 92 - 48 * (1 - abs(u) ** 1.6) - 5 * abs(np.sin(t * np.pi * 5))))
                poly = pts + [(ax + aw, y + 204), (ax, y + 204)]
                c = f.r.uniform(.03, .09); f.da.polygon(poly, fill=tuple(int(255 * c * v) for v in (1.15, 1, .9))); f.dh.polygon(poly, fill=50); f.dg.polygon(poly, fill=255)
                for k in range(1, 6): f.rect(ax + k * aw // 6, y + 150, 3, 54, [.55, .31, .2], 140, 0)
                f.rect(ax, y + 146, aw, 6, [.70, .43, .30], 200, 0)
    f.done("f_stone")
    # Alpine: white plaster, timber shutters.
    f = Facade([.78, .76, .70], 140, .12, "white_plaster_02", 2, 1.5)
    for j in range(4):
        y = j * C; f.rect(0, y + 236, 1024, 20, [.27, .16, .09], 215, 0)
        for i in range(4):
            x = i * C; f.window(x + 84, y + 58, 88, 122, [.88, .86, .82], 8, 2, True, True)
            for q in (x + 34, x + 180):
                f.rect(q, y + 50, 42, 138, [.20, .30, .21], 200, 0)
                for k in range(11): f.rect(q + 5, y + 57 + k * 12, 32, 3, [.12, .19, .13], 160, 0)
            f.rect(x + 78, y + 192, 100, 13, [.30, .19, .11], 245, 0)
            for k in range(26): 
                px, py = x + 80 + f.r.integers(96), y + 182 + f.r.integers(14); c = [(190, 40, 40), (60, 110, 40), (225, 90, 110)][k % 3]
                f.da.ellipse([px, py, px + 8, py + 7], fill=c)
    f.done("f_alpine")
    # Ground-floor shops: 8 units, each 6.4 m wide, two rows of four.
    f = Facade([.45, .43, .40], 150, .16, "white_plaster_02", 2, 1.5)
    names = ["HOTEL", "SWEETS", "MEDICAL", "CAFE", "BOOKS", "MOBILE", "BAZAAR", "TEXTILES"]
    hues = [(120, 34, 32), (168, 112, 44), (30, 84, 66), (84, 54, 38), (38, 58, 104), (40, 96, 116), (112, 40, 68), (62, 48, 92)]
    font = ImageFont.truetype(FONT, 82)
    for k in range(8):
        x, y = (k % 2) * 512, (k // 2) * 256
        f.rect(x, y, 512, 74, [v / 255 for v in hues[k]], 240, 0); f.rect(x, y + 74, 512, 6, [.8, .8, .78], 250, 0)
        w = f.da.textlength(names[k], font); f.da.text((x + 256 - w / 2, y - 12), names[k], font=font, fill=(250, 244, 226)); f.dg.rectangle([x, y, x + 511, y + 73], fill=110)
        if k in (1, 4, 6):  # rolled-up shutter with goods
            f.rect(x + 18, y + 84, 476, 172, [.10, .075, .05], 40, 200)
            for q in range(90):
                px, py = x + 24 + f.r.integers(440), y + 118 + (q % 5) * 27; c = f.r.integers(60, 235, 3); f.da.rectangle([px, py, px + 20, py + 20], fill=tuple(int(v * .75) for v in c))
            for q in range(5): f.rect(x + 18, y + 139 + q * 27, 476, 4, [.35, .24, .14], 90, 60)
        else:
            f.window(x + 24, y + 92, 300, 150, [.12, .12, .13], 6, 3, False); f.window(x + 354, y + 92, 124, 158, [.12, .12, .13], 6, 1, False)
    f.done("f_shop")

def foliage():
    def canvas(n): return Image.new("RGBA", (n, n), (0, 0, 0, 0))
    def finish(im, name, fill):
        # Bleed colour under transparent pixels so mipmaps keep green edges.
        a = np.asarray(im).astype(float) / 255; al = a[..., 3:]; rgb = a[..., :3] * al; w = al.copy()
        for s in (2, 6, 18):
            bl = lambda v: gaussian_filter(v, (s, s, 0))
            rgb2, w2 = bl(a[..., :3] * al), bl(al); m = w < .05; rgb = np.where(m, rgb2, rgb); w = np.where(m, w2, w)
        c = np.where(w > 1e-3, rgb / np.maximum(w, 1e-3), col(fill)); save(name, np.dstack([c, al[..., 0]]))
    r = np.random.default_rng(5); K = 2; n = 512 * K
    def leaf(d, x, y, ang, l, w, c):
        p = []; ca, sa = np.cos(ang), np.sin(ang)
        for t in np.linspace(0, 1, 9): p.append((t * l, np.sin(np.pi * t ** .8) * w))
        q = p + [(a, -b) for a, b in reversed(p)]
        d.polygon([(x + a * ca - b * sa, y + a * sa + b * ca) for a, b in q], fill=tuple(int(v) for v in c) + (255,))
        d.line([(x, y), (x + l * ca, y + l * sa)], fill=tuple(int(v * 1.25) for v in c) + (255,), width=2)
    im = canvas(n); d = ImageDraw.Draw(im)
    for layer in range(3):
        for b in range(26):
            a = r.uniform(0, 2 * np.pi); R = n * .43 * r.uniform(.35, 1); cx = n / 2; tx, ty = cx + np.cos(a) * R, cx + np.sin(a) * R
            d.line([(cx + np.cos(a) * R * .2, cx + np.sin(a) * R * .2), (tx, ty)], fill=(62, 48, 30, 255), width=4)
            for k in range(15):
                t = r.uniform(-.1, 1); s = .5 + .28 * layer + r.uniform(-.1, .14)
                leaf(d, cx + np.cos(a) * R * t, cx + np.sin(a) * R * t, a + r.uniform(-1.3, 1.3), r.uniform(46, 82), r.uniform(11, 17), np.array([92, 128, 42]) * s)
    finish(im.resize((512, 512), Image.LANCZOS), "leaf_broad", [.15, .22, .07])
    im = canvas(n); d = ImageDraw.Draw(im)  # Pine bough, stem runs left to right.
    for layer in range(2):
        d.line([(0, n / 2), (n * .96, n / 2)], fill=(64, 46, 30, 255), width=9)
        for t in np.linspace(.03, .97, 25):
            for sgn in (-1, 1):
                L = n * .46 * (1 - t) ** .75 + 22; a = sgn * r.uniform(.75, 1.05); x0 = t * n * .95
                d.line([(x0, n / 2), (x0 + np.cos(a) * L, n / 2 + np.sin(a) * L)], fill=(58, 44, 28, 255), width=4)
                for q in np.linspace(.05, 1, int(L / 8)):
                    px, py = x0 + np.cos(a) * L * q, n / 2 + np.sin(a) * L * q
                    for z in (-1, 1):
                        g = np.array([50, 82, 44]) * r.uniform(.55, 1.25) * (.75 + .3 * layer); b = a + z * r.uniform(.45, .9)
                        d.line([(px, py), (px + np.cos(b) * 30, py + np.sin(b) * 30)], fill=tuple(int(v) for v in g) + (255,), width=4)
    finish(im.resize((512, 512), Image.LANCZOS), "leaf_pine", [.08, .13, .07])
    im = canvas(n); d = ImageDraw.Draw(im)  # Palm frond.
    for t in np.linspace(.04, .99, 60):
        for sgn in (-1, 1):
            L = n * .42 * np.sin(np.pi * min(1, t * .8 + .18)) + 30
            leaf(d, t * n * .9, n / 2, sgn * (1.05 - .55 * t), L, 9, np.array([98, 122, 48]) * r.uniform(.6, 1.15))
    d.line([(0, n / 2), (n * .97, n / 2)], fill=(140, 130, 70, 255), width=9)
    finish(im.resize((512, 512), Image.LANCZOS), "leaf_palm", [.2, .26, .1])
    im = canvas(n); d = ImageDraw.Draw(im)  # Grass tuft.
    for k in range(150):
        x = n / 2 + r.normal() * n * .16; h = n * r.uniform(.35, .92); lean = r.normal() * n * .16; c = np.array([110, 128, 52]) * r.uniform(.55, 1.2)
        d.polygon([(x - 7, n), (x + 7, n), (x + lean * .4 + 4, n - h * .6), (x + lean, n - h)], fill=tuple(int(v) for v in c) + (255,))
    finish(im.resize((256, 256), Image.LANCZOS), "leaf_grass", [.2, .25, .1])

def fbm3(p, seed, octs, freq):
    """Value noise on unit-sphere points, so panoramas have no seam or pole pinch."""
    r = np.random.default_rng(seed); g = r.random((64, 64, 64)).astype(np.float32); out = 0; amp = .5; q = p * freq
    for o in range(octs):
        i = np.floor(q).astype(int); f = q - i; f = f * f * (3 - 2 * f); i &= 63; j = (i + 1) & 63; v = 0
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1):
                    w = (f[..., 0] if a else 1 - f[..., 0]) * (f[..., 1] if b else 1 - f[..., 1]) * (f[..., 2] if c else 1 - f[..., 2])
                    v = v + w * g[(j if a else i)[..., 0], (j if b else i)[..., 1], (j if c else i)[..., 2]]
        out = out + v * amp; amp *= .5; q = q * 2.03 + 17.3
    return out / (1 - .5 ** octs)

def sky(only=None):
    W, H = 2048, 1024; v, u = np.mgrid[0:H, 0:W]; th = (v + .5) / H * np.pi; ph = (u + .5) / W * 2 * np.pi
    # Matches Godot's panorama mapping: the image centre looks along -Z... sun is placed by angle below.
    d = np.stack([np.sin(th) * -np.sin(ph), np.cos(th), np.sin(th) * np.cos(ph)], -1).astype(np.float32)
    up = d[..., 1]; e = np.maximum(up, 0)
    def sun(az, el): az, el = np.radians([az, el]); return np.array([np.cos(el) * np.sin(az), np.sin(el), -np.cos(el) * np.cos(az)])
    def clouds(seed, cover, s, lit, dark, freq=1.7, soft=.22):
        # Project on a dome so clouds flatten toward the horizon.
        q = np.stack([d[..., 0] / (e + .16), np.full_like(up, seed), d[..., 2] / (e + .16)], -1)
        n = fbm3(q, seed, 6, freq); sh = fbm3(q + s * .16, seed, 5, freq)
        a = ss(cover, cover + soft, n) * ss(0, .10, up); light = np.clip(.55 + (n - sh) * 4.5, 0, 1)
        g = np.clip(d @ s, 0, 1); edge = (1 - a) * a * 4
        c = mix(col(dark), col(lit), light[..., None]) * (1 + (g ** 5 * .9 + g ** 40 * edge * 2)[..., None]); return a[..., None], c
    def base(zen, hor, s, glow, gp):
        g = np.clip(d @ s, 0, 1); c = mix(col(hor), col(zen), (1 - np.exp(-e * 4.2))[..., None])
        return c + col(glow) * ((g ** gp * .55 + g ** (gp * 12) * .8) * (1 - .55 * e))[..., None]
    for name, s, zen, hor, glow, gp, layers in [
        ("day", sun(35, 42), [.17, .29, .47], [.66, .72, .76], [.5, .45, .35], 9, [(71, .50, [.93, .93, .92], [.55, .60, .66], 1.7, .32), (72, .56, [.95, .96, .97], [.66, .73, .82], 4, .35)]),
        ("sunset", sun(35, 9), [.12, .17, .33], [.93, .56, .30], [1.0, .55, .18], 5, [(74, .43, [1.0, .55, .32], [.27, .19, .26], 1.5, .22), (75, .50, [1.0, .72, .42], [.50, .30, .33], 4.2, .3)]),
        ("rain", sun(35, 40), [.27, .30, .34], [.50, .54, .57], [.1, .1, .1], 3, [(77, .30, [.55, .58, .61], [.22, .24, .28], 1.3, .4)])]:
        if only and name != only: continue
        c = base(zen, hor, s, glow, gp)
        for a in layers:
            al, cc = clouds(*a[:2], s, *a[2:]); c = mix(c, cc, al * .92)
        if name != "rain": c = c + col([1.6, 1.3, .9]) * ss(.9994, .9998, d @ s)[..., None]
        c = mix(c, col(hor) * .8, ss(0, -.05, up)[..., None]); save("sky_" + name, c)
    if only and only != "night": return
    r = np.random.default_rng(8); c = mix(col([.055, .06, .085]), col([.008, .012, .03]), (1 - np.exp(-e * 4))[..., None])
    st = r.random((H, W)) > .9992; c = c + (st * r.random((H, W)) * ss(.02, .3, up))[..., None] * .9
    al, cc = clouds(79, .52, sun(35, 42), [.06, .07, .10], [.018, .022, .036], 1.6, .3); c = mix(c, cc, al * .85)
    m = d @ sun(35, 42); c = c + col([.9, .92, .85]) * ss(.99965, .9998, m)[..., None] + col([.10, .11, .13]) * (np.clip(m, 0, 1) ** 90)[..., None]
    save("sky_night", c)

if __name__ == "__main__":
    for g in sys.argv[2:]:
        f, _, a = g.partition(":"); globals()[f](*([a] if a else []))  # e.g. sky:sunset
