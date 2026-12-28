"""Road, wall and dashboard textures from CC0 scans. python build_surface_textures.py <photo dir> <assets/tex> <font.ttf>"""
import sys, glob, math, numpy as np; sys.path.insert(0, __file__.rsplit("/", 1)[0])
import build_textures as bt
from build_textures import noise, worley, ss, mix, normal
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scipy.ndimage import gaussian_filter
PH, OUT, FONT = sys.argv[1:4]; bt.OUT = Path(OUT)
def img(n, m="Diffuse", size=1024, grey=False):
    return np.asarray(Image.open(glob.glob(f"{PH}/{n}/{m}.*")[0]).convert("L" if grey else "RGB").resize((size, size), Image.LANCZOS)) / 255.
def flat(a, s=60):  # Grey detail around .5, without the slow drift that would show the tiling
    g = a if a.ndim == 2 else a.mean(-1); g = g - gaussian_filter(g, s, mode="wrap"); return np.clip(.5 + g / (g.std() * 6), 0, 1)
def tone(a, target, sat=1., level=0.):
    g = a.mean(-1, keepdims=True); a = g + (a - g) * sat; low = gaussian_filter(a.mean(-1), 90, mode="wrap")[..., None]; a = a * (1 + level * (low.mean() / low - 1)); return a * (np.array(target) / a.mean((0, 1)))
n = 1024
# Asphalt close up. R: stones of a fresh mix, G: crack network, B: stains, A: worn, polished stone.
d1, d2 = worley(n, 60, 4, 150); e1, e2 = worley(n, 300, 6, 50); f = d2 - d1
crack = (1 - ss(.6, 2.6, f)) * ss(.50, .62, noise(n, 1.8, 5)) + (1 - ss(.5, 1.8, e2 - e1)) * ss(.62, .70, noise(n, 1.9, 7)) * .8
stain = ss(.50, .74, noise(n, 1.7, 15, 2)) * .7 + ss(.62, .72, noise(n, 1.2, 16, 5)) * .3
bt.save("road_fine", np.dstack([flat(img("tarred_gravel")), np.clip(crack, 0, 1), stain, flat(img("asphalt_01"))]))
nm = img("tarred_gravel", "nor_gl"); k = normal(-gaussian_filter(np.clip(crack, 0, 1), .8) * 2.6, 1.); q = (nm - .5) + (k - .5); q[..., 2] = .5; bt.save("road_fine_n", np.clip(q + .5, 0, 1))
m = ss(.42, .60, noise(n, 1.6, 21))[..., None]
bt.save("gravel", mix(tone(img("gravel_floor_02"), [.40, .37, .32], .6, .7), tone(img("gravel_ground_01"), [.41, .35, .26], .8, .8), m)); bt.save("gravel_n", mix(img("gravel_floor_02", "nor_gl"), img("gravel_ground_01", "nor_gl"), m))
# Walls. R: rain streaks and algae, G: blotches of damp, B: plaster fallen off, A: grain of the plaster.
mo = img("worn_mossy_plasterwall").mean(-1); mo = ss(.10, .75, 1 - mo / np.percentile(mo, 97)); di = img("dirty_concrete").mean(-1); di = ss(.08, .6, 1 - di / np.percentile(di, 90))
da = img("damaged_plaster"); red = da[..., 0] - da[..., 2]; pe = ss(.17, .27, gaussian_filter(red, 2)); bt.save("wall_wear", np.dstack([mo, di, pe, flat(img("white_plaster_rough_01"), 30) * .5 + flat(img("concrete_wall_007"), 30) * .5]))
bt.save("wall_n", img("concrete_wall_007", "nor_gl") * .5 + img("white_plaster_rough_01", "nor_gl") * .5)
bt.save("brick", tone(img("damaged_plaster", size=512), [.40, .29, .24], .9, .4))
bt.save("tiles", tone(img("clay_roof_tiles_03"), [.47, .235, .155], .85, .4)); bt.save("tiles_n", img("clay_roof_tiles_03", "nor_gl"))
bt.save("planks", tone(img("weathered_brown_planks", size=512), [.30, .20, .14], .9, .3))

