"""Coach body, wheel, cockpit and cabin. blender -b --python build_bus.py -- <models dir> <what>"""
import sys, math, os; sys.path.insert(0, os.path.dirname(__file__)); from mk import *
OUT, what = sys.argv[sys.argv.index("--") + 1:][:2]; reset(); pi = math.pi
AX = (-3.4, 2.95, 4.2)

# Shape and texture charts of each body. Half width, nose, tail, where the roof begins to curl in, that curl (in, up),
# how far the windscreen leans back, side segments; then the charts: z offset, side scale, top edge, front scales.
COACH = dict(W=1.275, nose=-6, tail=6, sh=3.22, curl=(.26, .23), rake=(.50, 1.12, 2.3, 1.7), corner=.42, ns=26, uv=(6.05, 169, 3.55, 240, 236))
MINI = dict(W=1.15, nose=-3.8, tail=3.8, sh=2.70, curl=(.30, .24), rake=(.42, 1.15, 1.75, 1.6), corner=.38, ns=18, uv=(3.9, 215, 3.0, 290, 300))
SLEEPER = dict(COACH, sh=3.62, curl=(.22, .20), uv=(6.05, 162, 3.95, 240, 228))

def body(q=1, S=COACH):
    """Lofted shell. q multiplies density; q=4 is the high-poly source."""
    nc, nf, ns = 7 * q, 12 * q, S["ns"] * q; W, top, (ci, cu), (ra, r0, rh, re_) = S["W"], S["sh"], S["curl"], S["rake"]; zo, ks, y0, kx, ky = S["uv"]
    def prof(y):
        hw = W - .05 * max(0, (y - 1.7) / 1.8) ** 1.5 - .05 * max(0, (.62 - y) / .3) ** 2
        zf = S["nose"] + ra * max(0, (y - r0) / rh) ** re_ + .10 * max(0, (.62 - y) / .3) ** 2 - .03 * math.exp(-((y - .8) / .3) ** 2); return hw, zf, S["tail"] - .10 * max(0, (y - 1.8) / 1.6) ** 1.6 - .07 * max(0, (.6 - y) / .3) ** 2
    def ring(y, inset=0, yy=None):
        hw, zf, zr = prof(y); hw -= inset; zf += inset * 1.6; zr -= inset * 1.2; rf = max(.02, S["corner"] - inset * .5); rr = max(.02, .20 - inset * .3); bow = .17 * max(0, 1 - inset); P = []; Y = yy if yy is not None else y
        for i in range(ns): P.append((hw, Y, zr - rr + (zf + bow + rf - zr + rr) * i / ns))
        for i in range(nc): a = pi / 2 * i / nc; P.append((hw - rf + rf * math.cos(a), Y, zf + bow + rf - rf * math.sin(a)))
        for i in range(nf): x = (hw - rf) * (1 - 2 * i / nf); P.append((x, Y, zf + bow * (x / (hw - rf)) ** 2))
        for i in range(nc): a = pi / 2 * i / nc; P.append((-hw + rf - rf * math.sin(a), Y, zf + bow + rf - rf * math.cos(a)))
        for i in range(ns): P.append((-hw, Y, zf + bow + rf + (zr - rr - zf - bow - rf) * i / ns))
        for i in range(nc): a = pi / 2 * i / nc; P.append((-hw + rr - rr * math.cos(a), Y, zr - rr + rr * math.sin(a)))
        for i in range(nf): P.append((-(hw - rr) * (1 - 2 * i / nf), Y, zr))
        for i in range(nc): a = pi / 2 * i / nc; P.append((hw - rr + rr * math.sin(a), Y, zr - rr + rr * math.cos(a)))
        return P
    ys = np.interp(np.linspace(0, 1, 20 * q + 1), [0, .12, 1], [.32, .5, top]); R = [ring(y) for y in ys]
    for i in range(1, 6 * q + 1): a = pi / 2 * i / (6 * q); R.append(ring(top, ci * (1 - math.cos(a)), top + cu * math.sin(a)))
    for i in range(1, 5 * q + 1): t = i / (5 * q); R.append(ring(top, ci + (1.0 - ci) * t, top + cu + .05 * math.sin(t * pi / 2)))
    N_ = len(R[0]); half = nc // 2
    e = [ns + half, ns + nc + nf + nc - half, 2 * ns + 2 * nc + nf + half, 2 * ns + 3 * nc + 2 * nf + nc - half]
    def chart(j): return "R" if j < e[0] or j >= e[3] else "F" if j < e[1] else "L" if j < e[2] else "B"
    k = Kit(); P = R
    for i in range(len(P) - 1):
        for j in range(N_):
            j2 = (j + 1) % N_; c = chart(j); roof = i >= 20 * q + 3 * q; q4 = [P[i][j2], P[i][j], P[i + 1][j], P[i + 1][j2]]; uv = []
            for x, y, z in q4:
                if roof: u, v = 1500, 1250
                elif c == "L": u, v = (z + zo) * ks, (y0 - y) * ks
                elif c == "R": u, v = (zo - z) * ks, (y0 - y) * ks + 600
                elif c == "F": u, v = 350 - x * kx, 1200 + (y0 - y) * ky
                else: u, v = 1050 + x * kx, 1200 + (y0 - y) * ky
                uv.append((u / 2048, 1 - v / 2048))
            k.f.append([i * N_ + j2, i * N_ + j, (i + 1) * N_ + j, (i + 1) * N_ + j2][::-1]); k.uv.append(uv[::-1]); k.m.append(k.mi("bus_paint"))
    k.v = [p for r in P for p in r]; k.f.append([(len(P) - 1) * N_ + j for j in range(N_)]); k.uv.append([(1500 / 2048, 1 - 1250 / 2048)] * N_); k.m.append(0)
    return k

