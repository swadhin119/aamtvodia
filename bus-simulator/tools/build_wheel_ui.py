"""Steering wheel picture for the screen, shaded from its own heights: python build_wheel_ui.py <tex dir>"""
import sys, numpy as np; from PIL import Image; from scipy import ndimage as nd
OUT = sys.argv[1]; N = 1024; y, x = np.mgrid[0:N, 0:N].astype(np.float32); x = (x + .5) / N * 2 - 1; y = (y + .5) / N * 2 - 1; r = np.hypot(x, y); px = 2 / N
grain = np.asarray(Image.open(OUT + "/interior.png").resize((N, N)))[..., 1] / 255. - .5; cover = lambda d: np.clip(.5 - d / px, 0, 1)
rgb = np.zeros((N, N, 3), np.float32); al = np.zeros((N, N), np.float32)
def layer(d, h, col, spec, shine, bump=0.):
    """d: signed distance (inside < 0), h: height field, lit from the upper left."""
    global rgb, al; q = h + grain * bump; gy, gx = np.gradient(q, px); n = np.dstack([-gx, -gy, np.ones_like(h)]); n /= np.linalg.norm(n, axis=2, keepdims=True); L = np.array([-.42, -.62, .66]); H = L + [0, 0, 1]; H = H / np.linalg.norm(H)
    c = np.asarray(col, np.float32) * (.30 + .95 * np.clip(n @ L, 0, 1))[..., None] + (spec * np.clip(n @ H, 0, 1) ** shine)[..., None]; a = cover(d); rgb = rgb * (1 - a[..., None]) + c * a[..., None]; al = al + a * (1 - al)
def box(px_, py_, w, h_, rad): qx, qy = np.abs(px_) - w + rad, np.abs(py_) - h_ + rad; return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - rad
# Spokes, then the rim, then the horn pad.
for a in (-8, 188, 62, 118):
    t = np.radians(a); u = x * np.cos(t) + y * np.sin(t); v = -x * np.sin(t) + y * np.cos(t); w = .085 - .03 * np.clip(u, 0, 1); d = np.maximum(np.abs(v) - w, np.maximum(-u, u - .86)); h = .03 * np.sqrt(np.clip(1 - (v / w) ** 2, 0, 1)); layer(d, h, (.20, .205, .215), .35, 22, .002); layer(np.maximum(np.abs(np.abs(v) - w * .62) - .006, np.maximum(.42 - u, u - .74)), h, (.62, .63, .65), .3, 30)
R, T = .885, .095; e = np.abs(r - R); ang = np.degrees(np.arctan2(y, x)); layer(e - T, np.sqrt(np.clip(T * T - (r - R) ** 2, 0, None)) * .9, (.085, .086, .092), .30, 16, .010)
for c in (-45, -135, 45, 135):   # Seams of the leather cover
    k = (ang - c + 180) % 360 - 180; layer(np.maximum(np.abs(np.radians(k) * r) - .0045, e - T * .98), np.zeros_like(r), (.03, .03, .032), 0, 1)
k = (ang * 1.0) % 2.4; layer(np.maximum(np.maximum(np.abs(k - 1.2) - .62, 0) * .02 + np.abs(r - R + T * .74) - .0055, 0) - .0005, np.zeros_like(r), (.42, .42, .43), 0, 1)
k = (ang + 90 + 180) % 360 - 180; layer(np.maximum(np.abs(np.radians(k) * r) - .022, e - T), np.sqrt(np.clip(T * T - (r - R) ** 2, 0, None)) * .9, (.86, .62, .10), .25, 14)
d = box(x, y - .02, .34, .25, .13); layer(d, np.clip(-d, 0, .06) * .9, (.13, .134, .142), .28, 18, .006); d2 = box(x, y - .02, .29, .20, .10); layer(np.abs(d2) - .004, np.zeros_like(r), (.05, .05, .055), 0, 1)
layer(np.hypot(x, y - .02) - .085, np.sqrt(np.clip(.085 ** 2 - x ** 2 - (y - .02) ** 2, 0, None)) * .25, (.55, .56, .58), .5, 30); layer(np.minimum(np.abs(box(x, y - .02, .045, .028, .010)) - .006, np.minimum(np.hypot(x + .024, y - .058) - .011, np.hypot(x - .024, y - .058) - .011)), np.zeros_like(r), (.07, .08, .1), 0, 1)
sh = nd.gaussian_filter(np.roll(al, 10, 0), 9) * .45; A = al + sh * (1 - al); C = rgb * al[..., None] / np.maximum(A, 1e-4)[..., None]
im = Image.fromarray(np.round(np.clip(np.dstack([np.clip(C, 0, 1) ** (1 / 1.6), A]), 0, 1) * 255).astype(np.uint8), "RGBA"); im.resize((512, 512), Image.LANCZOS).save(OUT + "/wheel_ui.png")
