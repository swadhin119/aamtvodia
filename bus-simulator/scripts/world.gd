class_name BusWorld
extends Node3D
## The 7.2 km open map. Only chunks near the bus exist: they are parsed on worker threads,
## added a piece per frame, and freed again once the bus has left them behind.

const DIR := "res://assets/world/"
const RANGES := {"tuft": 130.0, "bush": 175.0, "rail": 330.0, "boulder": 220.0, "lamp": 420.0, "pool": 420.0, "pothole": 150.0, "decal": 130.0, "barrier": 330.0, "busstop": 420.0, "pump": 520.0}
const SOLID := {"lamp": Vector3(0.3, 6, 0.3), "rail": Vector3(0.25, 2, 4), "barrier": Vector3(0.6, 2.4, 4), "busstop": Vector3(10.4, 3, 2.8),
	"tree_broad_a": Vector3(0.7, 5, 0.7), "tree_broad_b": Vector3(0.6, 5, 0.6), "tree_pine_a": Vector3(0.8, 6, 0.8), "tree_pine_b": Vector3(0.6, 6, 0.6), "tree_palm": Vector3(0.6, 6, 0.6), "pump": Vector3(20.6, 4.4, 8.4), "boulder": Vector3(1.6, 1.6, 1.6)}

class Chunk:
	var key: Vector2i
	var root: Node3D
	var task := -1
	var parts: Array = []      # Finished pieces waiting for the main thread
	var solids: Array = []     # [prototype, Transform3D]
	var people := PackedFloat32Array()   # x y z yaw seed, drawn by Crowd
	var body := RID()
	var ready := false

var data: Dictionary
var half := 3600.0
var size := 240.0
var step := 8.0
var grid := 901
var heights: PackedFloat32Array
var kinds: PackedByteArray
var edges: Array = []
var nodes: Array = []
var places: Dictionary = {}
var protos: Array = []
var radius := 420.0
var density := 1.0
var wet := 0.0               # 0 dry, 1 raining
var potholes := {}           # 8 m cell -> [[x, z, radius, depth], ...]
var chunks := {}
var _cells := {}
var _out := {}
var _loaded: Image
var _shapes := {}
var _water: MeshInstance3D
var _far_buildings: MultiMeshInstance3D

func _init() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string(DIR + "world.json"))
	half = data["half"]
	size = data["chunk"]
	step = data["step"]
	grid = int(half * 2.0 / step) + 1
	protos = data["protos"]
	nodes = data["nodes"]
	var raw := FileAccess.get_file_as_bytes(DIR + "terrain.bin")
	heights = raw.slice(0, grid * grid * 4).to_float32_array()
	kinds = raw.slice(grid * grid * 4)
	for p: Dictionary in data["places"]:
		places[p["name"]] = p
	for p: Array in data.get("potholes", []):
		for dx in [-1, 1]:
			for dz in [-1, 1]:
				var c := Vector2i(floori((p[0] + dx * p[2]) / 8.0), floori((p[1] + dz * p[2]) / 8.0))
				if not potholes.has(c):
					potholes[c] = []
				if not potholes[c].has(p):
					potholes[c].append(p)
	for i in (data["edges"] as Array).size():
		var e: Dictionary = data["edges"][i]
		var c: Dictionary = data["classes"][e["kind"]]
		var flat: Array = e["pts"]
		var pts := PackedVector2Array()
		var at := PackedFloat32Array()
		var run := 0.0
		for k in range(0, flat.size(), 2):
			var q := Vector2(flat[k], flat[k + 1])
			if k > 0:
				run += q.distance_to(pts[-1])
			pts.append(q)
			at.append(run)
			var cell := Vector2i((q / 32.0).floor())
			if not _cells.has(cell):
				_cells[cell] = []
			_cells[cell].append(Vector2i(i, k / 2))
		edges.append({"a": int(e["a"]), "b": int(e["b"]), "kind": e["kind"], "zone": e["zone"], "pts": pts, "at": at, "len": run,
			"half": float(c["half"]), "med": float(c["med"]), "n": int(c["n"]), "walk": float(c["walk"]), "bridge": e["bridge"]})
		for side: Array in [[int(e["a"]), i], [int(e["b"]), i]]:
			if not _out.has(side[0]):
				_out[side[0]] = []
			_out[side[0]].append(side[1])

