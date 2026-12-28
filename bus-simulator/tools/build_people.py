"""People of the game: blender -b --python build_people.py -- <ara3d assets dir> <out dir> [index ...]
Writes person_<i>.npz (near and far mesh, bone weights, atlas rectangles, bone matrices of every pose)."""
import sys, json, math, bpy, bmesh, numpy as np
from mathutils import Vector; from mathutils.bvhtree import BVHTree
sys.path.insert(0, __file__.rsplit("/", 1)[0]); from people import *
argv = sys.argv[sys.argv.index("--") + 1:]; SRC, OUT = argv[:2]; D = Data(SRC); TILE = 1024
CAST = [
    dict(name="shirt", male=1, outfit="male_casualsuit01", hair="hair_short01", shoes="shoes_shoes04", skin=("middleage", .40), shape=dict(old=.25, weight=.58, muscle=.5, height=.48), moustache=.85, brow=1),
    dict(name="stripe", male=1, outfit="male_casualsuit03", hair="hair_culturalibre_hair_02", shoes="shoes_shoes01", skin=("young", .30), shape=dict(old=.0, weight=.45, muscle=.55, height=.52), moustache=0, brow=6),
    dict(name="tee", male=1, outfit="male_casualsuit04", hair="hair_short04", shoes="shoes_shoes02", skin=("young", .55), shape=dict(old=.0, weight=.42, muscle=.55, height=.55), moustache=0, brow=3),
    dict(name="kurta", male=1, outfit="male_casualsuit02", hair="hair_short01", grey=.8, shoes="shoes_shoes04", skin=("old", .35), shape=dict(old=.75, weight=.55, muscle=.42, height=.42), moustache=.9, brow=1, skirt=dict(hem=.44, flare=.06, top=1)),
    dict(name="suit", male=1, outfit="male_elegantsuit01", hair="hair_short01", shoes="shoes_shoes01", skin=("middleage", .22), shape=dict(old=.3, weight=.62, muscle=.5, height=.50), moustache=0, brow=6),
    dict(name="saree", male=0, outfit="female_casualsuit01", hair="hair_rehmanpolanski_hair_bun_brown", shoes="shoes_shoes04", skin=("middleage", .30), shape=dict(old=.25, weight=.60, muscle=.45, height=.42), moustache=0, brow=9, skirt=dict(hem=.035, flare=.05, top=0), sash="pallu", cut="skirt", bindi=1),
    dict(name="salwar", male=0, outfit="female_casualsuit01", hair="hair_culturalibre_hair_01", shoes="shoes_shoes04", skin=("young", .25), shape=dict(old=.0, weight=.48, muscle=.45, height=.45), moustache=0, brow=9, skirt=dict(hem=.42, flare=.09, top=1), sash="dupatta", bindi=1),
    dict(name="jeans", male=0, outfit="female_casualsuit01", hair="hair_ponytail01", shoes="shoes_shoes02", skin=("young", .18), shape=dict(old=.0, weight=.42, muscle=.5, height=.50), moustache=0, brow=9)]
smooth = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

def bvh(v, f): return BVHTree.FromPolygons([[float(q) for q in p] for p in v], [[int(i) for i in dict.fromkeys(q)] for q in f if len(set(q)) > 2])

class Part:
    def __init__(s, name, v, f, fuv, uv, w, src=None, rect=None, channel=0, budget=600): s.name, s.v, s.f, s.fuv, s.uv, s.w, s.src, s.rect, s.channel, s.budget = name, np.asarray(v, float), f, fuv, np.asarray(uv, float), w, src, rect, channel, budget

def components(n, faces):
    p = np.arange(n)
    def find(a):
        while p[a] != a: p[a] = p[p[a]]; a = p[a]
        return a
    for f in faces:
        r = find(f[0])
        for q in f[1:]: p[find(q)] = r
    return np.array([find(i) for i in range(n)])