if what == "body":
    k = body(); shell = k.obj("shell", 50)
    d = Kit()
    # AC pod, roof hatches, belly, arches.
    P = []
    for i in range(9):
        t = i / 8; z = -1.6 + 3.2 * t; hgt = .19 * min(1, math.sin(pi * t) * 2.2); P.append([(x, 3.49 + hgt * (1 - abs(x / .92) ** 5), z) for x in np.linspace(-.92, .92, 13)])
    d.grid(P, "white_paint", flip=False)
    for i in range(4): d.lathe([(.0, .02), (.05, .02), (.16, .0), (.19, .02), (.2, -.03)], "black", 18, "y", (0, 3.685, -1.05 + i * .7))
    for z in (-3.6, 3.2): d.box((0, 3.51, z), (.75, .07, .75), "white_paint", bevel=.03)
    d.box((0, .40, 0), (2.36, .06, 11.6), "black")
    for z in AX:
        for s in (-1, 1): d.lathe([(.63, s * .70), (.63, s * 1.25)], "black", 20, "x", (0, .5, z), 0 - .3, pi + .3); d.box((s * .69, .8, z), (.03, 1.0, 1.3), "black")
    # Mirrors on swept arms.
    for s in (-1, 1):
        d.tube([(s * 1.10, 3.16, -5.55), (s * 1.24, 3.22, -5.86), (s * 1.42, 3.14, -6.08), (s * 1.50, 2.94, -6.14)], [.045, .042, .04, .036], "chrome", 10)
        d.x = T((s * 1.50, 2.66, -6.12), (0, s * -.18, 0)); d.box((0, 0, 0), (.25, .56, .15), "black", bevel=.05); d.box((0, .02, .077), (.21, .48, .006), "mirror", bevel=.002); d.x = Matrix.Identity(4)
    # Wipers: separate objects that turn about their spindles.
    arms = []
    for nm, x0 in (("wiper_l", -1.02), ("wiper_r", .04)):
        q = Kit(); q.lathe([(0, -.03), (.03, -.03), (.035, .02)], "black", 10, "z", (x0, 1.17, -6.055)); q.tube([(x0, 1.17, -6.08), (x0 + .25, 1.20, -6.085), (x0 + .60, 1.215, -6.075)], [.013, .011, .008], "black", 6)
        q.box((x0 + .60, 1.222, -6.066), (.74, .016, .014), "black"); q.box((x0 + .60, 1.222, -6.055), (.74, .008, .012), "tyre"); arms.append(q.obj(nm, 35, origin=(x0, 1.17, -6.055)))
    # Exhaust, tow eye, mud flaps, side steps, roof ladder, aerial.
    d.tube([(-.72, .34, 5.2), (-.72, .33, 5.95), (-.72, .31, 6.10)], [.055, .055, .058], "rim", 14, caps=False); d.lathe([(.048, 0), (0, 0)], "black", 14, "z", (-.72, .32, 6.0))
    for s in (-1, 1): d.box((s * 1.02, .30, 4.92), (.42, .42, .015), "tyre"); d.box((s * 1.02, .30, -2.62), (.36, .40, .015), "tyre")
    d.tube([(.35, .40, 6.02), (.35, .40, 6.09), (.42, .40, 6.09), (.42, .40, 6.02)], .014, "black", 6); d.tube([(.7, 3.48, -4.6), (.72, 4.1, -4.4)], .006, "black", 5)
    d.box((0, .74, -6.055), (.52, .125, .012), "plate", 0, faces="z"); d.poly([(.25, .68, -6.066), (-.25, .68, -6.066), (-.25, .80, -6.066), (.25, .80, -6.066)], "plate", [(0, 0), (1, 0), (1, 1), (0, 1)])
    d.poly([(-.25, .78, 6.02), (.25, .78, 6.02), (.25, .90, 6.02), (-.25, .90, 6.02)], "plate", [(0, 0), (1, 0), (1, 1), (0, 1)])
    for s in (-1, 1): d.box((s * .85, .42, 6.0), (.5, .1, .12), "black", bevel=.03)
    detail = d.obj("detail", 35)
    bake_ao([shell, detail, *arms], 1.6, 32, 0.0); export(OUT + "/bus_body.glb")
    reset(); body(4).obj("coach_high_poly", 50); bpy.ops.wm.save_as_mainfile(filepath=os.path.dirname(os.path.abspath(__file__)) + "/coach_high_poly.blend", compress=True); print("HIGH", sum(len(p.vertices) - 2 for p in bpy.data.objects[0].data.polygons))

if what == "wheel":
    k = Kit()
    prof = [(.30, -.13), (.33, -.155), (.42, -.16), (.475, -.14), (.495, -.115), (.50, -.10)]
    groove = [(.50, -.062), (.487, -.058), (.487, -.05), (.50, -.046), (.50, -.006), (.487, -.004), (.487, .004), (.50, .006), (.50, .046), (.487, .05), (.487, .058), (.50, .062)]
    k.lathe(prof + groove + [(r, -h) for r, h in reversed(prof)], "tyre", 40, "x")
    for i in range(40):  # Shoulder tread blocks
        a = 2 * pi * i / 40
        for s in (-1, 1): k.box((s * .118, .497 * math.cos(a), .497 * math.sin(a)), (.045, .014, .045), "tyre", rot=(a, 0, 0))
    for r, h in ((.36, .1605), (.45, .155)): k.lathe([(r - .006, h - .001), (r, h + .004), (r + .006, h - .002)], "tyre", 36, "x")
    k.lathe([(.305, .13), (.318, .148), (.30, .152), (.285, .12), (.27, .07), (.245, .055), (.17, .10), (.15, .115), (.12, .115), (.115, .17), (.09, .185), (0, .188)], "rim", 36, "x")
    k.lathe([(.31, -.12), (.2, -.1), (0, -.1)], "black", 20, "x")
    for i in range(10):
        a = 2 * pi * i / 10; c = (0, .148 * math.cos(a), .148 * math.sin(a)); k.lathe([(.017, .11), (.017, .14), (.01, .148), (0, .148)], "rim", 6, "x", c)
        a += pi / 10; k.lathe([(0, .083), (.021, .085), (.027, .092)], "black", 10, "x", (0, .212 * math.cos(a), .212 * math.sin(a)))
    o = k.obj("wheel", 38); bake_ao([o], .25, 24); export(OUT + "/bus_wheel.glb")

def narrow(k):
    """The same cockpit squeezed into the mini bus: only the middle of the dash and the space over the driver's head shrink."""
    k.v = [(x - .125 if x > -.16 else x + .125 if x < -1.02 else -.895 + (x + 1.02) * .61 / .86, y if y < 1.9 else 1.9 + (y - 1.9) * .56, z + 2.2) for x, y, z in k.v]

