"""Lays out the 7.2 km map and writes streamable chunks. python build_world.py <out dir>
world.json: road graph, places, chunk index. chunks.bin: road meshes and prop instances per chunk.
terrain.bin: height (float32) and ground kind (uint8) on an 8 m raster.
baked.png: static light that never moves: open sky (R), street lamps (G), height of the buildings around (B)."""
import sys, json, math, random, struct, numpy as np, shapely
from collections import defaultdict
from pathlib import Path
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter
from shapely.geometry import LineString, Polygon, box, Point
from shapely.ops import unary_union
from build_textures import noise, ss
OUT = Path(sys.argv[1]); HALF = 3600; CH = 240; NC = 30; STEP = 8; rnd = random.Random(11)
HOUSES = "bld_house_a bld_house_b bld_house_c bld_house_d bld_house_e".split()
PROTO = "pothole decal barrier bld_house_a bld_house_b bld_house_c bld_house_d bld_house_e bld_tower_a bld_tower_b bld_office_a bld_office_b bld_apart_a bld_apart_b bld_apart_c bld_stone_a bld_stone_b bld_alpine_a bld_alpine_b temple tree_broad_a tree_broad_b tree_pine_a tree_pine_b tree_palm bush tuft lamp busstop rail pier person_a person_b boulder pump".split()
SIZE = dict(bld_tower_a=(25.6, 25.6), bld_tower_b=(28.8, 19.2), bld_office_a=(25.6, 19.2), bld_office_b=(19.2, 16), bld_apart_a=(12.8, 12.8), bld_apart_b=(16, 12.8), bld_apart_c=(9.6, 12.8), bld_stone_a=(16, 12.8), bld_stone_b=(12.8, 12.8), bld_alpine_a=(12.8, 9.6), bld_alpine_b=(9.6, 9.6), bld_house_a=(11, 10), bld_house_b=(11, 11.5), bld_house_c=(11, 9), bld_house_d=(9, 11), bld_house_e=(14, 12))
TALL = dict(bld_tower_a=85, bld_tower_b=54, bld_office_a=36, bld_office_b=23, bld_apart_a=14, bld_apart_b=20, bld_apart_c=10.4, bld_stone_a=10.4, bld_stone_b=13.6, bld_alpine_a=8, bld_alpine_b=11, bld_house_a=4.2, bld_house_b=7.4, bld_house_c=4, bld_house_d=10.6, bld_house_e=7.4, temple=20)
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
grid("india", -3200, 300, 6, 5, 160, 3, 2, 4); grid("puri", -300, 2500, 4, 4, 140, 9, 9, 0); grid("puri", 2500, 0, 4, 4, 150, 9, 9, 0); grid("alpine", 900, -2900, 3, 3, 130, 9, 9, 0)
road("highway", (-440, 820), (-150, 760), (100, 600)); road("highway", (100, 600), (480, 380), (700, 180), (1040, -50))
road("highway", (-440, 1140), (-100, 1290), (350, 1220), (700, 1400), (1000, 1490)); road("highway", (1380, -50), (1440, 300), (1440, 700), (1455, 1050), (1420, 1350), bridge=(1, 455, 965))
road("rural", (700, -560), (420, -680), (260, -950), (60, -1250), (60, -1500), (200, -1750)); road("rural", (200, -1750), (60, -1980), (-250, -2010), (-480, -1850), (-640, -1650))
road("rural", (-770, -1390), (-700, -1150), (-900, -900)); road("rural", (-900, -900), (-1180, -640), (-1300, -300)); road("rural", (-1300, -300), (-1240, 60), (-1060, 280), (-1080, 500))
road("rural", (-1400, 980), (-1700, 900), (-2000, 650), (-2020, 200), (-1900, -250), (-1600, -380), (-1300, -300)); road("rural", (100, 600), (140, 300), (0, 0), (-300, -260), (-620, -520), (-900, -900))
# West, south, the island behind the long sea bridge, and the northern hills.
road("highway", (-1400, 1140), (-1750, 1250), (-2100, 1050), (-2400, 780)); road("highway", (-2400, 940), (-2250, 1500), (-1950, 1850), (-1500, 2100)); road("highway", (-1500, 2100), (-1100, 2350), (-700, 2560), (-300, 2640))
road("highway", (1000, 1770), (760, 1800), (480, 1980), (250, 2250), (120, 2500)); road("highway", (1550, -220), (1800, -200), (2150, 0), (2500, 150), bridge=(0, 1655, 2235))
road("rural", (-1080, 1300), (-1150, 1650), (-1500, 2100)); road("rural", (-300, 2920), (-700, 3050), (-1300, 2900), (-1700, 2500), (-1500, 2100)); road("rural", (2950, 450), (3060, 680), (2820, 850), (2600, 700), (2500, 450))
road("rural", (200, -1750), (480, -2050), (700, -2450), (900, -2640)); road("rural", (1160, -2640), (1500, -2300), (1650, -1700), (1400, -1250), (1040, -900)); road("rural", (-900, -1650), (-1400, -1950), (-2000, -1800), (-2500, -1300), (-2800, -600), (-2880, 300))
near = lambda x, z: min(range(len(nodes)), key=lambda i: math.dist(nodes[i], (x, z)))
deg = defaultdict(list)
for i, e in enumerate(edges): deg[e["a"]].append(i); deg[e["b"]].append(i)
R = [0.] * len(nodes)
for n, es in deg.items(): R[n] = 0. if len(es) == 1 else max(CLASS[edges[i]["kind"]]["half"] for i in es) + 4.5
for e in edges: e["c"] = CLASS[e["kind"]]; e["len"] = e["line"].length
ROUND = [r - 4.5 for r in R]  # Radius of the asphalt disc at a junction
for n, es in deg.items():  # Where two roads meet at a sharp angle, traffic has to stop farther back to be clear of the other road.
    arms = []
    for i in es:
        e = edges[i]; q = e["line"].interpolate(20 if e["a"] == n else e["len"] - 20); arms.append((math.atan2(q.y - nodes[n][1], q.x - nodes[n][0]), e))
    for x, (u, e) in enumerate(arms):
        for v, f in arms[x + 1:]:
            t = abs((u - v + math.pi) % math.tau - math.pi)
            if t < math.radians(72):
                h, k = e["c"]["half"], f["c"]["half"]; need = max(h, k) / math.sin(t) + min(h, k) / math.tan(t) + 1; R[n] = max(R[n], min(need, 30, .3 * min(edges[i]["len"] for i in es)))
                print("sharp junction", nodes[n], round(math.degrees(t)), "deg, clear", round(R[n], 1), "wanted", round(need, 1))
