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
    """k.fine holds railings, grilles and the like: a second object that the game only draws near by."""
    o = [k.obj(name, smooth)] + ([k.fine.obj("fine", smooth)] if getattr(k, "fine", None) else []); bake_ao(o, ao, s, 0.0); export(f"{OUT}/{name}.glb"); reset()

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
        k = Kit(); k.fine = Kit(); shops(k, w, d, r=r); block(k, w, d, 4, h, "f_apart", 0, 0, r.randint(0, 3) * .25)
        nf = int((h - 4) / 3.2 + .1)
        for x in (-w / 2 + .12, w / 2 - .12):
            for e in (-1, 1): k.box((x, h / 2 + 2, e * (d / 2 + .05)), (.36, h - 4, .22), "trim", faces="xXzZ")
        for f in range(nf): k.box((0, 4 + 3.2 * f + .08, 0), (w + .34, .16, d + .34), "slab")
        for f in range(nf):
            x = -w / 2 + 1.6 + 3.2 * r.randint(0, int(w / 3.2) - 1); y = 4 + 3.2 * f + .32
            k.box((x, y, d / 2 + .55), (2.9, .16, 1.1), "concrete", .3); k.box((x, y + .98, d / 2 + 1.06), (2.9, .06, .06), "metal")
            for q in range(9): k.fine.box((x - 1.4 + q * .35, y + .5, d / 2 + 1.06), (.03, .95, .03), "metal", faces="xXzZ")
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
    k = Kit(); k.box((0, .08, 0), (11, .16, 3.2), "paving", .4); k.box((0, 2.92, -.1), (10.4, .13, 2.9), "galv", bevel=.05); k.box((0, 2.80, -.1), (9.8, .05, .12), "lamp_street", faces="y")
    for x in (-4.8, -1.6, 1.6, 4.8): k.box((x, 1.5, -1.3), (.09, 2.8, .09), "galv")
    for x in (-3.2, 0, 3.2): k.box((x, 1.55, -1.3), (3.0, 2.1, .02), "clear_glass"); k.box((x, 2.62, -1.3), (3.1, .05, .05), "galv"); k.box((x, .48, -1.3), (3.1, .05, .05), "galv")
    for x in (-3, 0.2): k.box((x, .58, -.75), (2.6, .07, .45), "timber", bevel=.02); k.box((x - 1, .33, -.75), (.07, .45, .35), "galv"); k.box((x + 1, .33, -.75), (.07, .45, .35), "galv")
    k.box((5.15, 1.5, -.2), (.16, 2.5, 1.5), "galv", bevel=.03)
    for s, f in ((-1, "x"), (1, "X")): k.poly([(5.15 + s * .083, .5, -.2 + s * .65), (5.15 + s * .083, .5, -.2 - s * .65), (5.15 + s * .083, 2.6, -.2 - s * .65), (5.15 + s * .083, 2.6, -.2 + s * .65)], "poster", [(0, 0), (1, 0), (1, 1), (0, 1)])
    k.tube([(-5.6, 0, 1.2), (-5.6, 3.0, 1.2)], .04, "galv", 8); k.box((-5.6, 2.85, 1.2), (.04, .62, .62), "sign_blue", bevel=.01); save(k, "busstop", 2.5, 24)
    k = Kit(); w = [(.0, .42), (.035, .45), (.06, .50), (.06, .54), (.02, .575), (.02, .60), (.06, .635), (.06, .675), (.035, .725), (.0, .755)]
    k.grid([[(-x - .06, y, z) for x, y in w] for z in (-2, -.7, .7, 2)], "galv", flip=True); k.grid([[(-x - .05, y, z) for x, y in w] for z in (-2, 2)], "galv")
    for z in (-1, 1): k.box((0, .28, z), (.1, .95, .14), "galv")
    save(k, "rail", 1, 12)
    k = Kit(); k.lathe([(1.0, -26), (1.0, 0), (1.6, 0)], "concrete", 16); k.box((0, .6, 0), (17, 1.3, 2.4), "concrete", .3, bevel=.2); save(k, "pier", 4, 12)
    k = Kit(); q = random.Random(2); n = 14; R = [[(lambda d, e: (d[0] * e * 1.4, d[1] * e, d[2] * e * 1.1))((math.sin(pi * i / 9) * math.cos(2 * pi * j / n), math.cos(pi * i / 9), -math.sin(pi * i / 9) * math.sin(2 * pi * j / n)), 1 if i in (0, 9) else q.uniform(.78, 1.12)) for j in range(n)] for i in range(10)]
    k.grid(R, "rock", lambda i, j: (j * .2, i * .2), wrap=True, flip=True); save(k, "boulder", 1.5, 12, 25)