def hull_radius(P, th):
    """Distance from the origin to the convex hull of 2D points along each angle."""
    P = P[np.lexsort((P[:, 1], P[:, 0]))]; cr = lambda o, a, b: (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]); H = []
    for part in (P, P[::-1]):
        h = []
        for q in part:
            while len(h) > 1 and cr(h[-2], h[-1], q) <= 0: h.pop()
            h.append(q)
        H += h[:-1]
    A = np.array(H); B = np.roll(A, -1, 0); E = B - A; n = np.stack([E[:, 1], -E[:, 0]], 1); d = (n * A).sum(1); u = np.stack([np.cos(th), np.sin(th)], 1); k = n @ u.T
    with np.errstate(divide="ignore", invalid="ignore"): t = np.where(k > 1e-9, d[:, None] / k, 9e9)
    return t.min(0)

def skirt(r, V, W, hem, flare, top, waist=None):
    """Cloth hanging from the waist, shaped in the standing pose and then moved back to the rest pose."""
    walk(r, .25, 0.0, 0.0); P = r.skin(V, W); body = W[:, [BID[b] for b in BID if b.split(".")[0] in ("arm", "fore", "twist", "hand", "thumb", "fingers", "tips", "clav")]].sum(1) < .2; P = P[body]; hipy = r.at("thigh.L")[1]; kneey = r.at("calf.L")[1]
    y0 = waist or r.at("waist")[1] + .05; n = 40; th = np.linspace(0, 2 * np.pi, n + 1)[:-1]; ys = np.concatenate([np.linspace(y0, hipy, 6), np.linspace(hipy, hem, 13)[1:]]); c = np.array([P[np.abs(P[:, 1] - hipy) < .05][:, 0].mean(), P[np.abs(P[:, 1] - hipy) < .05][:, 2].mean()]); R = []
    for i, y in enumerate(ys):
        q = P[np.abs(P[:, 1] - y) < .035][:, [0, 2]] - c; rad = hull_radius(q, th) + .012
        if R and y < hipy + .05: rad = np.maximum(rad, R[-1] * (.985 if hem < .2 else .995))
        R.append(rad)
    R = np.array(R)
    for _ in range(2): R = (np.roll(R, 1, 1) + 2 * R + np.roll(R, -1, 1)) / 4
    drop = np.clip((hipy - ys) / (hipy - hem), 0, 1)[:, None]; pl = np.exp(-((np.angle(np.exp(1j * (th - np.pi / 2)))) / .55) ** 2); R = R + drop * flare * .5 + drop ** .7 * .010 * np.cos(9 * th + .6) + drop ** .6 * .014 * np.cos(26 * th) * (pl if hem < .2 else .2)
    X = np.stack([c[0] + R * np.cos(th), np.repeat(ys[:, None], n, 1), c[1] + R * np.sin(th)], 2).reshape(-1, 3); w = np.zeros((len(X), len(BONES))); x, y = X[:, 0], X[:, 1]
    down = smooth(hipy + .07, hipy - .13, y); left = smooth(-.11, .11, x); low = smooth(kneey + .07, kneey - .07, y); up = smooth(hipy + .06, y0, y); w[:, BID["hips"]] = (1 - down) * (1 - up); w[:, BID["waist"]] = (1 - down) * up
    for e, s_ in (("L", left), ("R", 1 - left)): w[:, BID[f"thigh.{e}"]] = down * s_ * (1 - low); w[:, BID[f"calf.{e}"]] = down * s_ * low
    f = [(i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j) for i in range(len(ys) - 1) for j in range(n)]; uv = [(j / n, 1 - (y0 - y) / (y0 - hem)) for y in ys for j in range(n + 1)]; fu = [(i * (n + 1) + j, i * (n + 1) + j + 1, (i + 1) * (n + 1) + j + 1, (i + 1) * (n + 1) + j) for i in range(len(ys) - 1) for j in range(n)]
    f = [q[::-1] for q in f]; fu = [q[::-1] for q in fu]; r_ = r.unskin(X, w); r.reset(); return r_, f, fu, uv, w

