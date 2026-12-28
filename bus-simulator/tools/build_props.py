"""Buildings, vegetation, traffic and street furniture. blender -b --python build_props.py -- <models dir> <group>"""
import sys, math, os, random; sys.path.insert(0, os.path.dirname(__file__)); from mk import *
OUT, group = sys.argv[sys.argv.index("--") + 1:][:2]; pi = math.pi; BAY = 3.2; TILE = 12.8

def wall(k, a, b, y0, y1, m, u0=0., v0=0., vs=TILE):
    """Vertical wall from a to b (x, z), outward on the right-hand side, split per bay so AO has vertices."""
    L = math.dist(a, b); nx = max(1, round(L / BAY)); ny = max(1, round((y1 - y0) / BAY)); us = nx * BAY / TILE
    k.grid([[(a[0] + (b[0] - a[0]) * j / nx, y0 + (y1 - y0) * i / ny, a[1] + (b[1] - a[1]) * j / nx) for j in range(nx + 1)] for i in range(ny + 1)], m, lambda i, j: (u0 + us * j / nx, v0 + (y1 - y0) / vs * i / ny))
def block(k, w, d, y0, y1, m, cx=0, cz=0, u=0., vs=TILE, v0=0.):
    c = [(cx - w / 2, cz + d / 2), (cx + w / 2, cz + d / 2), (cx + w / 2, cz - d / 2), (cx - w / 2, cz - d / 2)]
    for i in range(4): wall(k, c[i], c[(i + 1) % 4], y0, y1, m, u + i * .25, v0, vs)
def roof(k, w, d, y, r, cx=0, cz=0, par=.9, m="concrete"):
    k.box((cx, y - .1, cz), (w - .2, .2, d - .2), "roof", .2, faces="Y")
    for s in (-1, 1): k.box((cx, y + par / 2 - .15, cz + s * (d / 2 - .1)), (w + .3, par + .3, .3), m, .3); k.box((cx + s * (w / 2 - .1), y + par / 2 - .15, cz), (.3, par + .3, d - .3), m, .3)
    for i in range(r.randint(2, 4)): x, z = cx + r.uniform(-.33, .33) * w, cz + r.uniform(-.33, .33) * d; k.box((x, y + .55, z), (1.5, 1.1, 1.1), "metal", bevel=.06)
    k.box((cx + w * .22, y + 1.4, cz - d * .2), (3.4, 2.8, 3.4), m, .3)
def shops(k, w, d, m="concrete", r=None):
    c = [(-w / 2, d / 2), (w / 2, d / 2), (w / 2, -d / 2), (-w / 2, -d / 2)]
    for i in range(4):
        L = math.dist(c[i], c[(i + 1) % 4]); wall(k, c[i], c[(i + 1) % 4], 0, 4, "f_shop", r.randint(0, 1) * .5, r.randint(0, 3) * .25, 16)
    k.box((0, 4.02, 0), (w + 1.5, .22, d + 1.5), m, .3)
def save(k, name, ao=5, s=20, smooth=35): 
    o = k.obj(name, smooth); bake_ao([o], ao, s, 0.0); export(f"{OUT}/{name}.glb"); reset()

reset(); r = random.Random(4)
if group == "bld1":
    k = Kit(); block(k, 25.6, 25.6, 0, 8, "f_glass"); k.box((0, 8.1, 0), (27, .5, 27), "concrete", .3); block(k, 22.4, 22.4, 8, 72, "f_glass"); block(k, 16, 16, 72, 84.8, "f_glass", 0, 0, .5)
    for s in (-1, 1):
        for t in (-1, 1): k.box((s * 11.3, 40, t * 11.3), (.7, 64, .7), "metal", .2)
    roof(k, 22.4, 22.4, 72, r); roof(k, 16, 16, 84.8, r); k.tube([(0, 85, 0), (0, 102, 0)], .22, "metal", 6); save(k, "bld_tower_a", 9)
    k = Kit(); block(k, 28.8, 19.2, 0, 54.4, "f_glass", 0, 0, .25)
    for i in range(1, 5): k.box((0, i * 10.8, 0), (29.5, .5, 19.9), "metal", .2)
    k.box((0, 2.2, 10.2), (9, 4.4, 1.6), "concrete", .3); k.box((0, 4.5, 11), (11, .3, 4), "metal", .3); roof(k, 28.8, 19.2, 54.4, r); save(k, "bld_tower_b", 9)
    k = Kit(); shops(k, 25.6, 19.2, r=r); block(k, 25.6, 19.2, 4, 36, "f_office"); roof(k, 25.6, 19.2, 36, r); save(k, "bld_office_a", 6)