# A teak door with raised panels: grain from the scan, relief drawn and shaded.
W, H = 512, 1024; g = np.asarray(Image.fromarray((np.clip(tone(img("rough_pine_door")[60:470, 30:470].copy(), [.33, .17, .085], .85), 0, 1) * 255).astype(np.uint8)).resize((W, H), Image.LANCZOS)) / 255.
hm = Image.new("L", (W, H), 150); d = ImageDraw.Draw(hm)
for x0 in (36, 268):
    for y0, y1 in ((40, 330), (370, 660), (700, 984)): d.rectangle([x0, y0, x0 + 208, y1], fill=70); d.rectangle([x0 + 24, y0 + 24, x0 + 184, y1 - 24], fill=165)
d.rectangle([252, 0, 259, H], fill=20); h = np.asarray(hm.filter(ImageFilter.GaussianBlur(3))) / 255.; gy, gx = np.gradient(h); sh = 1 + (-gx * 5 - gy * 7); ao = .72 + .28 * ss(.0, .5, h)
o = Image.fromarray((np.clip(g * np.clip(sh, .45, 1.6)[..., None] * ao[..., None], 0, 1) * 255).astype(np.uint8)); d = ImageDraw.Draw(o)
for x in (236, 275): d.rounded_rectangle([x - 6, 470, x + 6, 560], 6, fill=(150, 118, 58)); d.line([x - 2, 474, x - 2, 556], fill=(226, 196, 130), width=2)
d.rectangle([222, 400, 290, 412], fill=(96, 92, 86)); o.save(f"{OUT}/door.png")

# --- Marks on the road: 4 x 4 cells, up in the picture is along the lane.
C = 256; A = np.zeros((4 * C, 4 * C, 4)); Hh = np.zeros((4 * C, 4 * C)); r = np.random.default_rng(3); y, x = np.mgrid[0:C, 0:C]; u, v = (x + .5) / C * 2 - 1, (y + .5) / C * 2 - 1
fine = flat(img("tarred_gravel", size=C * 2))[:C, :C]; old = flat(img("asphalt_pit_lane", size=C * 2))[:C, :C]
def cell(i, rgb, a, h=None): cy, cx = i // 4 * C, i % 4 * C; A[cy:cy + C, cx:cx + C, :3] = np.asarray(rgb) * np.ones((C, C, 3)); A[cy:cy + C, cx:cx + C, 3] = np.clip(a, 0, 1); Hh[cy:cy + C, cx:cx + C] = 0 if h is None else h
def nz(s, b=1.3, lo=1): return noise(C, b, s, lo) - .5
def rectd(w, hh, wob, s): return np.maximum(np.abs(u) - w + nz(s, 1.4, 3) * wob, np.abs(v) - hh + nz(s + 50, 1.4, 3) * wob)
for i, (tone_, wob, s) in enumerate(((.085, .05, 11), (.115, .16, 12))):   # Repairs, sealed round the edge with bitumen
    q = rectd(.88, .92, wob, s); a = 1 - ss(-.02, .02, q); seal = np.exp(-((q + .035) / .035) ** 2) * ss(.35, .5, nz(s + 9, 1., 4) + .5); c = tone_ * (1 + (fine - .5) * 1.3)[..., None] * np.array([1.02, 1., .98]); c = c * (1 - .72 * seal[..., None]); cell(i, c, a * (.94 - .2 * ss(.55, .75, nz(s + 5) + .5)), a * .5 + fine * .25 * a + seal * .3)
