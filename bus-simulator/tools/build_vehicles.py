"""Traffic. blender -b --python build_vehicles.py -- <models dir> cars|auto|bike|truck|tractor|bus
Plain parts carry two codes in UV: u = (wheel index + 1) / 8 for parts that spin, .9 for parts that take the
vehicle's paint; v = lamp: .2 head, .4 tail and brake, .6 left and .8 right indicator."""
import sys, math, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from mk import *; from vehicle_specs import *
OUT, group = sys.argv[sys.argv.index("--") + 1:][:2]; reset(); pi = math.pi; I4 = Matrix.Identity(4)
HEAD, TAIL, LEFT, RIGHT, PAINT = .2, .4, .6, .8, .9
FLAT.update(carpet=(.13, .13, .14, .95, 0), trim_dark=(.11, .11, .12, .6, 0), trim_mid=(.30, .295, .285, .75, 0), trim_seat=(.22, .215, .21, .8, 0), cloth_in=(.42, .39, .35, .95, 0), paint=(1, 1, 1, .28, .1), alloy=(.74, .75, .77, .25, .7), steel=(.30, .31, .33, .45, .7), hub=(.10, .10, .11, .5, .5), cream=(.78, .70, .52, .4, 0), wood=(.36, .22, .12, .85, 0), rust=(.25, .13, .08, .9, 0), canvas=(.17, .20, .15, .95, 0), rexine=(.05, .05, .055, .5, 0),
    lamp=(.85, .87, .9, .06, .1), lens_red=(.42, .012, .012, .12, 0), lens_amber=(.65, .22, .02, .15, 0), skin_=(.34, .20, .13, .7, 0), shirt=(.33, .37, .46, .9, 0), khaki=(.40, .33, .22, .9, 0), denim=(.07, .09, .16, .9, 0), helmet=(.05, .05, .06, .15, 0), red_deep=(.42, .035, .03, .35, .1), blue_deep=(.03, .08, .26, .35, .1), auto_top=(.88, .70, .10, .75, 0), auto_body=(.09, .36, .17, .28, 0), white_dirty=(.66, .65, .60, .5, 0), under=(.018, .018, .02, .9, 0))

class V(Kit):
    def __init__(s): super().__init__(); s.keep = {}
    def tag(s, i0, u=0., v=0.): s.keep.update({i: (u, v) for i in range(i0, len(s.f))})
    def obj(s, *a, **k): s.uv = [[s.keep.get(i, (0, 0))] * len(f) for i, f in enumerate(s.f)]; return super().obj(*a, **k)
    def lampbox(s, c, d, code, m, **k): i = len(s.f); s.box(c, d, m, bevel=k.pop("bevel", .012), **k); s.tag(i, 0, code)
    def paintbox(s, c, d, m="paint", **k): i = len(s.f); s.box(c, d, m, **k); s.tag(i, PAINT)
    def wheel(s, x, y, z, r, w, idx, spokes=5, rim="alloy", n=28, dual=False):
        """x is the outer face side; the disc looks outward."""
        i = len(s.f); e = 1 if x > 0 else -1; s.x = T((x, y, z)) @ Matrix.Rotation(0 if e > 0 else pi, 4, "Y"); h = w / 2; q = r * .64
        s.lathe([(q, -h * .9), (r * .80, -h), (r * .95, -h * .92), (r, -h * .7), (r, -h * .12), (r * .982, -h * .10), (r * .982, h * .10), (r, h * .12), (r, h * .7), (r * .95, h * .92), (r * .80, h), (q, h * .9)], "tyre", n, "x")
        s.lathe([(q, -h * .9), (q, h * .9), (q * .93, h * .86), (q * .90, h * .45), (q * .90, -h * .6)], rim, n, "x"); s.lathe([(q * .9, h * .1), (0, h * .1)], "under", 12, "x")
        s.lathe([(q * .30, h * .15), (q * .28, h * .74), (q * .16, h * .80), (0, h * .80)], rim, 12, "x")
        for k in range(spokes):
            old = s.x; s.x = s.x @ Matrix.Rotation(2 * pi * k / spokes, 4, "X"); a, b = q * .22, q * .94; wa, wb = q * .13, q * .19
            s.grid([[(h * .40, a, -wa), (h * .68, a, -wa * .8), (h * .68, a, wa * .8), (h * .40, a, wa)], [(h * .55, b, -wb), (h * .80, b, -wb * .8), (h * .80, b, wb * .8), (h * .55, b, wb)]], rim); s.x = old
        if dual: s.lathe([(q, -h * 3.1), (r * .95, -h * 3.1), (r, -h * 2.8), (r, -h * 1.3), (r * .95, -h * 1.1), (q, -h * 1.1)], "tyre", n, "x")
        s.x = I4; s.tag(i, (idx + 1) / 8)
    def truckwheel(s, x, y, z, r, w, idx, front, dual=False, rim="white_dirty", n=26):
        i = len(s.f); e = 1 if x > 0 else -1; s.x = T((x, y, z)) @ Matrix.Rotation(0 if e > 0 else pi, 4, "Y"); h = w / 2; q = r * .60; dish = h * 1.0 if front else -h * .7
        s.lathe([(q, -h), (r * .86, -h), (r * .97, -h * .9), (r, -h * .7), (r, -h * .4), (r * .97, -h * .36), (r * .97, -h * .2), (r, -h * .16), (r, h * .16), (r * .97, h * .2), (r * .97, h * .36), (r, h * .4), (r, h * .7), (r * .97, h * .9), (r * .86, h), (q, h)], "tyre", n, "x")
        s.lathe([(q, -h), (q, h), (q * .92, h * .9), (q * .86, dish * .55), (q * .62, dish), (q * .40, dish), (q * .36, dish + .06), (q * .22, dish + .10), (0, dish + .10)], rim, n, "x")
        for k in range(8): a = 2 * pi * k / 8; s.lathe([(.018, dish), (.018, dish + .03), (0, dish + .03)], "steel", 6, "x", (0, q * .51 * math.cos(a), q * .51 * math.sin(a)))
        if dual: s.lathe([(q, -h * 3.2), (r * .97, -h * 3.2), (r, -h * 2.9), (r, -h * 1.4), (r * .97, -h * 1.15), (q, -h * 1.15)], "tyre", n, "x")
        s.x = I4; s.tag(i, (idx + 1) / 8)