if group == "bld2":
    k = Kit(); shops(k, 19.2, 16, r=r); block(k, 19.2, 16, 4, 23.2, "f_office", 0, 0, .25); roof(k, 19.2, 16, 23.2, r); save(k, "bld_office_b", 6)
    for nm, w, d, h in (("a", 12.8, 12.8, 13.6), ("b", 16, 12.8, 20), ("c", 9.6, 12.8, 10.4)):
        k = Kit(); shops(k, w, d, r=r); block(k, w, d, 4, h, "f_apart", 0, 0, r.randint(0, 3) * .25)
        for f in range(int((h - 4) / 3.2 + .1)):
            x = -w / 2 + 1.6 + 3.2 * r.randint(0, int(w / 3.2) - 1); y = 4 + 3.2 * f + .32
            k.box((x, y, d / 2 + .55), (2.9, .16, 1.1), "concrete", .3); k.box((x, y + .98, d / 2 + 1.06), (2.9, .06, .06), "metal")
            for q in range(9): k.box((x - 1.4 + q * .35, y + .5, d / 2 + 1.06), (.03, .95, .03), "metal", faces="xXzZ")
            for s in (-1, 1): k.box((x + s * 1.42, y + .98, d / 2 + .55), (.05, .05, 1.0), "metal")
        roof(k, w, d, h, r)
        for q in range(2): k.lathe([(0, 2.35), (.3, 2.32), (.36, 2.15), (.75, 2.0), (.8, 1.9), (.8, .75), (0, .75)], "tank", 14, "y", (-w * .25 + q * 1.9, h, -d * .25))
        save(k, "bld_apart_" + nm)