func _ready() -> void:
	var across := roundi(half * 2.0 / size)
	_loaded = Image.create(across, across, false, Image.FORMAT_R8)
	if Mats.loaded_map == null:
		Mats.loaded_map = ImageTexture.create_from_image(_loaded)
	for n: String in protos:
		if n not in ["pothole", "decal"] and not n.begins_with("person"):
			Mats.mesh(n)
	_build_far()

func _exit_tree() -> void:
	for c: Chunk in chunks.values():
		_drop(c)
	chunks.clear()
	for r: RID in _shapes.values():
		PhysicsServer3D.free_rid(r)
	_shapes.clear()

# --- Heights ---------------------------------------------------------------

## Must match H0 in tools/build_world.py.
static func road_height(x: float, z: float) -> float:
	return 12.0 + 4.0 * sin(x / 520.0) * cos(z / 610.0) + 52.0 * exp(-((x + 350.0) * (x + 350.0) + (z + 1750.0) * (z + 1750.0)) / 980000.0)

func ground(x: float, z: float) -> float:
	var u := clampf((x + half) / step, 0.0, grid - 1.001)
	var v := clampf((z + half) / step, 0.0, grid - 1.001)
	var i := int(u)
	var j := int(v)
	var o := j * grid + i
	return lerpf(lerpf(heights[o], heights[o + 1], u - i), lerpf(heights[o + grid], heights[o + grid + 1], u - i), v - j)

## Height a wheel rests on: road, raised pavement or open ground.
func surface(x: float, z: float) -> float:
	var r := nearest(Vector2(x, z))
	if r.is_empty():
		return ground(x, z)
	var e: Dictionary = edges[r["edge"]]
	var d: float = r["dist"]
	if d < e["half"] + 0.3:
		return road_height(x, z)
	if d < e["half"] + e["walk"]:
		return road_height(x, z) + 0.16
	if e["walk"] == 0.0 and d < e["half"] + 5.0:   # The shoulder slopes away to the open ground.
		var out: float = d - e["half"]
		var bank := road_height(x, z) - (out * 0.055 if out < 1.85 else 0.10 + (out - 1.85) * 0.06)
		return lerpf(bank, maxf(ground(x, z), bank - 0.1), clampf((out - 3.2) / 1.8, 0.0, 1.0))
	return maxf(ground(x, z), road_height(x, z) - 0.28 if d < e["half"] + 3.0 else -99.0)

## Surface with potholes: what a single tyre feels.
func wheel_height(x: float, z: float) -> float:
	var y := surface(x, z)
	for p: Array in potholes.get(Vector2i(floori(x / 8.0), floori(z / 8.0)), []):
		var d: float = Vector2(x - p[0], z - p[1]).length() / p[2]
		if d < 1.0:
			y -= p[3] * (1.0 - d * d)
	return y

# --- Road network ----------------------------------------------------------

## Closest road within about 60 m: edge, s (metres along), dist and lateral (right is positive).
func nearest(p: Vector2, reach := 1) -> Dictionary:
	var c := Vector2i((p / 32.0).floor())
	var best := INF
	var hit := {}
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			for ref: Vector2i in _cells.get(c + Vector2i(dx, dz), []):
				var pts: PackedVector2Array = edges[ref.x]["pts"]
				if ref.y + 1 >= pts.size():
					continue
				var a := pts[ref.y]
				var ab := pts[ref.y + 1] - a
				var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
				var q := a + ab * t
				var d := q.distance_squared_to(p)
				if d < best:
					best = d
					hit = {"edge": ref.x, "s": edges[ref.x]["at"][ref.y] + ab.length() * t, "dir": ab.normalized(), "dist": sqrt(d), "point": q}
	if not hit.is_empty():
		var f: Vector2 = hit["dir"]
		hit["lateral"] = (p - hit["point"]).dot(Vector2(-f.y, f.x))
	return hit