if group == "yard":
    # Fuel station with a small workshop, one piece; +z faces the road. The canopy stands clear of a sleeper coach.
    k = Kit(); k.box((0, -.55, 0), (21, 1.3, 9), "paving", .4, bevel=.04, faces="xXyzZ"); k.grid([[(x, .10, z) for x in np.linspace(-10.46, 10.46, 22)] for z in np.linspace(4.46, -4.46, 10)], "paving", lambda i, j: (j * .4, i * .4))
    def post(x, z, y0, y1, w, m):   # In lengths, because the shade is baked at the corners
        n = max(2, int((y1 - y0) / .7)); k.grid([[(x + a * w / 2, y0 + (y1 - y0) * i / n, z + b * w / 2) for a, b in ((-1, 1), (1, 1), (1, -1), (-1, -1))] for i in range(n + 1)], m, wrap=True)
    k.box((0, .115, 4.25), (21, .03, .16), "yellow")
    k.box((-3, 5.05, 1.6), (10.6, .62, 6.6), "white_paint", bevel=.04); k.box((-3, 5.05, 1.6), (10.66, .20, 6.66), "red_plastic", bevel=.02); k.box((-3, 4.72, 1.6), (10.2, .04, 6.2), "galv")
    for x in (-6, -3, 0): k.box((x, 4.69, 2.2), (1.3, .03, .34), "lamp_street", faces="yxXzZ")
    for x in (-6.9, .9): post(x, 1.0, .11, 4.72, .34, "white_paint"); k.box((x, .55, 1.0), (.42, .9, .42), "yellow", bevel=.04)
    k.poly([(-5.2, 4.80, 4.96), (-.8, 4.80, 4.96), (-.8, 5.32, 4.96), (-5.2, 5.32, 4.96)], "pump_sign", [(0, .75), (1, .75), (1, 1), (0, 1)])
    for x in (-4.9, -1.1):
        k.box((x, .17, 3.1), (1.7, .18, .9), "concrete", bevel=.05); k.box((x, 1.12, 3.1), (.86, 1.76, .50), "white_paint", bevel=.05); k.box((x, .62, 3.1), (.88, .62, .52), "red_plastic", bevel=.03)
        for e in (-1, 1): k.box((x, 1.62, 3.1 + e * .255), (.62, .34, .01), "black"); k.box((x - .10, 1.67, 3.1 + e * .262), (.34, .10, .004), "led_green", faces="zZ"); k.box((x + .455, 1.25, 3.1 + e * .12), (.06, .30, .10), "black", bevel=.02); k.tube([(x + .47, 1.36, 3.1 + e * .12), (x + .62, 1.0, 3.1 + e * .16), (x + .60, .45, 3.1 + e * .20), (x + .50, .34, 3.1 + e * .15), (x + .44, .60, 3.1 + e * .12)], .020, "black", 6)
        k.lathe([(.05, 0), (.05, 1.0), (0, 1.02)], "yellow", 10, "y", (x - .72, .26, 3.35)); k.lathe([(.05, 0), (.05, 1.0), (0, 1.02)], "yellow", 10, "y", (x + .72, .26, 3.35))
    # Price board on a mast.
    post(4.0, 3.7, .11, 3.76, .18, "galv"); k.box((4.0, 4.9, 3.7), (.22, 2.3, 1.7), "white_paint", bevel=.03)
    for e in (-1, 1): k.poly([(4.0 + e * .115, 3.8, 3.7 + e * .8), (4.0 + e * .115, 3.8, 3.7 - e * .8), (4.0 + e * .115, 6.0, 3.7 - e * .8), (4.0 + e * .115, 6.0, 3.7 + e * .8)], "pump_sign", [(0, .25), (.5, .25), (.5, .75), (0, .75)])
    # Office
    k.box((-4.6, 1.65, -3.0), (4.6, 3.1, 2.4), "plaster", .25); k.box((-4.6, 3.27, -3.0), (5.0, .16, 2.9), "concrete", .3); k.box((-3.3, 1.15, -1.79), (.95, 2.1, .04), "timber"); k.box((-5.4, 1.65, -1.79), (1.7, 1.1, .05), "car_glass"); k.box((-5.4, 1.07, -1.76), (1.85, .06, .12), "galv")
    # Workshop: steel posts, sheet roof, back wall, bench, a wheel on the wall, tyres and drums.
    for x in (5.2, 10.1):
        for z in (-3.9, .9): post(x, z, .11, 4.2, .14, "metal")
    k.box((7.65, 1.9, -4.04), (5.0, 3.6, .08), "galv"); [k.box((7.65, .3 + q * .3, -3.98), (4.9, .02, .03), "metal", faces="zZyY") for q in range(12)]; k.box((10.15, 1.9, -1.6), (.06, 3.6, 4.7), "galv")
    k.grid([[(x, 4.35 + .035 * math.cos(q * pi) + (z + 4.3) * .06, z) for q, x in enumerate(np.linspace(4.9, 10.4, 45))] for z in (-4.3, 1.5)], "galv", flip=True); k.box((7.65, 4.30, 1.45), (5.4, .62, .06), "white_paint")
    k.poly([(5.1, 4.02, 1.49), (10.2, 4.02, 1.49), (10.2, 4.58, 1.49), (5.1, 4.58, 1.49)], "pump_sign", [(0, 0), (1, 0), (1, .25), (0, .25)])
    k.box((7.2, .95, -3.55), (3.2, .08, .7), "timber", bevel=.02); [k.box((x, .5, -3.55), (.08, .85, .6), "metal") for x in (5.7, 7.2, 8.7)]; k.box((6.2, 1.12, -3.55), (.5, .25, .3), "red_plastic", bevel=.03); k.box((8.1, 1.08, -3.5), (.22, .18, .34), "metal", bevel=.03)
    for q in range(4): k.x = T((9.5, .24 + q * .27, .3), (0, q * .4, pi / 2)); k.lathe([(.29, -.12), (.44, -.12), (.49, -.07), (.49, .07), (.44, .12), (.29, .12), (.29, -.12)], "tyre", 22, "x"); k.x = Matrix.Identity(4)
    k.x = T((9.55, .62, -1.1), (0, 0, .22)); k.lathe([(.29, -.12), (.44, -.12), (.49, -.07), (.49, .07), (.44, .12), (.29, .12), (.29, -.12)], "tyre", 22, "x"); k.x = Matrix.Identity(4)
    for x, z, m in ((5.75, -.1, "sign_blue"), (5.9, -.85, "red_plastic"), (6.45, -.45, "sign_blue")): k.lathe([(0, 0), (.285, 0), (.29, .02), (.285, .29), (.30, .30), (.285, .31), (.285, .58), (.30, .59), (.285, .60), (.29, .86), (.27, .88), (0, .87)], m, 20, "y", (x, .1, z))
    k.box((7.9, .18, -.9), (1.5, .10, .5), "yellow", bevel=.03); k.lathe([(.05, 0), (.05, .4), (.035, .4), (.035, .62), (0, .62)], "red_plastic", 10, "y", (7.4, .2, -.9)); k.tube([(8.5, .25, -.9), (9.0, .9, -.9)], .02, "metal", 6)
    save(k, "pump", 3, 20)
    # What people send by bus: carton, jute sack, tin trunk. Origin under the middle.
    k = Kit(); k.box((0, .18, 0), (.46, .36, .36), "crate", bevel=.012); k.box((0, .361, 0), (.462, .003, .06), "truck_box"); k.box((0, .18, 0), (.464, .02, .364), "tarp"); save(k, "cargo_a", .5, 16)
    k = Kit(); se = lambda a, q: math.copysign(abs(a) ** q, a); k.grid([[(hw * se(math.cos(a), .6) * 1.25, y, hw * se(math.sin(a), .6)) for a in np.linspace(0, 2 * pi, 19)[:-1]] for y, hw in ((0, .14), (.02, .19), (.12, .215), (.26, .205), (.36, .17), (.41, .10), (.43, .05), (.47, .06), (.50, .085))], "jute", wrap=True, flip=True); k.torus(.052, .010, "tarp", 14, 5); 
    save(k, "cargo_b", .5, 16)
    k = Kit(); k.box((0, .17, 0), (.60, .33, .34), "sign_blue", bevel=.018); k.box((0, .30, 0), (.612, .025, .352), "galv", bevel=.004); [k.box((x, .17, 0), (.03, .345, .355), "galv", bevel=.004) for x in (-.2, .2)]; k.box((0, .26, .178), (.07, .09, .012), "galv", bevel=.003); [k.tube([(e * .30, .20, -.06), (e * .335, .16, -.05), (e * .335, .16, .05), (e * .30, .20, .06)], .008, "galv", 6) for e in (-1, 1)]; save(k, "cargo_c", .5, 16)

