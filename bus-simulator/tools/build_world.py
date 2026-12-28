"""Lays out the 4.8 km map and writes streamable chunks. python build_world.py <out dir>
world.json: road graph, places, chunk index. chunks.bin: road meshes and prop instances per chunk.
terrain.bin: height (float32) and ground kind (uint8) on an 8 m raster."""
import sys, json, math, random, struct, numpy as np, shapely
from collections import defaultdict
from pathlib import Path
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter
from shapely.geometry import LineString, Polygon, box, Point
from shapely.ops import unary_union
from build_textures import noise, ss
OUT = Path(sys.argv[1]); HALF = 2400; CH = 240; NC = 20; STEP = 8; rnd = random.Random(11)
PROTO = "pothole bld_tower_a bld_tower_b bld_office_a bld_office_b bld_apart_a bld_apart_b bld_apart_c bld_stone_a bld_stone_b bld_alpine_a bld_alpine_b temple tree_broad_a tree_broad_b tree_pine_a tree_pine_b tree_palm bush tuft lamp busstop rail pier person_a person_b boulder".split()
SIZE = dict(bld_tower_a=(25.6, 25.6), bld_tower_b=(28.8, 19.2), bld_office_a=(25.6, 19.2), bld_office_b=(19.2, 16), bld_apart_a=(12.8, 12.8), bld_apart_b=(16, 12.8), bld_apart_c=(9.6, 12.8), bld_stone_a=(16, 12.8), bld_stone_b=(12.8, 12.8), bld_alpine_a=(12.8, 9.6), bld_alpine_b=(9.6, 9.6))
CLASS = {"street": dict(half=5.4, med=0, n=1, walk=3.6), "avenue": dict(half=8.9, med=1.0, n=2, walk=4.4), "highway": dict(half=9.2, med=1.0, n=2, walk=0), "rural": dict(half=4.3, med=0, n=1, walk=0)}
LANE = 3.5

def H0(x, z):  # Road level. Keep identical to World.road_height in world.gd.
    return 12 + 4 * np.sin(x / 520) * np.cos(z / 610) + 52 * np.exp(-((x + 350) ** 2 + (z + 1750) ** 2) / (2 * 700 ** 2))

# --- Road graph
nodes = []; edges = []
def N(x, z):
    for i, (a, b) in enumerate(nodes):
        if abs(a - x) + abs(b - z) < 1: return i
    nodes.append((float(x), float(z))); return len(nodes) - 1
def road(kind, *pts, zone="", bridge=None):
    P = np.array(pts, float); out = []
    if len(P) == 2: out = [P[0] + (P[1] - P[0]) * t for t in np.linspace(0, 1, max(2, int(np.linalg.norm(P[1] - P[0]) / 7)))]
    else:
        Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
        for i in range(1, len(Q) - 2):
            a, b, c, d = Q[i - 1:i + 3]; n = int(np.linalg.norm(c - b) / 7)
            for t in np.linspace(0, 1, n, endpoint=False): out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
        out.append(P[-1])
    edges.append(dict(a=N(*P[0]), b=N(*P[-1]), kind=kind, zone=zone, bridge=bridge, line=LineString(out)))