if what in ("cockpit", "mini_cockpit"):
    k = Kit(); DX = .62
    # Dashboard: a profile swept across the cab, curling back around the driver.
    def curl(x): return .16 * math.exp(-((x - 1.12) / .16) ** 2) + .13 * math.exp(-((x - .1) / .16) ** 2) - (.10 if x < -.1 else .10 * max(0, (.1 - x) / .2))
    pr = [(-5.98, 1.18), (-5.93, 1.40), (-5.74, 1.475), (-5.48, 1.50), (-5.32, 1.51), (-5.265, 1.49), (-5.245, 1.45), (-5.20, 1.30), (-5.19, 1.25), (-5.24, 1.20), (-5.36, 1.10), (-5.42, .80)]
    xs = np.linspace(-1.17, 1.17, 40); lo = lambda x: .06 * (1 / (1 + math.exp((x + .05) * 14)))
    k.grid([[(x, y - lo(x) * (y > 1.2), z + curl(x) * min(1, max(0, (z + 5.95) / .45))) for x in xs] for z, y in pr], lambda i, j: "dash_soft" if i < 6 else "wood_trim" if i == 7 else "dash_low", (lambda i, j: (xs[j] * 2, i * .2)), flip=True)
    # Instrument binnacle.
    P = []
    for z, r in ((-5.44, .9), (-5.36, 1.0), (-5.20, 1.0), (-5.185, .97), (-5.20, .94), (-5.27, .93)):
        P.append([(DX + .285 * r * math.cos(a) * (1.02 if abs(math.cos(a)) > .7 else 1), 1.455 + .215 * r * max(-.3, math.sin(a)) ** 1.0, z - .05 * math.sin(a)) for a in np.linspace(-.12, pi + .12, 22)])
    k.grid(P, "dash_soft")
    k.x = T((DX, 1.525, -5.262), (-.42, 0, 0)); k.poly([(-.24, -.12, 0), (.24, -.12, 0), (.24, .12, 0), (-.24, .12, 0)], "gauges", [(0, 0), (1, 0), (1, 1), (0, 1)])
    for e in (-1, 1): k.lathe([(.1015, .001), (.1035, .013), (.108, .012), (.110, .0)], "chrome", 36, "z", (e * .1322, -.0028, 0))   # bezels
    k.box((0, .128, .010), (.50, .016, .03), "dash_soft", bevel=.005); k.box((0, -.126, .010), (.50, .012, .03), "dash_soft", bevel=.005); [k.box((e * .247, 0, .010), (.014, .25, .03), "dash_soft", bevel=.005) for e in (-1, 1)]
    k.x = Matrix.Identity(4)
    # Switch banks either side of the wheel, vents, big red buttons.
    def bank(x, y, z, cols, rows, ry=0):
        k.x = T((x, y, z), (-.32, ry, 0)); k.box((0, 0, 0), (cols * .036 + .02, rows * .05 + .016, .012), "black", bevel=.004)
        for i in range(cols):
            for j in range(rows):
                c = ((i - (cols - 1) / 2) * .036, (j - (rows - 1) / 2) * .05, .010); k.box(c, (.028, .042, .014), "dash", bevel=.004, rot=(.12 * (1 if (i + j) % 3 else -1), 0, 0))
                k.box((c[0], c[1] + .011, .0185), (.010, .006, .002), ("led_green", "led_white", "led_red")[(i * 5 + j * 3) % 7 % 3 if (i + j) % 4 else 0], faces="Z")
        k.x = Matrix.Identity(4)
    bank(.98, 1.375, -5.055, 4, 2, -.55); bank(.26, 1.385, -5.09, 5, 2, .3)
    for i in range(4): k.x = T((.17 + i * .052, 1.285, -5.085), (-.2, .3, 0)); k.lathe([(0, .02), (.014, .02), (.019, .014), (.019, 0)], "red_plastic" if i < 3 else "black", 14, "z"); k.x = Matrix.Identity(4)
    for x, r in ((-.35, 0), (-.85, 0)):
        k.x = T((x, 1.335, -5.268), (-.3, r, 0)); k.lathe([(.075, 0), (.08, .012), (.066, .014), (.06, .004)], "chrome", 28, "z")
        for i in range(-3, 4): k.box((0, i * .017, .006), (2 * math.sqrt(max(0, .06 ** 2 - (i * .017) ** 2)), .004, .012), "black")
        k.lathe([(.06, .001), (0, .001)], "black", 20, "z"); k.x = Matrix.Identity(4)
    # Navigation tablet, ticket machine, radio, handrails, mic.
    k.tube([(.02, 1.42, -5.30), (.02, 1.50, -5.22)], .014, "black"); k.x = T((.02, 1.60, -5.20), (-.22, .42, 0)); k.box((0, 0, 0), (.34, .225, .022), "black", bevel=.01); k.poly([(-.155, -.098, .0118), (.155, -.098, .0118), (.155, .098, .0118), (-.155, .098, .0118)], "screen_nav", [(0, 0), (1, 0), (1, 1), (0, 1)]); k.x = Matrix.Identity(4)
    k.x = T((-.28, 1.18, -4.86), (0, .3, 0)); k.box((0, 0, 0), (.30, .16, .26), "dash_light", bevel=.03); k.box((0, .1, -.02), (.24, .05, .18), "black", bevel=.015, rot=(.3, 0, 0)); k.box((0, .128, -.02), (.18, .004, .1), "screen_blue", rot=(.3, 0, 0), faces="Y"); k.x = Matrix.Identity(4)
    k.tube([(-.28, .86, -4.8), (-.28, 1.15, -4.84)], .035, "black")
    k.tube([(-.52, .8, -4.7), (-.52, 1.35, -4.7), (-.58, 1.42, -4.72), (-1.05, 1.42, -5.0), (-1.12, 1.38, -5.05), (-1.12, .8, -5.05)], .02, "yellow", 10)
    k.tube([(-1.08, .8, -4.55), (-1.08, 3.2, -4.55)], .02, "yellow", 10); k.tube([(-.42, .9, -3.95), (-.42, 3.3, -3.95)], .02, "yellow", 10)
    # Gear lever in a leather boot, parking brake, pedals, floor mat.
    k.lathe([(.075, 0), (.070, .02), (.050, .07), (.030, .13), (.016, .17)], "seat_side", 14, "y", (.24, .97, -4.62)); k.box((.24, .92, -4.60), (.24, .12, .46), "dash_low", bevel=.03); k.tube([(.24, 1.12, -4.62), (.25, 1.30, -4.66)], .009, "chrome", 8); k.sphere((.25, 1.325, -4.665), (.026, .034, .026), "wheel_rim", 12, 8); k.lathe([(.022, 0), (.024, .05), (.018, .07), (0, .07)], "led_red", 10, "y", (.18, .98, -4.45))
    for x, w in ((.42, .07), (.60, .08), (.80, .06)): k.box((x, .985, -5.36), (w, .11, .018), "tyre", bevel=.006, rot=(-.7, 0, 0)); k.tube([(x, 1.0, -5.38), (x, 1.12, -5.50)], .010, "alu", 6)
    k.box((.62, .862, -4.95), (.62, .010, .75), "tyre", bevel=.004)
    # A marigold garland over the windscreen.
    for q in range(46):
        t = q / 45; x = -1.02 + 2.04 * t; y = 3.075 - .14 * math.sin(pi * (t * 3 % 1)); k.sphere((x, y, -5.335 + .10 * abs(x) ** 2), (.024, .022, .024), "marigold" if q % 5 else "yellow", 6, 4)
    # Pillars, header, visor, window sills.
    for s in (-1, 1): k.tube([(s * 1.19, 1.15, -5.62), (s * 1.18, 2.1, -5.52), (s * 1.10, 3.05, -5.22)], [.055, .05, .06], "headliner", 10)
    k.box((0, 3.20, -5.12), (2.3, .22, .5), "headliner", bevel=.05); k.box((DX, 2.985, -5.30), (.8, .20, .015), "visor", bevel=.004, rot=(.18, 0, 0))
    k.box((0, 2.99, -5.12), (.42, .15, .05), "black", bevel=.02, rot=(.2, 0, 0)); k.box((0, 2.985, -5.092), (.38, .11, .004), "mirror", faces="Z", rot=(.2, 0, 0))
    k.box((1.17, 1.30, -4.9), (.13, .5, 1.5), "dash_low", bevel=.04); k.box((1.12, 1.575, -4.85), (.12, .06, 1.3), "seat_side", bevel=.025)
    k.box((0, .83, -5.2), (2.3, .05, 1.6), "vinyl")
    if what[0] == "m": narrow(k)
    main = k.obj("cockpit", 40)
    w = Kit(); w.torus(.235, .0175, "wheel_rim", 56, 12)
    w.lathe([(0, .018), (.045, .016), (.066, .006), (.074, -.008), (.070, -.032), (.03, -.05), (.03, -.14)], "dash_soft", 28, "z")
    for a in (pi * 1.08, -pi * .08, pi * 1.5):
        w.x = Euler((0, 0, a), "XYZ").to_matrix().to_4x4(); w.grid([[(x, y * (1.25 - x * 2.2), z - .012 + (.22 - x) * .03) for y, z in ((-.028, -.008), (-.022, .006), (.022, .006), (.028, -.008), (0, -.014), (-.028, -.008))] for x in np.linspace(.055, .228, 6)], "dash", flip=False); w.box((.15, 0, .004), (.085, .02, .006), "chrome", bevel=.003)
    w.x = Matrix.Identity(4); w.poly([(-.02, -.018, .0190), (0, .026, .0190), (0, -.006, .0190)], "chrome"); w.poly([(.02, -.018, .0190), (0, -.006, .0190), (0, .026, .0190)], "chrome")
    for s in (-1, 1):
        for i in range(3): w.box((s * (.10 + .0 * i), -.012 + i * .012, .009), (.016, .008, .005), "black")
    wheel = w.obj("steering", 40)
    n = Kit(); n.poly([(-.0028, -.012, 0), (.0028, -.012, 0), (.0010, .078, 0), (-.0010, .078, 0)], "led_red"); n.lathe([(.009, 0), (.008, .003), (0, .003)], "black", 12, "z"); needle = n.obj("needle", 40); needle.data.color_attributes.new("AO", "FLOAT_COLOR", "CORNER"); merge_flat(needle)
    lk = Kit(); lk.box((0, 0, 0), (.205, .135, .032), "dash", bevel=.008); lk.box((0, 0, .0165), (.185, .115, .001), "black"); lk.lathe([(.024, .016), (.024, .022), (.019, .025), (0, .025)], "chrome", 28, "z", (-.045, -.006, 0)); lk.box((-.045, -.006, .0252), (.004, .017, .001), "black"); lk.box((.052, -.008, .017), (.036, .062, .003), "chrome", bevel=.001); lk.box((-.045, .022, .0172), (.002, .008, .001), "white_paint", faces="Z"); lock = lk.obj("lock", 40)
    ky = Kit(); ky.box((0, 0, .006), (.0025, .010, .022), "chrome"); ky.box((0, 0, .020), (.009, .016, .010), "chrome", bevel=.002); ky.box((0, 0, .038), (.011, .036, .030), "black", bevel=.004); ky.tube([(0, -.016 - .012 * (1 - math.cos(a)), .044 + .012 * math.sin(a)) for a in np.linspace(0, 2 * pi, 17)], .0012, "chrome", 6); ky.box((0, -.060, .046), (.004, .044, .020), "led_red", bevel=.0018); key_ = ky.obj("key", 40)
    pb = Kit(); pb.box((0, 0, .028), (.009, .011, .056), "chrome", bevel=.002); pb.box((0, 0, .064), (.030, .026, .026), "yellow", bevel=.007); park = pb.obj("park", 40); bake_ao([lock, key_, park], .03, 16)
    bake_ao([main], .5, 40); bake_ao([wheel], .1, 16); export(OUT + ("/mini_cockpit.glb" if what[0] == "m" else "/bus_cockpit.glb"))

