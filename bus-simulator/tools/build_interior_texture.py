"""Fine structure of the bus interior, four grey maps in one tiling texture: python build_interior_texture.py <dir with Poly Haven photos> <tex dir>
R woven wool, G leather grain, B speckled vinyl floor, A flowered jacquard. 0.5 is neutral."""
import sys, numpy as np; from PIL import Image; from scipy import ndimage as nd
D, OUT = sys.argv[1:3]; N = 1024; g = lambda n: np.asarray(Image.open(f"{D}/{n}.jpg").convert("RGB").resize((N, N), Image.LANCZOS)).astype(np.float32) / 255
def flat(a, s, amp): a = a - nd.gaussian_filter(a, s, mode="wrap"); return np.clip(.5 + a / max(a.std(), 1e-6) * amp, 0, 1)
wool = flat(g("poly_wool_herringbone_diffuse").mean(2), 24, .13); n = g("leather_white_nor_gl"); hide = flat(-(n[..., 0] + n[..., 1]), 30, .12) * .6 + flat(nd.gaussian_filter(g("fabric_leather_02_diffuse").mean(2), .8, mode="wrap"), 18, .10) * .4; jac = flat(g("floral_jacquard_diffuse").mean(2), 60, .16)
r = np.random.default_rng(4); f = np.full((N, N), .5, np.float32)
for s, a, d in ((1.0, .26, .012), (1.8, .22, .003), (1.3, -.24, .010)): m = nd.gaussian_filter((r.random((N, N)) < d).astype(np.float32), s, mode="wrap"); f += a * np.clip(m / (m.max() * .35), 0, 1)
f += .03 * (nd.gaussian_filter(r.random((N, N)), 1, mode="wrap") - .5)
Image.fromarray(np.round(np.dstack([wool, hide, np.clip(f, 0, 1), jac]) * 255).astype(np.uint8)).save(OUT + "/interior.png")