if group == "bld3":
    for nm, w, d, h in (("a", 16, 12.8, 10.4), ("b", 12.8, 12.8, 13.6)):
        k = Kit(); shops(k, w, d, "stone", r); block(k, w, d, 4, h, "f_stone"); roof(k, w, d, h, r, m="stone")
        for sx in (-1, 1):
            c = (sx * (w / 2 - 1.6), h + .8, d / 2 - 1.6)
            for a in range(4): k.box((c[0] + (1, -1, -1, 1)[a] * .95, c[1] + 1.1, c[2] + (1, 1, -1, -1)[a] * .95), (.24, 2.2, .24), "stone")
            k.box((c[0], c[1], c[2]), (2.6, .25, 2.6), "stone"); k.box((c[0], c[1] + 2.25, c[2]), (2.9, .16, 2.9), "stone"); k.lathe([(1.25, 2.3), (1.32, 2.7), (1.1, 3.25), (.6, 3.65), (.12, 3.85), (.05, 4.4), (0, 4.45)], "stone", 16, "y", c)
        save(k, "bld_stone_" + nm)
    for nm, w, d, h in (("a", 12.8, 9.6, 6.4), ("b", 9.6, 9.6, 9.6)):
        k = Kit(); block(k, w, d, 0, h, "f_alpine", 0, 0, 0 if nm == "a" else .25); H = w * .30; o = 1.3
        for s in (1, -1):
            k.poly([(w / 2, h, s * d / 2), (0, h + H, s * d / 2), (-w / 2, h, s * d / 2)][::s], "timber", [(0, 0), (1, 1), (2, 0)])
            a, b, y0 = s * (w / 2 + o), 0, h - o * H / (w / 2); q = [(a, y0, -(d / 2 + o)), (a, y0, d / 2 + o), (b, h + H, d / 2 + o), (b, h + H, -(d / 2 + o))]; q = q if s < 0 else q[::-1]
            k.poly(q[::-1], "timber"); k.poly([(x, y + .28, z) for x, y, z in q], "tiles", [(0, 0), (d / 3, 0), (d / 3, 2), (0, 2)] if s < 0 else [(0, 2), (d / 3, 2), (d / 3, 0), (0, 0)])
            for zz in (-1, 1): e = zz * (d / 2 + o); p = [(a, y0, e), (0, h + H, e), (0, h + H + .28, e), (a, y0 + .28, e)]; k.poly(p if s * zz < 0 else p[::-1], "timber")
            k.poly([(a, y0, d / 2 + o), (a, y0, -d / 2 - o), (a, y0 + .28, -d / 2 - o), (a, y0 + .28, d / 2 + o)][::s], "timber")
        y = 3.3 if h > 4 else 3; k.box((0, y, d / 2 + .75), (w * .9, .16, 1.5), "timber")
        for q in range(int(w * 2.6)): k.box((-w * .44 + q * .34, y + .5, d / 2 + 1.42), (.16, .9, .05), "timber", faces="xXzZ")
        k.box((0, y + 1, d / 2 + 1.42), (w * .9, .09, .12), "timber"); k.box((w * .22, h + H * .8, -d * .2), (.9, 2.4, .9), "stone"); save(k, "bld_alpine_" + nm)
    # Curvilinear temple tower with porch.
    k = Kit(); k.box((0, .6, 0), (22, 1.2, 34), "stone", .3); prof = []
    for i in range(46): t = i / 45; prof.append(((6.2 * (1 - t ** 2.6) + 1.9) * (1 + .035 * (i % 3 == 0)), 7 + 27 * t))
    P = [[(rr * (1 + .06 * math.cos(20 * a)) * max(-1.18, min(1.18, 1.55 * math.cos(a))), y, rr * (1 + .06 * math.cos(20 * a)) * max(-1.18, min(1.18, 1.55 * math.sin(a))) - 7) for a in (2 * pi * j / 60 for j in range(60))] for rr, y in prof]
    k.grid(P, "stone_pale", lambda i, j: (j * .3, i * .2), wrap=True, flip=True); k.box((0, 4, -7), (17.4, 6, 17.4), "stone_pale", .3)
    k.lathe([(2.2, 34), (2.4, 34.4), (3.4, 35), (3.6, 35.6), (3.2, 36.2), (1.6, 36.8), (1.0, 37.6), (1.1, 38), (.3, 39), (.1, 41), (0, 41)], "stone_pale", 28, "y", (0, 0, -7)); k.poly([(0, 40.8, -7), (3, 40.2, -7), (0, 39.6, -7)], "red_plastic")
    for i in range(7): t = i / 7; k.box((0, 6.6 + i * 1.25, 8), (14.5 * (1 - t * .78), 1.0, 14.5 * (1 - t * .78)), "stone_pale", .3)
    k.box((0, 3.6, 8), (12, 5, 12), "stone_pale", .3)
    for x in (-3, 0, 3): k.box((x, 2.9, 14.02), (1.7, 3.4, .1), "black")
    save(k, "temple", 6)

def crown(k, blobs, n, size, m, seed, flat=.0):
    q = random.Random(seed)
    for c, rad in blobs:
        for _ in range(n):
            u = q.uniform(-1, 1); a = q.uniform(0, 2 * pi); s = math.sqrt(1 - u * u); f = q.uniform(.55, 1.0); d = Vector((s * math.cos(a), u * .8, s * math.sin(a))); p = Vector(c) + d * rad * f; z = size * q.uniform(.8, 1.25)
            nrm = (d + Vector((q.uniform(-.5, .5), q.uniform(-.2, .7), q.uniform(-.5, .5)))).normalized(); t = nrm.cross(Vector((0, 1, .01))).normalized(); b = nrm.cross(t); w = q.uniform(0, 2 * pi); t, b = t * math.cos(w) + b * math.sin(w), b * math.cos(w) - t * math.sin(w)
            k.poly([p - t * z - b * z, p + t * z - b * z, p + t * z + b * z, p - t * z + b * z], m, [(0, 0), (1, 0), (1, 1), (0, 1)])
