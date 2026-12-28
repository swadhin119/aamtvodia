"""Human figures from the CC0 MakeHuman base mesh: shape, clothes and pose, in numpy only.
The data is the `assets` folder of the npm package ara3d-data 1.4.0 (CC0-1.0); only its data files are read."""
import gzip, json, struct, numpy as np
TYPES = dict(Uint32Array="<u4", Float32Array="<f4", Uint16Array="<u2", Int16Array="<i2", Uint8Array="u1")

def pack(path):
    b = gzip.decompress(open(path, "rb").read()); n = struct.unpack_from("<I", b, 4)[0]; h = json.loads(b[8:8 + n]); base = 8 + n + (-n) % 4
    return h["meta"], {a["name"]: np.frombuffer(b, TYPES[a["type"]], a["length"], base + a["offset"]) for a in h["arrays"]}

class Data:
    def __init__(s, root):
        s.root = root; s.meta, a = pack(root + "/base.pack"); s.v = a["positions"].reshape(-1, 3).astype(float); s.f = a["faceVerts"].reshape(-1, 4).astype(int); s.fuv = a["faceUVs"].reshape(-1, 4).astype(int); s.uv = a["uvs"].reshape(-1, 2).astype(float)
        s.bones = s.meta["bones"]; s.bid = {b["name"]: i for i, b in enumerate(s.bones)}; n = len(s.v); s.w = np.zeros((n, len(s.bones))); row = np.repeat(np.arange(n), np.diff(a["wOff"].astype(int))); np.add.at(s.w, (row, a["wBone"].astype(int)), a["wVal"].astype(float)); s.w /= np.maximum(s.w.sum(1, keepdims=True), 1e-9)
        s.tm, s.ta = pack(root + "/targets.pack"); s.tm = s.tm["targets"]; s.order = []
        while len(s.order) < len(s.bones): s.order += [i for i, b in enumerate(s.bones) if i not in s.order and (b["parent"] is None or s.bid[b["parent"]] in s.order)]
    def target(s, v, name, w):
        if abs(w) < 1e-4: return
        o, n, k = s.tm[name][:3]; i = s.ta["idx"][o:o + n].astype(int)
        for c, ax in enumerate("xyz"): v[i, c] += w * k * (s.ta[ax + "hi"][o:o + n].astype(np.uint16) << 8 | s.ta[ax + "lo"][o:o + n]).astype(np.uint16).view(np.int16)
    def shape(s, male, old=0.0, muscle=.5, weight=.5, height=.5, race=(.55, .20, .25), extra=()):
        """All numbers 0..1; race is caucasian, african, asian."""
        v = s.v.copy(); g = "male" if male else "female"
        for r, wr in zip(("caucasian", "african", "asian"), race):
            for age, wa in (("young", 1 - old), ("old", old)): s.target(v, f"macrodetails/{r}-{g}-{age}", wr * wa)
        split = lambda x: (("min", max(0, 1 - 2 * x)), ("average", 1 - abs(2 * x - 1)), ("max", max(0, 2 * x - 1)))
        for age, wa in (("young", 1 - old), ("old", old)):
            for m, wm in split(muscle):
                for q, wq in split(weight):
                    s.target(v, f"macrodetails/universal-{g}-{age}-{m}muscle-{q}weight", wa * wm * wq)
                    for h, wh in split(height):
                        if h != "average": s.target(v, f"macrodetails/height/{g}-{age}-{m}muscle-{q}weight-{h}height", wa * wm * wq * wh)
        for n, w in extra: s.target(v, n, w)
        return v
    def joints(s, v): return {k: v[np.array(i, int)].mean(0) for k, i in s.meta["joints"].items()}
    def proxy(s, name, v):
        """A garment, hair or shoe fitted to the body v: vertices, faces, uv faces, uvs, weights, hidden body vertices."""
        m, a = pack(f"{s.root}/proxies/{name}.pack"); r = a["refs"].reshape(-1, 3).astype(int); w = a["weights"].reshape(-1, 3).astype(float); o = a["offsets"].reshape(-1, 3).astype(float)
        sc = np.array([abs(v[int(q[0]), k] - v[int(q[1]), k]) / q[2] if q else 1.0 for k, q in enumerate(m.get("scale") or [None] * 3)])
        p = (v[r] * w[..., None]).sum(1) + o * sc; bw = (s.w[r] * np.clip(w, 0, None)[..., None]).sum(1); bw /= np.maximum(bw.sum(1, keepdims=True), 1e-9)
        fs = a["faceSizes"].astype(int) if "faceSizes" in a and len(a["faceSizes"]) else np.full(len(a["faceVerts"]) // 4, 4); at = np.concatenate([[0], np.cumsum(fs)]); fv = a["faceVerts"].astype(int); fu = a["faceUVs"].astype(int)
        return dict(v=p, f=[tuple(fv[i:j]) for i, j in zip(at, at[1:])], fuv=[tuple(fu[i:j]) for i, j in zip(at, at[1:])], uv=a["uvs"].reshape(-1, 2).astype(float), w=bw, hide=a["deleteVerts"].astype(int) if "deleteVerts" in a else np.zeros(0, int))

def turn(axis, a):
    x, y, z = np.asarray(axis, float) / np.linalg.norm(axis); c, s = np.cos(a), np.sin(a); C = 1 - c
    return np.array([[c + x * x * C, x * y * C - z * s, x * z * C + y * s], [y * x * C + z * s, c + y * y * C, y * z * C - x * s], [z * x * C - y * s, z * y * C + x * s, c + z * z * C]])
def aim(a, b):
    a = a / np.linalg.norm(a); b = b / np.linalg.norm(b); c = np.cross(a, b); s = np.linalg.norm(c)
    return np.eye(3) if s < 1e-7 else turn(c, np.arctan2(s, a @ b))
unit = lambda a: np.asarray(a, float) / np.linalg.norm(a)
SIDES = ((1, "L"), (-1, "R"))   # the body faces +z here, so its left hand is on +x

# Skeleton of the game: name, parent, joint it turns about, MakeHuman bones it takes over (prefixes).
_side = lambda e: [(f"clav.{e}", "chest", f"clavicle.{e}", ["clavicle", "shoulder01"]), (f"arm.{e}", f"clav.{e}", f"upperarm01.{e}", ["upperarm"]), (f"fore.{e}", f"arm.{e}", f"lowerarm01.{e}", ["lowerarm01"]), (f"twist.{e}", f"fore.{e}", f"lowerarm02.{e}", ["lowerarm02"]), (f"hand.{e}", f"twist.{e}", f"wrist.{e}", ["wrist", "metacarpal"]), (f"thumb.{e}", f"hand.{e}", f"finger1-1.{e}", ["finger1-"]), (f"fingers.{e}", f"hand.{e}", f"finger3-1.{e}", ["finger2-1", "finger3-1", "finger4-1", "finger5-1"]), (f"tips.{e}", f"fingers.{e}", f"finger3-2.{e}", ["finger"]),
    (f"thigh.{e}", "hips", f"upperleg01.{e}", ["upperleg"]), (f"calf.{e}", f"thigh.{e}", f"lowerleg01.{e}", ["lowerleg"]), (f"foot.{e}", f"calf.{e}", f"foot.{e}", ["foot"]), (f"toes.{e}", f"foot.{e}", f"toe1-1.{e}", ["toe"])]
BONES = [("hips", None, "root", ["root", "pelvis", "spine05"]), ("waist", "hips", "spine04", ["spine04", "spine03"]), ("chest", "waist", "spine02", ["spine02", "spine01", "breast"]), ("neck", "chest", "neck01", ["neck"]), ("head", "neck", "head", [""])] + _side("L") + _side("R")
BID = {b[0]: i for i, b in enumerate(BONES)}

def reduce_weights(d, w, keep=3):
    """MakeHuman bone weights to the game's skeleton, at most three bones for each vertex."""
    out = np.zeros((len(w), len(BONES)))
    for i, b in enumerate(d.bones):
        n = b["name"]; e = n[-1] if n.endswith((".L", ".R")) else ""
        for k, (name, _, _, take) in sorted(enumerate(BONES), key=lambda q: q[1][0] == "head"):
            if any(n.startswith(t) for t in take) and (name[-2:] == "." + e if "." in name else True):
                if name.startswith("tips") and n.startswith("finger1-"): continue
                out[:, k] += w[:, i]; break
    o = np.argsort(-out, 1)[:, keep:]; np.put_along_axis(out, o, 0, 1); return out / np.maximum(out.sum(1, keepdims=True), 1e-9)

class Rig:
    """Poses a shaped body. Units are metres, the floor is y = 0; turns are about world axes at the bone's head."""
    def __init__(s, d, v, floor):
        j = d.joints(v); s.h = np.array([j[b[2] + "____head"] * .1 - [0, floor, 0] for b in BONES]); s.tip = {e: s.h[BID[f"fingers.{e}"]] for e in "LR"}; s.reset()
    def reset(s): s.local = {}; s.move = np.zeros(3); s.solve(); return s
    def solve(s):
        n = len(BONES); s.R = np.zeros((n, 3, 3)); s.t = np.zeros((n, 3))
        for i, (name, parent, _, _) in enumerate(BONES):
            Rp, tp = (np.eye(3), s.move) if parent is None else (s.R[BID[parent]], s.t[BID[parent]]); L = s.local.get(name, np.eye(3)); s.R[i] = Rp @ L; s.t[i] = Rp @ (s.h[i] - L @ s.h[i]) + tp
    def rest(s, b): return s.h[BID[b]]
    def at(s, b, p=None): i = BID[b]; return s.R[i] @ (s.h[i] if p is None else p) + s.t[i]
    def set(s, b, R): s.local[b] = R; s.solve()
    def turn(s, b, axis, a): s.set(b, turn(axis, np.radians(a)) @ s.local.get(b, np.eye(3)))
    def point(s, b, tip, way, roll=0.0):
        """Turn bone b so that the line from its head to the rest point tip runs along way."""
        p = BONES[BID[b]][1]; w = s.R[BID[p]].T @ unit(way); R = aim(tip - s.rest(b), w); s.set(b, turn(w, np.radians(roll)) @ R)
    def limb(s, a, b, c, goal, hint, roll=0.0):
        """Two-bone reach: a (shoulder or hip), b (elbow or knee), c (wrist or ankle) to goal, the joint pushed towards hint."""
        A = s.at(a); ra, rb, rc = s.rest(a), s.rest(b), s.rest(c); l1 = np.linalg.norm(rb - ra); l2 = np.linalg.norm(rc - rb); d = np.asarray(goal, float) - A; q = min(np.linalg.norm(d), (l1 + l2) * .998); u = unit(d); h = np.asarray(hint, float); h = unit(h - u * (h @ u)); ca = np.clip((l1 * l1 + q * q - l2 * l2) / (2 * l1 * q), -1, 1)
        k = A + u * l1 * ca + h * l1 * np.sqrt(1 - ca * ca); s.point(a, rb, k - A, roll); s.point(b, rc, A + u * q - k)
    def flat(s, b, R=None): p = BONES[BID[b]][1]; s.set(b, s.R[BID[p]].T @ (np.eye(3) if R is None else R))
    def curl(s, e, a, thumb=None):
        ax = unit(np.cross(s.rest(f"tips.{e}") - s.rest(f"fingers.{e}"), s.palm(e)))
        s.set(f"fingers.{e}", turn(ax, np.radians(a))); s.set(f"tips.{e}", turn(ax, np.radians(a * 1.25))); s.set(f"thumb.{e}", turn(ax, np.radians(a * .4 if thumb is None else thumb)))
    def palm(s, e): f = s.rest(f"fingers.{e}") - s.rest(f"hand.{e}"); t = s.rest(f"thumb.{e}") - s.rest(f"hand.{e}"); n = np.cross(f, t); return unit(n if n[1] < 0 else -n)
    def matrices(s): return np.concatenate([s.R, s.t[:, :, None]], 2)
    def skin(s, v, w): return np.einsum("ib,ibx->ix", w, np.einsum("bxy,iy->ibx", s.R, v) + s.t[None])
    def unskin(s, p, w):
        """Rest position of a point that is at p in the current pose."""
        M = np.einsum("ib,bxy->ixy", w, s.R); return np.linalg.solve(M, (p - w @ s.t)[..., None])[..., 0]

# ---- Poses, with the body facing +z and its left hand on +x. Lengths come from the figure's own limbs.
def ground(r, low=0.0):
    """Drop the body so that the lower sole touches the floor."""
    y = min(min(r.at(f"foot.{e}", r.rest(f"foot.{e}") * [1, 0, 1] + [0, 0, -.04])[1], r.at(f"toes.{e}", r.rest(f"toes.{e}") * [1, 0, 1])[1]) for e in "LR"); r.move = r.move + [0, low - y, 0]; r.solve()
def arms_down(r, swing=(0, 0), bend=(14, 14), out=.055):
    for (k, e), sw, bd in zip(SIDES, swing, bend):
        r.set(f"clav.{e}", turn([0, 0, 1], np.radians(-7 * k))); a = np.radians(sw); r.point(f"arm.{e}", r.rest(f"fore.{e}"), [k * out * 1.9, -np.cos(a), np.sin(a)], 0); b = a + np.radians(bd); r.point(f"fore.{e}", r.rest(f"hand.{e}"), [k * .02, -np.cos(b), np.sin(b)]); r.curl(e, 22)
def leg(r, e, hip, knee, ankle, k):
    a, b = np.radians(hip), np.radians(hip - knee); r.point(f"thigh.{e}", r.rest(f"calf.{e}"), [k * .035, -np.cos(a), np.sin(a)]); r.point(f"calf.{e}", r.rest(f"foot.{e}"), [k * .01, -np.cos(b), np.sin(b)]); r.flat(f"foot.{e}", turn([1, 0, 0], -np.radians(hip - knee + ankle)) @ turn([0, 1, 0], np.radians(5 * k)))
GAIT = dict(hip=([0, 12, 30, 50, 62, 75, 87, 100], [27, 21, 6, -11, -4, 17, 29, 27]), knee=([0, 13, 38, 50, 62, 72, 85, 96, 100], [4, 17, 5, 9, 36, 60, 34, 3, 4]), ankle=([0, 7, 20, 45, 54, 64, 80, 100], [2, -7, 2, 11, 2, -17, 1, 2]))
def gait(c, t):
    x, y = GAIT[c]; from_ = np.concatenate([np.array(x[:-1]) - 100, x, np.array(x[1:]) + 100]); val = np.concatenate([y[:-1], y, y[1:]]); t = (t % 1) * 100; w = np.exp(-.5 * ((np.linspace(-12, 12, 25)) / 4) ** 2); return (np.interp(t + np.linspace(-12, 12, 25), from_, val) * w).sum() / w.sum()
def walk(r, t, amount=1.0, arms=1.0):
    r.reset(); sw = np.sin(2 * np.pi * (t + .02)); r.set("hips", turn([0, 1, 0], np.radians(-5 * amount * np.cos(2 * np.pi * t))) @ turn([0, 0, 1], np.radians(2.5 * amount * sw))); r.set("waist", turn([1, 0, 0], np.radians(3))); r.set("chest", turn([0, 1, 0], np.radians(9 * amount * np.cos(2 * np.pi * t))) @ turn([0, 0, 1], np.radians(-2.5 * amount * sw))); r.set("head", turn([0, 1, 0], np.radians(-3.5 * amount * np.cos(2 * np.pi * t))) @ turn([1, 0, 0], np.radians(-2)))
    for (k, e), p in zip(SIDES, (t, t + .5)): leg(r, e, gait("hip", p) * amount, gait("knee", p) * amount, gait("ankle", p) * amount, k)
    c = np.cos(2 * np.pi * t); arms_down(r, (-20 * c * arms - 2, 20 * c * arms - 2), (18 - 8 * c, 18 + 8 * c)); r.move = np.array([.012 * np.sin(2 * np.pi * t), 0, 0]); r.solve(); ground(r)
def stand(r, breath=0.0, shift=1, phone=False, fold=False):
    r.reset(); r.set("hips", turn([0, 0, 1], np.radians(2.5 * shift))); r.set("waist", turn([0, 0, 1], np.radians(-3.0 * shift)) @ turn([1, 0, 0], np.radians(1 + breath))); r.set("chest", turn([1, 0, 0], np.radians(1 - 1.5 * breath))); r.set("head", turn([0, 1, 0], np.radians(8 * shift)) @ turn([1, 0, 0], np.radians(24 if phone else 2)))
    for k, e in SIDES: leg(r, e, 2 if k == shift else 9, 3 if k == shift else 16, 0, k * 1.6)
    arms_down(r, (3, 0), (14, 10)); r.move = np.array([.02 * shift, 0, 0]); r.solve(); ground(r)
    if phone: c = r.at("chest"); r.limb("arm.R", "fore.R", "hand.R", c + [-.06, -.02, .30], [-1, -.8, -.2], 0); r.curl("R", 40)
    if fold:
        c = r.at("waist"); [r.limb(f"arm.{e}", f"fore.{e}", f"hand.{e}", c + [k * .05, -.02 + .02 * k, .17 + .02 * k], [k, -.2, -.2]) for k, e in SIDES]
def sit(r, hip=(0, .52, 0), lean=-8, feet=((.12, .09, .42), (-.12, .09, .42)), hands=None, knees=.10, look=(0, 6), grip=25, elbow=(1, -.7, -.3), foot_pitch=0):
    """Feet and hands are relative to the hip on the floor line; the left one first."""
    r.reset(); r.move = np.array(hip) - r.rest("hips"); r.set("hips", turn([1, 0, 0], np.radians(lean * .9))); r.set("waist", turn([1, 0, 0], np.radians(-lean * .15 + 4))); r.set("chest", turn([1, 0, 0], np.radians(5))); r.set("neck", turn([1, 0, 0], np.radians(-lean * .5))); r.set("head", turn([0, 1, 0], np.radians(look[0])) @ turn([1, 0, 0], np.radians(look[1] - 6)))
    for i, (k, e) in enumerate(SIDES): r.limb(f"thigh.{e}", f"calf.{e}", f"foot.{e}", np.array(feet[i]), [k * knees, 1, .55]); r.flat(f"foot.{e}", turn([0, 1, 0], np.radians(6 * k)) @ turn([1, 0, 0], np.radians(foot_pitch)))
    for i, (k, e) in enumerate(SIDES):
        r.set(f"clav.{e}", turn([0, 0, 1], np.radians(-6 * k)))
        if hands is None: kn = r.at(f"calf.{e}"); hp = r.at(f"thigh.{e}"); g = hp + (kn - hp) * .70 + [k * -.01, .085, 0]
        else: g = np.array(hands[i])
        r.limb(f"arm.{e}", f"fore.{e}", f"hand.{e}", g, [k * elbow[0], elbow[1], elbow[2]]); r.curl(e, grip)
