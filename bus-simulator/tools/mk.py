"""Small mesh kit for Blender. Coordinates are Godot's: x right, y up, z back, metres."""
import bpy, math, numpy as np
from mathutils import Matrix, Vector, Euler

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    try: bpy.ops.preferences.addon_enable(module="io_scene_gltf2")
    except Exception: pass

def mat(name):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name); m.use_backface_culling = False; return m

def T(pos=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    if isinstance(scale, (int, float)): scale = (scale,) * 3
    return Matrix.Translation(pos) @ Euler(rot, "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((*scale, 1))

# Untextured materials are merged into one surface: colour goes to vertex colours, roughness and
# metalness to the second UV set. Fewer surfaces means fewer draw calls on phones.
FLAT = dict(concrete=(.60, .585, .55, .9, 0), paving=(.50, .49, .47, .9, 0), metal=(.32, .34, .36, .45, .6), galv=(.66, .68, .69, .42, .45), tank=(.05, .05, .06, .5, 0), black=(.035, .037, .04, .55, 0),
    tyre=(.045, .045, .048, .92, 0), rim=(.72, .74, .77, .22, .95), chrome=(.85, .86, .88, .08, 1), mirror=(.8, .84, .88, .02, 1), white_paint=(.78, .79, .80, .3, .1), car_glass=(.03, .04, .05, .05, .4), seat=(.10, .15, .34, .95, 0),
    leather=(.05, .05, .055, .55, 0), dash=(.085, .09, .098, .68, 0), dash_light=(.36, .37, .38, .72, 0), floor=(.17, .18, .2, .85, 0), visor=(.05, .06, .07, .4, 0), yellow=(.92, .66, .04, .35, 0), red_plastic=(.75, .04, .03, .35, 0),
    auto_green=(.03, .26, .11, .35, .1), auto_yellow=(.9, .62, .04, .45, 0), truck_paint=(.75, .22, .05, .4, 0), truck_box=(.42, .2, .09, .75, 0), tarp=(.24, .27, .2, .95, 0), sign_blue=(.05, .22, .65, .4, 0))
# Bus interior. The sixth number picks the fine structure: 1 wool, 2 leather or grained plastic, 3 floor, 4 jacquard, 5 curtain.
FLAT.update(seat_print=(.10, .145, .30, .95, 0, 4), seat_side=(.085, .092, .12, .62, 0, 2), seat_shell=(.15, .155, .165, .6, 0, 2), headcover=(.74, .72, .67, .95, 0, 1), curtain=(.36, .13, .07, .95, 0, 5), headliner=(.70, .69, .66, .9, 0, 1), panel=(.56, .555, .54, .62, 0, 2), panel_dark=(.20, .205, .215, .62, 0, 2), vinyl=(.20, .205, .215, .55, 0, 3), step_edge=(.80, .66, .14, .5, 0), wood_trim=(.20, .095, .045, .28, 0, 2), bag_a=(.09, .11, .17, .85, 0, 1), bag_b=(.30, .06, .05, .8, 0, 2), bag_c=(.27, .22, .14, .9, 0, 1), marigold=(.95, .42, .02, .9, 0, 1), dash_soft=(.085, .088, .096, .78, 0, 2), dash_low=(.27, .275, .28, .7, 0, 2), wheel_rim=(.035, .035, .038, .5, 0, 2), glass_edge=(.10, .14, .15, .1, .2), alu=(.62, .63, .64, .32, .85))
# Parcels.
FLAT.update(crate=(.55, .40, .24, .92, 0), jute=(.52, .42, .26, .97, 0))
# Houses.
FLAT.update(trim=(.80, .78, .73, .85, 0), slab=(.62, .605, .57, .9, 0), frame_wood=(.40, .23, .13, .55, 0), frame_white=(.80, .80, .78, .4, 0), iron=(.10, .105, .11, .5, .4), pipe=(.52, .53, .53, .5, 0), gate=(.12, .19, .24, .45, .3), stone_grey=(.50, .485, .46, .92, 0), ridge=(.52, .27, .18, .85, 0), reflector=(.95, .55, .05, .2, 0))
lin = lambda c: c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4

def merge_flat(o):
    me = o.data; names = [m.name for m in me.materials]; table = FLAT
    if not any(n in table for n in names): return
    uv = me.uv_layers[0]; uv2 = me.uv_layers.new(name="UV2"); uv = me.uv_layers[0]; col = me.color_attributes[0]; keep = [n for n in names if n not in table]; target = len(keep)
    for p in me.polygons:
        n = names[p.material_index]
        if n in table:
            c = table[n]
            for l in p.loop_indices:
                a = col.data[l].color[0]; col.data[l].color = (a * lin(c[0]), a * lin(c[1]), a * lin(c[2]), 1 - (c[5] if len(c) > 5 else 0) / 10); uv2.data[l].uv = (c[3], c[4])
            p.material_index = target
        else: p.material_index = keep.index(n)
    idx = [p.material_index for p in me.polygons]; me.materials.clear()
    for n in keep + ["flat"]: me.materials.append(mat(n))
    me.polygons.foreach_set("material_index", idx)

class Kit:
    def __init__(s): s.v = []; s.f = []; s.uv = []; s.m = []; s.names = []; s.x = Matrix.Identity(4)
    def mi(s, n):
        if n not in s.names: s.names.append(n)
        return s.names.index(n)
    def poly(s, pts, m, uv=None):
        b = len(s.v); s.v += [tuple(s.x @ Vector(p)) for p in pts]; s.f.append(list(range(b, b + len(pts)))); s.m.append(s.mi(m)); s.uv.append(uv or [(0, 0)] * len(pts))
    def grid(s, P, m, uv=None, flip=False, wrap=False):
        """P[i][j] points; shared vertices so shading is smooth."""
        b = len(s.v); R, C = len(P), len(P[0])
        for r in P: s.v += [tuple(s.x @ Vector(p)) for p in r]
        for i in range(R - 1):
            for j in range(C if wrap else C - 1):
                k = (j + 1) % C; q = [(i, j), (i, k), (i + 1, k), (i + 1, j)]
                if flip: q.reverse()
                s.f.append([b + a * C + c for a, c in q]); s.m.append(s.mi(m(i, j) if callable(m) else m))
                s.uv.append([uv(a, c if not (wrap and c == 0 and j == C - 1) else C) for a, c in q] if uv else [(0, 0)] * 4)
    def box(s, c, d, m, uvs=1., rot=None, bevel=0, faces="xXyYzZ"):
        old = s.x; s.x = s.x @ T(c, rot or (0, 0, 0)); x, y, z = (v / 2 for v in d)
        F = {"X": ([(x, -y, z), (x, -y, -z), (x, y, -z), (x, y, z)], d[2], d[1]), "x": ([(-x, -y, -z), (-x, -y, z), (-x, y, z), (-x, y, -z)], d[2], d[1]),
             "Y": ([(-x, y, z), (x, y, z), (x, y, -z), (-x, y, -z)], d[0], d[2]), "y": ([(-x, -y, -z), (x, -y, -z), (x, -y, z), (-x, -y, z)], d[0], d[2]),
             "Z": ([(-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)], d[0], d[1]), "z": ([(x, -y, -z), (-x, -y, -z), (-x, y, -z), (x, y, -z)], d[0], d[1])}
        if bevel:
            b = min(bevel, x * .9, y * .9, z * .9)
            for k in faces:
                pts = F[k][0]; ax = "xyz".index(k.lower()); s.poly([tuple(v if i == ax else math.copysign(abs(v) - b, v) for i, v in enumerate(p)) for p in pts], m, [(0, 0), (F[k][1] * uvs, 0), (F[k][1] * uvs, F[k][2] * uvs), (0, F[k][2] * uvs)])
            D = (x, y, z)
            for ax in range(3):
                o1, o2 = [i for i in range(3) if i != ax]
                for s1 in (1, -1):
                    for s2 in (1, -1):
                        def pt(t, in1):
                            p = [0, 0, 0]; p[ax] = t * (D[ax] - b); p[o1] = s1 * (D[o1] - (b if in1 else 0)); p[o2] = s2 * (D[o2] - (0 if in1 else b)); return tuple(p)
                        q = [pt(-1, 1), pt(1, 1), pt(1, 0), pt(-1, 0)]
                        n = (Vector(q[1]) - Vector(q[0])).cross(Vector(q[2]) - Vector(q[1]))
                        if n.dot(Vector(q[0]) + Vector(q[2])) < 0: q.reverse()
                        s.poly(q, m)
            for a in (1, -1):
                for e in (1, -1):
                    for g in (1, -1):
                        q = [(a * x, e * (y - b), g * (z - b)), (a * (x - b), e * y, g * (z - b)), (a * (x - b), e * (y - b), g * z)]
                        if a * e * g < 0: q.reverse()
                        s.poly(q, m)
        else:
            for k in faces: s.poly(F[k][0], m, [(0, 0), (F[k][1] * uvs, 0), (F[k][1] * uvs, F[k][2] * uvs), (0, F[k][2] * uvs)])
        s.x = old
    def lathe(s, prof, m, n=24, axis="y", c=(0, 0, 0), a0=0, a1=2 * math.pi):
        """prof: (radius, along axis) pairs."""
        full = abs(a1 - a0 - 2 * math.pi) < 1e-6; cols = n if full else n + 1; P = []
        for r, h in prof:
            row = []
            for j in range(cols):
                a = a0 + (a1 - a0) * j / n; u, w = r * math.cos(a), r * math.sin(a)
                p = {"y": (u, h, -w), "x": (h, u, w), "z": (u, w, h)}[axis]; row.append(tuple(p[i] + c[i] for i in range(3)))
            P.append(row)
        s.grid(P, m, (lambda i, j: (j / n * 2, i / max(1, len(prof) - 1))), wrap=full)
    def tube(s, path, r, m, n=8, caps=True):
        path = [Vector(p) for p in path]; P = []; ref = Vector((0, 1, 0))
        for i, p in enumerate(path):
            t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized(); q = ref if abs(t.dot(ref)) < .95 else Vector((1, 0, 0))
            a = t.cross(q).normalized(); b = t.cross(a); rr = r[i] if isinstance(r, (list, tuple)) else r
            P.append([tuple(p + a * rr * math.cos(k * 2 * math.pi / n) + b * rr * math.sin(k * 2 * math.pi / n)) for k in range(n)])
        s.grid(P, m, (lambda i, j: (j / n, i * .5)), wrap=True, flip=True)
        if caps: s.poly(P[0], m); s.poly(P[-1][::-1], m)
    def torus(s, R, r, m, n=36, k=10, a0=0, a1=2 * math.pi):
        full = abs(a1 - a0 - 2 * math.pi) < 1e-6; P = []
        for i in range(n + 1):
            a = a0 + (a1 - a0) * i / n; P.append([((R + r * math.cos(b)) * math.cos(a), (R + r * math.cos(b)) * math.sin(a), r * math.sin(b)) for b in (2 * math.pi * q / k for q in range(k))])
        s.grid(P, m, (lambda i, j: (i / n * 8, j / k)), wrap=True, flip=True)
    def sphere(s, c, r, m, n=12, k=8):
        r = (r,) * 3 if isinstance(r, (int, float)) else r
        s.grid([[(c[0] + r[0] * math.sin(math.pi * i / k) * math.cos(2 * math.pi * j / n), c[1] + r[1] * math.cos(math.pi * i / k), c[2] - r[2] * math.sin(math.pi * i / k) * math.sin(2 * math.pi * j / n)) for j in range(n)] for i in range(k + 1)], m, wrap=True, flip=True)
    def obj(s, name, smooth=40, parent=None, origin=(0, 0, 0)):
        me = bpy.data.meshes.new(name); o = Vector(origin)
        me.from_pydata([(v[0] - o.x, -(v[2] - o.z), v[1] - o.y) for v in s.v], [], s.f)
        for n in s.names: me.materials.append(mat(n))
        me.polygons.foreach_set("material_index", s.m); me.polygons.foreach_set("use_smooth", [True] * len(s.f))
        l = me.uv_layers.new(name="UVMap"); l.data.foreach_set("uv", [c for f in s.uv for p in f for c in p])
        me.use_auto_smooth = True; me.auto_smooth_angle = math.radians(smooth)
        me.validate(); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
        ob.location = (o.x, -o.z, o.y)
        if parent: ob.parent = parent
        return ob

def bake_ao(objs, dist=4, samples=24, ground=None):
    """Bakes ambient occlusion into vertex colours with Cycles."""
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.device = "CPU"; sc.cycles.use_denoising = False
    sc.world = sc.world or bpy.data.worlds.new("w"); sc.world.light_settings.distance = dist
    g = None
    if ground is not None: k = Kit(); k.poly([(-60, ground, 60), (60, ground, 60), (60, ground, -60), (-60, ground, -60)], "g"); g = k.obj("ground")
    for o in objs:
        if not o.data.color_attributes: o.data.color_attributes.new("AO", "FLOAT_COLOR", "CORNER")
        o.data.color_attributes.active_color_index = 0; o.data.color_attributes.render_color_index = 0
        bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
        bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
    if g: bpy.data.objects.remove(g)
    for o in objs:  # Lift the bake: game ambient light is already dim in corners.
        for c in o.data.color_attributes[0].data: v = .16 + .84 * c.color[0] ** .6; c.color = (v, v, v, 1)
        merge_flat(o)

def export(path):
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True, export_apply=True, export_animations=False, export_colors=True, export_materials="EXPORT", export_image_format="NONE", export_tangents=False)
    print("EXPORT", path, sum(len(o.data.loop_triangles) or sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH"))