def tree(k, name, y0, y1, dark=.35):
    """Leaves get a cheap depth-based occlusion: dark inside and below, bright on the outer crown."""
    o = k.obj(name, 60); c = o.data.color_attributes.new("AO", "BYTE_COLOR", "CORNER"); R = max(math.hypot(v[0], v[2]) for v in k.v)
    for l in o.data.loops:
        v = o.data.vertices[l.vertex_index].co; t = min(1, max(math.hypot(v.x, v.y) / R, (v.z - y0) / (y1 - y0)) ** 1.3); g = dark + (1 - dark) * t if v.z > y0 else .8; c.data[l.index].color = (g, g, g, 1)
    o.data.color_attributes.active_color_index = 0; o.data.color_attributes.render_color_index = 0; export(f"{OUT}/{name}.glb"); reset()
if group == "veg":
    for nm, H, blobs in (("tree_broad_a", 3.0, [((0, 6.6, 0), 2.3), ((1.9, 5.3, .5), 1.7), ((-1.7, 5.5, .9), 1.7), ((.2, 5.2, -1.9), 1.7), ((-.3, 5.0, 1.9), 1.5)]), ("tree_broad_b", 2.3, [((0, 5.2, 0), 2.0), ((1.4, 4.2, -.6), 1.5), ((-1.3, 4.3, .5), 1.5)])):
        k = Kit(); k.tube([(0, -.4, 0), (.05, H * .5, .03), (-.05, H, 0), (.1, H * 1.5, 0)], [.30, .21, .17, .09], "bark", 8)
        for c, rad in blobs: k.tube([(0, H * .85, 0), (c[0] * .5, (H + c[1]) / 2, c[2] * .5), c], [.12, .08, .03], "bark", 5, False)
        crown(k, blobs, 22, .98, "leaf_broad", 3 + int(H * 10)); tree(k, nm, H * .9, blobs[0][0][1] + 2.2)
    for nm, H in (("tree_pine_a", 13.), ("tree_pine_b", 8.5)):
        k = Kit(); k.tube([(0, -.4, 0), (0, H * .5, 0), (0, H, 0)], [.028 * H, .017 * H, .02], "bark", 7); y = H * .12; i = 0
        while y < H * .985:
            t = (y / H - .12) / .88; L = (1 - t) ** .85 * H * .235 + .25; n = 6 if t < .7 else 4
            for j in range(n):
                a = 2 * pi * j / n + i * .55 + r.uniform(-.2, .2); L2 = L * r.uniform(.82, 1.12); dy = -L2 * (.34 - .55 * t); ca, sa = math.cos(a), math.sin(a); w = L2 * .52
                p = lambda l, s, lift=0: (ca * l - sa * s, y + dy * (l / L2) ** 1.4 + lift, sa * l + ca * s); q = r.uniform(-.12, .12)
                k.poly([p(.02, -w, -.28 * w + q), p(.02, 0, q), p(L2, 0, q), p(L2, -w, -.28 * w + q)], "leaf_pine", [(0, 0), (0, .5), (1, .5), (1, 0)]); k.poly([p(.02, 0, q), p(.02, w, -.28 * w + q), p(L2, w, -.28 * w + q), p(L2, 0, q)], "leaf_pine", [(0, .5), (0, 1), (1, 1), (1, .5)])
            y += H * .042 * (1.1 - .45 * t); i += 1
        tree(k, nm, H * .1, H * 1.6, .45)
    k = Kit(); k.tube([(0, -.3, 0), (.15, 2.5, 0), (.5, 5.2, .1), (.95, 7.8, .1)], [.26, .19, .16, .14], "bark", 9); top = Vector((.95, 7.8, .1))
    for i in range(19):
        a = 2 * pi * i * .382; e = .95 - 1.5 * (i / 19); L = 3.3; P = []; p = top.copy(); el = e
        for s in range(6): P.append(p.copy()); p = p + Vector((math.cos(a) * math.cos(el), math.sin(el), math.sin(a) * math.cos(el))) * L / 5; el -= .34
        sd = Vector((-math.sin(a), 0, math.cos(a)))
        for s in range(5):
            for q in (-1, 1): d0, d1 = (sd * q * .62 + Vector((0, -.2, 0)) for _ in (0, 1)); k.poly([P[s], P[s + 1], P[s + 1] + d1, P[s] + d0][::q], "leaf_palm", [(s / 5, .5), ((s + 1) / 5, .5), ((s + 1) / 5, .5 + q * .5), (s / 5, .5 + q * .5)][::q])
    tree(k, "tree_palm", 6, 9.5, .6)
    k = Kit(); crown(k, [((-.5, .45, 0), .55), ((.5, .5, 0), .55)], 13, .52, "leaf_broad", 9); tree(k, "bush", 0, 1.1, .45)
    k = Kit()
    for i in range(4): a = i * pi / 4; c, s = math.cos(a) * .7, math.sin(a) * .7; k.poly([(-c, 0, -s), (c, 0, s), (c, .75, s), (-c, .75, -s)], "leaf_grass", [(0, 0), (1, 0), (1, 1), (0, 1)])
    tree(k, "tuft", 0, .7, .4)

