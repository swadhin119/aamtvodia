"""Atlas of the people: python build_people_textures.py <ara3d assets dir> <dir with person_*.npz> <tex dir> <people.bin>
Colour in RGB. Alpha: 0 = cut out, 0.6 = own colour, 1.0 = cloth that takes the dye of the instance."""
import sys, json, numpy as np; from PIL import Image, ImageDraw, ImageFilter; from scipy import ndimage as nd
from concurrent.futures import ThreadPoolExecutor
SRC, IN, OUT = sys.argv[1:4]; T = 1024; TEX = SRC + "/textures/"; load = lambda n, m="RGB": np.asarray(Image.open(TEX + n).convert(m)).astype(np.float32) / 255
KEEP = {"suit"}   # clothes that keep the colours of their photograph
LOGO = {"outfit_male_casualsuit04.jpg": (.555, .165, .068), "outfit_male_casualsuit02.jpg": (.555, .165, .068), "outfit_female_casualsuit01.jpg": (.79, .235, .082)}
def rs(a, w, h): c = [np.asarray(Image.fromarray(a[..., k]).resize((w, h), Image.BOX if w < a.shape[1] else Image.BICUBIC)) for k in range(a.shape[2])]; return np.stack(c, 2)
def noise(h, w, s, seed): return nd.zoom(np.random.default_rng(seed).random((h // s + 3, w // s + 3)), s, order=1)[:h, :w]

def cloth(kind, w, h, seed):
    """Printed cotton or silk in grey, the amount of dye, and the metal thread's own colour. The hem is at the bottom."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); g = .77 + .05 * (((x + y) % 2) - .5) + .05 * (noise(h, w, 24, seed) - .5) + .04 * (noise(h, w, 5, seed + 1) - .5); dye = np.ones((h, w)); col = np.zeros((h, w, 3)); gold = np.array([.62, .46, .17])
    def thread(m, c=gold): col[m] = c * (.75 + .5 * noise(h, w, 3, seed + 2)[m][:, None]); dye[m] = 0
    if kind.startswith("saree"):
        if "sash" in kind: e = np.minimum(y, h - 1 - y); a = x
        else: e = h - 1 - y; a = x; g += .10 * np.sin(2 * np.pi * x / w * 26) * np.linspace(.2, 1, h)[:, None]
        thread((e < 9) & (e > 2)); p = 16; thread((e >= 12) & (e < 26) & (np.abs((a % p) - p / 2) + np.abs(e - 19) < 6)); thread((e >= 28) & (e < 31))
        q = 32; bx = (a + (np.floor(e / q) % 2) * q / 2) % q - q / 2; by = e % q - q / 2; thread((e > 40) & (bx ** 2 / 9 + by ** 2 / 20 < 1))
    elif kind.startswith("salwar"):
        e = h - 1 - y if "cloth" in kind else np.minimum(y, h - 1 - y); q = 20; bx = (x + (np.floor(e / q) % 2) * q / 2) % q - q / 2; by = e % q - q / 2; m = (bx ** 2 + by ** 2 < 9) & (e > 22); g[m] = 1.0; g[(np.abs(bx) < 1) & (np.abs(by) < 6) & (e > 22)] = .55
        thread((e < 16) & (e > 11), np.array([.75, .70, .60])); g[e < 9] *= .7
    else: g += .05 * np.sin(2 * np.pi * x / w * 9)
    return g, dye, col

def tile(k):
    z = np.load(f"{IN}/person_{k}.npz"); m = json.loads(str(z["meta"])); rgb = np.zeros((T, T, 3), np.float32); a = np.full((T, T), .6, np.float32); age, dark = m["cast"]["skin"]; dark = dark + .16; g = "female" if m["name"] in ("saree", "salwar", "jeans") else "male"
    # Which cloth each texel belongs to, from the mesh itself.
    ch = Image.new("L", (T, T), 0); d = ImageDraw.Draw(ch); uv = z["near_uv"] * [4, 2] - [k % 4, k // 4]
    for t in z["near_i"]: c = int(z["near_b"][t[0], 3]); c and d.polygon([tuple(q) for q in uv[t] * T], fill=c, outline=c)
    ch = nd.grey_dilation(np.asarray(ch), size=5)
    s = load(f"skin_{age}_asian_{g}.jpg") ** 2.2 * (1 - dark) + load(f"skin_{'middleage' if age == 'middleage' else age}_african_{g}.jpg") ** 2.2 * dark; l_ = s.mean(2, keepdims=True); s = (l_ + (s - l_) * (.72 if age == 'old' else .92)) * np.array([1.0, .91, .82]) * .74; S = s.shape[0]
    if m["cast"].get("moustache"):
        im = Image.new("L", (S, S), 0); dd = ImageDraw.Draw(im); [dd.polygon([(u * S, (1 - v) * S) for u, v in p], fill=255) for p in m["lip"]]; w = np.asarray(im.filter(ImageFilter.GaussianBlur(5))).astype(np.float32) / 255; w = np.clip(w * 1.5 - .25, 0, 1) * (.65 + .6 * np.random.default_rng(3).random((S, S))) * m["cast"]["moustache"]; hc = np.array([.30, .29, .28]) if m["grey"] else np.array([.018, .014, .012]); s = s * (1 - np.clip(w, 0, 1)[..., None]) + hc * np.clip(w, 0, 1)[..., None]
    if m["bindi"]: y, x = np.mgrid[0:S, 0:S]; q = np.clip(7.5 - np.hypot(x - m["bindi"][0] * S, y - (1 - m["bindi"][1]) * S), 0, 1)[..., None]; s = s * (1 - q) + np.array([.35, .01, .02]) * q
    s = np.clip(s, 0, 1) ** (1 / 2.2)
    rgb[:640, 640:] = s[int(S * .55), int(S * .83)]
    for x0, y0, x1, y1, px, py, w, h in m["skin_jobs"]:
        W, H = max(2, round(w)), max(2, round(h)); c = s[max(0, int(y0 * S)):int(y1 * S) + 1, max(0, int(x0 * S)):int(x1 * S) + 1]; q = rs(c, W, H); X, Y = round(px), round(py); W, H = min(W, T - X), min(H, 640 - Y); rgb[Y:Y + H, X:X + W] = q[:H, :W]
    for src, (x, y, w, h), part in m["rects"]:
        sl = (slice(y, y + h), slice(x, x + w)); c = ch[sl]
        if src.endswith(("_cloth", "_sash")): gr, dye, col = cloth(src, w, h, k * 7); rgb[sl] = np.where(dye[..., None] > .5, gr[..., None], col); a[sl] = .6 + .4 * dye; continue
        if part in ("hair", "eyes", "brows"):
            q = load(src, "RGBA"); al = rs(q[..., 3:], w, h)[..., 0]; q = rs(q[..., :3] * np.clip(q[..., 3:], .02, 1), w, h) / np.clip(al, .02, 1)[..., None]
            if part != "eyes": l = q.mean(2); l = l / max(np.percentile(l[al > .5], 80), .05); l = .45 + .3 * l if m["grey"] else l; q = np.clip(l[..., None] * (np.array([.62, .60, .58]) if m["grey"] and part == "hair" else np.array([.115, .095, .085])), 0, 1)
            rgb[sl] = q; a[sl] = 1.0 if part == "eyes" else np.clip(al * 1.35, 0, 1) * .6; a[sl] = np.minimum(a[sl], .6); continue
        q = load(src)
        if src in LOGO:
            cx, cy, r = [v * q.shape[0] for v in LOGO[src]]; y_, x_ = np.mgrid[0:q.shape[0], 0:q.shape[1]]; hole = np.hypot(x_ - cx, y_ - cy) < r; q[hole] = (np.roll(q, int(r * 2.05), 1) if "female" in src else np.roll(q, -int(r * 2.05), 0))[hole]
        q = rs(q, w, h)
        if part in ("feet", "shoes") or m["name"] in KEEP: rgb[sl] = q * (.8 if part != "shoes" else .7); continue
        l = (q ** 2.2) @ np.array([.3, .5, .2]); mine = part == "top"; use = c == (1 if mine else 2); med = np.median(l[use]) if use.any() else .3; v = np.clip(.55 * (l / med) ** (.75 if mine else .6), 0, 1) ** (1 / 2.2); sel = use if (c > 0).any() else np.ones_like(use); rgb[sl] = np.where(sel[..., None], v[..., None], rgb[sl]); a[sl] = np.where(sel, 1.0, a[sl])
        if part == "top" and m["name"] == "salwar":
            y_, x_ = np.mgrid[0:h, 0:w]; bx = (x_ + (y_ // 20 % 2) * 10) % 20 - 10; by = y_ % 20 - 10; rgb[sl] *= np.where(bx ** 2 + by ** 2 < 9, 1.25, np.where((np.abs(bx) < 1) | (np.abs(by) < 1), .93, 1))[..., None]
        if part == "top": rgb[sl] = np.where((c == 0)[..., None], v[..., None], rgb[sl])
    return k, rgb, a

atlas = np.zeros((2 * T, 4 * T, 4), np.uint8)
with ThreadPoolExecutor(4) as ex:
    for k, rgb, a in ex.map(tile, [k for k in range(8) if __import__("os").path.exists(f"{IN}/person_{k}.npz")]): atlas[(k // 4) * T:(k // 4 + 1) * T, (k % 4) * T:(k % 4 + 1) * T] = np.round(np.dstack([np.clip(rgb, 0, 1), a]) * 255)
Image.fromarray(atlas).save(OUT + "/people.png")

# ---- One binary file for the game: header, then little-endian arrays of each figure.
import struct
order = [f"{l}_{a}" for l in ("near", "far") for a in ("v", "n", "uv", "b", "w", "i")]
with open(sys.argv[4], "wb") as f:
    z0 = np.load(f"{IN}/person_0.npz"); fr, bones = z0["pose"].shape[:2]; f.write(struct.pack("<4I", 0x31504250, 8, fr, bones))
    for k in range(8):
        z = np.load(f"{IN}/person_{k}.npz"); f.write(z["pose"].astype("<f2").tobytes())
        for l in ("near", "far"):
            n, t = len(z[l + "_v"]), len(z[l + "_i"]); w = np.concatenate([z[l + "_w"], np.zeros((n, 1), "u1")], 1); f.write(struct.pack("<2I", n, t)); [f.write(a.tobytes()) for a in (z[l + "_v"].astype("<f4"), z[l + "_n"].astype("<f4"), z[l + "_uv"].astype("<f4"), z[l + "_b"], w.astype("u1"), z[l + "_i"].astype("<i4"))]