def sash(r, V, W, F, path, width, lift):
    """A strip of cloth laid over the standing figure along a rough centre line."""
    arm = W[:, [BID[b] for b in BID if b.split(".")[0] in ("arm", "fore", "twist", "hand", "thumb", "fingers", "tips")]].sum(1) > .35; F = [q for q in ([int(i) for i in dict.fromkeys(f)] for f in F) if len(q) > 2 and not arm[q].any()]; walk(r, .25, 0.0, 0.0); P = r.skin(V, W); t = bvh(P, F); h = r.at("chest"); H = r.at("hips"); path = np.array([[p[0], (H if p[3] else h)[1] + p[1], h[2] + p[2], p[3], p[4]] for p in path], float); n = 26; m = 7
    s = np.linspace(0, len(path) - 1, n); C = np.stack([np.interp(s, range(len(path)), path[:, k]) for k in range(3)], 1)
    for _ in range(3): C[1:-1] = (C[:-2] + 2 * C[1:-1] + C[2:]) / 4
    X, w = [], []
    for i in range(n):
        d = unit(C[min(i + 1, n - 1)] - C[max(i - 1, 0)]); near = t.find_nearest(Vector(C[i])); o = unit(np.array(C[i]) - np.array(near[0])) if near[3] > .01 else np.array(near[1]); side = unit(np.cross(d, o))
        for j in range(m):
            q = C[i] + side * (j / (m - 1) - .5) * width * (1 + .15 * np.sin(i * .7)); loc, nor, k, dist = t.find_nearest(Vector(q)); loc = np.array(loc); nor = np.array(nor); ax_ = loc - [h[0], min(loc[1] - .01, h[1] + .12), h[2] + .03]; nor = nor if nor @ ax_ > 0 else -nor; free = path[int(round(s[i])), 4]; q = q * free + (loc + nor * (lift + .006 * np.sin(j * 2.1 + i * .4))) * (1 - free) if free else loc + nor * (lift + .006 * np.sin(j * 2.1 + i * .4)); X.append(q); vs = F[k]; dd = 1 / (np.linalg.norm(P[list(vs)] - loc, axis=1) + 1e-3); w.append((W[list(vs)] * dd[:, None]).sum(0) / dd.sum())
    X = np.array(X).reshape(n, m, 3); w = np.array(w).reshape(n, m, -1)
    for _ in range(3): X[1:-1] = (X[:-2] + 2 * X[1:-1] + X[2:]) / 4; X[:, 1:-1] = (X[:, :-2] + 2 * X[:, 1:-1] + X[:, 2:]) / 4; w[1:-1] = (w[:-2] + 2 * w[1:-1] + w[2:]) / 4
    X = X.reshape(-1, 3); w = w.reshape(n * m, -1); free = np.repeat(np.interp(s, range(len(path)), path[:, 4]), m)
    for i, q in enumerate(X):   # smoothing pulls the cloth into the shoulders: lift it out again
        loc, nor, _, _ = t.find_nearest(Vector(q)); loc = np.array(loc); nor = np.array(nor); ax_ = loc - [h[0], min(loc[1] - .01, h[1] + .12), h[2] + .03]; nor = nor if nor @ ax_ > 0 else -nor; d = (q - loc) @ nor
        if free[i] < .2 and d < lift * .8: X[i] = q + nor * (lift * .8 - d)
    o = np.argsort(-w, 1)[:, 3:]; np.put_along_axis(w, o, 0, 1); w /= w.sum(1, keepdims=True); f = [(i * m + j, i * m + j + 1, (i + 1) * m + j + 1, (i + 1) * m + j) for i in range(n - 1) for j in range(m - 1)]; uv = [(j / (m - 1), i / (n - 1)) for i in range(n) for j in range(m)]; R = r.unskin(X, w); r.reset(); return R, f, f, uv, w

def make_object(p):
    me = bpy.data.meshes.new(p.name); fs, us = [], []
    for f, u in zip(p.f, p.fuv):
        q = [(a, b) for k, (a, b) in enumerate(zip(f, u)) if a not in f[:k]]
        if len(q) > 2: fs.append([a for a, _ in q]); us += [b for _, b in q]
    me.from_pydata([tuple(x) for x in p.v], [], fs); l = me.uv_layers.new(name="UV"); l.data.foreach_set("uv", p.uv[us].ravel()); me.update(); o = bpy.data.objects.new(p.name, me); bpy.context.collection.objects.link(o)
    for i, b in enumerate(BONES):
        g = o.vertex_groups.new(name=str(i))
        for k in np.nonzero(p.w[:, i] > .004)[0]: g.add([int(k)], float(p.w[k, i]), "REPLACE")
    return o

def drop_loose(o): bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS"); bmesh.ops.triangulate(bm, faces=bm.faces); bm.to_mesh(o.data); bm.free()

