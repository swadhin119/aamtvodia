"""Coach body, wheel, cockpit and cabin. blender -b --python build_bus.py -- <models dir> <what>"""
import sys, math, os; sys.path.insert(0, os.path.dirname(__file__)); from mk import *
OUT, what = sys.argv[sys.argv.index("--") + 1:][:2]; reset(); pi = math.pi
AX = (-3.4, 2.95, 4.2)

def body(q=1):
    """Lofted shell. q multiplies density; q=4 is the high-poly source."""
    nc, nf, ns = 7 * q, 12 * q, 26 * q; W = 1.275
    def prof(y):
        hw = W - .05 * max(0, (y - 1.7) / 1.8) ** 1.5 - .05 * max(0, (.62 - y) / .3) ** 2
        zf = -6 + .50 * max(0, (y - 1.12) / 2.3) ** 1.7 + .10 * max(0, (.62 - y) / .3) ** 2 - .03 * math.exp(-((y - .8) / .3) ** 2); return hw, zf, 6 - .10 * max(0, (y - 1.8) / 1.6) ** 1.6 - .07 * max(0, (.6 - y) / .3) ** 2
    def ring(y, inset=0, yy=None):
        hw, zf, zr = prof(y); hw -= inset; zf += inset * 1.6; zr -= inset * 1.2; rf = max(.02, .42 - inset * .5); rr = max(.02, .20 - inset * .3); bow = .17 * max(0, 1 - inset); P = []; Y = yy if yy is not None else y
        for i in range(ns): P.append((hw, Y, zr - rr + (zf + bow + rf - zr + rr) * i / ns))
        for i in range(nc): a = pi / 2 * i / nc; P.append((hw - rf + rf * math.cos(a), Y, zf + bow + rf - rf * math.sin(a)))
        for i in range(nf): x = (hw - rf) * (1 - 2 * i / nf); P.append((x, Y, zf + bow * (x / (hw - rf)) ** 2))
        for i in range(nc): a = pi / 2 * i / nc; P.append((-hw + rf - rf * math.sin(a), Y, zf + bow + rf - rf * math.cos(a)))
        for i in range(ns): P.append((-hw, Y, zf + bow + rf + (zr - rr - zf - bow - rf) * i / ns))
        for i in range(nc): a = pi / 2 * i / nc; P.append((-hw + rr - rr * math.cos(a), Y, zr - rr + rr * math.sin(a)))
        for i in range(nf): P.append((-(hw - rr) * (1 - 2 * i / nf), Y, zr))
        for i in range(nc): a = pi / 2 * i / nc; P.append((hw - rr + rr * math.sin(a), Y, zr - rr + rr * math.cos(a)))
        return P
    ys = np.interp(np.linspace(0, 1, 20 * q + 1), [0, .12, 1], [.32, .5, 3.22]); R = [ring(y) for y in ys]
    for i in range(1, 6 * q + 1): a = pi / 2 * i / (6 * q); R.append(ring(3.22, .26 * (1 - math.cos(a)), 3.22 + .23 * math.sin(a)))
    for i in range(1, 5 * q + 1): t = i / (5 * q); R.append(ring(3.22, .26 + (1.0 - .26) * t, 3.45 + .05 * math.sin(t * pi / 2)))
    N_ = len(R[0]); half = nc // 2
    e = [ns + half, ns + nc + nf + nc - half, 2 * ns + 2 * nc + nf + half, 2 * ns + 3 * nc + 2 * nf + nc - half]
    def chart(j): return "R" if j < e[0] or j >= e[3] else "F" if j < e[1] else "L" if j < e[2] else "B"
    k = Kit(); P = R
    for i in range(len(P) - 1):
        for j in range(N_):
            j2 = (j + 1) % N_; c = chart(j); roof = i >= 20 * q + 3 * q; q4 = [P[i][j2], P[i][j], P[i + 1][j], P[i + 1][j2]]; uv = []
            for x, y, z in q4:
                if roof: u, v = 1500, 1250
                elif c == "L": u, v = (z + 6.05) * 169, (3.55 - y) * 169
                elif c == "R": u, v = (6.05 - z) * 169, (3.55 - y) * 169 + 600
                elif c == "F": u, v = 350 - x * 240, 1200 + (3.55 - y) * 236
                else: u, v = 1050 + x * 240, 1200 + (3.55 - y) * 236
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