def done(objs, name, ao=1.2, s=28): bake_ao(objs, ao, s, 0.0); export(f"{OUT}/{name}.glb"); reset()

IN = [None]
def inside(name, sp, hw, belt, cz, cy, zf, zr):
    """What shows through the glass: seats, dashboard, wheel, shelf. cz, cy is the floor below the driver's hips."""
    k = Kit(); w = hw - .10; back = cz + .98 if name != "car_suv" else cz + 1.02; k.box((0, cy - .01, cz), (w * 2, .04, 2.1), "carpet"); k.box((0, belt - .60, (zf + cz - .78) / 2 + .20), (w * 1.5, .5, cz - .78 - zf - .5), "under"); k.box((0, belt - .33, (back + .16 + zr) / 2 - .08), (w * 1.5, .5, zr - back - .30), "under"); k.box((0, belt - .07, (back + .18 + zr) / 2 - .14), (w * 1.75, .025, zr - back - .42), "trim_dark")
    def seat(x, z, wide=.24, tilt=.36, heads=(0,)):
        S = lambda a, q: math.copysign(abs(a) ** q, a); y = cy + .20; m = lambda i, j: "cloth_in" if 1 <= j <= 4 else "trim_seat"
        def pad(rows): k.grid([[(x + hh * S(math.cos(a), .55), yy + th * S(math.sin(a), .6) * math.cos(t), zz - th * S(math.sin(a), .6) * math.sin(t)) for a in (2 * pi * (j + .5) / 12 for j in range(12))] for yy, zz, hh, th, t in rows], m, wrap=True)
        pad([(y, z - .30, wide * .9, .03, 0), (y + .02, z - .27, wide, .06, 0), (y - .01, z, wide, .07, 0), (y - .01, z + .16, wide * .95, .04, 0)]); c, q = math.cos(tilt), math.sin(tilt); t = 1.57 - tilt
        pad([(y + h * c, z + .13 + h * q, wide * f, th, t) for h, f, th in ((.02, .85, .05), (.10, 1, .065), (.35, 1, .06), (.52, .92, .05), (.57, .75, .02))])
        for e in heads: h = .69; k.x = T((x + e, y + h * c, z + .13 + h * q), (tilt, 0, 0)); k.box((0, 0, 0), (.24, .17, .085), "trim_seat", bevel=.035); [k.box((v, -.11, 0), (.012, .10, .012), "chrome") for v in (-.05, .05)]; k.x = I4
        k.box((x, cy + .08, z - .05), (wide * 1.6, .14, .40), "under")
    for e in (-1, 1): seat(e * .37, cz)
    seat(0, back - .22, w * .92, .40, (-.42, .42)); dz = cz - .62; dy = belt - .04
    k.grid([[(x, dy + yy - .05 * abs(x / w) ** 3, dz + zz) for x in np.linspace(-w * .97, w * .97, 9)] for yy, zz in ((-.40, .10), (-.26, .08), (-.22, .02), (-.05, .0), (.0, -.05), (.01, -.28), (-.01, -.55))], lambda i, j: "trim_dark" if i > 2 else "trim_mid")
    k.box((.37, dy + .02, dz - .02), (.36, .07, .16), "trim_dark", bevel=.03); k.box((0, dy + .015, dz + .0), (.24, .14, .02), "car_glass", bevel=.008); k.box((0, cy + .16, cz - .20), (.18, .22, .8), "trim_mid", bevel=.03); k.tube([(0, cy + .27, cz - .34), (0, cy + .42, cz - .38)], .012, "chrome", 6); k.sphere((0, cy + .44, cz - .385), .026, "trim_dark", 8, 6)
    k.x = T((.37, cy + .60, cz - .43), (-.42, 0, 0)); k.lathe([(.180 + .015 * math.cos(q), .015 * math.sin(q)) for q in np.linspace(0, 2 * pi, 8)], "trim_dark", 26, "z"); k.box((0, 0, .0), (.33, .045, .02), "trim_dark", bevel=.008); k.box((0, -.08, 0), (.045, .16, .02), "trim_dark"); k.lathe([(0, .03), (.05, .025), (.055, -.02), (.02, -.28)], "trim_dark", 12, "z"); k.x = I4
    k.box((0, sp["top"] - .17, cz - .36), (.22, .065, .02), "trim_dark", bevel=.01)
    for e in (-1, 1): k.box((e * (w + .015), belt - .20, cz + .1), (.03, .36, 1.9), "trim_mid"); k.box((e * (w - .02), belt - .20, cz - .05), (.06, .05, .5), "trim_dark", bevel=.02)
    IN[0] = k.obj("inside", 40)