def grid(zone, x0, z0, nx, nz, s, av_c, av_r, drop):
    pos = lambda i, j: (x0 + i * s, z0 + j * s); E = []
    for i in range(nx):
        for j in range(nz):
            if i < nx - 1: E.append(((i, j), (i + 1, j), "avenue" if j == av_r else "street"))
            if j < nz - 1: E.append(((i, j), (i, j + 1), "avenue" if i == av_c else "street"))
    inner = [e for e in E if e[2] == "street" and 0 < e[0][0] < nx - 1 and 0 < e[0][1] < nz - 1 and e[1][0] < nx - 1 and e[1][1] < nz - 1]; gone = rnd.sample(inner, min(drop, len(inner) // 4))
    for a, b, k in E:
        if (a, b, k) not in gone: road(k, pos(*a), pos(*b), zone=zone)
grid("india", -1400, 500, 7, 6, 160, 3, 2, 6); grid("harbour", 700, -900, 6, 6, 170, 2, 3, 4); grid("puri", 1000, 1350, 4, 4, 140, 9, 9, 0); grid("alpine", -900, -1650, 3, 3, 130, 9, 9, 0)
road("highway", (-440, 820), (-150, 760), (100, 600)); road("highway", (100, 600), (480, 380), (700, 180), (1040, -50))
road("highway", (-440, 1140), (-100, 1290), (350, 1220), (700, 1400), (1000, 1490)); road("highway", (1380, -50), (1440, 300), (1440, 700), (1455, 1050), (1420, 1350), bridge=(455, 965))
road("rural", (700, -560), (420, -680), (260, -950), (60, -1250), (60, -1500), (200, -1750)); road("rural", (200, -1750), (60, -1980), (-250, -2010), (-480, -1850), (-640, -1650))
road("rural", (-770, -1390), (-700, -1150), (-900, -900)); road("rural", (-900, -900), (-1180, -640), (-1300, -300)); road("rural", (-1300, -300), (-1240, 60), (-1060, 280), (-1080, 500))
road("rural", (-1400, 980), (-1700, 900), (-2000, 650), (-2020, 200), (-1900, -250), (-1600, -380), (-1300, -300)); road("rural", (100, 600), (140, 300), (0, 0), (-300, -260), (-620, -520), (-900, -900))
near = lambda x, z: min(range(len(nodes)), key=lambda i: math.dist(nodes[i], (x, z)))
deg = defaultdict(list)
for i, e in enumerate(edges): deg[e["a"]].append(i); deg[e["b"]].append(i)
R = [0.] * len(nodes)
for n, es in deg.items(): R[n] = 0. if len(es) == 1 else max(CLASS[edges[i]["kind"]]["half"] for i in es) + 4.5
for e in edges: e["c"] = CLASS[e["kind"]]; e["len"] = e["line"].length
def at(line, s):
    s = min(max(s, 0), line.length)
    p, q = line.interpolate(max(0, s - .5)), line.interpolate(min(line.length, s + .5)); d = math.dist((p.x, p.y), (q.x, q.y)); c = line.interpolate(s); return c.x, c.y, (q.x - p.x) / d, (q.y - p.y) / d
def off(line, s, r):  # r metres to the right of travel
    x, z, fx, fz = at(line, s); return x - fz * r, z + fx * r, fx, fz
print("nodes", len(nodes), "edges", len(edges), "km", round(sum(e["len"] for e in edges) / 1000, 1))

# --- Terrain
g = np.arange(-HALF, HALF + 1, STEP).astype(float); X, Z = np.meshgrid(g, g); n = len(g)
pts = []; allp = []
for e in edges:
    for s in np.arange(0, e["len"] + 3, 4):
        p = e["line"].interpolate(min(s, e["len"])); allp.append((p.x, p.y, e["c"]["half"]))
        if not (e["bridge"] and e["bridge"][0] < p.y < e["bridge"][1]): pts.append((p.x, p.y))
D = cKDTree(pts).query(np.stack([X, Z], -1))[0]
f1, f2, f3 = (noise(1024, b, s, 2)[:n, :n] for b, s in ((1.9, 1), (1.3, 2), (1.7, 3))); ridge = 1 - np.abs(f1 - .5) * 3.2 + (f2 - .5) * .35
city = np.zeros_like(X)
for x0, z0, x1, z1 in ((-1430, 470, -410, 1330), (670, -930, 1580, -20), (970, 1320, 1450, 1800), (-930, -1680, -610, -1360)): city = np.maximum(city, ((X > x0) & (X < x1) & (Z > z0) & (Z < z1)).astype(float))
cityS = gaussian_filter(city, 4)
M = np.clip(ss(-950, -1750, Z) * .8 + ss(-1900, -2350, X) * 1.0 + ss(-1950, -2350, Z) * .7, 0, 1.3)
base = H0(X, Z); free = ss(26, 60, D) * (1 - ss(.02, .5, cityS))
T = base - .28 + free * ((f3 - .45) * 16 * ss(40, 160, D)) + ss(45, 330, D) * (1 - np.clip(cityS * 3, 0, 1)) * M * (40 + 330 * np.clip(ridge, .05, 1.1) ** 1.6)
sea = np.maximum(X - (1720 + 50 * np.sin(Z / 260)), Z - (1930 + 40 * np.sin(X / 300)))
inlet = 215 * (1 - np.sqrt(((X - 1750) / 720) ** 2 + ((Z - 710) / 215) ** 2)); inlet = np.maximum(sea, inlet)
T = T + (-9 - T) * ss(-25, 70, np.where(D < 26, -99, inlet)) ; lk = (-250, -1700); lvl = float(H0(*lk)) - 3.0
LD = np.hypot((X - lk[0]) / 1.35, Z - lk[1]) + (f3 - .5) * 60; T = T + (np.minimum(T, lvl - 6) - T) * ss(150, 95, LD) * (D > 24)
kind = np.zeros((n, n), np.uint8); kind[cityS > .35] = 1
def Tz(x, z):
    u, v = (x + HALF) / STEP, (z + HALF) / STEP; i, j = min(n - 2, max(0, int(u))), min(n - 2, max(0, int(v))); a, b = u - i, v - j
    return float((T[j, i] * (1 - a) + T[j, i + 1] * a) * (1 - b) + (T[j + 1, i] * (1 - a) + T[j + 1, i + 1] * a) * b)
(OUT / "terrain.bin").write_bytes(T.astype("<f4").tobytes() + kind.tobytes())

# --- Road polygons
def seg(l, m=7): return shapely.segmentize(l, m)
asph = unary_union([e["line"].buffer(e["c"]["half"], cap_style="round" if len(deg[e["a"]]) == 1 or len(deg[e["b"]]) == 1 else "flat") for e in edges] + [Point(nodes[i]).buffer(R[i] - 4.5 + .01) for i in range(len(nodes)) if R[i]])
asph = asph.buffer(5, quad_segs=5).buffer(-5, quad_segs=5).simplify(.04)
walk = unary_union([e["line"].buffer(e["c"]["half"] + e["c"]["walk"], cap_style="round") for e in edges if e["c"]["walk"]]).difference(asph).simplify(.04)
trim = lambda e, extra=0: (R[e["a"]] + extra, e["len"] - R[e["b"]] - extra)
sub = lambda e, a, b: shapely.ops.substring(e["line"], a, b)
med = unary_union([sub(e, *trim(e, 5)).buffer(e["c"]["med"], cap_style="round", quad_segs=3) for e in edges if e["c"]["med"]])
surf = defaultdict(lambda: defaultdict(lambda: ([], [])))  # chunk -> kind -> (verts, indices)
key = lambda x, z: (min(NC - 1, max(0, int((x + HALF) // CH))), min(NC - 1, max(0, int((z + HALF) // CH))))
def tri_poly(P, name, dy):
    tree = shapely.STRtree(shapely.get_parts(P)); parts = tree.geometries
    for cx in range(NC):
        for cz in range(NC):
            b = box(-HALF + cx * CH, -HALF + cz * CH, -HALF + (cx + 1) * CH, -HALF + (cz + 1) * CH)
            for i in tree.query(b):
                for q in shapely.get_parts(seg(shapely.make_valid(parts[i].intersection(b)))):
                    if q.geom_type != "Polygon" or q.area < .02: continue
                    V, I = surf[(cx, cz)][name]; idx = {}
                    for t in shapely.get_parts(shapely.constrained_delaunay_triangles(q)):
                        c = list(t.exterior.coords)[:3]
                        if (c[1][0] - c[0][0]) * (c[2][1] - c[0][1]) - (c[1][1] - c[0][1]) * (c[2][0] - c[0][0]) < 0: c.reverse()
                        for x, z in c:
                            k = (round(x, 3), round(z, 3))
                            if k not in idx: idx[k] = len(V); V.append((x, float(H0(x, z)) + dy, z))
                            I.append(idx[k])
def quad(ch, name, p):  # p in order, clockwise from above for tops
    V, I = surf[ch][name]; b = len(V); V += p; I += [b, b + 1, b + 2, b, b + 2, b + 3]
def skirt(P, name, y0, y1):
    for poly in shapely.get_parts(P):
        for ring in [poly.exterior, *poly.interiors]:
            c = list(seg(ring).coords)
            for (x0, z0), (x1, z1) in zip(c, c[1:]):
                h0, h1 = float(H0(x0, z0)), float(H0(x1, z1)); quad(key((x0 + x1) / 2, (z0 + z1) / 2), name, [(x0, h0 + y0, z0), (x0, h0 + y1, z0), (x1, h1 + y1, z1), (x1, h1 + y0, z1)])
tri_poly(asph, "asphalt", 0); tri_poly(walk, "paving", .16); skirt(walk, "concrete", -.4, .16); tri_poly(med, "median", .2); skirt(med, "concrete", -.1, .2)
def strip(e, s0, s1, r, w, name, dash=None, y=.022):
    s = s0; L = e["line"]
    while s < s1 - .3:
        t = min(s1, s + (dash[0] if dash else 6)); a, b = [off(L, s, r - w / 2)[:2], off(L, s, r + w / 2)[:2]], [off(L, t, r - w / 2)[:2], off(L, t, r + w / 2)[:2]]
        p = [a[0], b[0], b[1], a[1]]; quad(key(*a[0]), name, [(x, float(H0(x, z)) + y, z) for x, z in p]); s = t + (dash[1] if dash else 0)
for e in edges:  # Dusty shoulders where the tarmac meets open ground.
    if not e["c"]["walk"] and not e["bridge"]:
        for sg in (-1, 1): strip(e, 2, e["len"] - 2, sg * (e["c"]["half"] + .55), 1.7, "shoulder", None, -.015)
for e in edges:
    c = e["c"]; a, b = trim(e, 1)
    if b - a < 8: continue
    for sg in (-1, 1):
        strip(e, a, b, sg * (c["half"] - .45), .14, "yellow" if e["zone"] in ("india", "puri") else "white")
        if c["n"] == 2: strip(e, a + 4, b - 4, sg * (c["med"] + .5 + LANE), .13, "white", (3, 6)); strip(e, a, b, sg * (c["med"] + .35), .12, "yellow")
    if not c["med"]:
        if e["kind"] == "rural": strip(e, a, b, 0, .13, "white", (3, 5))
        else: strip(e, a, b, -.14, .1, "yellow"); strip(e, a, b, .14, .1, "yellow")
    if e["zone"]:
        for s0, nd in ((a, e["a"]), (b - 3, e["b"])):
            if len(deg[nd]) < 3: continue
            r = -c["half"] + .9
            while r < c["half"] - .6: strip(e, s0, s0 + 3, r + .25, .5, "white", (3, 9), .024); r += 1.05
for e in edges:  # Bridge deck
    if not e["bridge"]: continue
    ss_ = [s for s in np.arange(0, e["len"], 6) if e["bridge"][0] - 40 < at(e["line"], s)[1] < e["bridge"][1] + 40]; w = e["c"]["half"] + .5
    for s, t in zip(ss_, ss_[1:]):
        for prof in ([(-w, -1.6), (-w, .95)], [(-w, .95), (-w + .35, .95)], [(-w + .35, .95), (-w + .35, 0)], [(w - .35, 0), (w - .35, .95)], [(w - .35, .95), (w, .95)], [(w, .95), (w, -1.6)], [(w, -1.6), (-w, -1.6)]):
            p = [(off(e["line"], q, r)[:2], y) for q, (r, y) in ((s, prof[0]), (t, prof[0]), (t, prof[1]), (s, prof[1]))]; quad(key(*p[0][0]), "concrete", [(x, float(H0(x, z)) + y, z) for (x, z), y in p])

# --- Props
inst = defaultdict(lambda: defaultdict(list)); footprints = []; big = asph.union(walk).buffer(.4); shapely.prepare(big)
kerb = asph.buffer(.35); shapely.prepare(kerb); STREET = {"lamp", "rail", "tree_palm", "tree_pine_b", "tree_broad_a", "tree_broad_b", "person_a", "person_b"}
def put(name, x, z, yaw=0, sc=1, tint=(1, 1, 1), y=None):
    if name in STREET and kerb.contains(Point(x, z)): return  # Would stand on another road.
    inst[key(x, z)][name].append((x, Tz(x, z) if y is None else y, z, yaw, sc, *tint))
face = lambda dx, dz: math.atan2(dx, dz)  # yaw that turns local +Z toward (dx, dz)
PL = [(.93, .80, .62), (.86, .62, .50), (.70, .80, .80), (.95, .92, .84), (.80, .74, .88), (.92, .74, .45), (.66, .78, .62), (.90, .66, .66), (.98, .96, .92)]
def choose(zone, x, z):
    if zone == "harbour":
        d = math.dist((x, z), (1100, -450)); q = rnd.random()
        if d < 330: return rnd.choice(["bld_tower_a", "bld_tower_b", "bld_office_a", "bld_tower_a", "bld_tower_b"])
        return rnd.choice(["bld_office_a", "bld_office_b", "bld_apart_b", "bld_tower_b" if q < .4 else "bld_office_b"])
    if zone == "india":
        d = math.dist((x, z), (-920, 820)); return rnd.choice(["bld_office_a", "bld_office_b", "bld_stone_a", "bld_apart_b", "bld_stone_b"] if d < 300 else ["bld_apart_a", "bld_apart_b", "bld_apart_c", "bld_stone_b", "bld_stone_a", "bld_apart_a"])
    return rnd.choice(["bld_alpine_a", "bld_alpine_b"] if zone == "alpine" else ["bld_apart_a", "bld_apart_c", "bld_stone_b", "bld_apart_c", "bld_stone_a"])
def rect(x, z, yaw, w, d, m=0):
    c, s = math.cos(yaw), math.sin(yaw); return Polygon([(x + a * c + b * s, z - a * s + b * c) for a, b in ((-w / 2 - m, -d / 2 - m), (w / 2 + m, -d / 2 - m), (w / 2 + m, d / 2 + m), (-w / 2 - m, d / 2 + m))])
cells = defaultdict(list)
def clear(p):
    b = p.bounds; ks = {(int(x // 60), int(z // 60)) for x in (b[0], b[2]) for z in (b[1], b[3])}
    if big.intersects(p) or any(q.intersects(p) for k in ks for q in cells[k]): return False
    for k in ks: cells[k].append(p)
    return True
# Stops reserve their pavement first.
places = []
def place(name, x, z, icon, d=1):
    i = min(range(len(edges)), key=lambda i: edges[i]["line"].distance(Point(x, z))); e = edges[i]; s = e["line"].project(Point(x, z)); s = min(max(s, R[e["a"]] + 24), e["len"] - R[e["b"]] - 24); c = e["c"]
    lane = c["med"] + (c["n"] - .5) * LANE + (.35 if c["n"] == 1 else 0); bx, bz, fx, fz = off(e["line"], s, -d * (c["half"] + (2.2 if c["walk"] else 2.6))); wx, wz = off(e["line"], s, -d * lane)[:2]
    put("busstop", bx, bz, face(wx - bx, wz - bz), 1, y=float(H0(bx, bz)) + (.16 if c["walk"] else -.02)); clear(rect(bx, bz, face(wx - bx, wz - bz), 13, 3)); 
    places.append(dict(name=name, edge=i, s=round(s, 2), dir=d, pos=[round(wx, 2), round(wz, 2)], icon=icon, lane=lane))
put("temple", 1210, 1700, math.pi, 1, y=float(H0(1210, 1700)) - .3); cells_t = rect(1210, 1700, 0, 26, 40)
for k in {(int(x // 60), int(z // 60)) for x in range(1190, 1235, 5) for z in range(1675, 1725, 5)}: cells[k].append(cells_t)
for a in (("Bhubaneswar Bus Terminal", -920, 740, "depot"), ("Sandstone Market", -1160, 500, "stop"), ("West Gate", -1400, 1060, "stop", -1), ("Puri Bus Stand", 1140, 1700, "depot"), ("Sea Beach", 1210, 1770, "stop"), ("Harbour City Centre", 1040, -480, "stop"), ("Harbour Depot", 1380, -140, "depot"), ("Mountain Depot", 60, -1420, "depot"), ("Lake View Point", -330, -2000, "stop"), ("Alpine Village", -770, -1520, "stop"), ("Highway Dhaba", 330, 1225, "stop"), ("Green Valley", -1990, 100, "stop")): place(*a)
for e in edges:
    c = e["c"]; L = e["line"]; a, b = trim(e, 2); zone = e["zone"]
    if zone:
        for sg in (-1, 1):
            for row in (0, 1):
                s = a - 2
                while s < b:
                    x0, z0 = at(L, s)[:2]; nm = choose(zone, x0, z0); w, d = SIZE[nm]
                    if zone == "alpine" and rnd.random() < .35: s += 14; continue
                    set_ = c["half"] + c["walk"] + (1.4 if zone != "alpine" else 5) + d / 2 + row * 27; x, z, fx, fz = off(L, s + w / 2, sg * set_); yaw = face(fz * sg, -fx * sg)
                    if s + w > b + 4 or not clear(rect(x, z, yaw, w, d, .5)): s += 4; continue
                    tint = rnd.choice(PL) if "apart" in nm else tuple([rnd.uniform(.86, 1.06)] * 3); put(nm, x, z, yaw, 1, tint, float(H0(x, z)) - .1); s += w + rnd.choice([.6, .8, 3.5] if zone != "alpine" else [9, 16])
            for s in np.arange(a + 20, b - 18, 11):
                x, z, fx, fz = off(L, s, sg * (c["half"] + 1.4)); y = float(H0(x, z)) + .14
                if any(math.dist((x, z), p["pos"]) < 13 for p in places): continue
                k = int((s - a) // 11)
                if k % 3 == 0: put("lamp", x, z, face(fz * sg, -fx * sg), 1, y=y)
                elif rnd.random() < .7: put("tree_palm" if zone in ("harbour", "puri") and k % 2 else "tree_pine_b" if zone == "alpine" else rnd.choice(["tree_broad_b", "tree_broad_b", "tree_broad_a"]), x, z, rnd.random() * 6.28, rnd.uniform(.72, .95), y=y)
                if zone != "alpine" or rnd.random() < .4:
                    for q in range(rnd.randint(0, 3)):
                        xx, zz = off(L, min(b, s + rnd.uniform(1, 9)), sg * (c["half"] + rnd.uniform(1.9, c["walk"] - .5)))[:2]; put(rnd.choice(["person_a", "person_b"]), xx, zz, face(fx, fz), rnd.uniform(.94, 1.05), (rnd.random(), rnd.random(), rnd.random()), float(H0(xx, zz)) + .16)
    if c["med"]:
        for s in np.arange(a + 7, b - 6, 2.3 if zone else 3.4): x, z = at(L, s)[:2]; put("bush", x, z, rnd.random() * 6.28, rnd.uniform(.62, .95), y=float(H0(x, z)) + .15)
    if e["kind"] == "highway":
        for s in np.arange(a + 14, b - 14, 4):
            for sg in (-1, 1):
                x, z, fx, fz = off(L, s, sg * (c["half"] + .55))
                if e["bridge"] and e["bridge"][0] - 40 < z < e["bridge"][1] + 40: continue
                if any(math.dist((x, z), p["pos"]) < 16 for p in places): continue
                put("rail", x, z, face(fx * sg, fz * sg), 1, y=float(H0(x, z)) - .05)
        if e["bridge"]:
            for s in np.arange(0, e["len"], 42):
                x, z, fx, fz = at(L, s)
                if e["bridge"][0] - 10 < z < e["bridge"][1] + 10: put("pier", x, z, face(fx, fz), 1, y=float(H0(x, z)) - 2.9)
        for s in np.arange(a + 20, b - 20, 44): x, z, fx, fz = off(L, s, c["half"] + 1.3); put("lamp", x, z, face(fz, -fx), 1, y=float(H0(x, z)) - .1)
# Farm houses along rural roads, then forests, scrub and rocks everywhere else.
for e in edges:
    if e["kind"] != "rural": continue
    for s in np.arange(60, e["len"] - 60, 47):
        for sg in (-1, 1):
            if rnd.random() < .22:
                al = at(e["line"], s)[1] < -800; nm = rnd.choice(["bld_alpine_a", "bld_alpine_b"] if al else ["bld_apart_c", "bld_apart_a"]); x, z, fx, fz = off(e["line"], s, sg * rnd.uniform(17, 24)); yaw = face(fz * sg, -fx * sg)
                if clear(rect(x, z, yaw, *SIZE[nm], 1)): put(nm, x, z, yaw, 1, rnd.choice(PL), Tz(x, z) - .5)
rt = cKDTree([p[:2] for p in allp]); clump = noise(512, 1.3, 77, 4)
def scatter(count, dmin, dmax, bias):
    for _ in range(count):
        px, pz, h = rnd.choice(allp); a = rnd.random() * 2 * math.pi; r = h + dmin + (dmax - dmin) * rnd.random() ** bias; yield px + math.cos(a) * r, pz + math.sin(a) * r
def ok(x, z, m):
    if not (-HALF < x < HALF and -HALF < z < HALF): return False
    d, i = rt.query((x, z)); u, v = int((x + HALF) / STEP), int((z + HALF) / STEP)
    if d < allp[i][2] + m or cityS[v, u] > .12: return False
    p = Point(x, z); return not any(q.distance(p) < 2 for q in cells[(int(x // 60), int(z // 60))])
def slope(x, z): return abs(Tz(x + 4, z) - Tz(x - 4, z)) / 8 + abs(Tz(x, z + 4) - Tz(x, z - 4)) / 8
for x, z in scatter(42000, 5, 190, 1.6):
    if not ok(x, z, 5): continue
    y = Tz(x, z); al = z < -800 or x < -2050; cl = clump[int(z) % 512, int(x) % 512]
    if y < (lvl + 1 if math.dist((x, z), lk) < 300 else 2.5) or cl < (.42 if al else .56) or slope(x, z) > .9: continue
    put(("tree_pine_a" if rnd.random() < .65 else "tree_pine_b") if al else ("tree_palm" if (z > 1250 and x > 600) or rnd.random() < .08 else rnd.choice(["tree_broad_a", "tree_broad_b"])), x, z, rnd.random() * 6.28, rnd.uniform(.8, 1.45), (rnd.uniform(.8, 1.1),) * 3, y - .1)
for nm, cnt, dm in (("bush", 9000, 1.6), ("tuft", 26000, .8), ("boulder", 1500, 3)):
    for x, z in scatter(cnt, dm, 26, 1.5):
        if ok(x, z, dm) and Tz(x, z) > 2.5: put(nm, x, z, rnd.random() * 6.28, rnd.uniform(.6, 1.5), (rnd.uniform(.75, 1.1),) * 3, Tz(x, z) - .06)

# Potholes sit in the wheel tracks; the bus suspension reads the same list.
potholes = []; prnd = random.Random(12)
for e in edges:
    c = e["c"]; a, b = trim(e, 6); s = a + prnd.uniform(5, 60); gap = {"rural": 55, "street": 95, "avenue": 190, "highway": 210}[e["kind"]]
    if e["bridge"] or b - a < 30: continue
    while s < b:
        for _ in range(prnd.choice([1, 1, 2, 3])):
            lane = c["med"] + (prnd.randrange(c["n"]) + .5) * LANE + prnd.choice([-1.05, 1.05]) + prnd.uniform(-.2, .2); r = prnd.uniform(.28, .75); x, z = off(e["line"], min(b, s + prnd.uniform(0, 7)), prnd.choice([-1, 1]) * min(lane, c["half"] - .8))[:2]
            if any(math.dist((x, z), p["pos"]) < 14 for p in places) or not asph.contains(Point(x, z).buffer(r)): continue
            potholes.append([round(x, 2), round(z, 2), round(r, 2), round(prnd.uniform(.025, .065), 3)]); put("pothole", x, z, prnd.random() * 6.28, r, y=float(H0(x, z)) + .012)
        s += prnd.expovariate(1 / gap) + 12

# --- Pack
KINDS = ["asphalt", "paving", "concrete", "median", "white", "yellow", "shoulder"]; blob = bytearray(); index = {}
for cx in range(NC):
    for cz in range(NC):
        k = (cx, cz); start = len(blob); S_ = surf.get(k, {}); blob += struct.pack("<I", len(S_))
        ox, oz = -HALF + cx * CH, -HALF + cz * CH
        for nm, (V, I) in S_.items(): v = np.array(V, "<f4"); v[:, 0] -= ox; v[:, 2] -= oz; blob += struct.pack("<III", KINDS.index(nm), len(V), len(I)) + v.tobytes() + np.array(I, "<i4").tobytes()
        Q = inst.get(k, {}); blob += struct.pack("<I", len(Q))
        for nm, L in Q.items(): v = np.array(L, "<f4"); v[:, 0] -= ox; v[:, 2] -= oz; blob += struct.pack("<II", PROTO.index(nm), len(L)) + v.tobytes()
        index[f"{cx},{cz}"] = [start, len(blob) - start]
(OUT / "chunks.bin").write_bytes(blob)
json.dump(dict(half=HALF, chunk=CH, step=STEP, protos=PROTO, kinds=KINDS, lane=LANE, lake=[*lk, lvl, 260], classes=CLASS, nodes=[[round(a, 2), round(b, 2), round(R[i], 1)] for i, (a, b) in enumerate(nodes)], places=places, potholes=potholes, index=index,
    edges=[dict(a=e["a"], b=e["b"], kind=e["kind"], zone=e["zone"], bridge=e["bridge"] or [], pts=[round(v, 2) for p in e["line"].coords for v in p]) for e in edges]), open(OUT / "world.json", "w"), separators=(",", ":"))
# Overview image for the map screen.
from PIL import Image
hs = np.clip(.55 + (np.roll(T, 1, 1) - np.roll(T, -1, 1)) * .035 + (np.roll(T, 1, 0) - np.roll(T, -1, 0)) * .035, .2, 1)[..., None]
water = (T < 0) | ((LD < 135) & (T < lvl)); img = np.where(kind[..., None] == 1, [46, 47, 58], np.where((M * ss(45, 200, D) > .25)[..., None], [58, 60, 66], [50, 62, 50])) * (.55 + .75 * hs); img = np.where(water[..., None], [38, 64, 88], img)
Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).resize((1024, 1024), Image.LANCZOS).save(OUT / "map.png")
cnt = defaultdict(int)
for q in inst.values():
    for nm, L in q.items(): cnt[nm] += len(L)
print(dict(cnt)); print("MB", len(blob) / 1e6, "max chunk KB", max(v[1] for v in index.values()) / 1e3, "T", T.min(), T.max(), "tris", sum(len(I) // 3 for s in surf.values() for _, I in s.values()))
for p in places: print(p["name"], p["pos"], edges[p["edge"]]["kind"], edges[p["edge"]]["zone"])