## Point and direction on an edge, shifted right of the edge's own direction.
func along(edge: int, s: float, lateral := 0.0) -> Array:
	var e: Dictionary = edges[edge]
	var at: PackedFloat32Array = e["at"]
	var pts: PackedVector2Array = e["pts"]
	s = clampf(s, 0.0, e["len"])
	var i := clampi(at.bsearch(s) - 1, 0, pts.size() - 2)
	var d := (pts[i + 1] - pts[i]).normalized()
	return [pts[i] + d * (s - at[i]) + Vector2(-d.y, d.x) * lateral, d]

## Traffic keeps left, so a lane lies left of its travel direction. Lane 0 is the kerb lane.
func lane_offset(edge: int, lane := 0) -> float:
	var e: Dictionary = edges[edge]
	return e["med"] + (e["n"] - 0.5 - mini(lane, e["n"] - 1)) * 3.5 + (0.35 if e["n"] == 1 else 0.0)

func lane_xform(edge: int, s: float, dir: int, lane := 0) -> Transform3D:
	var r := along(edge, s, -dir * lane_offset(edge, lane))
	var p: Vector2 = r[0]
	var d: Vector2 = r[1] * dir
	return Transform3D(Basis.looking_at(Vector3(d.x, 0, d.y)), Vector3(p.x, road_height(p.x, p.y), p.y))

func node_of(edge: int, dir: int, end := true) -> int:
	return edges[edge]["b"] if (dir > 0) == end else edges[edge]["a"]

func trim(edge: int, s_end: bool) -> float:
	return float(nodes[edges[edge]["b"] if s_end else edges[edge]["a"]][2])

## Directed continuations at the end of an edge, without U-turns unless it is a dead end.
## Ways on from the end of an edge. Hairpins too tight for a bus count only when nothing else is left.
func exits(edge: int, dir: int) -> Array:
	var n := node_of(edge, dir)
	var into: Vector2 = along(edge, edges[edge]["len"] if dir > 0 else 0.0)[1] * dir
	var r := []
	var tight := []
	for e: int in _out[n]:
		if e != edge or (_out[n] as Array).size() == 1:
			var d := 1 if edges[e]["a"] == n else -1
			var out: Vector2 = along(e, 0.0 if d > 0 else edges[e]["len"])[1] * d
			(tight if into.dot(out) < -0.45 else r).append([e, d])
	return tight if r.is_empty() else r

## Shortest drive as [[edge, dir], ...], respecting the direction the bus faces and the stop's side.
func route(from: Vector2, heading: Vector2, place: Dictionary) -> Array:
	var h := nearest(from, 6)
	if h.is_empty():
		return []
	var goal := [int(place["edge"]), int(place["dir"])]
	var start := [h["edge"], 1 if heading.dot(h["dir"]) >= 0.0 else -1]
	var rem: float = edges[h["edge"]]["len"] - h["s"] if start[1] > 0 else h["s"]
	if start == goal and (place["s"] - h["s"]) * start[1] > -4.0:
		return [start]
	var cost := {start: rem}
	var prev := {}
	var open := [start]
	var done := {}
	while not open.is_empty():
		var k := 0
		for i in open.size():
			if cost[open[i]] < cost[open[k]]:
				k = i
		var cur: Array = open.pop_at(k)
		if done.has(cur):
			continue
		if cur == goal and prev.has(cur):
			break
		done[cur] = true
		for nx: Array in exits(cur[0], cur[1]):
			var c: float = cost[cur] + edges[nx[0]]["len"]
			if (not cost.has(nx) or c < cost[nx] or (nx == goal and not prev.has(nx))) and not (done.has(nx) and nx != goal):
				cost[nx] = c
				prev[nx] = cur
				open.append(nx)
	if not prev.has(goal):
		return []
	var out := [goal]
	var at: Array = prev[goal]
	while at != start:
		out.push_front(at)
		at = prev[at]
	out.push_front(start)
	return out