def loft_car(k, L, W, top, belt, prof_top, glass, wb, wr, paint="car_paint"):
    """prof_top: (z, roof height) knots. glass: z range knots of the greenhouse."""
    zs = np.unique(np.concatenate([np.linspace(-L / 2, L / 2, 44), [g for g in glass]])); PT = np.array(prof_top); hz = np.interp(zs, PT[:, 0], PT[:, 1]); hz = np.convolve(np.pad(hz, 2, "edge"), [.1, .2, .4, .2, .1], "valid"); ybot = .24; rows = []
    V = [0, .08, .3, .55, .8, 1.0]
    for z, h in zip(zs, hz):
        e = abs(z) / (L / 2); plan = W / 2 * (1 - .16 * max(0, (e - .72) / .28) ** 2.2); b = min(belt, h - .02) ; row = []
        for v in V: y = ybot + (b - ybot) * v; row.append((plan * (.93 + .07 * math.sin(pi * min(1, v * 1.15 + .12))) - (.02 if v == 1 else 0), y))
        g = max(0, h - b); ins = .20 * min(1, g / .45)
        row += [(plan * .95 - ins * .15, b + g * .06), (plan * .95 - ins * .95, b + g * .84), (plan * .95 - ins * 1.5 - .06, b + g * .97), (plan * .45, h + .012), (0, h + .02)]
        rows.append([(-x, y, z) for x, y in row] + [(x, y, z) for x, y in row[-2::-1]])
    n = len(rows[0]); half = n // 2
    def m(i, j):
        a = min(j, n - 2 - j); z = (zs[i] + zs[i + 1]) / 2; h = (hz[i] + hz[i + 1]) / 2; up = h - belt
        side = a == 6 and up > .22 and glass[1] < z < glass[2] and min(abs(z - p) for p in glass[4:]) > .045
        ws = a >= 7 - (up < .3) and (glass[0] < z < glass[1] - .02 or glass[2] + .02 < z < glass[3]); return "car_glass" if side or (ws and a >= 6) else "black" if a == 0 else paint
    k.grid(rows, m, flip=True); 
    for z, row, s in ((-L / 2, rows[0], 1), (L / 2, rows[-1], -1)): k.poly(row[::s], paint)
    for z in wb:
        for s in (-1, 1):
            k.x = T((s * (W / 2 - .10), wr, z)); k.lathe([(wr * 1.16, s * -.2), (wr * 1.16, s * .105)], "black", 18, "x"); k.lathe([(wr * 1.16, s * .107), (wr * .9, s * .109), (0, s * .109)], "black", 18, "x")
            k.lathe([(wr * .66, -.1), (wr * .95, -.1), (wr, -.07), (wr, .08), (wr * .94, .118), (wr * .68, .118)][::1], "tyre", 18, "x"); k.lathe([(wr * .68, s * .118), (wr * .62, s * .10), (wr * .3, s * .125), (0, s * .125)], "rim", 10, "x"); k.x = Matrix.Identity(4)
    for s in (-1, 1): k.sphere((s * (W / 2 + .06), belt + .06, glass[1] - .02), (.09, .07, .06), paint, 8, 5)