class Rods(Kit):
    def tube(s, path, r, m, n=8, caps=True):
        """Long rods get extra rings, because the shade is baked at the corners only."""
        if isinstance(r, (list, tuple)): return super().tube(path, r, m, n, caps)
        out = [path[0]]
        for a, b in zip(path, path[1:]): q = max(1, min(7, int(math.dist(a, b) / .35))); out += [tuple(a[i] + (b[i] - a[i]) * t / q for i in range(3)) for t in range(1, q + 1)]
        super().tube(out, r, m, n, caps)
F = .84; se = lambda a, q: math.copysign(abs(a) ** q, a)
def pad(rows, n, m, caps=True):
    """Upholstery: rounded sections (centre y, z, half width, half thickness, wing, tilt) joined along the pad."""
    P = []
    for y, z, hw, th, wing, tilt in rows:
        r = []
        for j in range(n):
            a = 2 * pi * (j + .5) / n; u = hw * se(math.cos(a), .55); t = th * se(math.sin(a), .6); t += wing * max(0, math.sin(a)) ** .5 * abs(u / hw) ** 3; r.append((u, y + t * math.cos(tilt), z - t * math.sin(tilt)))
        P.append(r)
    k.grid(P, m, wrap=True)
    if caps: k.poly(P[0][::-1], m(0, 0) if callable(m) else m); k.poly(P[-1], m(len(P) - 2, 0) if callable(m) else m)
def seat(x, z, driver=False, n=14, aisle=0, size=1.):
    k.x = T((x, F, z), scale=(size, 1, 1)); mid = lambda j: 1 <= j <= n // 2 - 2
    pad([(.385, -.245, .185, .02, 0, 0), (.395, -.235, .20, .045, .0, 0), (.395, -.19, .212, .062, .012, 0), (.385, -.05, .215, .062, .022, 0), (.375, .10, .215, .060, .022, 0), (.375, .20, .205, .05, .01, 0)], n, lambda i, j: "seat_print" if mid(j) and i > 0 else "seat_side")
    B = [(.40, .215, .19, .045, .01, 1.45), (.46, .222, .215, .058, .028, 1.45), (.60, .232, .218, .058, .040, 1.44), (.74, .252, .215, .054, .040, 1.42), (.88, .280, .205, .050, .036, 1.40), (.99, .303, .185, .050, .030, 1.38), (1.00, .305, .178, .052, .030, 1.38), (1.12, .325, .168, .055, .032, 1.37), (1.21, .342, .150, .046, .016, 1.36), (1.235, .348, .125, .024, 0, 1.36)]
    def back(i, j):
        front = j < n // 2
        if i >= 6: return "headcover" if not driver else "seat_side"
        return ("seat_print" if mid(j) else "seat_side") if front else "seat_shell"
    pad(B, n, back)
    if not driver:
        k.box((0, .63, .312), (.30, .20, .022), "seat_side", bevel=.008, rot=(.10, 0, 0)); k.tube([(-.15, .735, .325), (.15, .735, .325)], .006, "alu", 5, caps=False)   # magazine pocket
        k.tube([(-.13, .97, .345), (-.13, 1.00, .385), (.13, 1.00, .385), (.13, .97, .345)], .011, "step_edge", 6, caps=False)   # grab rail on the back
        for q in (-.12, .12): k.box((q, .165, .02), (.035, .33, .05), "alu", bevel=.01)
        k.box((0, .02, .02), (.30, .02, .32), "alu", bevel=.006); k.box((0, .325, 0), (.36, .03, .40), "seat_shell")
        if aisle: k.tube([(aisle * .238, .40, .20), (aisle * .238, .585, .18), (aisle * .238, .60, .13), (aisle * .238, .60, -.13), (aisle * .238, .575, -.155)], [.014, .016, .024, .024, .016], "seat_side", 7)
    else:
        k.box((0, .17, .02), (.34, .30, .36), "seat_shell", bevel=.03); k.box((.10, .33, -.02), (.02, .05, .30), "alu")
        for q in range(5): k.box((0, .07 + q * .05, .02), (.37 - .02 * (q % 2), .035, .39 - .02 * (q % 2)), "tyre", bevel=.012)   # air suspension bellows
        k.tube([(.235, 1.02, .30), (.20, .92, .20), (.0, .62, .14), (-.21, .43, .10)], .004, "tyre", 4); [k.tube([(e * .25, .60, .20), (e * .25, .60, -.12)], .026, "seat_side", 8) for e in (-1, 1)]
    k.x = Matrix.Identity(4)