# --- Houses -------------------------------------------------------------------
class House(Kit):
    """Walls have real openings: a frame, a recessed pane or door, a sill and a sunshade."""
    def __init__(s): super().__init__(); s.fine = Kit()
    def thin(s, *a, **k): s.fine.x = s.x; s.fine.box(*a, **k)
    def side(s, a, b, y0, y1, holes, m="plaster", depth=.16):
        """Wall from a to b (x, z), outside on the right. holes: (kind, centre along the wall, bottom over y0, width, height)."""
        L = math.dist(a, b); ux, uz = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, nz = -uz, ux; P = lambda t, y, o=0.: (a[0] + ux * t + nx * o, y, a[1] + uz * t + nz * o)
        H = [(k, c - w / 2, c + w / 2, y0 + lo, y0 + lo + h) for k, c, lo, w, h in holes]
        cut = lambda v, n: sorted({round(q, 4) for q in v} | {round(v[0] + (v[1] - v[0]) * i / n, 4) for i in range(1, n)})
        X = cut([0, L] + [q for h in H for q in h[1:3]], 1 if H else 2); Y = cut([y0, y1] + [q for h in H for q in h[3:]], 1 if H else 2)
        for x0, x1 in zip(X, X[1:]):
            for q0, q1 in zip(Y, Y[1:]):
                mx, my = (x0 + x1) / 2, (q0 + q1) / 2
                if not any(h[1] < mx < h[2] and h[3] < my < h[4] for h in H): s.poly([P(x0, q0), P(x1, q0), P(x1, q1), P(x0, q1)], m)
        yaw = math.atan2(nx, nz); old = s.x
        for k, x0, x1, q0, q1 in H:
            for p in ([(x0, q0), (x0, q1)], [(x1, q1), (x1, q0)], [(x0, q1), (x1, q1)], [(x1, q0), (x0, q0)]): s.poly([P(*p[0]), P(*p[1]), P(*p[1], -depth), P(*p[0], -depth)][::-1], "trim")
            w, h = x1 - x0, q1 - q0; s.x = old @ T(P((x0 + x1) / 2, (q0 + q1) / 2, -depth), (0, yaw, 0)); uv = [(0, 0), (1, 0), (1, 1), (0, 1)]
            if k == "door":
                s.poly([(-w / 2, -h / 2, .01), (w / 2, -h / 2, .01), (w / 2, h / 2, .01), (-w / 2, h / 2, .01)], "door", uv)
                for e in (-1, 1): s.thin((e * (w / 2 - .035), 0, .05), (.07, h, .08), "frame_wood", faces="xXZ")
                s.thin((0, h / 2 - .035, .05), (w, .07, .08), "frame_wood", faces="yZ"); s.box((0, -h / 2 - .06, .34), (w + .5, .12, .70), "slab"); s.box((0, -h / 2 - .16, .52), (w + .7, .14, 1.05), "slab")
            else:
                fm = "frame_wood" if k == "win" else "frame_white"; s.panes = getattr(s, "panes", -1) + 1; s.poly([(-w / 2, -h / 2, .02), (w / 2, -h / 2, .02), (w / 2, h / 2, .02), (-w / 2, h / 2, .02)], "pane", [(s.panes + .002 + u * .996, v) for u, v in uv])
                for e in (-1, 1): s.thin((e * (w / 2 - .03), 0, .05), (.06, h, .07), fm, faces="xXZ"); s.thin((0, e * (h / 2 - .03), .05), (w, .06, .07), fm, faces="yYZ")
                n = max(1, round(w / .62))
                for i in range(1, n): s.thin((-w / 2 + w * i / n, 0, .05), (.05, h, .06), fm, faces="xXZ")
                s.thin((0, h * .2, .05), (w, .045, .06), fm, faces="yYZ")
                if k == "win":
                    for i in range(1, 5): s.thin((0, -h / 2 + h * i / 5, .115), (w, .014, .014), "iron", faces="yYZ")
                s.box((0, -h / 2 - .04, depth + .05), (w + .24, .08, .22), "slab", faces="xXyYZ")
            if k != "bare": s.box((0, h / 2 + .20, depth + .25), (w + .5, .08, .56), "slab", faces="xXyYZ")   # Sunshade
            s.x = old
    def body(s, w, d, y0, y1, front=(), back=(), left=(), right=(), cx=0., cz=0., m="plaster"):
        c = [(cx - w / 2, cz + d / 2), (cx + w / 2, cz + d / 2), (cx + w / 2, cz - d / 2), (cx - w / 2, cz - d / 2)]
        for i, h in enumerate((front, right, back, left)): s.side(c[i], c[(i + 1) % 4], y0, y1, h, m)
    def slab(s, w, d, y, cx=0., cz=0., t=.16, o=.0): s.box((cx, y + t / 2, cz), (w + o * 2, t, d + o * 2), "slab")
    def pillar(s, x, z, y0, y1, r=.15, m="plaster"):
        s.box((x, (y0 + y1) / 2, z), (r * 2, y1 - y0, r * 2), m, faces="xXzZ"); s.box((x, y0 + .16, z), (r * 2 + .10, .32, r * 2 + .10), "trim"); s.box((x, y1 - .09, z), (r * 2 + .12, .18, r * 2 + .12), "trim")
    def rail(s, pts, y, m="iron", h=.95, step=.14):
        for (x0, z0), (x1, z1) in zip(pts, pts[1:]):
            L = math.dist((x0, z0), (x1, z1)); n = max(2, round(L / step)); yaw = math.atan2(-(z1 - z0), x1 - x0); s.box(((x0 + x1) / 2, y + h, (z0 + z1) / 2), (L + .05, .05, .06), m, rot=(0, yaw, 0)); s.box(((x0 + x1) / 2, y + .10, (z0 + z1) / 2), (L, .03, .03), m, rot=(0, yaw, 0), faces="yYzZ")
            for i in range(n + 1): s.thin((x0 + (x1 - x0) * i / n, y + h / 2 + .05, z0 + (z1 - z0) * i / n), (.018, h - .1, .018), m, rot=(0, yaw, 0), faces="xXzZ")
    def balusters(s, x0, x1, z, y):   # Cast concrete balustrade
        n = round((x1 - x0) / .24); s.box(((x0 + x1) / 2, y + .88, z), (x1 - x0 + .1, .10, .20), "trim", bevel=.02); s.box(((x0 + x1) / 2, y + .06, z), (x1 - x0 + .1, .12, .18), "trim")
        s.fine.x = s.x
        for i in range(n): s.fine.lathe([(.035, .12), (.075, .34), (.03, .62), (.055, .83)], "trim", 6, "y", (x0 + (i + .5) * (x1 - x0) / n, y, z))
    def flat_roof(s, w, d, y, cx=0., cz=0., par=.75, tank=True):
        s.box((cx, y - .1, cz), (w - .1, .2, d - .1), "roof", .2, faces="Y"); s.slab(w, d, y - .16, cx, cz, .16, .28)
        for e in (-1, 1): s.box((cx, y + par / 2, cz + e * (d / 2 - .06)), (w, par, .12), "plaster", faces="YzZ"); s.box((cx + e * (w / 2 - .06), y + par / 2, cz), (.12, par, d - .24), "plaster", faces="YxX"); s.box((cx, y + par + .03, cz + e * (d / 2 - .06)), (w + .08, .06, .22), "trim"); s.box((cx + e * (w / 2 - .06), y + par + .03, cz), (.22, .06, d), "trim")
        if tank: s.lathe([(0, 1.62), (.25, 1.60), (.30, 1.48), (.60, 1.36), (.63, 1.28), (.63, .30), (0, .30)], "tank", 14, "y", (cx - w * .28, y, cz - d * .26)); s.box((cx - w * .28, y + .15, cz - d * .26), (1.4, .3, 1.4), "slab")
        s.tube([(cx + w / 2 + .07, y - .1, cz + d / 2 - .5), (cx + w / 2 + .07, .1, cz + d / 2 - .5)], .045, "pipe", 6, False)
    def tiled(s, w, d, y, H, cx=0., cz=0., o=.65, hip=0.):
        """Pitched roof along x, with thickness, rafters' ends and a ridge."""
        for e in (1, -1):
            z0, y0 = e * (d / 2 + o), y - o * H / (d / 2); a, b = w / 2 + o, w / 2 + o - hip; sl = math.hypot(d / 2 + o, H + y - y0)
            q = [(cx - a, y0, cz + z0), (cx + a, y0, cz + z0), (cx + b, y + H, cz), (cx - b, y + H, cz)]; uv = [(0, 0), (2 * a / 2.6, 0), ((a + b) / 2.6, sl / 2.6), ((a - b) / 2.6, sl / 2.6)]
            top = [(px, py + .10, pz) for px, py, pz in q]; s.poly(top if e > 0 else top[::-1], "tiles", uv if e > 0 else uv[::-1]); s.poly(q[::-1] if e > 0 else q, "planks", [(0, 0), (3, 0), (3, 2), (0, 2)])
            f = [q[0], q[1], top[1], top[0]]; s.poly(f if e > 0 else f[::-1], "frame_wood")
            for sx in (-1, 1):
                if hip: continue
                g = [q[1], q[2], top[2], top[1]] if sx > 0 else [q[3], q[0], top[0], top[3]]; s.poly(g if e > 0 else g[::-1], "frame_wood")
        if hip:
            for sx in (1, -1): a, b = w / 2 + o, w / 2 + o - hip; y0 = y - o * H / (d / 2); q = [(cx + sx * a, y0 + .1, cz + d / 2 + o), (cx + sx * a, y0 + .1, cz - d / 2 - o), (cx + sx * b, y + H + .1, cz)]; s.poly(q if sx > 0 else q[::-1], "tiles", [(0, 0), (d / 2.6 + .5, 0), (d / 5.2 + .25, 2)])
        else:
            for sx in (1, -1): q = [(cx + sx * w / 2, y, cz + d / 2), (cx + sx * w / 2, y, cz - d / 2), (cx + sx * w / 2, y + H, cz)]; s.poly(q if sx > 0 else q[::-1], "plaster")
        s.tube([(cx - w / 2 - o + hip, y + H + .12, cz), (cx + w / 2 + o - hip, y + H + .12, cz)], .10, "ridge", 8)
    def plinth(s, w, d, h, cx=0., cz=0.): s.box((cx, h / 2 - .3, cz), (w + .16, h + .6, d + .16), "stone_grey", faces="xXYzZ")
    def yard(s, w, z, gate, y=1.15):
        """Front wall of the plot with a steel gate."""
        g0, g1 = gate - 1.1, gate + 1.1
        for x0, x1 in ((-w / 2, g0), (g1, w / 2)):
            if x1 - x0 > .4: s.box(((x0 + x1) / 2, y / 2 - .2, z), (x1 - x0, y + .4, .16), "plaster", faces="xXzZ"); s.box(((x0 + x1) / 2, y + .04, z), (x1 - x0 + .06, .08, .26), "trim")
        for x in (g0, g1, -w / 2, w / 2): s.box((x, y / 2, z), (.32, y + .5, .32), "plaster"); s.box((x, y + .30, z), (.42, .10, .42), "trim", bevel=.03)
        for i in range(17): s.thin((g0 + .2 + i * (g1 - g0 - .4) / 16, .62, z), (.02, 1.05, .02), "gate", faces="xXzZ")
        for yy in (.15, .62, 1.12): s.box((gate, yy, z), (g1 - g0 - .32, .045, .035), "gate")