if group == "cars":
    for name, sp in CARS.items():
        k = Kit(); n = len(sp["rows"]) - 1; ts = np.unique(np.round(np.concatenate([np.linspace(0, n, n * 3 + 1), [.1, n - .1]]), 3)); R = [ring(sp, t) for t in ts]; N = len(R[0]); aF = [arc(sp, "F", t) for t in ts]; aB = [arc(sp, "B", t) for t in ts]; slot = np.array(sp["slot"]) * SLOT
        k.v = [p[:3] for r in R for p in r]; m = k.mi("veh")
        def uvp(i, j, c):
            x, y, z, _ = R[i][j]; p = side_px(z, y) if c in "LR" else front_px(x, aF[i]) if c == "F" else rear_px(x, aB[i]); return ((p[0] + slot[0]) / 2048, 1 - (p[1] + slot[1]) / 2048)
        for i in range(len(R) - 1):
            for j in range(N):
                j2 = (j + 1) % N; c = R[i][j][3]; q = [(i, j2), (i, j), (i + 1, j), (i + 1, j2)][::-1]; k.f.append([a * N + b for a, b in q]); k.uv.append([uvp(a, b, c) for a, b in q]); k.m.append(m)
        k.f.append([(len(R) - 1) * N + j for j in range(N)]); k.uv.append([uvp(len(R) - 1, j, "F") for j in range(N)]); k.m.append(m); shell = k.obj("body", 55)
        d = V(); r = sp["wr"]; Ro = np.array(sp["rows"]); hw = Ro[3, 5]; zf, zr = Ro[:, 3].min(), Ro[:, 4].max(); a0, a1 = sp["axles"]; b0 = sp["belt"][0]; gx = sp["glass"][0][0]
        d.box((0, .23, 0), (hw * 1.7, .05, (zr - zf) * .86), "under"); cz, cy = {"car_sedan": (.16, .24), "car_hatch": (.10, .29), "car_suv": (.10, .42)}[name]; inside(name, sp, hw, b0, cz, cy, zf, zr)
        for w, z in enumerate((a0, a1)):
            for e in (-1, 1): d.lathe([(r * 1.2, e * (hw - .30)), (r * 1.2, e * (hw - .015))], "under", 18, "x", (0, r, z), -.35, pi + .35); d.lathe([(r * 1.19, e * (hw - .015)), (r * 1.19, e * (hw - .30))], "under", 18, "x", (0, r, z), -.35, pi + .35); d.box((e * (hw - .31), r + .1, z), (.03, r * 2.2, r * 2.4), "under"); d.wheel(e * (hw - .115), r, z, r, .205 if name != "car_suv" else .235, w, {"car_sedan": 10, "car_hatch": 6, "car_suv": 5}[name], "alloy" if name != "car_hatch" else "steel")
        for e in (-1, 1):
            i = len(d.f); d.x = T((e * (hw + .075), b0 + .07, gx + .30), (0, e * -.12, 0)); d.box((0, 0, 0), (.20, .135, .11), "paint", bevel=.045); d.tag(i, PAINT); d.box((0, 0, .056), (.165, .10, .006), "mirror", bevel=.002); d.x = I4; d.box((e * (hw - .02), b0 + .01, gx + .28), (.12, .03, .06), "black")
        d.tube([(-hw * .6, .24, zr - .25), (-hw * .6, .23, zr + .01)], .028, "chrome", 10)
        if name == "car_suv":
            for e in (-1, 1): d.tube([(e * .60, 1.72, -.15), (e * .62, 1.80, -.02), (e * .62, 1.80, 1.35), (e * .60, 1.71, 1.5)], .016, "chrome", 6)
        else: d.tube([(0, sp["top"] - .01, .45), (0, sp["top"] + .12, .56)], .008, "black", 5)
        done([shell, d.obj("parts", 35), IN[0]], name)