## Drivable lane line for one edge, with rounded joins handled by the caller via lane_join.
func lane_points(edge: int, dir: int, lane: int, from := -1.0, to := -1.0) -> PackedVector2Array:
	var e: Dictionary = edges[edge]
	var a := trim(edge, dir < 0)
	var b := trim(edge, dir > 0)
	if from >= 0.0:
		a = from if dir > 0 else e["len"] - from
	if to >= 0.0:
		b = e["len"] - to if dir > 0 else to
	var out := PackedVector2Array()
	var d := a
	while d < e["len"] - b:
		out.append(along(edge, d if dir > 0 else e["len"] - d, -dir * lane_offset(edge, lane))[0])
		d += 5.0
	out.append(along(edge, e["len"] - b if dir > 0 else b, -dir * lane_offset(edge, lane))[0])
	return out

static func join(path: PackedVector2Array, next: PackedVector2Array) -> void:
	var n := path.size()
	if n >= 2 and next.size() >= 2:
		var p0 := path[n - 1]
		var p3 := next[0]
		var k := p0.distance_to(p3) * 0.42
		var c1 := p0 + (path[n - 1] - path[n - 2]).normalized() * k
		var c2 := p3 - (next[1] - next[0]).normalized() * k
		for i in range(1, 7):
			path.append(p0.bezier_interpolate(c1, c2, p3, i / 7.0))
	path.append_array(next)

func route_path(r: Array, from: Vector2, place: Dictionary) -> PackedVector2Array:
	var path := PackedVector2Array()
	for i in r.size():
		var e: int = r[i][0]
		var a := -1.0
		var b := -1.0
		if i == 0:
			var h := nearest(from, 6)
			a = h["s"]
		if i == r.size() - 1:
			b = place["s"]
		join(path, lane_points(e, r[i][1], 0, a, b))
	return path

# --- Streaming -------------------------------------------------------------

func stream(at: Vector3) -> void:
	_water.position = Vector3(at.x, 0, at.z)
	var c := _key(at)
	var n := ceili(radius / size)
	for dx in range(-n, n + 1):
		for dz in range(-n, n + 1):
			var k := c + Vector2i(dx, dz)
			if not chunks.has(k) and _gap(k, at) < radius and data["index"].has("%d,%d" % [k.x, k.y]):
				var ch := Chunk.new()
				ch.key = k
				chunks[k] = ch
				ch.task = WorkerThreadPool.add_task(_parse.bind(ch))
	var budget := 3
	for k: Vector2i in chunks.keys():
		var ch: Chunk = chunks[k]
		var gap := _gap(k, at)
		if ch.task >= 0:
			if not WorkerThreadPool.is_task_completed(ch.task):
				continue
			WorkerThreadPool.wait_for_task_completion(ch.task)
			ch.task = -1
			ch.root = Node3D.new()
			ch.root.position = _origin(k)
			add_child(ch.root)
		if gap > radius + 70.0:
			_drop(ch)
			chunks.erase(k)
			_mark(k, false)
			continue
		while budget > 0 and not ch.parts.is_empty():
			_attach(ch, ch.parts.pop_back())
			budget -= 1
		if ch.parts.is_empty() and not ch.ready:
			ch.ready = true
			_mark(k, true)
		if gap < 60.0 and not ch.body.is_valid():
			_solidify(ch)
		elif gap > 140.0 and ch.body.is_valid():
			PhysicsServer3D.free_rid(ch.body)
			ch.body = RID()