q = np.hypot(u * .95, v * .95) + nz(21, 1.4, 2) * .9; w1, w2 = worley(C, 110, 9, 24); cr = 1 - ss(.6, 2.8, w2 - w1); a = 1 - ss(.55, .92, q); cell(2, .045 * np.ones(3), cr * a * .92 + a * .22, -cr * a * 1.4)   # Crocodile cracking
def seam(i, axis, s, wide):   # A crack filled with bitumen
    p, w = (u, v) if axis else (v, u); mid = gaussian_filter(nz(s, 1.9, 1)[5], 7, mode='wrap') * 1.3 + gaussian_filter(nz(s + 1, 1.2, 4)[7], 2, mode='wrap') * .22; mid = mid[None, :] if axis else mid[:, None]; mid = np.broadcast_to(mid - mid.mean(), (C, C)); w0 = wide * (.75 + nz(s + 2, 1., 3) * 1.4); d_ = np.abs(w - mid); a = (1 - ss(w0 * .8, w0, d_)) * (1 - ss(.86, .99, np.abs(p))); core = 1 - ss(.012, .03, d_)
    cell(i, (.030 + .02 * fine)[..., None] * np.ones(3) * (1 - .5 * core[..., None]), a * .95, a * .45)
seam(3, 1, 31, .10); seam(4, 0, 41, .085)
q = np.hypot(u, v) + nz(51, 1.3, 2) * .8; cell(5, np.array([.028, .026, .026]), (1 - ss(.15, .8, q)) * .75 * (.7 + .6 * (nz(52) + .5)))   # Oil
R_ = np.hypot(u, v); th = np.arctan2(v, u); grid = ((np.abs((u * 9) % 1 - .5) < .3) & (np.abs((v * 9) % 1 - .5) < .3)); rim = np.exp(-((R_ - .84) / .03) ** 2)   # Manhole cover in its collar
hh = np.where(R_ < .78, .35 + .5 * grid, 0) - rim * .7 + (R_ > .86) * .2; c = np.where((R_ < .86)[..., None], np.array([.15, .13, .115]) * (.8 + .5 * grid)[..., None], .20 * np.ones(3)) * (1 + (fine - .5) * .5)[..., None] * (1 - .7 * rim)[..., None]; cell(6, c, 1 - ss(.95, .985, R_), hh)
sl = np.abs(((v * 7) % 1) - .5) < .27; in_ = (np.abs(u) < .74) & (np.abs(v) < .86); fr = (np.abs(u) < .94) & (np.abs(v) < .95); c = np.where((in_ & sl)[..., None], .008, np.array([.17, .165, .155]) * (1 + (fine - .5) * .6)[..., None]); cell(7, c, fr * 1., np.where(in_ & sl, -1., .3))   # Grate
paint = ss(.30, .50, noise(C, .8, 61, 3) * .55 + noise(C, 1.7, 62) * .55)
def drawn(i, f):
    im = Image.new("L", (C * 2, C * 2), 0); f(ImageDraw.Draw(im)); cell(i, .80 * np.array([1, 1, .97]) * (.9 + .2 * fine)[..., None], np.asarray(im.resize((C, C), Image.LANCZOS)) / 255. * (.25 + .75 * paint))
shaft = lambda d, x=256, top=200: d.rectangle([x - 34, top, x + 34, 490], fill=255); up = lambda d, x=256: d.polygon([(x, 12), (x - 120, 210), (x + 120, 210)], fill=255)
def bend(d, sg):  # Side arrow
    d.rectangle([222, 250, 290, 490], fill=255); d.rectangle(sorted([256 + sg * -34, 256 + sg * 120])[:1] + [190] + sorted([256 + sg * -34, 256 + sg * 120])[1:] + [262], fill=255); d.polygon([(256 + sg * 236, 226), (256 + sg * 116, 120), (256 + sg * 116, 332)], fill=255)