if group == "auto":
    k = V(); z0 = -1.42
    # Nose cone, floor tub and rear body: one lofted shell. Rows: z, bottom, top, half width.
    Z = [(-1.40, .60, .84, .10), (-1.36, .50, .98, .22), (-1.22, .42, 1.05, .33), (-1.02, .40, 1.08, .44), (-.90, .40, 1.08, .50), (-.80, .34, .56, .58), (-.70, .30, .36, .62), (.28, .30, .36, .64), (.34, .30, .62, .65), (.40, .32, .92, .655), (.90, .33, 1.02, .66), (1.18, .36, 1.02, .655), (1.29, .44, .98, .63), (1.33, .52, .92, .58)]
    k.grid([[(-w * .93, y0, z), (-w, y0 + (y1 - y0) * .15, z), (-w * 1.02, (y0 + y1) / 2, z), (-w, y1 - (y1 - y0) * .10, z), (-w * .92, y1, z), (0, y1 + .015, z), (w * .92, y1, z), (w, y1 - (y1 - y0) * .10, z), (w * 1.02, (y0 + y1) / 2, z), (w, y0 + (y1 - y0) * .15, z), (w * .93, y0, z)] for z, y0, y1, w in Z], "auto_body", flip=True)
    z, y0, y1, w = Z[-1]; k.poly([(-w, y0, z), (w, y0, z), (w, y1, z), (-w, y1, z)], "auto_body"); z, y0, y1, w = Z[0]; k.poly([(w, y0, z), (-w, y0, z), (-w, y1, z), (w, y1, z)], "auto_body")
    k.box((0, .28, .1), (1.15, .05, 2.2), "under"); k.box((0, .43, -.95), (.92, .02, .02), "steel")
    # Hood: ribbed soft top with a rear curtain.
    H = [(-.98, 1.60, .50), (-.92, 1.68, .56), (-.62, 1.75, .60), (-.25, 1.775, .625), (.15, 1.78, .635), (.55, 1.77, .64), (.95, 1.73, .64), (1.18, 1.66, .635), (1.30, 1.50, .625), (1.34, 1.25, .62), (1.335, .98, .60)]
    k.grid([[(-w, y - .20 if i < 8 else y, z), (-w * .985, y - .07 if i < 8 else y, z), (-w * .86, y - .01, z), (-w * .4, y + .02, z), (w * .4, y + .02, z), (w * .86, y - .01, z), (w * .985, y - .07 if i < 8 else y, z), (w, y - .20 if i < 8 else y, z)] for i, (z, y, w) in enumerate(H)], "auto_top", flip=True)
    k.grid([[(-w * .96, y - .22 if i < 8 else y, z), (-w * .8, y - .045, z), (w * .8, y - .045, z), (w * .96, y - .22 if i < 8 else y, z)] for i, (z, y, w) in enumerate(H)], "rexine")
    for z, y, w in ((-.62, 1.75, .60), (.15, 1.78, .635), (.95, 1.73, .64)): k.tube([(-w - .008, y - .22, z), (-w - .004, y - .07, z), (-w * .86, y, z), (0, y + .03, z), (w * .86, y, z), (w + .004, y - .07, z), (w + .008, y - .22, z)], .013, "auto_top", 6)
    k.poly([(.24, 1.16, 1.352), (-.24, 1.16, 1.352), (-.24, 1.42, 1.342), (.24, 1.42, 1.342)][::-1], "car_glass")
    # Windscreen with frame and wiper.
    A, B, C, D = (-.47, 1.08, -1.00), (.47, 1.08, -1.00), (.49, 1.60, -.945), (-.49, 1.60, -.945); k.poly([A, B, C, D][::-1], "clear_glass"); k.tube([A, D, C, B, A], .020, "black", 6); k.tube([(.05, 1.08, -1.03), (.30, 1.35, -1.0)], .008, "black", 5)
    for e in (-1, 1):
        k.tube([(e * .60, .52, -.78), (e * .56, 1.05, -.90), (e * .53, 1.55, -.94)], .020, "black", 7); k.tube([(e * .63, .90, .36), (e * .63, 1.62, .32)], .020, "black", 7); k.tube([(e * .64, 1.0, .36), (e * .64, 1.0, 1.2)], .014, "chrome", 6)
        k.box((e * .645, 1.28, .82), (.016, .62, .92), "auto_top", bevel=.006); k.box((e * .655, 1.30, .84), (.008, .30, .44), "car_glass"); k.tube([(e * .52, 1.22, -.95), (e * .70, 1.28, -1.02)], .010, "chrome", 5); k.box((e * .72, 1.28, -1.03), (.11, .15, .03), "black", bevel=.014)
        k.lampbox((e * .36, .83, -1.22), (.10, .07, .05), LEFT if e < 0 else RIGHT, "lens_amber"); k.lampbox((e * .52, .78, 1.345), (.10, .13, .03), TAIL, "lens_red"); k.lampbox((e * .52, .66, 1.342), (.10, .07, .03), LEFT if e < 0 else RIGHT, "lens_amber")
    i = len(k.f); k.x = T((0, .86, -1.41)); k.lathe([(.0, -.02), (.085, -.015), (.098, .0), (.10, .05)], "lamp", 18, "z"); k.tag(i, 0, HEAD); k.lathe([(.099, -.012), (.112, -.012), (.115, .06)], "chrome", 18, "z"); k.x = I4
    # Seats, handlebar, driver and passenger.
    k.box((0, .72, -.02), (.62, .10, .36), "rexine", bevel=.04); k.box((0, .50, -.02), (.5, .34, .3), "auto_body"); k.box((0, .72, .82), (1.16, .14, .5), "red_deep", bevel=.05); k.box((0, 1.02, 1.10), (1.16, .52, .12), "red_deep", bevel=.05); k.tube([(-.30, 1.04, -.66), (-.10, 1.02, -.74), (.10, 1.02, -.74), (.30, 1.04, -.66)], .018, "black", 7); k.tube([(0, 1.02, -.74), (0, .5, -.95)], .03, "black", 7)
    # Front fork, mudguard, wheels, bumpers, number plates, exhaust.
    k.lathe([(.275, -.075), (.275, .075)], "auto_body", 14, "x", (0, .235, -1.08), .2, pi - .2); k.tube([(-.07, .24, -1.08), (-.07, .62, -.98)], .02, "steel", 6); k.tube([(-.45, .36, -1.10), (-.30, .33, -1.40), (0, .33, -1.50), (.30, .33, -1.40), (.45, .36, -1.10)], .016, "chrome", 6); k.tube([(-.6, .40, 1.40), (.6, .40, 1.40)], .022, "chrome", 7); k.tube([(.35, .27, 1.1), (.35, .27, 1.42)], .022, "rust", 7)
    k.box((0, .62, 1.345), (.34, .17, .015), "cream"); k.wheel(.05, .235, -1.08, .235, .10, 0, 0, "steel", 20)
    for e in (-1, 1): k.wheel(e * .56, .235, .95, .235, .11, 1, 0, "steel", 20); k.box((e * .60, .24, 1.22), (.16, .20, .012), "tyre")
    done([k.obj("parts", 38)], "auto", .9)