if what == "cabin":
    k = Rods()
    Z0, Z1 = -3.72, 5.72; L = Z1 - Z0; ZM = (Z0 + Z1) / 2
    # Floor: speckled vinyl, a darker aisle with yellow edges, coved skirting, wheel boxes.
    k.box((0, F - .02, .4), (2.40, .04, 10.7), "vinyl")
    for e in (-1, 1):
        k.box((e * .245, F + .003, ZM), (.022, .006, L), "step_edge", faces="xXY"); k.grid([[(e * 1.10, F, z), (e * 1.15, F + .02, z), (e * 1.17, F + .07, z)] for z in (Z0, Z1)], "panel_dark", flip=e < 0)
        # Side wall below the windows: lower kick panel, grab strip, upper panel, sill and heater duct.
        W = [(1.17, F + .07, "panel_dark"), (1.17, F + .30, "panel_dark"), (1.155, F + .31, "alu"), (1.155, F + .335, "alu"), (1.175, F + .345, "panel"), (1.18, 1.70, "panel"), (1.14, 1.755, "panel_dark"), (1.15, 1.80, "panel_dark"), (1.235, 1.815, "panel_dark")]
        k.grid([[(e * x, y, z) for z in np.linspace(Z0, Z1, 9)] for x, y, _ in W], lambda i, j: W[i][2], flip=e < 0)
        k.tube([(e * 1.12, F + .13, Z0 + .1), (e * 1.12, F + .13, Z1 - .5)], .035, "alu", 8)
        # Pillars between the panes, gathered curtains tied back beside them, the rail they hang from.
        PZ = [-2.55 + 1.42 * q for q in range(6)]
        for q, z in enumerate(PZ): k.box((e * 1.215, 2.33, z), (.035, 1.10, .085), "panel", bevel=.014)
        k.tube([(e * 1.165, 2.70, Z0 + .3), (e * 1.165, 2.70, Z1 - .1)], .009, "alu", 6)
        for z in PZ:
            for side in (-1, 1):
                P = []
                for t in np.linspace(0, 1, 9):
                    y = 2.70 - t * .92; tie = .55 + .45 * abs(t - .62) / .62 if t < .62 else .55 + .35 * (t - .62) / .38; w = .17 * tie; P.append([(e * (1.165 - .020 * math.cos(u * pi * 7) * tie), y, z + side * (.045 + w * u + .03 * (1 - tie))) for u in np.linspace(0, 1, 15)])
                k.grid(P, "curtain", flip=(side * e) > 0)
                k.box((e * 1.158, 2.70 - .62 * .92, z + side * .09), (.050, .035, .11), "step_edge", bevel=.012)
        # Luggage rack: closed underside with a service duct, open front with a rail.
        R = [(1.20, 2.76, "panel"), (1.06, 2.735, "panel"), (.86, 2.745, "panel"), (.80, 2.77, "panel_dark"), (.775, 2.81, "panel_dark"), (.785, 2.85, "panel_dark"), (.83, 2.845, "panel_dark"), (1.22, 2.80, "panel_dark")]
        k.grid([[(e * x, y, z) for z in np.linspace(Z0 + .15, Z1 - .15, 12)] for x, y, _ in R], lambda i, j: R[i][2], flip=e < 0)
        k.tube([(e * .79, 2.93, Z0 + .15), (e * .79, 2.93, Z1 - .15)], .011, "alu", 7); k.box((e * .835, 2.752, ZM), (.028, .010, L - .5), "cabin_light", faces="yxX")
        for z in np.arange(Z0 + .15, Z1, .94): k.tube([(e * .79, 2.84, z), (e * .79, 2.93, z), (e * .86, 3.17, z)], .009, "alu", 6, caps=False)
        # Air vents, reading lamps, call button and speaker above each pair of seats.
        for i in range(10):
            z = -2.95 + i * .87 - .12; k.box((e * .96, 2.732, z), (.17, .012, .34), "panel_dark", bevel=.005)
            for q in (-.11, .11):
                k.lathe([(.034, -.002), (.030, -.012), (.022, -.010), (.0, -.004)], "seat_shell", 12, "y", (e * .925, 2.727, z + q)); k.box((e * .925, 2.718, z + q), (.05, .003, .006), "alu"); k.lathe([(.018, 0), (.014, -.007), (0, -.007)], "cabin_light", 8, "y", (e * 1.0, 2.727, z + q))
            k.box((e * 1.0, 2.724, z), (.022, .004, .022), "led_green", faces="y")
    # Bags on the racks.
    rnd = np.random.default_rng(8)
    for e in (-1, 1):
        z = Z0 + .5
        while z < Z1 - .7:
            w = rnd.uniform(.34, .6); hgt = rnd.uniform(.17, .25); m = ("bag_a", "bag_b", "bag_c")[rnd.integers(3)]
            if rnd.random() < .62:
                k.x = T((e * 1.01, 2.83, z + w / 2), (0, rnd.uniform(-.12, .12), 0)); pad_ = [(hgt / 2 * a, (q - .5) * w * .98, .16 * b, hgt / 2 * b) for q, a, b in ((0, 1, .55), (.06, 1, .92), (.3, 1.03, 1), (.7, 1.03, 1), (.94, 1, .92), (1, 1, .55))]
                k.grid([[(hw * se(math.cos(a), .5), y + th * se(math.sin(a), .5), zz) for a in np.linspace(0, 2 * pi, 13)[:-1]] for y, zz, hw, th in pad_], m, wrap=True); k.tube([(-e * .10, hgt * .95, -.08), (-e * .13, hgt * 1.12, 0), (-e * .10, hgt * .95, .08)], .010, "black", 5, caps=False); k.x = Matrix.Identity(4)
            z += w + rnd.uniform(.08, .5)
    # Curved headliner with a lit centre panel, emergency hatch and round speakers.
    H = [(-1.24, 3.02), (-1.17, 3.17), (-1.02, 3.27), (-.80, 3.315), (-.42, 3.33), (-.40, 3.312), (0, 3.318), (.40, 3.312), (.42, 3.33), (.80, 3.315), (1.02, 3.27), (1.17, 3.17), (1.24, 3.02)]
    k.grid([[(x, y, z) for x, y in H] for z in np.linspace(-4.75, Z1, 13)], lambda i, j: "panel" if j in (5, 6) else "headliner")
    for e in (-1, 1): k.box((e * .455, 3.316, ZM), (.045, .012, L - .4), "cabin_light", faces="yxX")
    for z in (-1.2, 2.6): k.box((0, 3.305, z), (.62, .02, .62), "panel", bevel=.012); k.tube([(-.12, 3.29, z - .2), (-.12, 3.265, z - .2), (.12, 3.265, z - .2), (.12, 3.29, z - .2)], .008, "led_red", 5)
    # Rear wall with shelf, front partition behind the driver with a glass pane, clock and passenger display.
    k.box((0, 1.35, 5.76), (2.36, 1.1, .05), "panel"); k.box((0, 1.90, 5.70), (2.3, .04, .22), "panel_dark", bevel=.012); k.box((0, 3.10, 5.76), (2.3, .5, .05), "panel")
    k.box((.70, 1.28, -3.69), (.96, .86, .045), "panel", bevel=.012); k.tube([(.215, F, -3.69), (.215, 2.98, -3.69)], .019, "step_edge", 9); k.tube([(1.16, 1.7, -3.69), (1.16, 2.98, -3.69)], .014, "alu", 7); k.tube([(.215, 1.74, -3.69), (1.16, 1.74, -3.69)], .014, "alu", 7); k.tube([(.215, 2.60, -3.69), (1.16, 2.60, -3.69)], .012, "alu", 7)
    k.poly([(.23, 1.75, -3.69), (1.15, 1.75, -3.69), (1.15, 2.59, -3.69), (.23, 2.59, -3.69)], "clear_glass")
    k.box((-.70, 1.18, -3.69), (.90, .66, .045), "panel", bevel=.012); k.tube([(-.26, F, -3.69), (-.26, 3.30, -3.69)], .019, "step_edge", 9); k.tube([(-.26, 1.56, -3.69), (-1.14, 1.56, -3.69)], .018, "step_edge", 8)
    for x, z in ((-.265, .53), (.265, 2.27)): k.tube([(x, 1.55, z + .30), (x, 3.31, z + .30)], .016, "alu", 8)
    for e in (-1, 1):   # hand rail with straps along the aisle
        k.tube([(e * .33, 3.05, -3.3), (e * .33, 3.05, 5.3)], .014, "alu", 7)
        for z in np.arange(-3.0, 5.2, 1.74): k.tube([(e * .33, 3.05, z), (e * .33, 3.32, z)], .010, "alu", 6, caps=False)
        for z in np.arange(-2.4, 5.0, .87): k.box((e * .33, 2.985, z), (.022, .11, .006), "seat_side"); k.x = T((e * .33, 2.885, z)) @ Matrix.Rotation(pi / 2, 4, "Y"); k.torus(.048, .008, "seat_shell", 10, 5); k.x = Matrix.Identity(4)
    k.box((0, 3.18, -3.72), (.86, .17, .05), "black", bevel=.01)
    k.lathe([(.055, 0), (.055, .30), (.045, .345), (.018, .355), (.018, .39), (0, .39)], "red_plastic", 14, "y", (-1.02, .90, -3.52)); k.box((-1.02, 1.30, -3.52), (.05, .03, .10), "black"); k.box((-.62, 1.36, -3.655), (.26, .18, .05), "white_paint", bevel=.012); k.box((-.62, 1.36, -3.629), (.10, .03, .002), "red_plastic"); k.box((-.62, 1.36, -3.629), (.03, .10, .002), "red_plastic")
    for i in range(10):
        for x, a in ((-.96, 0), (-.50, 1), (.50, -1), (.96, 0)): seat(x, -2.95 + i * .87, aisle=a)
    seat(.62, -4.18, True, 16)
    o = k.obj("cabin", 44); bake_ao([o], .9, 24); export(OUT + "/bus_cabin.glb")

# --- Mini bus and sleeper coach -----------------------------------------------
def wheels_well(d, axles, r, x0, x1, inner):
    for z in axles:
        for s in (-1, 1): d.lathe([(r + .13, s * x0), (r + .13, s * x1)], "black", 20, "x", (0, r, z), -.3, pi + .3); d.box((s * x0, r + .3, z), (.03, 1.0, 2.6 * r), "black")