drawn(8, lambda d: (shaft(d), up(d))); drawn(9, lambda d: bend(d, 1)); drawn(11, lambda d: (shaft(d), up(d)))
def both(d): d.rectangle([286, 200, 346, 490], fill=255); d.polygon([(316, 12), (216, 210), (416, 210)], fill=255); d.rectangle([130, 300, 300, 366], fill=255); d.polygon([(20, 333), (132, 240), (132, 426)], fill=255)
drawn(10, both)
q = (u * .5 + .5); a = ss(.25, .95, q + nz(71, 1.4, 2) * 1.0) * (1 - ss(.75, .98, np.abs(v) + nz(72, 1.3, 3) * .4)); gr = np.asarray(Image.fromarray((np.clip(tone(img("gravel_ground_01"), [.30, .245, .175], .8, .7), 0, 1) * 255).astype(np.uint8)).resize((C, C))) / 255.; cell(12, gr, a * .9, a * .3)   # Sand blown in from the right
sk = np.exp(-((np.abs(u) - .72 + nz(81, 1.9)[:, :1] * .08) / .10) ** 2) * (1 - ss(.55, 1., np.abs(v) + nz(82, 1.5, 2) * .5)); cell(13, .018 * np.ones(3), sk * .62 * (.6 + .8 * old))   # Skid marks
q = rectd(.9, .9, .4, 91); a = 1 - ss(-.03, .03, q); cell(14, (.14 * (1 + (old - .5) * 1.2))[..., None] * np.array([1.04, 1., .95]), a * .85, a * .35 + fine * .2 * a)
def words(d):
    for t, y0 in (("BUS", 12), ("STOP", 262)):
        im = Image.new("L", (1200, 400), 0); ImageDraw.Draw(im).text((10, 0), t, font=ImageFont.truetype(FONT, 330), fill=255); b = im.crop(im.getbbox()).resize((480, 226), Image.LANCZOS); d._image.paste(b, (16, y0))
drawn(15, words)
bt.save("road_decals", np.dstack([np.where(A[..., :3] <= .0031308, A[..., :3] * 12.92, 1.055 * np.maximum(A[..., :3], 1e-6) ** (1 / 2.4) - .055), A[..., 3]])); bt.save("road_decals_n", normal(gaussian_filter(Hh, .7), 1.6))

# Dashboard tell-tales: battery, oil, parking brake, door, engine.
im = Image.new("RGBA", (5 * 128, 128), (0, 0, 0, 0)); d = ImageDraw.Draw(im); f1 = ImageFont.truetype(FONT, 72); w = 9; RED, AMB = (255, 42, 26, 255), (255, 160, 16, 255)
d.rectangle([18, 44, 110, 100], outline=RED, width=w); d.rectangle([30, 30, 48, 44], fill=RED); d.rectangle([80, 30, 98, 44], fill=RED); d.line([32, 72, 52, 72], fill=RED, width=7); d.line([76, 72, 96, 72], fill=RED, width=7); d.line([86, 62, 86, 82], fill=RED, width=7)
o_ = 128; d.polygon([(o_ + 22, 62), (o_ + 78, 62), (o_ + 112, 48), (o_ + 84, 96), (o_ + 30, 96)], outline=RED, width=w); d.line([o_ + 40, 48, o_ + 64, 48], fill=RED, width=w); d.ellipse([o_ + 104, 76, o_ + 116, 94], fill=RED)
o_ = 256; d.ellipse([o_ + 28, 28, o_ + 100, 100], outline=RED, width=w); d.text((o_ + 64, 64), "P", font=f1, fill=RED, anchor="mm"); d.arc([o_ + 10, 14, o_ + 118, 114], 130, 230, fill=RED, width=w); d.arc([o_ + 10, 14, o_ + 118, 114], -50, 50, fill=RED, width=w)
o_ = 384; d.rounded_rectangle([o_ + 26, 16, o_ + 102, 112], 8, outline=RED, width=w); d.line([o_ + 64, 16, o_ + 64, 112], fill=RED, width=w); d.rectangle([o_ + 38, 30, o_ + 53, 62], fill=RED); d.rectangle([o_ + 75, 30, o_ + 90, 62], fill=RED)
o_ = 512; d.rounded_rectangle([o_ + 28, 46, o_ + 92, 96], 6, outline=AMB, width=w); d.rectangle([o_ + 44, 30, o_ + 76, 44], fill=AMB); d.rectangle([o_ + 92, 58, o_ + 112, 84], fill=AMB); d.rectangle([o_ + 12, 60, o_ + 26, 82], fill=AMB); im.save(f"{OUT}/telltales.png")