if group == "bike":
    k = V(); r = .30
    for i_, z in enumerate((-.66, .64)):
        i = len(k.f); k.torus(r - .045, .045, "tyre", 26, 8) if False else None; k.x = T((0, r, z)); w = .042 + .008 * i_
        k.lathe([(r - .075, -w * .8), (r - .03, -w), (r - .008, -w * .6), (r, 0), (r - .008, w * .6), (r - .03, w), (r - .075, w * .8)], "tyre", 28, "x"); k.lathe([(r - .074, -w * .8), (r - .074, w * .8), (r - .095, w * .5), (r - .095, -w * .5), (r - .074, -w * .8)], "alloy", 28, "x"); k.lathe([(0, -.05), (.05, -.045), (.05, .045), (0, .05)], "hub", 12, "x"); k.lathe([(.10, .046), (.10, .05), (.05, .05)], "steel", 18, "x")
        for q in range(6): a = 2 * pi * q / 6; k.tube([(0, .04 * math.cos(a), .04 * math.sin(a)), (0, (r - .09) * math.cos(a + .18), (r - .09) * math.sin(a + .18))], [.014, .010], "alloy", 5, caps=False)
        k.x = I4; k.tag(i, (i_ + 1) / 8)
    for e in (-1, 1): k.tube([(e * .075, r, -.66), (e * .08, .72, -.48), (e * .08, .90, -.41)], [.020, .022, .024], "chrome", 8); k.tube([(e * .10, r, .64), (e * .11, .70, .50)], .022, "chrome", 8); k.tube([(e * .09, r + .01, .64), (e * .08, .38, .12)], .018, "black", 6)
    k.lathe([(r + .035, -.055), (r + .045, 0), (r + .035, .055)], "black", 14, "x", (0, r, -.66), .5, pi - .3); i = len(k.f); k.lathe([(r + .05, -.07), (r + .065, 0), (r + .05, .07)], "paint", 14, "x", (0, r, .64), .3, 1.9); k.tag(i, PAINT)
    # Tank, side panels, tail: painted. Seat, engine, exhaust.
    i = len(k.f); k.grid([[(w * math.cos(a), y + h * math.sin(a), z) for a in np.linspace(0, 2 * pi, 15)[:-1]] for z, y, w, h in ((-.40, .84, .02, .02), (-.38, .85, .09, .09), (-.26, .87, .135, .115), (-.10, .86, .14, .11), (.04, .82, .10, .08), (.10, .80, .04, .03))], "paint", wrap=True); k.box((0, .64, .22), (.17, .17, .26), "paint", bevel=.05); k.grid([[(w * math.cos(a), y + h * math.sin(a), z) for a in np.linspace(0, 2 * pi, 13)[:-1]] for z, y, w, h in ((.22, .72, .09, .07), (.5, .76, .10, .07), (.80, .82, .06, .04), (.84, .82, .02, .02))], "paint", wrap=True); k.tag(i, PAINT)
    k.grid([[(-w, y - .03, z), (-w, y + .02, z), (-w * .7, y + .05, z), (w * .7, y + .05, z), (w, y + .02, z), (w, y - .03, z)] for z, y, w in ((-.02, .82, .05), (.08, .81, .11), (.3, .81, .13), (.42, .84, .13), (.72, .87, .11), (.78, .87, .06))], "rexine", flip=True)
    k.box((0, .40, -.10), (.20, .26, .30), "steel", bevel=.04); k.tube([(0, .50, -.14), (0, .72, -.20)], .085, "hub", 12)
    for j in range(5): k.box((0, .54 + j * .035, -.155 - j * .008), (.20, .010, .20), "alloy")
    k.tube([(0, .86, -.40), (0, .62, -.34), (0, .30, -.28), (0, .26, .10)], .022, "black", 6); k.tube([(0, .80, -.30), (0, .74, .2), (0, .70, .5)], .02, "black", 6); k.tube([(.06, .58, -.24), (.09, .34, -.32), (.12, .24, -.10), (.14, .27, .30), (.15, .33, .74)], [.018, .018, .02, .036, .040], "chrome", 9)
    k.tube([(-.36, .99, -.24), (-.20, 1.01, -.34), (0, .97, -.40), (.20, 1.01, -.34), (.36, .99, -.24)], .013, "black", 6)
    for e in (-1, 1): k.tube([(e * .22, 1.01, -.34), (e * .30, 1.18, -.38)], .007, "black", 5); k.box((e * .32, 1.20, -.38), (.13, .08, .02), "black", bevel=.015); c = LEFT if e < 0 else RIGHT; k.lampbox((e * .17, .86, -.52), (.09, .045, .05), c, "lens_amber"); k.lampbox((e * .15, .76, .82), (.09, .045, .05), c, "lens_amber"); k.tube([(e * .10, .33, .0), (e * .22, .32, .0)], .014, "black", 6)
    i = len(k.f); k.x = T((0, .88, -.55)); k.lathe([(0, -.015), (.075, -.01), (.085, .0)], "lamp", 16, "z"); k.tag(i, 0, HEAD); k.lathe([(.086, -.004), (.09, .02), (.06, .10), (0, .12)], "black", 16, "z"); k.x = I4; k.lampbox((0, .80, .85), (.13, .06, .03), TAIL, "lens_red"); k.box((0, .62, .88), (.22, .13, .01), "white_dirty")
    HX, HY, HZ = 0, 1.485, -.11; HR = [(.02, .150), (.07, .142), (.108, .115), (.130, .07), (.137, .02), (.134, -.04), (.122, -.085)]
    k.grid([[(HX + r * .93 * math.cos(a), HY + y - .02 * max(0, -math.sin(a)) * (y < 0), HZ + r * 1.08 * math.sin(a)) for a in np.linspace(0, 2 * pi, 21)[:-1]] for r, y in HR], "helmet", wrap=True); k.poly([(HX + .02 * math.cos(a), HY + .15, HZ + .02 * math.sin(a)) for a in np.linspace(2 * pi, 0, 9)[:-1]], "helmet"); k.box((HX, HY - .015, HZ - .150), (.20, .02, .07), "black", bevel=.008)
    done([k.obj("parts", 40)], "bike", .7)