if group in ("house1", "house2"):
    H1 = 3.2; P = .45
    if group == "house1":
        # One storey, porch on pillars, flat roof with the stair head.
        k = House(); k.plinth(9, 7.4, P, 0, -.9); k.body(9, 7.4, P, P + H1, [("door", 3.2, 0, 1.15, 2.2), ("win", 6.8, .85, 1.7, 1.35)], [("win", 2.2, .95, 1.2, 1.2), ("win", 6.4, .95, 1.2, 1.2)], [("win", 3.6, .95, 1.4, 1.2)], [("win", 2.2, .95, 1.2, 1.2), ("win", 5.2, .95, 1.2, 1.2)], 0, -.9)
        k.plinth(4.6, 1.7, P - .02, -2.2, 3.6); k.slab(4.8, 2.0, P + 2.62, -2.2, 3.7, .18, .1); [k.pillar(x, 4.35, P, P + 2.62) for x in (-4.3, -.1)]; k.rail([(-4.15, 4.35), (-2.1, 4.35)], P); k.flat_roof(9, 7.4, P + H1, 0, -.9); y = P + H1
        k.body(2.6, 2.6, y, y + 2.3, [("door", 1.3, .02, .9, 1.9)], cx=2.6, cz=-2.6); k.slab(2.6, 2.6, y + 2.3, 2.6, -2.6, .14, .25); k.yard(11, 4.95, -2.1); save(k, "bld_house_a", 2.2, 24)
        # Two storeys with a balcony over the porch.
        k = House(); k.plinth(9, 8, P, 0, -1.4); W2 = [("win", 2.0, .9, 1.3, 1.3), ("win", 6.0, .9, 1.3, 1.3)]; B = [("win", 2.2, .95, 1.2, 1.2), ("win", 6.6, .95, 1.2, 1.2)]
        k.body(9, 8, P, P + H1, [("win", 2.2, .85, 1.8, 1.4), ("door", 6.4, 0, 1.2, 2.25)], B, W2, W2, 0, -1.4); y = P + H1; k.slab(9, 8, y - .1, 0, -1.4, .2, .05); k.body(9, 8, y + .1, y + H1, [("winw", 2.2, .75, 2.0, 1.5), ("door", 6.4, 0, 1.2, 2.2)], B, W2, W2, 0, -1.4)
        k.plinth(5, 2, P - .02, 1.9, 3.6); k.slab(5.0, 2.1, y - .12, 1.9, 3.65, .2, .06); [k.pillar(x, 4.45, P, y - .12, .17) for x in (-.35, 4.15)]; k.balusters(-.5, 4.3, 4.55, y + .08); k.rail([(-.5, 4.5), (-.5, 2.7)], y + .06); k.rail([(4.3, 4.5), (4.3, 2.7)], y + .06)
        k.slab(5.2, 1.6, y + H1 - .3, 1.9, 3.3, .12, .05); k.flat_roof(9, 8, y + H1, 0, -1.4); k.yard(11, 5.6, 1.9); save(k, "bld_house_b", 2.4, 24)
        # Village house: clay tiles, veranda on wooden posts.
        k = House(); k.plinth(9, 8.4, .5, 0, 0); k.body(9, 6, .5, 3.3, [("win", 1.7, .8, 1.1, 1.15), ("door", 4.5, 0, 1.15, 2.1), ("win", 7.3, .8, 1.1, 1.15)], [("win", 4.5, .9, 1.1, 1.0)], [("win", 3, .9, 1.0, 1.0)], [("win", 3, .9, 1.0, 1.0)], 0, -1.2); k.tiled(9, 6, 3.3, 1.75, 0, -1.2, .55)
        for x in (-4.2, -1.45, 1.45, 4.2): k.box((x, 1.6, 3.85), (.15, 2.2, .15), "frame_wood", faces="xXzZ"); k.box((x, .62, 3.85), (.28, .26, .28), "stone_grey")
        k.box((0, 2.70, 3.85), (9.2, .14, .16), "frame_wood"); q = [(-4.9, 2.62, 4.35), (4.9, 2.62, 4.35), (4.9, 3.28, 1.6), (-4.9, 3.28, 1.6)]; k.poly([(a, b + .09, c) for a, b, c in q], "tiles", [(0, 0), (3.8, 0), (3.8, 1.1), (0, 1.1)]); k.poly(q[::-1], "planks", [(0, 0), (3, 0), (3, 1), (0, 1)]); k.poly([q[0], q[1], (4.9, 2.71, 4.35), (-4.9, 2.71, 4.35)], "frame_wood"); [k.poly([(e * 4.9, 2.62, 4.35), (e * 4.9, 3.28, 1.6), (e * 4.9, 3.37, 1.6), (e * 4.9, 2.71, 4.35)][::e], "frame_wood") for e in (-1, 1)]
        k.box((-3, .72, 3.3), (1.9, .06, .8), "planks"); [k.box((-3 + a * .85, .6, 3.3 + b * .33), (.07, .25, .07), "frame_wood") for a in (-1, 1) for b in (-1, 1)]; save(k, "bld_house_c", 2.2, 24)
    else:
        # Narrow town house of three storeys, a balcony on every floor.
        k = House(); k.plinth(7.6, 8.6, .3, 0, -.9); y = .3; S_ = [("win", 2.2, .9, 1.2, 1.25), ("win", 6.2, .9, 1.2, 1.25)]; B = [("win", 2, .95, 1.1, 1.2), ("win", 5.6, .95, 1.1, 1.2)]
        k.body(7.6, 8.6, y, y + 3.2, [("winw", 2.3, .7, 2.3, 1.6), ("door", 5.9, 0, 1.2, 2.25)], B, S_, S_, 0, -.9)
        for f in (1, 2):
            y += 3.2; k.slab(7.6, 8.6, y - .1, 0, -.9, .2, .06); k.body(7.6, 8.6, y + .1, y + 3.2, [("door", 2.3, 0, 1.3, 2.2), ("winw", 5.7, .8, 1.7, 1.4)], B, S_, S_, 0, -.9); k.slab(4.0, 1.35, y - .08, -1.5, 4.0, .16, .04); k.rail([(-3.4, 3.4), (-3.4, 4.6), (.4, 4.6), (.4, 3.4)], y + .06, "iron" if f == 1 else "frame_white")
        for x in (-3.65, 3.65): k.box((x, 5.1, 3.5), (.34, 9.6, .24), "trim", faces="xXzZ")
        k.slab(4.2, 1.5, y + 2.75, -1.5, 4.0, .12, .04); k.flat_roof(7.6, 8.6, y + 3.2, 0, -.9); y += 3.2; k.body(2.4, 2.6, y, y + 2.3, [("door", 1.2, .02, .9, 1.9)], cx=1.9, cz=-3.2); k.slab(2.4, 2.6, y + 2.3, 1.9, -3.2, .14, .22); save(k, "bld_house_d", 2.6, 24)
        # Villa: tiled main house with a round-pillared porch and a lower flat wing with a roof terrace.
        k = House(); k.plinth(8, 8, P, -2.6, -1.2); W2 = [("win", 2.0, .9, 1.3, 1.3), ("win", 6.0, .9, 1.3, 1.3)]
        k.body(8, 8, P, P + H1, [("winw", 2.0, .8, 1.9, 1.5), ("door", 5.4, 0, 1.4, 2.3)], W2, W2, W2[1:], -2.6, -1.2); y = P + H1; k.slab(8, 8, y - .1, -2.6, -1.2, .2, .10); k.body(8, 8, y + .1, y + 2.9, [("winw", 2.0, .8, 1.9, 1.35), ("door", 5.4, 0, 1.4, 2.15)], W2, W2, W2, -2.6, -1.2); k.tiled(8, 8, y + 2.9, 2.1, -2.6, -1.2, .7, 2.6)
        k.plinth(5, 6, P, 3.9, -2.2); k.body(5, 6, P, y, [("winw", 2.5, .8, 2.2, 1.5)], [("win", 2.5, .95, 1.2, 1.2)], (), [("win", 3, .9, 1.5, 1.3)], 3.9, -2.2); k.slab(5, 6, y - .1, 3.9, -2.2, .2, .2); k.box((3.9, y + .11, -2.2), (5, .02, 6), "roof", .3, faces="Y"); k.balusters(1.6, 6.3, .72, y + .1); k.rail([(6.35, .7), (6.35, -5.1), (1.5, -5.1)], y + .1, "frame_white")
        k.plinth(4.4, 2.0, P - .02, -1.2, 3.75); k.slab(4.4, 2.1, y - .12, -1.2, 3.8, .2, .08)
        for x in (-3.1, .7): k.lathe([(.24, P), (.24, P + .18), (.17, P + .28), (.15, y - .5), (.21, y - .36), (.24, y - .12)], "trim", 14, "y", (x, 0, 4.55))
        k.balusters(-3.3, .9, 4.7, y + .08); k.rail([(-3.3, 4.6), (-3.3, 2.9)], y + .06, "frame_white"); k.rail([(.9, 4.6), (.9, 2.9)], y + .06, "frame_white"); k.yard(14, 5.9, -1.2); save(k, "bld_house_e", 2.4, 24)
if group == "barrier":   # Cast concrete divider, 4 m
    k = Kit(); w = [(.30, 0), (.30, .08), (.145, .33), (.10, .84), (.08, .87)]; P = [[(-x, y, z) for x, y in w] + [(x, y, z) for x, y in w[::-1]] for z in (-1.985, -1, 0, 1, 1.985)]; k.grid(P, "barrier", flip=True)
    for z, e in ((-1.985, 1), (1.985, -1)): k.poly([(-x, y, z) for x, y in w][::e] + [(x, y, z) for x, y in w[::-1]][::e] if e > 0 else ([(-x, y, z) for x, y in w] + [(x, y, z) for x, y in w[::-1]])[::-1], "barrier")
    for e in (-1, 1): k.box((e * .115, .62, 0), (.03, .10, .10), "reflector")
    save(k, "barrier", 1, 16)