def arrays(o, budget):
    drop_loose(o); n = len(o.data.polygons)
    if n > budget:
        bpy.context.view_layer.objects.active = o; m = o.modifiers.new("d", "DECIMATE"); m.ratio = budget / n; m.use_collapse_triangulate = True; dg = bpy.context.evaluated_depsgraph_get(); me = o.evaluated_get(dg).to_mesh()
    else: me = o.data
    v = np.array([x.co for x in me.vertices]); nr = np.array([x.normal for x in me.vertices]); w = np.zeros((len(v), len(BONES)))
    for x in me.vertices:
        for g in x.groups: w[x.index, g.group] = g.weight
    uv = np.zeros(len(me.loops) * 2); me.uv_layers[0].data.foreach_get("uv", uv); li = np.array([l.vertex_index for l in me.loops]); tri = np.array([list(p.loop_indices) for p in me.polygons]); return v, nr, w, uv.reshape(-1, 2), li, tri

def pack_islands(parts, area, big):
    """Skin islands (a UV rectangle of the source each) placed into the free areas; faces keep more pixels."""
    P = parts; isl = {}; comp = components(len(P.uv), P.fuv); rects = []
    for c in np.unique(comp[[f[0] for f in P.fuv]]):
        u = P.uv[comp == c]; a, b = u.min(0) - .004, u.max(0) + .004; rects.append((c, a, b, 1.6 if big(u) else 1.0))
    lo, hi = 50.0, 3000.0
    def place(s):
        out = {}; shelves = [[x, y, x + w, y + h, 0, 0, 0] for x, y, w, h in area]   # x0 y0 x1 y1 cursor-x cursor-y row-height
        for c, a, b, g in sorted(rects, key=lambda q: -(q[2] - q[1])[1] * q[3]):
            w, h = (b - a) * s * g; done = False
            for sh in shelves:
                if sh[4] + w > sh[2] - sh[0]: nx, ny, rh = 0, sh[5] + sh[6], 0
                else: nx, ny, rh = sh[4], sh[5], sh[6]
                if nx + w <= sh[2] - sh[0] and ny + h <= sh[3] - sh[1]: out[c] = (a, b, sh[0] + nx, sh[1] + ny, w, h); sh[4], sh[5], sh[6] = nx + w, ny, max(rh, h); done = True; break
            if not done: return None
        return out
    for _ in range(30):
        m = (lo + hi) / 2
        if place(m): lo = m
        else: hi = m
    pl = place(lo); uv = P.uv.copy(); jobs = []
    for c, (a, b, x, y, w, h) in pl.items(): k = comp == c; uv[k] = np.stack([(x + (P.uv[k, 0] - a[0]) / (b[0] - a[0]) * w) / TILE, 1 - (y + (b[1] - P.uv[k, 1]) / (b[1] - a[1]) * h) / TILE], 1); jobs.append([float(a[0]), float(1 - b[1]), float(b[0]), float(1 - a[1]), float(x), float(y), float(w), float(h)])
    return uv, jobs