if group == "truck":
    k = V(); C = "paint"; w = 1.2
    # Cab: lofted forward-control shell with raked screen.
    def cab(y): t = np.clip((y - 1.75) / 1.0, 0, 1); return -3.62 + .20 * t ** 1.4, -1.98, w - .07 * t
    ys = [.72, .78, 1.2, 1.7, 1.78, 2.60, 2.68, 2.80, 2.86]; ring_ = []
    for y in ys:
        zf, zr, hw = cab(y); ins = max(0, y - 2.68) * 1.0 + (.04 if y < .75 else 0); hw -= ins; zf += ins; c = .14
        ring_.append([(hw, y, zr), (hw, y, (zf + zr) / 2), (hw, y, zf + c), (hw - c * .3, y, zf + c * .3), (hw - c, y, zf), (0, y, zf - .03), (-hw + c, y, zf), (-hw + c * .3, y, zf + c * .3), (-hw, y, zf + c), (-hw, y, (zf + zr) / 2), (-hw, y, zr)])
    i = len(k.f); k.grid(ring_, C, flip=False); k.poly(ring_[-1][::-1], C); k.tag(i, PAINT); k.poly([(w, .75, -1.98), (w - .07, 2.8, -1.98), (-w + .07, 2.8, -1.98), (-w, .75, -1.98)][::-1], "under")
    # Split windscreen, visor board, side glass, doors, grille, bumper.
    for e in (-1, 1):
        a = [(e * .03, 1.86, -3.665), (e * 1.02, 1.86, -3.625), (e * .98, 2.54, -3.49), (e * .03, 2.54, -3.53)]; k.poly(a if e < 0 else a[::-1], "car_glass"); k.tube(a + a[:1], .018, "black", 5); k.tube([(e * .2, 1.84, -3.69), (e * .62, 2.15, -3.625)], .009, "black", 5)
        g = [(e * 1.203, 1.86, -3.30), (e * 1.203, 1.86, -2.42), (e * 1.150, 2.52, -2.42), (e * 1.152, 2.52, -3.22)]; k.poly(g if e > 0 else g[::-1], "car_glass"); k.tube(g + g[:1], .014, "black", 5); k.tube([(e * 1.206, .98, -3.36), (e * 1.206, 1.82, -3.36)], .007, "under", 4); k.tube([(e * 1.206, .98, -2.36), (e * 1.206, 1.82, -2.36)], .007, "under", 4); k.box((e * 1.21, 1.60, -2.50), (.03, .035, .16), "chrome", bevel=.01)
        k.paintbox((e * 1.208, 1.32, -2.86), (.012, .12, .9), "cream"); k.box((e * 1.21, 1.05, -2.85), (.012, .05, .9), "red_deep"); k.tube([(e * 1.17, 2.62, -3.42), (e * 1.42, 2.58, -3.66), (e * 1.42, 1.85, -3.66), (e * 1.20, 1.80, -3.48)], .014, "black", 6); k.box((e * 1.42, 2.22, -3.66), (.20, .46, .06), "black", bevel=.02); k.box((e * 1.42, 2.22, -3.626), (.165, .41, .005), "mirror")
        i = len(k.f); k.x = T((e * .86, 1.08, -3.68)); k.lathe([(0, -.03), (.10, -.02), (.115, .0)], "lamp", 18, "z"); k.tag(i, 0, HEAD); k.lathe([(.116, -.012), (.135, -.01), (.14, .05)], "chrome", 18, "z"); k.x = I4; k.lampbox((e * 1.06, 1.08, -3.63), (.11, .16, .06), LEFT if e < 0 else RIGHT, "lens_amber"); k.box((e * 1.0, .42, -3.05), (.3, .05, .5), "steel")
        k.lathe([(.60, e * .75), (.60, e * 1.24), (.66, e * 1.24)], "black", 18, "x", (0, .5, -2.72), -.1, pi + .1); k.box((e * 1.12, .62, -2.08), (.14, .30, .16), "steel"); k.lampbox((e * .98, .92, 3.80), (.13, .20, .03), TAIL, "lens_red"); k.lampbox((e * .82, .92, 3.80), (.12, .13, .03), LEFT if e < 0 else RIGHT, "lens_amber"); k.box((e * 1.0, .55, 3.35), (.5, .5, .015), "tyre")
    k.box((0, 2.70, -3.60), (2.16, .20, .30), "cream", bevel=.03, rot=(-.22, 0, 0)); k.box((0, 2.70, -3.755), (1.7, .10, .012), "red_deep", rot=(-.22, 0, 0)); k.box((0, 1.22, -3.665), (1.36, .52, .03), "under", bevel=.01)
    for q in range(6): k.box((0, 1.02 + q * .08, -3.685), (1.30, .025, .03), "chrome", bevel=.008)
    k.box((0, .60, -3.66), (2.40, .30, .20), "white_dirty", bevel=.04)
    for q in range(-4, 5): k.box((q * .26, .60, -3.763), (.10, .28, .006), "black" if q % 2 else "auto_top", rot=(0, 0, .35))
    k.box((0, .45, -3.775), (.52, .13, .01), "auto_top")
    # Chassis, tank, spare, high-sided body with ribs and painted panels, load under canvas.
    for e in (-1, 1): k.box((e * .42, .86, .8), (.09, .22, 6.0), "steel")
    k.x = T((1.0, .72, -.9)); k.lathe([(0, -.45), (.24, -.45), (.27, -.42), (.27, .42), (.24, .45), (0, .45)], "steel", 18, "z"); k.x = I4; k.box((-1.0, .72, -.9), (.5, .42, .7), "steel", bevel=.03); k.lathe([(.28, .60), (.48, .62), (.50, .70), (.48, .78), (.28, .80)], "tyre", 18, "y", (0, 0, -.55)) ; L0, L1 = -1.85, 3.78; mid = (L0 + L1) / 2
    k.box((0, 1.06, mid), (2.44, .14, L1 - L0), "wood"); 
    for e in (-1, 1):
        k.paintbox((e * 1.20, 2.0, mid), (.05, 1.75, L1 - L0), C); n = 9
        for q in range(n + 1): k.box((e * 1.235, 2.0, L0 + .04 + (L1 - L0 - .08) * q / n), (.05, 1.78, .075), "auto_top" if q % 3 == 0 else "steel", bevel=.01)
        for y, m in ((1.18, "steel"), (1.72, "cream"), (2.30, "steel"), (2.88, "auto_top")): k.box((e * 1.232, y, mid), (.035, .07, L1 - L0), m)
        for q in range(n):
            z = L0 + .04 + (L1 - L0 - .08) * (q + .5) / n; k.x = T((e * 1.228, 2.02, z), (pi / 4, 0, 0)); k.box((0, 0, 0), (.012, .20, .20), "blue_deep" if q % 2 else "red_deep"); k.x = I4
    k.paintbox((0, 2.0, L1), (2.4, 1.75, .06), C); k.paintbox((0, 2.15, L0), (2.4, 2.1, .06), C); k.box((0, 1.45, L1 + .035), (2.2, .42, .012), "cream"); k.box((0, 1.0, L1 + .02), (2.44, .20, .07), "auto_top", bevel=.015); k.box((0, .70, L1 - .02), (.52, .13, .012), "auto_top")
    for x in (-1.1, -.4, .4, 1.1): k.box((x, 2.0, L1 + .04), (.07, 1.75, .04), "steel")
    P = [[(x, 2.84 + .52 * (1 - abs(x / 1.19) ** 3.2) * min(1, math.sin(pi * np.clip(t, .02, .98)) * 2.6) + .035 * math.sin(t * 26 + x * 2.2), L0 + (L1 - L0) * t) for x in np.linspace(-1.19, 1.19, 13)] for t in np.linspace(0, 1, 19)]; k.grid(P, "canvas", flip=False)
    for t in (3, 7, 11, 15): k.tube([(p[0], p[1] + .012, p[2]) for p in P[t]], .013, "wood", 5)
    for w_, z, front in ((0, -2.72, True), (1, 1.55, False), (2, 2.70, False)):
        for e in (-1, 1): k.truckwheel(e * (1.02 if front else 1.04), .5, z, .5, .27, w_, front, not front, "red_deep")
        k.tube([(-.9, .5, z), (.9, .5, z)], .07, "steel", 8)
    done([k.obj("parts", 35)], "truck", 1.3)