def wipers(at, y, z, w):
    out = []
    for nm, x0 in at:
        q = Kit(); q.lathe([(0, -.03), (.03, -.03), (.035, .02)], "black", 10, "z", (x0, y, z)); q.tube([(x0, y, z - .025), (x0 + w * .42, y + .03, z - .03), (x0 + w, y + .045, z - .02)], [.013, .011, .008], "black", 6)
        q.box((x0 + w, y + .052, z - .011), (w * 1.2, .016, .014), "black"); q.box((x0 + w, y + .052, z), (w * 1.2, .008, .012), "tyre"); out.append(q.obj(nm, 35, origin=(x0, y, z)))
    return out
def plates(d, front, rear):
    (y, z) = front; d.box((0, y, z + .011), (.52, .125, .012), "plate", 0, faces="z"); d.poly([(.25, y - .06, z), (-.25, y - .06, z), (-.25, y + .06, z), (.25, y + .06, z)], "plate", [(0, 0), (1, 0), (1, 1), (0, 1)])
    (y, z) = rear; d.poly([(-.25, y - .06, z), (.25, y - .06, z), (.25, y + .06, z), (-.25, y + .06, z)], "plate", [(0, 0), (1, 0), (1, 1), (0, 1)])

if what == "mini_body":
    shell = body(1, MINI).obj("shell", 50); d = Kit(); d.box((0, .42, 0), (2.10, .06, 7.2), "black"); wheels_well(d, (-2.75, 1.55), .42, .62, 1.12, .8)
    # Luggage carrier on the roof, with the ladder that leads up to it.
    for x in (-.88, .88): d.tube([(x, 3.02, -1.7), (x, 3.02, 3.2)], .018, "galv", 8); d.tube([(x, 3.22, -1.7), (x, 3.22, 3.2)], .018, "galv", 8)
    for z in (-1.7, 3.2): d.tube([(-.88, 3.22, z), (.88, 3.22, z)], .018, "galv", 8)
    for z in np.linspace(-1.7, 3.2, 8):
        d.tube([(-.88, 3.02, z), (.88, 3.02, z)], .014, "galv", 6)
        for x in (-.88, .88): d.tube([(x, 2.93, z), (x, 3.22, z)], .013, "galv", 6, caps=False)
    for x in np.linspace(-.66, .66, 5): d.box((x, 3.036, .75), (.09, .014, 4.85), "timber", bevel=.004)
    for x in (.45, .82): d.tube([(x, .72, 3.93), (x, 2.5, 3.90), (x, 3.05, 3.72), (x, 3.22, 3.45), (x, 3.22, 3.2)], .017, "galv", 8); [d.tube([(x, y, 3.80), (x, y, 3.92)], .012, "galv", 6, caps=False) for y in (.85, 1.55, 2.3)]
    for q in range(8): d.tube([(.45, .82 + q * .27, 3.925 - max(0, q - 6) * .05), (.82, .82 + q * .27, 3.925 - max(0, q - 6) * .05)], .013, "galv", 6, caps=False)
    # Mirrors, bumpers, exhaust, flaps, aerial.
    for s in (-1, 1):
        d.tube([(s * 1.08, 1.62, -3.35), (s * 1.24, 1.70, -3.62), (s * 1.34, 1.86, -3.74)], [.024, .022, .020], "black", 8); d.tube([(s * 1.06, 2.42, -3.10), (s * 1.24, 2.36, -3.58), (s * 1.34, 2.22, -3.74)], [.024, .022, .020], "black", 8)
        d.x = T((s * 1.34, 2.04, -3.74), (0, s * -.18, 0)); d.box((0, 0, 0), (.21, .40, .11), "black", bevel=.045); d.box((0, .01, .057), (.175, .34, .005), "mirror", bevel=.002); d.x = Matrix.Identity(4)
        d.box((s * .93, .34, 2.22), (.40, .36, .015), "tyre"); d.box((s * .93, .34, -2.12), (.34, .32, .015), "tyre")
    P = []
    for y, o in ((.36, .0), (.38, .05), (.46, .07), (.60, .07), (.66, .05), (.67, .0)): P.append([(x, y, -3.80 + .17 * (abs(x) / .8) ** 2 * min(1, (.8 / max(.8, abs(x))) ** 2) + max(0, abs(x) - .8) ** 2 * 1.9 - o) for x in np.linspace(-1.12, 1.12, 21)])
    d.grid(P, "bag_a", flip=True); d.box((0, .48, 3.84), (2.12, .20, .10), "bag_a", bevel=.03)
    d.tube([(.62, .33, 2.6), (.62, .32, 3.85), (.62, .30, 3.96)], [.036, .036, .038], "rim", 12, caps=False); d.lathe([(.033, 0), (0, 0)], "black", 12, "z", (.62, .31, 3.88))
    d.tube([(-.7, 2.9, -2.9), (-.72, 3.5, -2.7)], .005, "black", 5); plates(d, (.52, -3.875), (.66, 3.895))
    for s in (-1, 1): d.lathe([(.05, 0), (.055, .02), (.05, .035), (0, .04)], "yellow", 12, "y", (s * .75, 2.955, -2.9))
    arms = wipers((("wiper_l", -.92), ("wiper_r", .04)), 1.20, -3.855, .50); detail = d.obj("detail", 35); bake_ao([shell, detail, *arms], 1.4, 32, 0.0); export(OUT + "/mini_body.glb")

if what == "sleeper_body":
    shell = body(1, SLEEPER).obj("shell", 50); d = Kit(); d.box((0, .40, 0), (2.36, .06, 11.6), "black"); wheels_well(d, (-3.4, 3.1), .5, .70, 1.25, .8)
    # Two flat roof units with louvres, cap over the windscreen with marker lamps.
    for zc in (-2.3, 2.6):
        P = [[(x, 3.86 + .15 * min(1, math.sin(pi * t) * 3.0) * (1 - abs(x / .95) ** 7), zc - 1.15 + 2.3 * t) for x in np.linspace(-.95, .95, 13)] for t in np.linspace(0, 1, 9)]; d.grid(P, "white_paint", flip=False)
        for i in range(2): d.lathe([(.0, .02), (.05, .02), (.17, .0), (.21, .02), (.22, -.03)], "black", 18, "y", (0, 4.015, zc - .45 + i * .9))
        for i in range(6): d.box((.72, 4.0, zc - .5 + i * .2), (.22, .012, .05), "black"); d.box((-.72, 4.0, zc - .5 + i * .2), (.22, .012, .05), "black")
    for x in (-.8, -.27, .27, .8): d.box((x, 3.70, -5.34 + .10 * x * x), (.13, .045, .06), "yellow", bevel=.015)
    for s in (-1, 1):
        d.tube([(s * 1.12, 2.98, -5.52), (s * 1.30, 3.06, -5.86), (s * 1.46, 2.92, -6.10), (s * 1.50, 2.72, -6.14)], [.045, .042, .04, .036], "black", 10)
        d.x = T((s * 1.50, 2.44, -6.12), (0, s * -.18, 0)); d.box((0, 0, 0), (.25, .60, .15), "black", bevel=.05); d.box((0, .10, .077), (.21, .32, .006), "mirror", bevel=.002); d.box((0, -.18, .077), (.21, .16, .006), "mirror", bevel=.002); d.x = Matrix.Identity(4)
        d.box((s * 1.02, .30, 3.80), (.42, .42, .015), "tyre"); d.box((s * 1.02, .30, -2.62), (.36, .40, .015), "tyre"); d.box((s * .85, .42, 6.0), (.5, .1, .12), "black", bevel=.03)
        for z in (-2.0, -.6, .8, 2.0, 4.6): d.box((s * 1.279, 1.36, z), (.012, .035, .09), "yellow", bevel=.004)
    d.tube([(-.72, .34, 5.2), (-.72, .33, 5.95), (-.72, .31, 6.10)], [.055, .055, .058], "rim", 14, caps=False); d.lathe([(.048, 0), (0, 0)], "black", 14, "z", (-.72, .32, 6.0))
    d.tube([(.35, .40, 6.02), (.35, .40, 6.09), (.42, .40, 6.09), (.42, .40, 6.02)], .014, "black", 6); plates(d, (.74, -6.066), (.84, 6.02))
    arms = wipers((("wiper_l", -1.02), ("wiper_r", .04)), 1.17, -6.055, .60); detail = d.obj("detail", 35); bake_ao([shell, detail, *arms], 1.6, 32, 0.0); export(OUT + "/sleeper_body.glb")