## Blocks until everything around a point exists; used behind the loading screen.
func stream_now(at: Vector3) -> void:
	stream(at)
	for i in 4000:
		var busy := false
		for ch: Chunk in chunks.values():
			busy = busy or not ch.ready
		if not busy:
			return
		stream(at)
		OS.delay_usec(300)

func _key(p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x + half) / size), floori((p.z + half) / size))

func _origin(k: Vector2i) -> Vector3:
	return Vector3(k.x * size - half, 0, k.y * size - half)

func _gap(k: Vector2i, p: Vector3) -> float:
	var o := _origin(k)
	return Vector2(maxf(maxf(o.x - p.x, p.x - o.x - size), 0.0), maxf(maxf(o.z - p.z, p.z - o.z - size), 0.0)).length()

func _mark(k: Vector2i, on: bool) -> void:
	_loaded.set_pixel(k.x, k.y, Color(1, 0, 0) if on else Color(0, 0, 0))
	Mats.loaded_map.update(_loaded)

func _drop(ch: Chunk) -> void:
	if ch.task >= 0:
		WorkerThreadPool.wait_for_task_completion(ch.task)
	if ch.body.is_valid():
		PhysicsServer3D.free_rid(ch.body)
	if is_instance_valid(ch.root):
		ch.root.queue_free()

## Worker thread: turns the packed bytes into mesh arrays and instance buffers.
func _parse(ch: Chunk) -> void:
	var where: Array = data["index"]["%d,%d" % [ch.key.x, ch.key.y]]
	var f := FileAccess.open(DIR + "chunks.bin", FileAccess.READ)
	f.seek(int(where[0]))
	var raw := f.get_buffer(int(where[1])).decompress(int(where[2]), FileAccess.COMPRESSION_DEFLATE)
	var at := 0
	var names: Array = data["kinds"]
	at += 4
	for i in raw.decode_u32(0):
		var kind: String = names[raw.decode_u32(at)]
		var nv := raw.decode_u32(at + 4)
		var ni := raw.decode_u32(at + 8)
		at += 12
		var v := PackedVector3Array()
		v.resize(nv)
		var uv := PackedVector2Array()
		uv.resize(nv)
		var nrm := PackedVector3Array()
		nrm.resize(nv)
		nrm.fill(Vector3.UP)
		var k := (size + 16.0) / 65535.0
		for q in nv:
			v[q] = Vector3(raw.decode_u16(at + q * 2) * k - 8.0, raw.decode_float(at + nv * 4 + q * 4), raw.decode_u16(at + nv * 2 + q * 2) * k - 8.0)
			uv[q] = Vector2(raw.decode_half(at + nv * 8 + q * 2), raw.decode_half(at + nv * 10 + q * 2))
		at += nv * 12
		var idx := PackedInt32Array()
		idx.resize(ni)
		for q in ni:
			idx[q] = raw.decode_u16(at + q * 2)
		at += ni * 2
		ch.parts.append(["mesh", "kerb" if kind == "concrete" else kind, _arrays(v, nrm, idx, PackedColorArray(), uv)])
	at += 4
	for i in raw.decode_u32(at - 4):
		var nm: String = protos[raw.decode_u32(at)]
		var cnt := raw.decode_u32(at + 4)
		var d := raw.slice(at + 8, at + 8 + cnt * 32).to_float32_array()
		at += 8 + cnt * 32
		if nm.begins_with("person"):
			for q in cnt:
				ch.people.append_array([d[q * 8], d[q * 8 + 1], d[q * 8 + 2], d[q * 8 + 3], fposmod(d[q * 8] * 0.371 + d[q * 8 + 2] * 0.713, 1.0)])
			continue
		var split := RANGES.has(nm) and nm not in ["lamp", "busstop", "pump"] or nm.begins_with("bld_house") or nm.begins_with("bld_apart")
		var keep := density if nm in ["tuft", "bush"] else 1.0
		var bufs := {}
		var pools := PackedFloat32Array()
		for q in cnt:
			var o := q * 8
			if keep < 1.0 and fposmod(q * 0.618, 1.0) > keep:
				continue
			var b := Basis(Vector3.UP, d[o + 3])
			var sc := d[o + 4]
			var bucket := (1 if d[o] > size * 0.5 else 0) + (2 if d[o + 2] > size * 0.5 else 0) if split else 0
			if not bufs.has(bucket):
				bufs[bucket] = PackedFloat32Array()
			bufs[bucket].append_array(PackedFloat32Array([b.x.x * sc, 0, b.z.x * sc, d[o], 0, sc, 0, d[o + 1], b.x.z * sc, 0, b.z.z * sc, d[o + 2], d[o + 5], d[o + 6], d[o + 7], 1.0]))
			if nm == "lamp":
				var p := b * Vector3(0, 0.12, 3.2) + Vector3(d[o], d[o + 1], d[o + 2])
				pools.append_array(PackedFloat32Array([b.x.x, 0, b.z.x, p.x, 0, 1, 0, p.y, b.x.z, 0, b.z.z, p.z, 1, 1, 1, 1]))
			if SOLID.has(nm) or nm.begins_with("bld") or nm == "temple":
				ch.solids.append([nm, Transform3D(b, Vector3(d[o], d[o + 1], d[o + 2]))])
		var bars := nm.begins_with("bld_house") or nm.begins_with("bld_apart")
		if bars:   # Railings and window bars go by quarters of the chunk, so that only near ones are drawn.
			var all := PackedFloat32Array()
			for bucket: int in bufs:
				ch.parts.append(["many", nm + "_fine", bufs[bucket]])
				all.append_array(bufs[bucket])
			bufs = {0: all}
		for bucket: int in bufs:
			ch.parts.append(["many", nm, bufs[bucket]])
		if not pools.is_empty():
			ch.parts.append(["many", "pool", pools])
	ch.parts.append(["mesh", "terrain", _terrain(ch.key.x * int(size / step), ch.key.y * int(size / step), int(size / step), 1)])