if group == "tractor":
    k = V(); i = len(k.f)
    k.grid([[(-w, y0, z), (-w, y1 - .10, z), (-w * .8, y1 - .02, z), (0, y1, z), (w * .8, y1 - .02, z), (w, y1 - .10, z), (w, y0, z)] for z, y0, y1, w in ((-1.62, .82, 1.22, .24), (-1.58, .78, 1.28, .28), (-1.0, .78, 1.34, .30), (-.35, .80, 1.38, .30))], "paint", flip=True); k.poly([(.24, .82, -1.62), (-.24, .82, -1.62), (-.24, 1.12, -1.62), (.24, 1.12, -1.62)], "paint")
    for e in (-1, 1):
        k.grid([[(e * x, .78 + .80 * math.sin(a), .88 - .80 * math.cos(a)) for x in (.46, .50, .90, .94)] for a in np.linspace(.25, 2.6, 12)], "paint", flip=e > 0); k.grid([[(e * .46, .78 + rr * math.sin(a), .88 - rr * math.cos(a)) for rr in (.45, .80)] for a in np.linspace(.25, 2.6, 12)], "paint", flip=e < 0)
    k.tag(i, PAINT); k.box((0, .72, -1.0), (.34, .32, 1.3), "steel", bevel=.03); k.box((0, .70, .3), (.44, .5, 1.5), "hub", bevel=.05); k.box((0, .56, -1.35), (1.1, .10, .12), "steel"); k.box((0, .60, -1.68), (.6, .16, .1), "steel", bevel=.02)
    for q in range(7): k.box((0, .86 + q * .045, -1.625), (.40, .015, .01), "under")
    for e in (-1, 1):
        i = len(k.f); k.x = T((e * .16, 1.02, -1.64)); k.lathe([(0, -.012), (.062, -.008), (.07, .0)], "lamp", 14, "z"); k.tag(i, 0, HEAD); k.x = I4; k.lampbox((e * .72, 1.50, .55), (.12, .06, .06), LEFT if e < 0 else RIGHT, "lens_amber"); k.lampbox((e * .72, 1.18, 1.66), (.12, .10, .03), TAIL, "lens_red"); k.box((e * .40, .70, .10), (.34, .03, .5), "steel")
        for q in range(5): k.tube([(e * .305, .92 + q * .06, -.95), (e * .305, .92 + q * .06, -.55)], .008, "under", 4)
    k.tube([(.20, 1.3, -.95), (.20, 1.95, -.95), (.20, 2.0, -.99)], .032, "rust", 9); k.tube([(-.15, 1.3, -.75), (-.15, 1.55, -.75)], .05, "black", 9); k.tube([(0, 1.30, -.30), (0, 1.42, -.02)], .02, "black", 6); k.x = T((0, 1.43, 0), (1.05, 0, 0)); k.torus(.20, .014, "black", 22, 6); k.box((0, 0, 0), (.38, .03, .02), "black"); k.x = I4
    k.box((0, 1.08, .62), (.46, .08, .42), "rexine", bevel=.03); k.box((0, 1.28, .82), (.46, .32, .07), "rexine", bevel=.03); k.tube([(-.42, 1.0, 1.05), (-.42, 2.0, 1.0), (.42, 2.0, 1.0), (.42, 1.0, 1.05)], .03, "black", 8)
    for e in (-1, 1):
        k.truckwheel(e * .58, .36, -1.25, .36, .17, 0, True, False, "cream", 22); k.truckwheel(e * .70, .68, .88, .68, .36, 1, False, False, "cream", 30); i = len(k.f)
        for q in range(18): a = 2 * pi * q / 18; k.x = T((e * .70, .68, .88)) @ Matrix.Rotation(a, 4, "X"); [k.box((s * .085, .685, s * .03), (.17, .035, .035), "tyre", rot=(0, s * .5, 0)) for s in (-1, 1)]
        k.x = I4; k.tag(i, 2 / 8)
    done([k.obj("parts", 38)], "tractor", 1.0)

