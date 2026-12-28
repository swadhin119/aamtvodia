"""Shapes shared by the vehicle mesh and texture builders. Metres; front is -z.
Each body is a stack of closed rings. A row gives, for one ring: heights at nose, flank and tail,
the z of nose and tail, half width, and corner radii. Between rows the surface is a smooth spline."""
import numpy as np
#        yf    ys    yr     zf     zr    hw    rf   rr
SEDAN = dict(slot=(0, 0), wr=.315, axles=(-1.33, 1.27), top=1.48, rows=[
    (.21, .22, .24, -2.06,  2.07, .800, .40, .34), (.27, .27, .31, -2.17,  2.17, .845, .42, .36), (.42, .45, .50, -2.225, 2.225, .872, .44, .36), (.60, .66, .74, -2.215, 2.225, .880, .46, .34),
    (.72, .80, .90, -2.15,  2.20, .876, .48, .32), (.79, .89, .985, -2.02, 2.14, .858, .50, .30), (.865, .925, 1.03, -1.62, 1.98, .820, .42, .28), (.93, .945, 1.06, -1.22, 1.72, .795, .34, .26), (.965, .955, 1.075, -.96, 1.50, .782, .28, .26),
    (1.02, .975, 1.09, -.86, 1.42, .772, .26, .26), (1.22, 1.20, 1.23, -.47, 1.12, .705, .24, .24), (1.375, 1.365, 1.375, -.13, .80, .640, .22, .22), (1.435, 1.425, 1.435, .03, .66, .590, .20, .20), (1.468, 1.462, 1.468, .16, .56, .46, .16, .16), (1.48, 1.48, 1.48, .32, .42, .16, .04, .04)],
    glass=((-1.0, .985), (-.02, 1.375), (.62, 1.385), (1.36, 1.10), (1.0, 1.02)), pillars=(.27, .98), belt=(.99, 1.03), ws=(9, 12), rw=(9, 11.6))
HATCH = dict(slot=(1, 0), wr=.30, axles=(-1.20, 1.19), top=1.53, rows=[
    (.21, .22, .25, -1.76,  1.78, .775, .40, .30), (.28, .28, .33, -1.86,  1.86, .815, .42, .32), (.45, .48, .52, -1.90, 1.895, .838, .44, .32), (.64, .70, .74, -1.885, 1.90, .845, .46, .32),
    (.78, .84, .90, -1.82,  1.885, .840, .46, .30), (.87, .93, .97, -1.69, 1.865, .822, .46, .30), (.95, .97, 1.00, -1.40, 1.85, .795, .38, .28), (1.00, .99, 1.02, -1.14, 1.835, .775, .30, .28), (1.03, 1.0, 1.035, -.98, 1.825, .765, .28, .28),
    (1.08, 1.02, 1.05, -.89, 1.815, .755, .26, .28), (1.28, 1.26, 1.28, -.55, 1.70, .705, .24, .26), (1.43, 1.42, 1.43, -.24, 1.56, .650, .22, .24), (1.49, 1.48, 1.485, -.08, 1.46, .600, .20, .22), (1.52, 1.515, 1.515, .08, 1.30, .47, .16, .16), (1.53, 1.53, 1.53, .4, .9, .16, .04, .04)],
    glass=((-1.02, 1.045), (-.14, 1.43), (1.30, 1.43), (1.60, 1.14), (1.45, 1.08)), pillars=(.20, 1.02), belt=(1.05, 1.08), ws=(9, 12), rw=(9.4, 11.4))
SUV = dict(slot=(0, 1), wr=.36, axles=(-1.36, 1.34), top=1.76, rows=[
    (.30, .30, .34, -2.02,  2.03, .820, .36, .30), (.38, .38, .42, -2.13,  2.12, .870, .38, .32), (.55, .60, .62, -2.18, 2.17, .895, .40, .32), (.76, .84, .86, -2.18, 2.18, .905, .42, .30),
    (.93, 1.0, 1.02, -2.14, 2.17, .900, .42, .28), (1.03, 1.08, 1.09, -2.03, 2.15, .885, .42, .28), (1.09, 1.11, 1.12, -1.68, 2.13, .855, .34, .26), (1.13, 1.125, 1.14, -1.36, 2.12, .835, .28, .26), (1.155, 1.135, 1.15, -1.14, 2.11, .825, .26, .26),
    (1.21, 1.155, 1.17, -1.05, 2.10, .818, .24, .26), (1.44, 1.42, 1.42, -.72, 2.02, .765, .22, .24), (1.62, 1.61, 1.61, -.45, 1.93, .715, .20, .22), (1.69, 1.68, 1.68, -.30, 1.86, .665, .18, .20), (1.735, 1.73, 1.73, -.12, 1.70, .52, .14, .16), (1.76, 1.76, 1.76, .3, 1.2, .16, .04, .04)],
    glass=((-1.12, 1.18), (-.36, 1.62), (1.72, 1.61), (1.98, 1.24), (1.90, 1.20)), pillars=(.02, .95), belt=(1.18, 1.20), ws=(9, 12), rw=(9.6, 11.4))