func _arrays(v: PackedVector3Array, n: PackedVector3Array, i: PackedInt32Array, c := PackedColorArray(), uv := PackedVector2Array()) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_INDEX] = i
	if not c.is_empty():
		a[Mesh.ARRAY_COLOR] = c
	if not uv.is_empty():
		a[Mesh.ARRAY_TEX_UV] = uv
	return a

func _terrain(x0: int, z0: int, cells: int, stride: int) -> Array:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	for j in cells + 1:
		for i in cells + 1:
			var gx := x0 + i * stride
			var gz := z0 + j * stride
			v.append(Vector3(i, 0, j) * stride * step + Vector3(0, heights[gz * grid + gx], 0))
			var l := heights[gz * grid + maxi(gx - stride, 0)]
			var r := heights[gz * grid + mini(gx + stride, grid - 1)]
			var u := heights[maxi(gz - stride, 0) * grid + gx]
			var d := heights[mini(gz + stride, grid - 1) * grid + gx]
			n.append(Vector3(l - r, 2.0 * step * stride, u - d).normalized())
			c.append(Color(kinds[gz * grid + gx], 0, 0))
			if i < cells and j < cells:
				var b := j * (cells + 1) + i
				idx.append_array([b, b + 1, b + cells + 2, b, b + cells + 2, b + cells + 1])
	return _arrays(v, n, idx, c)

func _attach(ch: Chunk, part: Array) -> void:
	if part[0] == "mesh":
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part[2])
		m.surface_set_material(0, Mats.get_mat(part[1]))
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ch.root.add_child(mi)
		return
	var nm: String = part[1]
	var buf: PackedFloat32Array = part[2]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _decal(nm, Vector2(17, 13) if nm == "pool" else Vector2(2.5, 2.5)) if nm in ["pool", "pothole"] else _decal(nm, Vector2.ONE, 4) if nm == "decal" else _fine(nm) if nm.ends_with("_fine") else Mats.mesh(nm)
	mm.instance_count = buf.size() / 16
	mm.buffer = buf
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	if nm in ["pool", "pothole", "decal", "tuft", "rail", "boulder"] or nm.ends_with("_fine"):
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if RANGES.has(nm):
		node.visibility_range_end = RANGES[nm]
	elif nm.ends_with("_fine"):
		node.visibility_range_end = radius * 0.42
	ch.root.add_child(node)

