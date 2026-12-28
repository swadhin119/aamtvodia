"""Bakes scanned CC0 material photos, skies and plants into the game's texture set.
python build_photo_textures.py <photo dir> <hdr dir> <card dir> <assets/tex> <group>...   groups: ground sky plants"""
import sys, glob, numpy as np; sys.path.insert(0, __file__.rsplit("/", 1)[0])
import build_textures as bt
from build_textures import noise, ss, mix, col
from PIL import Image
from scipy.ndimage import gaussian_filter
PH, HD, CD, OUT = sys.argv[1:5]; from pathlib import Path; bt.OUT = Path(OUT)
def img(n, m="Diffuse", size=1024, grey=False):
    a = Image.open(glob.glob(f"{PH}/{n}/{m}.*")[0]).convert("L" if grey else "RGB").resize((size, size), Image.LANCZOS); return np.asarray(a) / 255.
def tone(a, target, sat=1., flat=0.):
    """Sets the mean colour; `flat` removes that share of the slow light-to-dark drift, which makes tiling show."""
    g = a.mean(-1, keepdims=True); a = g + (a - g) * sat
    if flat: low = gaussian_filter(a.mean(-1), 90, mode="wrap")[..., None]; a = a * (1 + flat * (low.mean() / low - 1))
    return a * (np.array(target) / a.mean((0, 1)))
def nrm(n, s=1024): return img(n, "nor_gl", s)

def ground():
    n = 1024; m = ss(.66, .76, noise(n, 1.9, 5))[..., None] * .8   # Where the cracked scan shows through the sound one.
    a = tone(img("asphalt_04"), [.300, .298, .292], .5, .8); b = tone(img("asphalt_02"), [.275, .275, .270], .4, .6); r = mix(img("asphalt_04", "Rough", n, True), img("asphalt_02", "Rough", n, True), m[..., 0])
    bt.save("asphalt", np.dstack([mix(a, b, m), np.clip(r * .5 + .42, 0, 1)])); bt.save("asphalt_n", mix(nrm("asphalt_04"), nrm("asphalt_02"), m))
    bt.save("paving", tone(img("concrete_pavement"), [.47, .45, .42], .7, .7)); bt.save("paving_n", nrm("concrete_pavement"))
    bt.save("grass", mix(tone(img("rocky_terrain_02"), [.25, .28, .12], .75, .8), tone(img("leafy_grass"), [.31, .33, .19], .9, .8), ss(.40, .60, noise(n, 1.7, 21))[..., None])); bt.save("grass_n", nrm("leafy_grass"))
    bt.save("verge", tone(img("grass_path_2"), [.44, .40, .31], .9, .7)); bt.save("dirt", tone(img("brown_mud_dry"), [.43, .34, .25], .85, .7)); bt.save("dirt_n", nrm("brown_mud_dry"))
    bt.save("rock", tone(img("rock_face_03"), [.36, .34, .31], .45, .6)); bt.save("rock_n", nrm("rock_face_03"))
    bt.save("bark", tone(img("bark_brown_02", size=512), [.27, .23, .18], .55, .6)); bt.save("tiles", tone(img("clay_roof_tiles_02", size=512), [.46, .25, .17], .75, .5)); bt.save("sandstone", tone(img("red_sandstone_wall", size=512), [.52, .36, .27], .8, .5))
    bt.save("concrete", tone(img("concrete_wall_001", size=512), [.50, .49, .46], .7, .5))

def sky():
    from read_hdr import read
    r = np.random.default_rng(1)
    for name, f, mean, sat in (("day", "kloofendal_48d_partly_cloudy_puresky", .34, .82), ("sunset", "kloppenheim_06_puresky", .36, 1.05), ("rain", "kloofendal_overcast_puresky", .36, .6)):
        a = read(f"{HD}/{f}.hdr"); up = a[:500]; g = np.median(up.mean(-1)); a = a * (mean / g); l = a.mean(-1, keepdims=True); a = l + (a - l) * sat
        a = np.clip(a, 0, 4) / 4   # The sky shader multiplies by four again, so the sun and bright cloud edges stay brighter than white.
        s = np.where(a <= .0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - .055); bt.save("sky_" + name, s + (r.random(s.shape) - .5) / 255)

def plants():
    # Leaf cluster: two crown details overlaid, cut to a ragged round outline.
    n = 1024; y, x = np.mgrid[0:n, 0:n] / (n - 1) * 2 - 1; out = np.zeros((n, n, 4))
    for i, (f, k) in enumerate((("leafb", 1), ("leafa", 0), ("leafb", 3))):
        a = np.asarray(Image.open(f"{CD}/{f}.png").convert("RGBA").rotate(90 * k)) / 255.; out[..., :3] = out[..., :3] * (1 - a[..., 3:]) + a[..., :3] * a[..., 3:]; out[..., 3] = np.maximum(out[..., 3], a[..., 3])
    rad = np.hypot(x, y) + (noise(n, 1.4, 4, 3) - .5) * 1.1 + (noise(n, .4, 5, 12) - .5) * .5; al = out[..., 3] * (rad < .84); finish(out[..., :3], al, "leaf_broad", [.30, .34, .14], 512)
    a = np.asarray(Image.open(f"{CD}/grass.png").convert("RGBA")) / 255.; finish(a[..., :3], a[..., 3], "leaf_grass", [.36, .36, .19], 256)
def finish(rgb, al, name, target, size):
    m = al > .5; rgb = rgb * (np.array(target) / rgb[m].mean(0)) ; rgb = np.clip(rgb, 0, 1); w = al[..., None].copy(); acc = rgb * w
    for s in (3, 9, 30, 90): bl = gaussian_filter(rgb * al[..., None], (s, s, 0)); bw = gaussian_filter(al, s)[..., None]; e = w < .05; acc = np.where(e, bl, acc); w = np.where(e, bw, w)
    c = np.where(w > 1e-4, acc / np.maximum(w, 1e-4), np.array(target)); f = lambda v: np.asarray(Image.fromarray((np.clip(v, 0, 1) * 255).astype(np.uint8)).resize((size, size), Image.LANCZOS)) / 255.
    bt.save(name, np.dstack([f(c), f(np.clip(al * 1.25, 0, 1))]))
for g in sys.argv[5:]: globals()[g]()