def frames(r):
    out = []; add = lambda: out.append(r.matrices().copy())
    for i in range(16): walk(r, i / 16); add()
    for b in (0, 1.6): stand(r, b, 1); add()
    for b in (0, 1.2): stand(r, b, -1, phone=True); add()
    for b in (0, 1.6): stand(r, b, -1, fold=True); add()
    for b in (0, 1.4): sit(r, look=(0, 8 + b)); add()
    for b in (0, 1.4): sit(r, look=(26, 4 + b), feet=((.13, .09, .47), (-.10, .09, .38))); add()
    c = np.array([0, .59, .79]); g = lambda a, rad=.215: c + np.array([math.cos(a) * rad, math.sin(a) * rad * .72, math.sin(a) * rad * .69 - .055]); sit(r, lean=-10, hands=(g(.25), g(math.pi - .25)), feet=((.20, .12, .62), (-.16, .14, .64)), grip=62, elbow=(1, -1, -.2), foot_pitch=-24, look=(0, 2)); add()   # 26 bus driver
    sit(r, hip=(0, .30, 0), lean=-20, hands=((.17, .62, .42), (-.17, .62, .42)), feet=((.14, .12, .72), (-.10, .12, .72)), grip=62, foot_pitch=-30, look=(0, 2)); add()   # 27 car
    sit(r, hip=(0, .86, 0), lean=8, hands=((.31, 1.02, .42), (-.31, 1.02, .42)), feet=((.19, .38, .12), (-.19, .38, .12)), knees=.55, grip=66, elbow=(1, -.4, -.3), look=(0, 0)); add()   # 28 motorcycle
    sit(r, hip=(0, .80, 0), lean=-2, hands=((.27, 1.06, .62), (-.27, 1.06, .62)), feet=((.15, .44, .46), (-.15, .44, .46)), knees=.4, grip=66, look=(0, 2)); add()   # 29 auto rickshaw
    sit(r, hip=(0, 1.16, 0), lean=0, hands=((.17, 1.46, .50), (-.17, 1.46, .50)), feet=((.27, .78, .50), (-.27, .78, .50)), knees=.5, grip=66, look=(0, 6)); add()   # 30 tractor
    sit(r, hip=(0, .92, 0), lean=-2, hands=((.13, 1.02, .24), (-.13, 1.02, .24)), feet=((.22, .46, .16), (-.22, .46, .16)), knees=.5, grip=40, look=(12, 2)); add()   # 31 pillion
    r.reset(); return np.array(out)