static func _fine(nm: String) -> Mesh:
	Mats.mesh(nm.trim_suffix("_fine"))
	return Mats._meshes[nm]

## Flat ground decal: lamp glow or pothole.
func _decal(nm: String, extent: Vector2, cuts := 0) -> Mesh:
	if not Mats._meshes.has(nm):
		var q := PlaneMesh.new()
		q.size = extent
		q.subdivide_depth = cuts
		q.material = Mats.get_mat(nm)
		Mats._meshes[nm] = q
	return Mats._meshes[nm]

func _solidify(ch: Chunk) -> void:
	ch.body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(ch.body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(ch.body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, _origin(ch.key)))
	for s: Array in ch.solids:
		var nm: String = s[0]
		var ext: Vector3 = SOLID[nm] if SOLID.has(nm) else Mats.mesh(nm).get_aabb().size
		if nm.begins_with("bld"):
			ext -= Vector3(1.4, 0, 1.6)
		if not _shapes.has(nm):
			var r := PhysicsServer3D.box_shape_create()
			PhysicsServer3D.shape_set_data(r, ext * 0.5)
			_shapes[nm] = r
		var t: Transform3D = s[1]
		PhysicsServer3D.body_add_shape(ch.body, _shapes[nm], t.translated_local(Vector3(0, ext.y * 0.5 - 0.5, 0)))
	PhysicsServer3D.body_set_space(ch.body, get_world_3d().space)

## Coarse terrain, simple building boxes and water beyond the streamed area: three draw calls.
func _build_far() -> void:
	var far := ArrayMesh.new()
	far.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _terrain(0, 0, 150, 6))
	far.surface_set_material(0, Mats.get_mat("terrain_far"))
	var mi := MeshInstance3D.new()
	mi.mesh = far
	mi.position = Vector3(-half, -0.6, -half)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_water = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(16000, 16000)
	plane.material = Mats.get_mat("water")
	_water.mesh = plane
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)
	var lake := MeshInstance3D.new()
	var disc := PlaneMesh.new()
	var l: Array = data["lake"]
	disc.size = Vector2(1.5, 1.1) * l[3] * 1.35
	disc.material = Mats.get_mat("water")
	lake.mesh = disc
	lake.position = Vector3(l[0], l[2], l[1])
	add_child(lake)
	var buf := PackedFloat32Array()
	var all := FileAccess.get_file_as_bytes(DIR + "far.bin").to_float32_array()
	for q in range(0, all.size(), 9):
		var nm: String = protos[int(all[q])]
		var ext := Mats.mesh(nm).get_aabb().size - Vector3(1.4, 0, 1.6)
		if nm == "bld_tower_a":
			ext.y = 80.0
		var b := Basis(Vector3.UP, all[q + 4])
		var dim := 0.5 if nm.begins_with("bld_tower") else 1.0
		buf.append_array(PackedFloat32Array([b.x.x * ext.x, 0, b.z.x * ext.z, all[q + 1], 0, ext.y, 0, all[q + 2] + ext.y * 0.5, b.x.z * ext.x, 0, b.z.z * ext.z, all[q + 3],
			all[q + 6] * dim, all[q + 7] * dim, all[q + 8] * dim, 1.0]))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.material = Mats.get_mat("far_buildings")
	mm.mesh = box
	mm.instance_count = buf.size() / 16
	mm.buffer = buf
	_far_buildings = MultiMeshInstance3D.new()
	_far_buildings.multimesh = mm
	_far_buildings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_far_buildings)