if what == "cockpit":
    k = Kit(); DX = .62
    # Dashboard: a profile swept across the cab, curling back around the driver.
    def curl(x): return .16 * math.exp(-((x - 1.12) / .16) ** 2) + .13 * math.exp(-((x - .1) / .16) ** 2) - (.10 if x < -.1 else .10 * max(0, (.1 - x) / .2))
    pr = [(-5.98, 1.18), (-5.93, 1.40), (-5.74, 1.475), (-5.48, 1.50), (-5.32, 1.51), (-5.265, 1.49), (-5.245, 1.45), (-5.20, 1.30), (-5.19, 1.25), (-5.24, 1.20), (-5.36, 1.10), (-5.42, .80)]
    xs = np.linspace(-1.17, 1.17, 40); lo = lambda x: .06 * (1 / (1 + math.exp((x + .05) * 14)))
    k.grid([[(x, y - lo(x) * (y > 1.2), z + curl(x) * min(1, max(0, (z + 5.95) / .45))) for x in xs] for z, y in pr], lambda i, j: "dash" if i < 8 else "dash_light", (lambda i, j: (xs[j] * 2, i * .2)), flip=True)
    # Instrument binnacle.
    P = []
    for z, r in ((-5.44, .9), (-5.36, 1.0), (-5.20, 1.0), (-5.185, .97), (-5.20, .94), (-5.27, .93)):
        P.append([(DX + .27 * r * math.cos(a) * (1.02 if abs(math.cos(a)) > .7 else 1), 1.47 + .155 * r * math.sin(a), z - .05 * math.sin(a)) for a in np.linspace(-.12, pi + .12, 22)])
    k.grid(P, "dash")
    k.x = T((DX, 1.525, -5.262), (-.42, 0, 0)); k.poly([(-.24, -.12, 0), (.24, -.12, 0), (.24, .12, 0), (-.24, .12, 0)], "gauges", [(0, 0), (1, 0), (1, 1), (0, 1)]); k.x = Matrix.Identity(4)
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
    # Pillars, header, visor, window sills.
    for s in (-1, 1): k.tube([(s * 1.19, 1.15, -5.62), (s * 1.18, 2.1, -5.52), (s * 1.10, 3.05, -5.22)], [.055, .05, .06], "dash", 8)
    k.box((0, 3.20, -5.12), (2.3, .22, .5), "dash_light", bevel=.05); k.box((DX, 2.985, -5.30), (.8, .20, .015), "visor", bevel=.004, rot=(.18, 0, 0))
    k.box((0, 2.99, -5.12), (.42, .15, .05), "black", bevel=.02, rot=(.2, 0, 0)); k.box((0, 2.985, -5.092), (.38, .11, .004), "mirror", faces="Z", rot=(.2, 0, 0))
    k.box((1.17, 1.30, -4.9), (.13, .5, 1.5), "dash_light", bevel=.04); k.box((1.12, 1.575, -4.85), (.12, .06, 1.3), "dash", bevel=.025)
    k.box((0, .83, -5.2), (2.3, .05, 1.6), "floor")
    main = k.obj("cockpit", 40)
    w = Kit(); w.torus(.235, .0165, "leather", 44, 10)
    w.lathe([(0, .012), (.05, .010), (.068, -.004), (.066, -.03), (.03, -.05), (.03, -.14)], "dash", 24, "z")
    for a in (pi * 1.08, -pi * .08, pi * 1.5):
        w.x = Euler((0, 0, a), "XYZ").to_matrix().to_4x4(); w.grid([[(x, y * (1.25 - x * 2.2), z - .012 + (.22 - x) * .03) for y, z in ((-.028, -.008), (-.022, .006), (.022, .006), (.028, -.008), (0, -.014), (-.028, -.008))] for x in np.linspace(.055, .228, 6)], "dash", flip=False); w.box((.15, 0, .004), (.085, .02, .006), "chrome", bevel=.003)
    w.x = Matrix.Identity(4); w.poly([(-.02, -.018, .0145), (0, .026, .0145), (0, -.006, .0145)], "chrome"); w.poly([(.02, -.018, .0145), (0, -.006, .0145), (0, .026, .0145)], "chrome")
    for s in (-1, 1):
        for i in range(3): w.box((s * (.10 + .0 * i), -.012 + i * .012, .009), (.016, .008, .005), "black")
    wheel = w.obj("steering", 40)
    n = Kit(); n.poly([(-.0028, -.012, 0), (.0028, -.012, 0), (.0010, .078, 0), (-.0010, .078, 0)], "led_red"); n.lathe([(.009, 0), (.008, .003), (0, .003)], "black", 12, "z"); needle = n.obj("needle", 40); needle.data.color_attributes.new("AO", "FLOAT_COLOR", "CORNER"); merge_flat(needle)
    bake_ao([main], .5, 40); bake_ao([wheel], .1, 16); export(OUT + "/bus_cockpit.glb")

if what == "cabin":
    k = Kit(); k.box((0, .82, .4), (2.36, .04, 10.6), "floor", 1); 
    k.box((0, 3.30, .4), (2.0, .03, 10.4), "dash_light")
    for s in (-1, 1): k.box((s * 1.0, 3.08, .8), (.36, .14, 9.4), "dash_light", bevel=.05); k.box((s * .80, 3.02, .8), (.04, .015, 9.2), "cabin_light"); k.box((s * 1.19, 1.3, .6), (.05, .95, 10.6), "dash_light")
    k.box((DX := .62, 1.7, -3.72), (1.05, 1.75, .04), "visor", bevel=.01)
    def seat(x, z, m="seat"):
        k.x = T((x, .84, z)); k.box((0, .40, .02), (.43, .12, .44), m, bevel=.045, uvs=2); k.box((0, .80, .23), (.43, .72, .11), m, bevel=.045, rot=(.16, 0, 0), uvs=2); k.box((0, 1.20, .30), (.27, .17, .085), "leather", bevel=.035, rot=(.16, 0, 0)); k.box((0, .17, .05), (.30, .32, .28), "black"); k.box((.225, .56, .03), (.035, .035, .34), "black", bevel=.012); k.x = Matrix.Identity(4)
    for i in range(10):
        for x in (-.98 + .02, -.50, .50, .96): seat(x, -2.95 + i * .87)
    seat(.62, -4.18)
    o = k.obj("cabin", 40); bake_ao([o], 1.0, 20); export(OUT + "/bus_cabin.glb")