def lights(k, L, W, y, ins=.10):
    for s in (-1, 1): k.box((s * W * .33, y, -L / 2 + ins * .55), (W * .22, .13, ins), "lamp_white", bevel=.03); k.box((s * W * .35, y + .06, L / 2 - ins * .55), (W * .17, .17, ins), "lamp_red", bevel=.03)
    k.box((0, y - .10, -L / 2 + .02), (W * .5, .15, .06), "black", bevel=.02); k.box((0, y - .02, L / 2), (.5, .12, .03), "white_paint")
if group == "cars":
    k = Kit(); loft_car(k, 4.4, 1.74, 1.46, .92, [(-2.2, .62), (-2.05, .80), (-1.1, .94), (-.95, .98), (-.2, 1.40), (.35, 1.46), (.95, 1.42), (1.6, 1.06), (2.1, 1.0), (2.2, .75)], (-1.05, -.55, 1.15, 1.7, .3), (-1.35, 1.32), .31); lights(k, 4.4, 1.74, .70); save(k, "car_sedan", 1, 24, 42)
    k = Kit(); loft_car(k, 3.75, 1.66, 1.53, .94, [(-1.87, .62), (-1.75, .82), (-1.0, .98), (-.9, 1.0), (-.25, 1.45), (.3, 1.53), (1.2, 1.50), (1.68, 1.05), (1.8, .95), (1.87, .7)], (-1.0, -.5, 1.18, 1.72, .32), (-1.18, 1.18), .30); lights(k, 3.75, 1.66, .74); save(k, "car_hatch", 1, 24, 42)
    # Auto-rickshaw: yellow canopy over a green tub, three wheels.
    k = Kit(); Z = [(-1.35, .55, .28, .75), (-1.2, .62, .42, .95), (-.85, .72, .56, 1.06), (-.6, .30, .60, .52), (.0, .30, .64, .50), (.35, .32, .66, .95), (1.25, .40, .66, 1.0), (1.32, .5, .6, .95)]
    k.grid([[(-w, y0, z), (-w * 1.03, (y0 + y1) / 2, z), (-w, y1, z), (w, y1, z), (w * 1.03, (y0 + y1) / 2, z), (w, y0, z)] for z, y0, w, y1 in Z], "auto_green", flip=True); k.poly([(-.28, .55, -1.35), (.28, .55, -1.35), (.28, .75, -1.35), (-.28, .75, -1.35)][::-1], "auto_green")
    k.grid([[(-w, y - .16, z), (-w * .96, y - .03, z), (-w * .7, y, z), (w * .7, y, z), (w * .96, y - .03, z), (w, y - .16, z)] for z, y, w in ((-.9, 1.62, .52), (-.6, 1.74, .60), (.4, 1.78, .64), (1.2, 1.72, .64), (1.36, 1.5, .62))], "auto_yellow", flip=True); k.grid([[(-.62, y, z), (.62, y, z)] for y, z in ((1.5, 1.36), (.95, 1.33))], "auto_yellow", flip=True)
    k.poly([(-.50, 1.02, -.92), (.50, 1.02, -.92), (.50, 1.56, -.80), (-.50, 1.56, -.80)][::-1], "car_glass")
    for s in (-1, 1):
        for z in (-.75, .3, 1.2): k.tube([(s * .60, .9, z - (.1 if z < 0 else 0)), (s * .60, 1.62, z)], .022, "black", 6)
        k.box((s * .6, 1.25, .8), (.02, .55, .85), "auto_yellow")
    k.box((0, .72, .85), (1.15, .16, .5), "seat", bevel=.05); k.box((0, 1.02, 1.12), (1.15, .5, .1), "seat", bevel=.04); k.box((0, .72, -.15), (.5, .14, .35), "seat", bevel=.05); k.sphere((0, .86, -1.33), (.09, .09, .06), "lamp_white", 10, 6)
    for x, z in ((0, -1.12), (-.55, .95), (.55, .95)): k.x = T((x, .23, z)); k.lathe([(.12, -.05), (.2, -.055), (.23, -.03), (.23, .03), (.2, .055), (.12, .05), (0, .05)], "tyre", 14, "x"); k.lathe([(0, -.05), (.12, -.05)], "rim", 14, "x"); k.x = Matrix.Identity(4)
    for s in (-1, 1): k.box((s * .5, .72, 1.34), (.12, .1, .03), "lamp_red")
    save(k, "auto", 1, 24)
    k = Kit(); k.box((0, 1.55, -2.75), (2.3, 1.9, 1.7), "truck_paint", bevel=.16); k.box((0, 2.72, -2.55), (2.2, .5, 1.6), "auto_yellow", bevel=.12); k.box((0, 1.98, -3.60), (2.0, .72, .05), "car_glass", bevel=.02); k.box((0, .78, -3.62), (2.35, .34, .25), "white_paint", bevel=.06)
    for s in (-1, 1): k.box((s * 1.155, 2.0, -2.8), (.03, .6, .85), "car_glass"); k.box((s * .85, 1.15, -3.62), (.28, .24, .06), "lamp_white", bevel=.03); k.box((s * .95, .9, 3.62), (.24, .2, .05), "lamp_red"); k.box((s * 1.3, 2.0, -3.4), (.1, .45, .2), "black", bevel=.03)
    k.box((0, 1.0, .9), (2.0, .25, 5.4), "black"); k.box((0, 2.2, .95), (2.4, 2.1, 5.3), "truck_box", .4)
    for i in range(9): 
        for s in (-1, 1): k.box((s * 1.22, 2.2, -1.55 + i * .625), (.06, 2.1, .09), "auto_yellow" if i % 2 else "truck_paint")
    k.box((0, 3.3, .95), (2.3, .18, 5.2), "tarp", bevel=.08)
    for z in (-2.7, 1.6, 2.7):
        for s in (-1, 1): k.x = T((s * 1.02, .5, z)); k.lathe([(.3, -.14), (.47, -.14), (.5, -.1), (.5, .1), (.47, .14), (.3, .14), (.26, .08), (0, .1)] if s > 0 else [(0, -.1), (.26, -.08), (.3, -.14), (.47, -.14), (.5, -.1), (.5, .1), (.47, .14), (.3, .14)], "tyre", 18, "x"); k.x = Matrix.Identity(4)
    save(k, "truck", 1.5, 24)