def curtain(x, z0, z1, y0, y1, side, folds=9):
    """Gathered cloth hanging along the aisle or at a window."""
    n = folds * 3; P = [[(x + side * .022 * math.cos(u * pi * folds * 2) * (.6 + .4 * t), y1 - (y1 - y0) * t, z0 + (z1 - z0) * (u + .01 * math.sin(t * 9 + u * 20))) for u in np.linspace(0, 1, n)] for t in np.linspace(0, 1, 5)]; [k.grid([[(px + o, py, pz) for px, py, pz in r] for r in P], "curtain", flip=o < 0) for o in (.008, -.008)]   # Both sides, a little apart so that they do not shade each other

if what == "mini_cabin":
    k = Rods(); Z0, Z1 = -1.42, 3.62; W = 1.045; ZM = (Z0 + Z1) / 2; L = Z1 - Z0; PZ = {-1: [-.12, .88, 1.88, 2.88], 1: [-1.12, -.12, .88, 1.88, 2.88]}
    k.box((0, F - .02, 1.25), (2.2, .04, 4.9), "vinyl"); k.box((.55, F - .02, -1.7), (1.1, .04, 1.1), "vinyl")
    for y, z in ((.62, -1.66), (.40, -1.66)): k.box((-.80 - (.62 - y) * .5, y, z), (.62, .05, .86), "vinyl"); k.box((-1.09 + (y - .40) * .5, y + .012, z), (.03, .035, .86), "step_edge")
    k.box((-.49, .62, -1.66), (.03, .46, .92), "panel_dark"); k.box((-.80, .62, -1.215), (.62, .46, .03), "panel_dark"); k.box((-.80, .62, -2.11), (.62, .46, .03), "panel_dark")
    for e in (-1, 1):
        a = Z0 if e > 0 else -1.16; prof_ = [(W, F, "panel_dark"), (W + .02, F + .05, "panel_dark"), (W + .02, F + .30, "panel_dark"), (W + .01, F + .31, "alu"), (W + .01, F + .335, "alu"), (W + .03, F + .345, "panel"), (W + .035, 1.50, "panel"), (W - .005, 1.545, "panel_dark"), (W + .005, 1.585, "panel_dark"), (W + .085, 1.60, "panel_dark")]
        k.grid([[(e * x, y, z) for z in np.linspace(a, Z1, 9)] for x, y, _ in prof_], lambda i, j: prof_[i][2], flip=e < 0)
        for z in PZ[e]:
            k.box((e * 1.085, 2.02, z), (.035, .86, .08), "panel", bevel=.012)
            for side in (-1, 1):
                P = []
                for t in np.linspace(0, 1, 8):
                    y = 2.36 - t * .74; tie = .6 + .4 * abs(t - .6) / .6; w = .11 * tie; P.append([(e * (1.05 - .016 * math.cos(u * pi * 5) * tie), y, z + side * (.04 + w * u)) for u in np.linspace(0, 1, 11)])
                k.grid(P, "curtain", flip=(side * e) > 0)
        k.tube([(e * 1.045, 2.36, a + .1), (e * 1.045, 2.36, Z1 - .1)], .008, "alu", 6)
        # Open parcel rack of tubes with a net-like floor, and a lamp strip under it.
        k.tube([(e * .74, 2.42, a + .1), (e * .74, 2.42, Z1 - .1)], .013, "alu", 7); k.tube([(e * .90, 2.40, a + .1), (e * .90, 2.40, Z1 - .1)], .009, "alu", 6); k.box((e * .82, 2.405, (a + Z1) / 2), (.34, .008, Z1 - a - .25), "panel_dark"); k.tube([(e * .74, 2.50, a + .1), (e * .74, 2.50, Z1 - .1)], .010, "alu", 7)
        for z in np.arange(a + .15, Z1, .8): k.tube([(e * .74, 2.42, z), (e * .74, 2.50, z), (e * .82, 2.73, z)], .009, "alu", 6, caps=False)
        k.tube([(e * .30, 2.62, a + .2), (e * .30, 2.62, Z1 - .3)], .013, "step_edge", 7)
        for z in np.arange(a + .4, Z1 - .3, 1.1): k.tube([(e * .30, 2.62, z), (e * .30, 2.80, z)], .009, "alu", 6, caps=False)
    H = [(-1.10, 2.44), (-1.06, 2.60), (-.92, 2.74), (-.66, 2.80), (0, 2.82), (.66, 2.80), (.92, 2.74), (1.06, 2.60), (1.10, 2.44)]; k.grid([[(x, y, z) for x, y in H] for z in np.linspace(-2.75, Z1, 9)], "headliner")
    for z in (-.6, .9, 2.4): k.lathe([(.11, 0), (.10, -.025), (.07, -.035), (0, -.035)], "cabin_light", 18, "y", (0, 2.815, z)); k.lathe([(.125, .005), (.125, -.012), (.108, -.014)], "alu", 18, "y", (0, 2.815, z))
    for z in (-1.0, .2, 1.6, 2.9):   # Little fans, as every Indian mini bus has.
        e = 1 if int(z * 10) % 4 else -1; k.x = T((e * .62, 2.66, z), (0, e * .9, 0)); k.torus(.085, .005, "alu", 18, 5); [k.box((0, .042, .0), (.03, .075, .006), "seat_shell", rot=(0, 0, 0)) for _ in (0,)]; k.box((.037, -.022, 0), (.075, .03, .006), "seat_shell", rot=(0, 0, -.5)); k.box((-.037, -.022, 0), (.075, .03, .006), "seat_shell", rot=(0, 0, .5)); k.sphere((0, 0, -.015), (.026, .026, .03), "black", 10, 6); k.tube([(0, 0, -.03), (0, .14, -.05)], .008, "black", 6); k.x = Matrix.Identity(4)
    k.box((0, 1.25, 3.66), (2.12, .86, .04), "panel"); k.box((0, 1.66, 3.60), (2.08, .03, .18), "panel_dark", bevel=.01); k.box((0, 2.62, 3.62), (2.1, .36, .04), "panel")
    k.box((.55, 1.24, -1.44), (.92, .80, .04), "panel", bevel=.012); k.tube([(.09, F, -1.44), (.09, 2.80, -1.44)], .018, "step_edge", 9); k.tube([(.09, 1.95, -1.44), (1.06, 1.95, -1.44)], .014, "alu", 7)
    k.tube([(-.47, F, -1.18), (-.47, 2.80, -1.18)], .018, "step_edge", 9); k.tube([(-.47, 1.62, -1.18), (-1.04, 1.62, -1.18)], .017, "step_edge", 8); k.box((-.76, 1.18, -1.18), (.56, .60, .035), "panel", bevel=.01)
    k.lathe([(.05, 0), (.05, .27), (.04, .31), (.016, .32), (.016, .35), (0, .35)], "red_plastic", 14, "y", (.98, .86, -1.32))
    # Engine cover beside the driver, padded: people sit on it when the bus is full.
    k.box((-.12, 1.02, -2.62), (.62, .36, .95), "panel_dark", bevel=.05); k.box((-.12, 1.23, -2.62), (.58, .08, .90), "seat_side", bevel=.035)
    for z in (1.55,):
        for e in (-1, 1): k.box((e * .92, F + .10, z), (.26, .20, 1.10), "panel_dark", bevel=.05)
    for i in range(5):
        for x, a in ((-.83, 0), (-.43, 1), (.43, -1), (.83, 0)): seat(x, -.72 + i * .76, aisle=a, size=.90)
    for q in range(5): seat(-.83 + q * .415, 3.10, size=.90)
    rnd = np.random.default_rng(3)
    for e in (-1, 1):
        for z in np.arange(-.6, 3.0, .95): w = rnd.uniform(.3, .5); k.box((e * .84, 2.49, z + rnd.uniform(-.1, .1)), (.24, .14, w), ("bag_a", "bag_b", "bag_c")[rnd.integers(3)], bevel=.05)
    seat(.495, -1.98, True, 16); o = k.obj("cabin", 44); bake_ao([o], .8, 24); export(OUT + "/mini_cabin.glb")