CARS = dict(car_sedan=SEDAN, car_hatch=HATCH, car_suv=SUV)
PX = 205.; SLOT = 1024          # Texture pixels per metre, and the atlas cell of one car

def rows_at(spec, t):
    """Catmull-Rom through the rows; t runs from 0 to len(rows)-1."""
    R = np.array(spec["rows"]); n = len(R); i = min(int(t), n - 2); f = t - i; P = [R[max(0, min(n - 1, i + k))] for k in (-1, 0, 1, 2)]
    m1, m2 = (P[2] - P[0]) / 2, (P[3] - P[1]) / 2
    for m, d in ((m1, P[1] - P[0]), (m1, P[2] - P[1]), (m2, P[2] - P[1]), (m2, P[3] - P[2])): bad = m * d <= 0; m[bad] = 0
    return (2 * f ** 3 - 3 * f * f + 1) * P[1] + (f ** 3 - 2 * f * f + f) * m1 + (-2 * f ** 3 + 3 * f * f) * P[2] + (f ** 3 - f * f) * m2

def ring(spec, t, ns=18, nc=6, nf=10):
    """Points (x, y, z, chart) of one ring, starting mid right flank and running forward."""
    yf, ys, yr, zf, zr, hw, rf, rr = rows_at(spec, t); rf, rr = min(rf, hw * .9), min(rr, hw * .9); bow = min(.16, hw * .2); tail = min(.09, hw * .12); out = []; L = zr - zf
    def y(z):
        a = np.clip((z - zf) / (.33 * L), 0, 1); b = np.clip((zr - z) / (.33 * L), 0, 1); s = lambda q: q * q * (3 - 2 * q); return ys + (yf - ys) * (1 - s(a)) + (yr - ys) * (1 - s(b))
    def add(x, z, c): out.append((x, y(z), z, c))
    zc, zd = zf + bow + rf, zr - tail - rr
    for i in range(ns): add(hw, zd + (zc - zd) * i / ns, "R")
    for i in range(nc): a = np.pi / 2 * i / nc; add(hw - rf + rf * np.cos(a), zc - rf * np.sin(a), "R" if i < nc / 2 else "F")
    for i in range(nf): x = (hw - rf) * (1 - 2 * i / nf); add(x, zf + bow * (x / (hw - rf)) ** 2, "F")
    for i in range(nc): a = np.pi / 2 * i / nc; add(-hw + rf - rf * np.sin(a), zc - rf * np.cos(a), "F" if i < nc / 2 else "L")
    for i in range(ns): add(-hw, zc + (zd - zc) * i / ns, "L")
    for i in range(nc): a = np.pi / 2 * i / nc; add(-hw + rr - rr * np.cos(a), zd + rr * np.sin(a), "L" if i < nc / 2 else "B")
    for i in range(nf): x = -(hw - rr) * (1 - 2 * i / nf); add(x, zr - tail * (x / (hw - rr)) ** 2, "B")
    for i in range(nc): a = np.pi / 2 * i / nc; add(hw - rr + rr * np.sin(a), zd + rr * np.cos(a), "B" if i < nc / 2 else "R")
    return out

def arc(spec, which, t):
    """Length along the centre line from the sill up to row t, for nose (3) or tail (4)."""
    q = np.linspace(0, t, max(2, int(t * 12))); P = np.array([rows_at(spec, a) for a in q]); yi = 0 if which == "F" else 2; zi = 3 if which == "F" else 4
    return float(np.hypot(np.diff(P[:, yi]), np.diff(P[:, zi])).sum())

def side_px(z, y): return 512 + z * PX, 340 - (y - .12) * PX
def front_px(x, s): return 206 - x * PX, 1010 - s * PX
def rear_px(x, s): return 618 + x * PX, 1010 - s * PX