if group == "street":
    k = Kit(); k.tube([(0, 0, 0), (0, 4, 0), (0, 7.6, 0), (0, 8.5, .35), (0, 8.85, 1.1), (0, 8.95, 2.2)], [.11, .085, .07, .06, .05, .045], "metal", 8); k.box((0, .25, 0), (.36, .5, .36), "concrete", bevel=.04); k.box((0, 8.93, 2.5), (.30, .11, .85), "metal", bevel=.04); k.box((0, 8.87, 2.52), (.22, .02, .62), "lamp_street", faces="yxXzZ"); save(k, "lamp", 2, 12)
    k = Kit(); k.box((0, .08, 0), (11, .16, 3.2), "paving", .4); k.box((0, 2.92, -.1), (10.4, .13, 2.9), "metal", bevel=.05); k.box((0, 2.80, -.1), (9.8, .05, .12), "lamp_street", faces="y")
    for x in (-4.8, -1.6, 1.6, 4.8): k.box((x, 1.5, -1.3), (.09, 2.8, .09), "metal")
    for x in (-3.2, 0, 3.2): k.box((x, 1.55, -1.3), (3.0, 2.1, .03), "car_glass")
    for x in (-3, 0.2): k.box((x, .58, -.75), (2.6, .07, .45), "timber", bevel=.02); k.box((x - 1, .33, -.75), (.07, .45, .35), "metal"); k.box((x + 1, .33, -.75), (.07, .45, .35), "metal")
    k.box((5.15, 1.5, -.2), (.16, 2.5, 1.5), "metal", bevel=.03)
    for s, f in ((-1, "x"), (1, "X")): k.box((5.15 + s * .085, 1.55, -.2), (.01, 2.1, 1.3), "poster", faces=f)
    k.tube([(-5.6, 0, 1.2), (-5.6, 3.0, 1.2)], .04, "metal", 8); k.box((-5.6, 2.85, 1.2), (.04, .62, .62), "sign_blue", bevel=.01); save(k, "busstop", 2.5, 24)
    k = Kit(); w = [(.0, .42), (.035, .45), (.06, .50), (.06, .54), (.02, .575), (.02, .60), (.06, .635), (.06, .675), (.035, .725), (.0, .755)]
    k.grid([[(-x - .06, y, z) for x, y in w] for z in (-2, -.7, .7, 2)], "galv"); k.grid([[(-x - .05, y, z) for x, y in w] for z in (-2, 2)], "galv", flip=True)
    for z in (-1, 1): k.box((0, .28, z), (.1, .95, .14), "galv")
    save(k, "rail", 1, 12)
    k = Kit(); k.lathe([(1.0, -26), (1.0, 0), (1.6, 0)], "concrete", 16); k.box((0, .6, 0), (17, 1.3, 2.4), "concrete", .3, bevel=.2); save(k, "pier", 4, 12)
    for nm, sit in (("person_a", 0), ("person_b", 0), ("person_sit", 1)):
        k = Kit(); f = nm == "person_b"
        if sit:
            for s in (-1, 1): k.tube([(s * .1, .50, .05), (s * .11, .52, -.35), (s * .11, .1, -.40)], [.085, .07, .05], "trousers", 8)
        else:
            for s in (-1, 1): st = s * .11; k.tube([(s * .10, .9, 0), (s * .10, .48, st * .6), (s * .10, .08, st)], [.09, .065, .048], "trousers", 8); k.box((s * .10, .045, st - .05), (.09, .09, .26), "black", bevel=.03)
            if f: k.lathe([(.27, .35), (.21, .75), (.16, 1.0)], "cloth", 12)
        b = -.38 if sit else 0; k.lathe([(.155, .86 + b), (.165, .95 + b), (.15, 1.1 + b), (.19, 1.32 + b), (.175, 1.42 + b), (.07, 1.48 + b), (.055, 1.54 + b)], "cloth", 12)
        k.sphere((0, 1.63 + b, -.005), (.085, .115, .10), "skin", 12, 9); k.sphere((0, 1.665 + b, .02), (.094, .10, .102), "hair", 12, 8)
        if f: k.sphere((0, 1.55 + b, .08), (.07, .12, .05), "hair", 8, 6)
        for s in (-1, 1): k.tube([(s * .19, 1.39 + b, 0), (s * .235, 1.12 + b, s * .03), (s * .22, .9 + b + (.05 if sit else 0), -s * .07 - (.2 if sit else 0))], [.055, .045, .035], "cloth" if s else "skin", 7); k.sphere((s * .22, .85 + b + (.05 if sit else 0), -s * .08 - (.24 if sit else 0)), .042, "skin", 6, 5)
        save(k, nm, .5, 16, 60)
    k = Kit(); q = random.Random(2); n = 14; R = [[(lambda d, e: (d[0] * e * 1.4, d[1] * e, d[2] * e * 1.1))((math.sin(pi * i / 9) * math.cos(2 * pi * j / n), math.cos(pi * i / 9), -math.sin(pi * i / 9) * math.sin(2 * pi * j / n)), 1 if i in (0, 9) else q.uniform(.78, 1.12)) for j in range(n)] for i in range(10)]
    k.grid(R, "rock", lambda i, j: (j * .2, i * .2), wrap=True, flip=True); save(k, "boulder", 1.5, 12, 25)