def over_water(e, x, z, m=0): return bool(e["bridge"]) and e["bridge"][1] - m < (x, z)[e["bridge"][0]] < e["bridge"][2] + m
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
        if not over_water(e, p.x, p.y): pts.append((p.x, p.y))
D = cKDTree(pts).query(np.stack([X, Z], -1))[0]
f1, f2, f3 = (noise(1024, b, s, 3)[:n, :n] for b, s in ((1.9, 1), (1.3, 2), (1.7, 3))); ridge = 1 - np.abs(f1 - .5) * 3.2 + (f2 - .5) * .35
city = np.zeros_like(X)
for x0, z0, x1, z1 in ((-1430, 470, -410, 1330), (670, -930, 1580, -20), (970, 1320, 1450, 1800), (-930, -1680, -610, -1360), (-3230, 270, -2370, 970), (-330, 2470, 150, 2950), (2470, -30, 2980, 480), (870, -2930, 1190, -2610)): city = np.maximum(city, ((X > x0) & (X < x1) & (Z > z0) & (Z < z1)).astype(float))
cityS = gaussian_filter(city, 4)
M = np.clip(ss(-950, -1750, Z) * .8 + ss(-3080, -3500, X) * 1.0, 0, 1.3)
base = H0(X, Z); free = ss(26, 60, D) * (1 - ss(.02, .5, cityS))
T = base - .28 + free * ((f3 - .45) * 16 * ss(40, 160, D)) + ss(45, 330, D) * (1 - np.clip(cityS * 3, 0, 1)) * M * (40 + 330 * np.clip(ridge, .05, 1.1) ** 1.6)
sea = np.maximum(X - (1720 + 50 * np.sin(Z / 260)), Z - (1930 + 40 * np.sin(X / 300) + 1370 * ss(700, -100, X)))
sea = np.minimum(sea, 600 * (np.sqrt(((X - 2760) / 575) ** 2 + ((Z - 300) / 720) ** 2) - 1) + (f1 - .5) * 90)  # Sagar Island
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
asph = unary_union([e["line"].buffer(e["c"]["half"], cap_style="round" if len(deg[e["a"]]) == 1 or len(deg[e["b"]]) == 1 else "flat") for e in edges] + [Point(nodes[i]).buffer(ROUND[i] + .01) for i in range(len(nodes)) if R[i]])
asph = asph.buffer(5, quad_segs=5).buffer(-5, quad_segs=5).simplify(.04)
walk = unary_union([e["line"].buffer(e["c"]["half"] + e["c"]["walk"], cap_style="round") for e in edges if e["c"]["walk"]]).difference(asph).simplify(.04)
trim = lambda e, extra=0: (R[e["a"]] + extra, e["len"] - R[e["b"]] - extra)
sub = lambda e, a, b: shapely.ops.substring(e["line"], a, b)
med = unary_union([sub(e, *trim(e, 5)).buffer(e["c"]["med"], cap_style="round", quad_segs=3) for e in edges if e["c"]["med"]])
surf = defaultdict(lambda: defaultdict(lambda: ([], [], [])))  # chunk -> kind -> (verts, indices, uv)
FAR_UV = (-50., 50.)  # Nowhere near a lane or an edge
key = lambda x, z: (min(NC - 1, max(0, int((x + HALF) // CH))), min(NC - 1, max(0, int((z + HALF) // CH))))
def tri_poly(P, name, dy):
    tree = shapely.STRtree(shapely.get_parts(P)); parts = tree.geometries
    for cx in range(NC):
        for cz in range(NC):
            b = box(-HALF + cx * CH, -HALF + cz * CH, -HALF + (cx + 1) * CH, -HALF + (cz + 1) * CH)
            for i in tree.query(b):
                for q in shapely.get_parts(seg(shapely.make_valid(parts[i].intersection(b)))):
                    if q.geom_type != "Polygon" or q.area < .02: continue
                    V, I, U = surf[(cx, cz)][name]; idx = {}
                    for t in shapely.get_parts(shapely.constrained_delaunay_triangles(q)):
                        c = list(t.exterior.coords)[:3]
                        if (c[1][0] - c[0][0]) * (c[2][1] - c[0][1]) - (c[1][1] - c[0][1]) * (c[2][0] - c[0][0]) < 0: c.reverse()
                        for x, z in c:
                            k = (round(x, 3), round(z, 3))
                            if k not in idx: idx[k] = len(V); V.append((x, float(H0(x, z)) + dy, z)); U.append(FAR_UV)
                            I.append(idx[k])
def quad(ch, name, p, uv=None):  # p in order, clockwise from above for tops
    V, I, U = surf[ch][name]; b = len(V); V += p; U += uv or [FAR_UV] * 4; I += [b, b + 1, b + 2, b, b + 2, b + 3]
def skirt(P, name, y0, y1):
    for poly in shapely.get_parts(P):
        for ring in [poly.exterior, *poly.interiors]:
            c = list(seg(ring).coords)
            for (x0, z0), (x1, z1) in zip(c, c[1:]):
                h0, h1 = float(H0(x0, z0)), float(H0(x1, z1)); quad(key((x0 + x1) / 2, (z0 + z1) / 2), name, [(x0, h0 + y0, z0), (x0, h0 + y1, z0), (x1, h1 + y1, z1), (x1, h1 + y0, z1)])
# Between junctions the road is a ribbon that knows where its lanes are: UV = (metres from the median's edge, metres to the road's edge).
SURF = {"street": "asphalt", "avenue": "asphalt", "highway": "asphalt_new", "rural": "asphalt_old"}
def ribbon(e, s0, s1, cols, name, uv=None, step=6., skip=None):
    """cols: (metres to the right of the axis, height over the road or a function of x, z)."""
    m = max(1, math.ceil((s1 - s0) / step)); S = [s0 + (s1 - s0) * i / m for i in range(m + 1)]; rows = []
    for s in S:
        row = []
        for r, y in cols: x, z = off(e["line"], s, r)[:2]; row.append((x, y(x, z) if callable(y) else float(H0(x, z)) + y, z))
        rows.append(row)
    for i in range(m):
        if skip and skip(*off(e["line"], (S[i] + S[i + 1]) / 2, (cols[0][0] + cols[-1][0]) / 2)[:2]): continue
        for j in range(len(cols) - 1):
            p = [rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]]; quad(key((p[0][0] + p[2][0]) / 2, (p[0][2] + p[2][2]) / 2), name, p, uv and [uv[j], uv[j], uv[j + 1], uv[j + 1]])
lanes = []
for e in edges:
    c = e["c"]; a, b = trim(e); h = c["half"]
    if b - a < 4: continue
    ribbon(e, a, b, [(-h - .06, 0), (0, 0), (h + .06, 0)], SURF[e["kind"]], [(h - c["med"], 0), (-c["med"], h), (h - c["med"], 0)])
    m = max(1, math.ceil((b - a) / 6.)); L = [off(e["line"], a + (b - a) * i / m, -h - .06)[:2] for i in range(m + 1)] + [off(e["line"], a + (b - a) * i / m, h + .06)[:2] for i in range(m, -1, -1)]; lanes.append(Polygon(L).buffer(0))
rest = asph.difference(unary_union(lanes).buffer(-.02)); rank = {"rural": 0, "street": 1, "avenue": 1, "highway": 2}
for q in shapely.get_parts(rest):
    if q.area < 1 or q.buffer(-.2).is_empty: continue
    i = min(range(len(nodes)), key=lambda i: q.distance(Point(nodes[i])) + (0 if deg[i] else 1e9)); kinds_ = [edges[j]["kind"] for j in deg[i]]
    tri_poly(q.buffer(.03), SURF[max(kinds_, key=lambda k: rank[k])], -.001)
med_hw = unary_union([sub(e, *trim(e, 5)).buffer(e["c"]["med"], cap_style="round", quad_segs=3) for e in edges if e["kind"] == "highway"]); med = med.difference(med_hw.buffer(.01))
tri_poly(med_hw, "paving", .12); skirt(med_hw, "concrete", -.1, .12)
tri_poly(walk, "paving", .16); skirt(walk, "concrete", -.4, .16); tri_poly(med, "median", .2); skirt(med, "concrete", -.1, .2)
def strip(e, s0, s1, r, w, name, dash=None, y=.022):
    s = s0; L = e["line"]
    while s < s1 - .3:
        t = min(s1, s + (dash[0] if dash else 6)); a, b = [off(L, s, r - w / 2)[:2], off(L, s, r + w / 2)[:2]], [off(L, t, r - w / 2)[:2], off(L, t, r + w / 2)[:2]]
        p = [a[0], b[0], b[1], a[1]]; quad(key(*a[0]), name, [(x, float(H0(x, z)) + y, z) for x, z in p]); s = t + (dash[1] if dash else 0)
# Beside the tarmac of country roads: gravel shoulder, a concrete drain on highways (one side of rural roads), then earth that thins out into the grass.
STOPS = []   # Filled by hand so that drains leave room for the shelters: (x, z)
def shoulders():
    prep = shapely.prepared.prep(asph.union(walk).buffer(.2)); ground = lambda x, z: max(Tz(x, z), float(H0(x, z)) - .3) + .03
    for k, e in enumerate(edges):
        c = e["c"]; h = c["half"]
        if c["walk"]: continue
        a = 2 if len(deg[e["a"]]) == 1 else trim(e)[0]; b = e["len"] - 2 if len(deg[e["b"]]) == 1 else trim(e)[1]
        for sg in (-1, 1):
            drain = e["kind"] == "highway" or sg == (1 if k % 2 else -1); flip = lambda q: q if sg > 0 else q[::-1]
            def skip(x, z, wide=0): return over_water(e, x, z, 45) or prep.contains(Point(x, z))
            by_stop = lambda x, z: skip(x, z) or any(math.dist((x, z), p) < 13 for p in STOPS)
            not_stop = lambda x, z: skip(x, z) or not any(math.dist((x, z), p) < 13 for p in STOPS)
            R_ = lambda q: flip([(sg * (h + d), y) for d, y in q]); W = lambda q: flip([(d, 4.8) for d, _ in q])
            q = [(-.12, -.012), (.9, -.04), (1.85, -.10)]; ribbon(e, a, b, R_(q), "shoulder", W(q), skip=skip)
            if drain:
                q = [(1.85, -.10), (1.9, -.05), (2.06, -.05), (2.16, -.27), (2.56, -.27), (2.66, -.05), (2.82, -.05), (2.86, -.3)]; ribbon(e, a, b, R_(q), "drain", W(q), skip=by_stop)
                q = [(2.82, -.09), (3.6, -.17), (5.0, ground)]; ribbon(e, a, b, R_(q), "verge_edge", W(q), skip=by_stop)
            q = [(1.85, -.10), (3.2, -.18), (5.0, ground)]; ribbon(e, a, b, R_(q), "verge_edge", W(q), skip=not_stop if drain else skip)
for e in edges:   # Concrete gutter along the kerbs of the towns.
    c = e["c"]; a, b = trim(e)
    if c["walk"] and b - a > 6:
        for sg in (-1, 1): q = [(sg * (c["half"] - .40), .004), (sg * (c["half"] + .03), -.012)]; ribbon(e, a, b, q if sg > 0 else q[::-1], "gutter")
for e in edges:
    c = e["c"]; a, b = trim(e, 1)
    if b - a < 8: continue
    for sg in (-1, 1):
        strip(e, a, b, sg * (c["half"] - (.62 if c["walk"] else .32)), .14, "yellow" if e["zone"] in ("india", "puri") else "white")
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
    ss_ = [s for s in np.arange(0, e["len"], 6) if over_water(e, *at(e["line"], s)[:2], 40)]; w = e["c"]["half"] + .5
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
        d = min(math.dist((x, z), (-920, 820)), math.dist((x, z), (-2720, 620)) + 60)
        if d > 330 and rnd.random() < .62: return rnd.choice(["bld_house_b", "bld_house_d", "bld_house_e", "bld_house_a", "bld_house_d"])
        return rnd.choice(["bld_office_a", "bld_office_b", "bld_stone_a", "bld_apart_b", "bld_stone_b"] if d < 300 else ["bld_apart_a", "bld_apart_b", "bld_apart_c", "bld_stone_b", "bld_stone_a", "bld_apart_a"])
    return rnd.choice(["bld_alpine_a", "bld_alpine_b"] if zone == "alpine" else ["bld_apart_a", "bld_apart_c", "bld_stone_b", "bld_house_b", "bld_stone_a", "bld_house_a", "bld_house_c", "bld_house_d", "bld_house_e", "bld_house_b"])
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
for a in (("Bhubaneswar Bus Terminal", -920, 740, "depot"), ("Sandstone Market", -1160, 500, "stop"), ("West Gate", -1400, 1060, "stop", -1), ("Puri Bus Stand", 1140, 1700, "depot"), ("Sea Beach", 1210, 1770, "stop"), ("Harbour City Centre", 1040, -480, "stop"), ("Harbour Depot", 1380, -140, "depot"), ("Mountain Depot", 60, -1420, "depot"), ("Lake View Point", -330, -2000, "stop"), ("Alpine Village", -770, -1520, "stop"), ("Highway Dhaba", 330, 1225, "stop"), ("Green Valley", -1990, 100, "stop"),
    ("Sambalpur Bus Stand", -2720, 620, "depot"), ("Konark Bus Stand", -90, 2640, "depot"), ("Konark Beach", -20, 2920, "stop"), ("Island Market", 2720, 150, "depot"), ("Island Lighthouse", 2820, 850, "stop"), ("Daringbadi", 1030, -2770, "stop"), ("Forest Checkpost", -2500, -1300, "stop"), ("Coast Road", 480, 1980, "stop"), ("Riverside Dhaba", -1950, 1850, "stop")): place(*a)
def pump(name, x, z):
    """Fuel station on the nearest level ground beside a straight piece of road, reached from the kerb lane."""
    best = None
    for i, e in enumerate(edges):
        L = e["line"]; c = e["c"]
        if L.distance(Point(x, z)) > 700 or e["bridge"]: continue
        for s in np.arange(R[e["a"]] + 34, e["len"] - R[e["b"]] - 34, 12):
            px_, pz_, fx, fz = at(L, s); far = math.dist((px_, pz_), (x, z)); bend = sum(abs(at(L, s + q)[2] - fx) + abs(at(L, s + q)[3] - fz) for q in (-18, 18))
            if bend > .12 or (best and far > best[0]) or any(math.dist((px_, pz_), p["pos"]) < 90 for p in places): continue
            for d in (1, -1):
                bx, bz = off(L, s, -d * (c["half"] + c["walk"] + 5.2))[:2]; wx, wz = off(L, s, -d * 1.)[:2]; yaw = face(wx - bx, wz - bz); r_ = rect(bx, bz, yaw, 21, 9.2)
                if big.intersects(r_): continue
                y = float(H0(px_, pz_)); lv = [Tz(*q) - y for q in r_.exterior.coords[:4]] + [Tz(bx, bz) - y]
                if min(lv) < -1.1 or max(lv) > .45 or max(abs(float(H0(*at(L, s + q)[:2])) - y) for q in (-10, 10)) > .35: continue
                best = (far, i, s, d, bx, bz, yaw, y)
    far, i, s, d, bx, bz, yaw, y = best; e = edges[i]; c = e["c"]; assert clear(rect(bx, bz, yaw, 21, 9.2)); lane = c["med"] + (c["n"] - .5) * LANE + (.35 if c["n"] == 1 else 0)
    put("pump", bx, bz, yaw, 1, y=y + (.05 if c["walk"] else -.08)); wx, wz = off(e["line"], s, -d * lane)[:2]
    places.append(dict(name=name, edge=i, s=round(float(s), 2), dir=d, pos=[round(wx, 2), round(wz, 2)], icon="pump", lane=lane)); print("PUMP", name, round(far), e["kind"], e["zone"], round(y, 1))
for a in (("City Fuel Pump", -1000, 900), ("Highway Fuel Pump", 330, 1400), ("Harbour Fuel Pump", 1250, -350), ("Mountain Fuel Pump", -100, -1500), ("Sambalpur Fuel Pump", -2600, 700), ("Konark Fuel Pump", 0, 2500), ("Island Fuel Pump", 2650, 350), ("Forest Fuel Pump", -1900, -1500)): pump(*a)
STOPS += [p["pos"] for p in places]; shoulders()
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
                    tint = rnd.choice(PL) if "apart" in nm or "house" in nm else tuple([rnd.uniform(.86, 1.06)] * 3); put(nm, x, z, yaw, 1, tint, float(H0(x, z)) - .1); s += w + rnd.choice([.6, .8, 3.5] if zone != "alpine" else [9, 16])
            for s in np.arange(a + 20, b - 18, 11):
                x, z, fx, fz = off(L, s, sg * (c["half"] + 1.4)); y = float(H0(x, z)) + .14
                if any(math.dist((x, z), p["pos"]) < 13 for p in places): continue
                k = int((s - a) // 11)
                if k % 3 == 0: put("lamp", x, z, face(fz * sg, -fx * sg), 1, y=y)
                elif rnd.random() < .7: put("tree_palm" if zone in ("harbour", "puri") and k % 2 else "tree_pine_b" if zone == "alpine" else rnd.choice(["tree_broad_b", "tree_broad_b", "tree_broad_a"]), x, z, rnd.random() * 6.28, rnd.uniform(.72, .95), y=y)
                if zone != "alpine" or rnd.random() < .4:
                    for q in range(rnd.randint(0, 3)):
                        xx, zz = off(L, min(b, s + rnd.uniform(1, 9)), sg * (c["half"] + rnd.uniform(1.9, c["walk"] - .5)))[:2]; put(rnd.choice(["person_a", "person_b"]), xx, zz, face(fx, fz), rnd.uniform(.94, 1.05), (rnd.random(), rnd.random(), rnd.random()), float(H0(xx, zz)) + .16)
    if e["kind"] == "highway":   # Concrete divider
        for s in np.arange(a + 9, b - 9, 3.98): x, z, fx, fz = at(L, s); put("barrier", x, z, face(fx, fz), 1, y=float(H0(x, z)) + .10)
    elif c["med"]:
        for s in np.arange(a + 7, b - 6, 2.3): x, z = at(L, s)[:2]; put("bush", x, z, rnd.random() * 6.28, rnd.uniform(.62, .95), y=float(H0(x, z)) + .15)
    if e["kind"] == "highway":
        for s in np.arange(a + 14, b - 14, 4):
            for sg in (-1, 1):
                x, z, fx, fz = off(L, s, sg * (c["half"] + .55))
                if over_water(e, x, z, 40): continue
                if any(math.dist((x, z), p["pos"]) < 16 for p in places): continue
                put("rail", x, z, face(fx * sg, fz * sg), 1, y=float(H0(x, z)) - .05)
        if e["bridge"]:
            for s in np.arange(0, e["len"], 42):
                x, z, fx, fz = at(L, s)
                if over_water(e, x, z, 10): put("pier", x, z, face(fx, fz), 1, y=float(H0(x, z)) - 2.9)
        for s in np.arange(a + 20, b - 20, 44): x, z, fx, fz = off(L, s, c["half"] + 1.3); put("lamp", x, z, face(fz, -fx), 1, y=float(H0(x, z)) - .1)
# Guard rails where a country road bends or the ground falls away beside it.
for e in edges:
    if e["kind"] != "rural": continue
    a, b = trim(e, 6)
    for s in np.arange(a + 6, b - 6, 4):
        f0, f1_ = at(e["line"], max(0, s - 14))[2:], at(e["line"], min(e["len"], s + 14))[2:]; bend = f0[0] * f1_[1] - f0[1] * f1_[0]
        for sg in (-1, 1):
            x, z, fx, fz = off(e["line"], s, sg * (c0 := e["c"]["half"] + .75)); ox, oz = off(e["line"], s, sg * 34)[:2]
            if any(math.dist((x, z), p["pos"]) < 16 for p in places) or not (bend * sg < -.10 or Tz(ox, oz) < float(H0(x, z)) - 4): continue
            put("rail", x, z, face(fx * sg, fz * sg), 1, y=float(H0(x, z)) - .05)
# Villages: short rows of houses along the country roads.
for e in edges:
    if e["kind"] != "rural" or e["len"] < 500: continue
    for c_ in np.arange(260, e["len"] - 200, 640):
        al = at(e["line"], c_)[1] < -900 and abs(at(e["line"], c_)[0]) < 1300
        for sg in (-1, 1):
            s = c_ - rnd.uniform(40, 90)
            while s < c_ + 80:
                nm = rnd.choice(["bld_alpine_a", "bld_alpine_b"] if al else ["bld_house_c", "bld_house_c", "bld_house_a", "bld_house_b", "bld_house_e"]); w, d = SIZE[nm]; x, z, fx, fz = off(e["line"], s + w / 2, sg * (e["c"]["half"] + 7.5 + d / 2 + rnd.uniform(0, 3))); yaw = face(fz * sg, -fx * sg)
                if clear(rect(x, z, yaw, w, d, .6)) and abs(Tz(x, z) - float(H0(x, z))) < .8: put(nm, x, z, yaw, 1, rnd.choice(PL), Tz(x, z) - .1)
                if rnd.random() < .8: xx, zz = off(e["line"], s, sg * (e["c"]["half"] + rnd.uniform(3.2, 6)))[:2]; put(rnd.choice(["person_a", "person_b"]), xx, zz, face(fx, fz), rnd.uniform(.94, 1.05), (rnd.random(), rnd.random(), rnd.random()), Tz(xx, zz) + .05)
                s += w + rnd.uniform(3, 9)
            x, z, fx, fz = off(e["line"], c_ + sg * 22, sg * (e["c"]["half"] + 1.3)); put("lamp", x, z, face(fz * sg, -fx * sg), 1, y=float(H0(x, z)) - .1)
# Farm houses along rural roads, then forests, scrub and rocks everywhere else.
for e in edges:
    if e["kind"] != "rural": continue
    for s in np.arange(60, e["len"] - 60, 47):
        for sg in (-1, 1):
            if rnd.random() < .22:
                al = at(e["line"], s)[1] < -800; nm = rnd.choice(["bld_alpine_a", "bld_alpine_b"] if al else ["bld_house_c", "bld_house_a", "bld_house_e"]); x, z, fx, fz = off(e["line"], s, sg * rnd.uniform(17, 24)); yaw = face(fz * sg, -fx * sg)
                if clear(rect(x, z, yaw, *SIZE[nm], 1)): put(nm, x, z, yaw, 1, rnd.choice(PL), Tz(x, z) - .15)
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
for x, z in scatter(80000, 5, 190, 1.6):
    if not ok(x, z, 5): continue
    y = Tz(x, z); al = z < -800; cl = clump[int(z) % 512, int(x) % 512]
    if y < (lvl + 1 if math.dist((x, z), lk) < 300 else 2.5) or cl < (.42 if al else .56) or slope(x, z) > .9: continue
    put(("tree_pine_a" if rnd.random() < .65 else "tree_pine_b") if al else ("tree_palm" if (z > 1250 and x > 600) or x > 2100 or z > 2650 or rnd.random() < .08 else rnd.choice(["tree_broad_a", "tree_broad_b"])), x, z, rnd.random() * 6.28, rnd.uniform(.8, 1.45), (rnd.uniform(.8, 1.1),) * 3, y - .1)
for nm, cnt, dm in (("bush", 17000, 3.4), ("tuft", 52000, 3.0), ("boulder", 2800, 3.6)):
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

# Marks on the road: repairs, sealed cracks, oil, skids, covers, grates and arrows. One textured patch each (tools/build_road_decals.py);
# the tint carries its cell in the atlas, its width and its length.
drnd = random.Random(31)
def decal(cell, e, s, r, w, l, back=False, turn=0.):
    x, z, fx, fz = off(e["line"], s, r); k = -1 if back else 1; put("decal", x, z, face(-fx * k, -fz * k) + turn, 1, ((cell + .5) / 16, w / 20, l / 20), float(H0(x, z)))
for e in edges:
    c = e["c"]; a, b = trim(e, 3); K = e["kind"]
    if b - a < 24: continue
    lane = lambda i: c["med"] + (i + .5) * LANE
    def along_(gap):
        s = a + drnd.uniform(2, gap)
        while s < b - 3: yield s; s += 3 + drnd.expovariate(1 / gap)
    old = {"rural": 1.0, "street": .8, "avenue": 1.3, "highway": 2.6}[K]
    for s in along_(24 * old): w, l = drnd.uniform(1.1, 3.0), drnd.uniform(1.6, 7); decal(drnd.choice([0, 1, 14]), e, s, drnd.choice([-1, 1]) * (lane(drnd.randrange(c["n"])) + drnd.uniform(-.5, .5)), w, l, drnd.random() < .5)
    for s in along_(15 * old): decal(3, e, s, drnd.choice([-1, 1]) * lane(drnd.randrange(c["n"])), drnd.uniform(2.8, 3.6), drnd.uniform(1.0, 1.8), drnd.random() < .5, drnd.uniform(-.12, .12))
    for s in along_(20 * old): decal(4, e, s, drnd.choice([-1, 1]) * (lane(drnd.randrange(c["n"])) + drnd.choice([-1.2, 0, 1.2])), drnd.uniform(.9, 1.5), drnd.uniform(5, 10), drnd.random() < .5)
    for s in along_(34 * old): decal(2, e, s, drnd.choice([-1, 1]) * (lane(drnd.randrange(c["n"])) + drnd.choice([-.95, .95])), drnd.uniform(1.0, 1.9), drnd.uniform(1.8, 5), drnd.random() < .5)
    for s in along_(45): decal(5, e, s, drnd.choice([-1, 1]) * lane(drnd.randrange(c["n"])), drnd.uniform(.8, 1.9), drnd.uniform(.9, 2.6), drnd.random() < .5)
    if not c["walk"]:
        for s in along_(16): sg = drnd.choice([-1, 1]); decal(12, e, s, sg * (c["half"] - .5), drnd.uniform(1.2, 2.2), drnd.uniform(4, 9), sg < 0)
    else:
        for s in along_(55): decal(6, e, s, drnd.choice([-1, 1]) * (lane(0) + drnd.uniform(-.6, .9)), .92, .92, False, drnd.random() * 6)
        for s in np.arange(a + 9, b - 6, 26):
            for sg in (-1, 1): decal(7, e, s, sg * (c["half"] - .21), .40, .70)
    for nd, s, d in ((e["b"], b - 4, 1), (e["a"], a + 4, -1)):
        if len(deg[nd]) < 3 or not e["zone"]: continue
        for i in range(c["n"]):
            decal(13, e, s - d * drnd.uniform(3, 7), -d * (lane(i) + drnd.uniform(-.2, .2)), 2.3, drnd.uniform(6, 10), d < 0)
            if c["n"] == 2 and b - a > 60: [decal(11 if i else 10, e, s - d * q, -d * lane(i), 1.5, 4.6, d < 0) for q in (12, 34)]   # Kerb lane: straight and left
for p in places:
    if p["icon"] == "pump": continue
    e = edges[p["edge"]]; decal(15, e, p["s"] - p["dir"] * 9.5, -p["dir"] * p["lane"], 2.5, 4.2, p["dir"] < 0)

# --- Baked light. Buildings and lamps never move, so what they do to the light of their surroundings is worked out here once.
from PIL import Image
BN = 2048; px = 2 * HALF / BN; roofs = Image.new("F", (BN, BN), 0.); from PIL import ImageDraw; rd = ImageDraw.Draw(roofs); lampmap = np.zeros((BN, BN), np.float32)
for q in inst.values():
    for nm, L in q.items():
        if nm in TALL:
            w, d = SIZE.get(nm, (18, 26))
            for x, y, z, yaw, *_ in L: rd.polygon([((u + HALF) / px, (v + HALF) / px) for u, v in list(rect(x, z, yaw, w, d).exterior.coords)[:4]], fill=float(TALL[nm]))
        elif nm == "lamp":
            for x, y, z, yaw, *_ in L:
                x += math.sin(yaw) * 2.6; z += math.cos(yaw) * 2.6; i, j = int((x + HALF) / px), int((z + HALF) / px); R0 = 9
                if not (R0 < i < BN - R0 - 1 and R0 < j < BN - R0 - 1): continue
                jj, ii = np.mgrid[j - R0:j + R0 + 1, i - R0:i + R0 + 1]; r2 = ((ii + .5) * px - HALF - x) ** 2 + ((jj + .5) * px - HALF - z) ** 2; lampmap[j - R0:j + R0 + 1, i - R0:i + R0 + 1] += np.clip(8.5 ** 3 / (8.5 ** 2 + r2) ** 1.5 - .035, 0, 1)
roofs = np.asarray(roofs, np.float32); sky_ = np.zeros_like(roofs); near_ = np.zeros_like(roofs); inside = roofs > 0
for k in range(16):
    t = np.zeros_like(roofs); a = 2 * math.pi * (k + .5) / 16
    for dist in (4, 8, 13, 19, 27, 38, 54, 76):
        q = np.roll(roofs, (round(math.sin(a) * dist / px), round(math.cos(a) * dist / px)), (0, 1)); t = np.maximum(t, q / dist)
        if dist < 30: near_ = np.maximum(near_, q)
    sky_ += 1 / (1 + t * t) / 16   # Share of the sky's light over the skyline, cosine weighted
sky_ = gaussian_filter(np.where(inside, gaussian_filter(np.where(inside, 0, sky_), 2) / np.maximum(gaussian_filter((~inside).astype(np.float32), 2), .05), sky_), .7)
Image.fromarray((np.clip(np.dstack([sky_, gaussian_filter(lampmap, .6), gaussian_filter(near_, 2) / 90]), 0, 1) * 255 + .5).astype(np.uint8)).save(OUT / "baked.png")

# --- Pack
import zlib
KINDS = ["asphalt", "asphalt_new", "asphalt_old", "drain", "gutter", "verge_edge", "paving", "concrete", "median", "white", "yellow", "shoulder"]; out = bytearray(); index = {}
for cx in range(NC):
    for cz in range(NC):   # Each chunk is deflated by itself: x and z as 16 bit steps of the chunk, y as float, UV as half floats.
        k = (cx, cz); blob = bytearray(); S_ = surf.get(k, {}); blob += struct.pack("<I", len(S_))
        ox, oz = -HALF + cx * CH, -HALF + cz * CH
        for nm, (V, I, U) in S_.items():
            v = np.array(V, "<f8") - (ox, 0, oz); xz = np.clip(np.round((v[:, ::2] + 8) / (CH + 16) * 65535), 0, 65535).astype("<u2"); assert len(V) < 65536
            blob += struct.pack("<III", KINDS.index(nm), len(V), len(I)) + xz[:, 0].tobytes() + xz[:, 1].tobytes() + v[:, 1].astype("<f4").tobytes() + np.array(U, "<f2").T.tobytes() + np.array(I, "<u2").tobytes()
        Q = inst.get(k, {}); blob += struct.pack("<I", len(Q))
        for nm, L in Q.items(): v = np.array(L, "<f4"); v[:, 0] -= ox; v[:, 2] -= oz; blob += struct.pack("<II", PROTO.index(nm), len(L)) + v.tobytes()
        z = zlib.compress(bytes(blob), 9); index[f"{cx},{cz}"] = [len(out), len(z), len(blob)]; out += z
blob = out
(OUT / "far.bin").write_bytes(np.array([[PROTO.index(nm), *l] for q in inst.values() for nm, L in q.items() if nm.startswith("bld") for l in L], "<f4").tobytes())   # Every building, for the skyline
(OUT / "chunks.bin").write_bytes(blob)
json.dump(dict(half=HALF, chunk=CH, step=STEP, protos=PROTO, kinds=KINDS, lane=LANE, lake=[*lk, lvl, 260], classes=CLASS, nodes=[[round(a, 2), round(b, 2), round(R[i], 1)] for i, (a, b) in enumerate(nodes)], places=places, potholes=potholes, index=index,
    edges=[dict(a=e["a"], b=e["b"], kind=e["kind"], zone=e["zone"], bridge=e["bridge"] or [], pts=[round(v, 2) for p in e["line"].coords for v in p]) for e in edges]), open(OUT / "world.json", "w"), separators=(",", ":"))
# Overview image for the map screen.
from PIL import Image
hs = np.clip(.55 + (np.roll(T, 1, 1) - np.roll(T, -1, 1)) * .035 + (np.roll(T, 1, 0) - np.roll(T, -1, 0)) * .035, .2, 1)[..., None]
water = (T < 0) | ((LD < 135) & (T < lvl)); img = np.where(kind[..., None] == 1, [46, 47, 58], np.where((M * ss(45, 200, D) > .25)[..., None], [58, 60, 66], [50, 62, 50])) * (.55 + .75 * hs); img = np.where(water[..., None], [38, 64, 88], img)
Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).resize((1536, 1536), Image.LANCZOS).save(OUT / "map.png")
cnt = defaultdict(int)
for q in inst.values():
    for nm, L in q.items(): cnt[nm] += len(L)
print(dict(cnt)); print("MB", len(blob) / 1e6, "max chunk KB", max(v[1] for v in index.values()) / 1e3, "T", T.min(), T.max(), "tris", sum(len(I) // 3 for s in surf.values() for _, I, _u in s.values()))
for p in places: print(p["name"], p["pos"], edges[p["edge"]]["kind"], edges[p["edge"]]["zone"])