if what == "sleeper_cabin":
    k = Rods(); Z0 = -3.50; BAY = 1.82; Z1 = Z0 + 5 * BAY; W = 1.19; ZM = (Z0 + Z1) / 2; L = Z1 - Z0; rnd = np.random.default_rng(5)
    k.box((0, F - .02, .5), (2.40, .04, 10.9), "vinyl")
    for x in (-.435, .005): k.box((x, F + .003, ZM), (.02, .006, L), "step_edge", faces="xXY")
    for e in (-1, 1):   # Side lining with the openings of both rows of windows
        for y0, y1 in ((F, 1.50), (2.20, 2.66), (3.38, 3.62)): k.grid([[(e * (W + (.02 if y in (y0, y1) else 0)), y, z) for z in np.linspace(Z0, Z1, 11)] for y in (y0, (y0 + y1) / 2, y1)], "panel", flip=e < 0)
        for q in range(6): k.box((e * (W + .012), 2.44, Z0 + q * BAY), (.05, 2.4, .50 if 0 < q < 5 else .56), "panel", bevel=.02)
        for q in range(5):
            zc = Z0 + (q + .5) * BAY
            for y0, y1 in ((1.50, 2.20), (2.66, 3.38)):
                for side in (-1, 1): curtain(e * (W - .02), zc + side * .62, zc + side * .40, y0 - .03, y1 + .03, e, 4)
                k.tube([(e * (W - .02), y1 + .03, zc - .64), (e * (W - .02), y1 + .03, zc + .64)], .007, "alu", 5)
    for q in range(5):
        a = Z0 + q * BAY; b = a + BAY; zc = (a + b) / 2
        for x0, x1, aisle in ((-1.18, -.455, 1), (.025, 1.18, -1)):
            xc, w = (x0 + x1) / 2, x1 - x0; xa = x1 if aisle > 0 else x0; n = 1 if w < 1 else 2
            k.box((xc, F + .15, zc), (w, .30, BAY), "wood_trim", bevel=.012); k.box((xa + aisle * .006, F + .15, zc), (.012, .20, .70), "panel_dark", bevel=.004); k.box((xc, 2.34, zc), (w, .06, BAY), "wood_trim", bevel=.012); k.box((xa, 2.345, zc), (.03, .10, BAY - .02), "alu", bevel=.01)
            for y in (F + .30, 2.37):
                k.box((xc, y + .055, zc), (w - .06, .11, BAY - .08), "seat_side", bevel=.04); k.box((xc, y + .107, zc + .06), (w - .10, .02, BAY - .36), "headcover", bevel=.008)
                for m in range(n):
                    px = xc + (m - (n - 1) / 2) * .54; k.sphere((px, y + .15, a + .24), (.21, .055, .14), "headcover", 14, 8); bl = ("bag_b", "bag_a", "seat_print")[rnd.integers(3)]; k.box((px, y + .145, b - .22), (.40, .08, .26), bl, bevel=.035); k.box((px, y + .155, b - .22), (.41, .03, .10), "headcover", bevel=.012)
                top = 2.30 if y < 2 else 3.60; k.tube([(xa, top - .02, a + .03), (xa, top - .02, b - .03)], .009, "alu", 6)
                pulled = rnd.random() < .35; z1 = a + (.95 if pulled else .34); curtain(xa - aisle * .03, a + .05, z1, y + .06, top - .02, aisle, 12 if pulled else 7); curtain(xa - aisle * .03, b - .24, b - .05, y + .06, top - .02, aisle, 5)
                k.box((xc + (w / 2 - .10) * -aisle, top - .05, a + .12), (.09, .03, .07), "cabin_light", bevel=.01); k.lathe([(.034, -.002), (.030, -.012), (0, -.004)], "seat_shell", 12, "y", (xc, top - .04, a + .16))
            k.box((xa, 2.53, zc - .1), (.02, .02, .9), "alu", bevel=.006); [k.tube([(xa, 2.38, zc + o_), (xa, 2.53, zc + o_)], .009, "alu", 6, caps=False) for o_ in (-.55, .35)]
            for z in (a, b) if q == 4 else (a,): k.box((xc, 2.23, z + .012), (w, 2.76, .024), "panel", bevel=.004)
            for h in (.55, .85, 1.15, 1.45): k.box((xa + aisle * .035, F + h - .15, b - .13), (.05, .022, .20), "alu", bevel=.006)   # Steps to the upper berth
            k.tube([(xa + aisle * .045, 2.45, b - .24), (xa + aisle * .045, 3.05, b - .24)], .012, "step_edge", 7)
    H = [(-1.24, 3.60), (-1.10, 3.645), (-.46, 3.655), (-.44, 3.635), (-.03, 3.635), (.02, 3.655), (1.10, 3.645), (1.24, 3.60)]; k.grid([[(x, y, z) for x, y in H] for z in np.linspace(-4.85, Z1, 12)], lambda i, j: "panel" if j in (3,) else "headliner")
    k.box((-.235, 3.628, ZM), (.10, .012, L - .4), "cabin_light", faces="yxX"); k.tube([(-.235, 3.50, Z0 + .3), (-.235, 3.50, Z1 - .3)], .013, "alu", 7); [k.tube([(-.235, 3.50, z), (-.235, 3.63, z)], .009, "alu", 6, caps=False) for z in np.arange(Z0 + .4, Z1, 1.6)]
    k.box((0, 2.2, Z1 + .03), (2.40, 2.80, .05), "panel"); k.box((-.215, 1.75, Z1 - .005), (.40, 1.7, .03), "wood_trim", bevel=.01)
    # Driver's cabin: partition with a glazed sliding door, roof locker above the windscreen.
    k.box((.60, 2.23, Z0 - .04), (1.18, 2.78, .05), "wood_trim", bevel=.01); k.box((-.84, 2.23, Z0 - .04), (.76, 2.78, .05), "wood_trim", bevel=.01); k.box((-.215, 3.25, Z0 - .04), (.50, .74, .05), "wood_trim"); k.box((-.215, 3.12, Z0 - .07), (.42, .16, .02), "black", bevel=.006); k.box((-.215, 3.12, Z0 - .082), (.36, .03, .004), "led_green", faces="z")
    k.tube([(-.45, F, Z0 - .08), (-.45, 2.86, Z0 - .08)], .016, "alu", 8); k.tube([(.0, F, Z0 - .08), (.0, 2.86, Z0 - .08)], .016, "alu", 8)
    k.box((0, 3.30, -4.98), (2.36, .05, .95), "headliner", bevel=.02); k.box((0, 3.47, -4.52), (2.36, .34, .04), "panel", bevel=.012); [k.box((x, 3.45, -4.495), (.60, .22, .02), "wood_trim", bevel=.008) for x in (-.72, 0, .72)]
    k.box((-.80, 1.16, -3.72), (.62, .10, .40), "seat_side", bevel=.04); k.box((-.80, 1.00, -3.72), (.56, .32, .34), "panel_dark", bevel=.02)   # Conductor's seat
    k.lathe([(.055, 0), (.055, .30), (.045, .345), (.018, .355), (.018, .39), (0, .39)], "red_plastic", 14, "y", (1.05, .90, -3.72))
    seat(.62, -4.18, True, 16); o = k.obj("cabin", 44); bake_ao([o], .8, 24); export(OUT + "/sleeper_cabin.glb")