def build(k):
    c = CAST[k]; bpy.ops.wm.read_factory_settings(use_empty=True); v = D.shape(c["male"], **c["shape"]); W = reduce_weights(D, D.w); fit = lambda n: D.proxy(n, v); o = fit("outfit_" + c["outfit"]); h = fit(c["hair"]); hide = np.zeros(len(v), bool); hide[o["hide"]] = True; hide[13380:] = True
    shoe = fit(c["shoes"]) if c["shoes"] else None
    if shoe: hide[shoe["hide"]] = True
    if c.get("cut") == "skirt": hide[(W[:, [BID["thigh.L"], BID["thigh.R"], BID["calf.L"], BID["calf.R"]]].sum(1) > .5)] = True
    allp = [o["v"]] + ([shoe["v"]] if shoe else []) + [v[~hide]]; floor = min(p[:, 1].min() for p in allp) * .1; m = lambda p: p * .1 - [0, floor, 0]; r = Rig(D, v, floor); V = m(v); src = f"outfit_{c['outfit']}.jpg"; parts = []
    # Skin that still shows, without mouth, tongue and the like.
    keep = [i for i, q in enumerate(D.f) if q.max() < 13380 and not hide[q].any()]; hv = bvh(m(h["v"]), h["f"]); up = r.rest("head")[1]
    inner = components(len(v), [D.f[i] for i in range(len(D.f)) if D.f[i].max() < 13380]); main = np.bincount(inner[:13380]).argmax(); keep = [i for i in keep if inner[D.f[i][0]] == main]
    used = np.unique(D.f[keep]); nm = np.zeros_like(V); T = V[D.f]; fn = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); [np.add.at(nm, D.f[:, q], fn) for q in range(4)]; nm /= np.maximum(np.linalg.norm(nm, axis=1, keepdims=True), 1e-9); VS = V.copy()
    for i in used:
        if V[i, 1] > up - .02:
            hit = hv.find_nearest(Vector(V[i]), .02)
            if hit[0] is not None: ray = hv.ray_cast(Vector(V[i] - nm[i] * .012), Vector(nm[i]), .035); VS[i] -= nm[i] * (.007 if ray[0] is not None else 0)
    skin = Part("skin", VS, [tuple(D.f[i]) for i in keep], [tuple(D.fuv[i]) for i in keep], D.uv, W, "skin", budget=1150); face = lambda u: len(u) > 700
    skin.uv, jobs = pack_islands(skin, [(640, 0, 384, 640)], face); parts.append(skin)
    comp = components(len(o["v"]), o["f"]); ov = m(o["v"]); ow = reduce_weights_direct(o["w"]); hipy = r.rest("thigh.L")[1]; groups = {}
    for i, f in enumerate(o["f"]): groups.setdefault(comp[f[0]], []).append(i)
    sel = {"top": [], "bottom": [], "feet": []}
    for q, fs in groups.items():
        y = ov[comp == q][:, 1]; kind = "feet" if y.max() < .2 else "top" if y.max() > hipy + .22 else "bottom"
        if not (c.get("cut") == "skirt" and kind == "bottom"): sel[kind] += fs
    for kind, ch, bd in (("top", 1, 900), ("bottom", 2, 560), ("feet", 0, 160)):
        if sel[kind]: parts.append(Part(kind, ov, [o["f"][i] for i in sel[kind]], [o["fuv"][i] for i in sel[kind]], o["uv"], ow, src, (0, 0, 640, 640), ch, bd))
    if shoe: parts.append(Part("shoes", m(shoe["v"]), shoe["f"], shoe["fuv"], shoe["uv"], reduce_weights_direct(shoe["w"]), c["shoes"].replace("shoes_", "outfit_") + ".jpg", (0, 640, 256, 256), 0, 200))
    parts.append(Part("hair", m(h["v"]), h["f"], h["fuv"], h["uv"], reduce_weights_direct(h["w"]), c["hair"] + ".png", (640, 640, 384, 384), 0, 680))
    e = fit("eyes_low-poly"); parts.append(Part("eyes", m(e["v"]), e["f"], e["fuv"], e["uv"], reduce_weights_direct(e["w"]), "eyes_darkbrown.png", (0, 960, 64, 64), 0, 200))
    b = fit(f"eyebrows_eyebrow{c['brow']:03d}"); parts.append(Part("brows", m(b["v"]), b["f"], b["fuv"], b["uv"], reduce_weights_direct(b["w"]), f"eyebrows_eyebrow{c['brow']:03d}.png", (64, 960, 128, 64), 0, 120))
    if "skirt" in c:
        q = c["skirt"]; allv = np.concatenate([VS[used], ov]) if c.get("cut") != "skirt" else np.concatenate([V[:13380], ov]); allw = np.concatenate([W[used], ow]) if c.get("cut") != "skirt" else np.concatenate([W[:13380], ow])
        a, f, fu, uv, w = skirt(r, allv, allw, q["hem"], q["flare"], q["top"]); parts.append(Part("cloth", a, f, fu, uv, w, c["name"] + "_cloth", (256, 640, 384, 320), 1 if q["top"] else 2, 760))
    if "sash" in c:
        # x, y from the chest (or hips when the 4th is 1), z, hips?, hanging free
        path = [(-.13, .06, .20, 1, 0), (.02, .10, .22, 1, 0), (.03, -.05, .22, 0, 0), (.07, .08, .22, 0, 0), (.125, .20, .16, 0, 0), (.135, .27, .0, 0, 0), (.13, .19, -.17, 0, 0), (.12, 0, -.22, 0, 0), (.11, -.02, -.24, 1, .3), (.12, -.28, -.24, 1, 1)] if c["sash"] == "pallu" else [(-.15, -.25, -.19, 0, 0), (-.14, 0, -.19, 0, 0), (-.13, .19, -.15, 0, 0), (-.13, .25, -.02, 0, 0), (-.11, .19, .14, 0, 0), (-.03, .10, .19, 0, 0), (.03, .10, .19, 0, 0), (.11, .19, .14, 0, 0), (.13, .25, -.02, 0, 0), (.13, .19, -.15, 0, 0), (.14, 0, -.19, 0, 0), (.15, -.25, -.19, 0, 0)]
        base = [p for p in parts if p.name in ("skin", "top", "bottom", "cloth")]; bv = np.concatenate([p.v for p in base]); bw = np.concatenate([p.w for p in base]); off = np.cumsum([0] + [len(p.v) for p in base]); bf = [tuple(int(i + a) for i in f) for p, a in zip(base, off) for f in p.f]
        a, f, fu, uv, w = sash(r, bv, bw, bf, path, .30 if c["sash"] == "pallu" else .20, .020); parts.append(Part("sash", a, f, fu, uv, w, c["name"] + "_sash", (192, 960, 448, 64), 3 if c["sash"] == "dupatta" else 2, 260))
    near, far = [], []; total = sum(1 for _ in parts); fb = dict(skin=190, top=170, bottom=120, feet=20, shoes=36, hair=90, eyes=0, brows=0, cloth=190, sash=60)
    for p in parts:
        if p.rect: x, y, w_, h_ = p.rect; p.uv = np.stack([(x + 1 + np.clip(p.uv[:, 0], 0, 1) * (w_ - 2)) / TILE, 1 - (y + 1 + (1 - np.clip(p.uv[:, 1], 0, 1)) * (h_ - 2)) / TILE], 1)
        for lod, budget in ((near, p.budget), (far, fb[p.name])):
            if budget: ob = make_object(p); lod.append((arrays(ob, budget), p.channel)); bpy.data.objects.remove(ob)
    res = dict(); tile = np.array([k % 4, k // 4])
    for nme, lod in (("near", near), ("far", far)):
        P, N, B, Wt, U, I = [], [], [], [], [], []; n = 0
        for (a, nr, w, uv, li, tri), ch in lod:
            key = np.concatenate([li[:, None], np.round(uv * 4096).astype(int)], 1); u, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.reshape(-1); vi = li[first]; ww = w[vi]; o3 = np.argsort(-ww, 1)[:, :3]; w3 = np.take_along_axis(ww, o3, 1); w3 /= np.maximum(w3.sum(1, keepdims=True), 1e-9)
            P.append(a[vi]); N.append(nr[vi]); B.append(np.concatenate([o3, np.full((len(vi), 1), ch)], 1)); Wt.append(w3); t = uv[first]; U.append(np.stack([(tile[0] + t[:, 0]) / 4, (tile[1] + 1 - t[:, 1]) / 2], 1)); I.append(inv[tri] + n); n += len(vi)
        P, N, B, Wt, U, I = map(np.concatenate, (P, N, B, Wt, U, I)); print(c["name"], nme, len(P), "verts", len(I), "tris"); flip = np.array([-1, 1, -1]); res.update({nme + "_v": (P * flip).astype("f4"), nme + "_n": (N * flip).astype("f4"), nme + "_b": B.astype("u1"), nme + "_w": np.round(Wt * 255).astype("u1"), nme + "_uv": U.astype("f4"), nme + "_i": I[:, ::-1].astype("i4")})
    M = frames(r); F = np.diag([-1.0, 1, -1]); M = np.concatenate([F @ M[..., :3] @ F, F @ M[..., 3:]], 3); res["pose"] = M.astype("f4")
    # Where the moustache and the bindi go in the skin's own UVs.
    st = lambda n: D.ta["idx"][D.tm[n][0]:D.tm[n][0] + D.tm[n][1]].astype(int); lip = [i for i, q in enumerate(D.f) if q.max() < 13380 and np.isin(q, st("mouth/mouth-philtrum-volume-incr")).all()]; polys = [D.uv[D.fuv[i]].tolist() for i in lip]
    g = v[13380:]; eyes = v[np.unique(D.proxy("eyes_low-poly", v)["v"][:0].astype(int))] if False else None; ey = r.rest("head"); jt = D.joints(v); el = jt["eye.L____head"]; er = jt["eye.R____head"]; mid = (el + er) / 2 + [0, .23, 0]; cand = np.unique(D.f[keep]); cand = cand[v[cand, 2] > mid[2]]; bi = cand[np.argmin(np.linalg.norm(v[cand, :2] - mid[:2], axis=1))]; fi = [i for i in keep if bi in D.f[i]][0]; bind = D.uv[D.fuv[fi][list(D.f[fi]).index(bi)]].tolist()
    res["meta"] = json.dumps(dict(name=c["name"], cast={q: c[q] for q in ("skin", "moustache") if q in c}, grey=c.get("grey", 0), bindi=bind if c.get("bindi") else None, lip=polys, skin_jobs=jobs, rects=[[p.src, p.rect, p.name] for p in parts if p.rect], bones=[b[0] for b in BONES]))
    np.savez(f"{OUT}/person_{k}.npz", **res)

_MAP = np.zeros((len(D.bones), len(BONES))); _MAP[:] = reduce_weights(D, np.eye(len(D.bones)))
def reduce_weights_direct(w): x = w @ _MAP; o = np.argsort(-x, 1)[:, 3:]; np.put_along_axis(x, o, 0, 1); return x / np.maximum(x.sum(1, keepdims=True), 1e-9)
for k in ([int(a) for a in argv[2:]] or range(len(CAST))): build(k)