if group == "bus":
    # The player's coach shell with closed doors, plus plain wheels: one of the "other" buses on the road.
    bpy.ops.import_scene.gltf(filepath=f"{OUT}/bus_body.glb"); keep = bpy.data.objects["shell"]
    for o in list(bpy.data.objects):
        if o is not keep: bpy.data.objects.remove(o)
    keep.name = "body"; keep.data.materials.clear(); keep.data.materials.append(mat("traffic_bus")); k = V(); k.box((0, .40, 0), (2.36, .06, 11.6), "under"); k.box((0, 1.0, .1), (2.3, .9, 10.6), "under")
    for e in (-1, 1): k.tube([(e * 1.10, 3.16, -5.55), (e * 1.42, 3.14, -6.08), (e * 1.50, 2.94, -6.14)], .04, "black", 7); k.box((e * 1.50, 2.66, -6.12), (.25, .56, .15), "black", bevel=.05)
    for w_, z in enumerate((-3.4, 2.95, 4.2)):
        for e in (-1, 1): k.truckwheel(e * 1.08, .5, z, .5, .29, w_, w_ == 0, w_ == 1, "alloy"); k.lathe([(.63, e * .70), (.63, e * 1.25)], "under", 16, "x", (0, .5, z), -.3, pi + .3)
    p = k.obj("parts", 35); bake_ao([p], 1.2, 16, 0.0); export(f"{OUT}/traffic_bus.glb")
