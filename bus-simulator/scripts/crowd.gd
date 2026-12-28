class_name Crowd
extends Node3D
## Everybody outside the player's bus: people on the pavements, the queue at a stop and the crews of
## other vehicles. One MultiMesh per figure and level of detail, filled again every frame.

const NEAR := 20.0
const FAR := 130.0
const MAX_NEAR := 12
const MAX_FAR := 90
const LOOP := 28.0 + PI        ## Length of a walker's beat: two straights of 14 m and two half turns.

class Queuer:
	var at := Vector3.ZERO
	var goal := Vector3.ZERO
	var yaw := 0.0
	var kind := 0
	var seed_ := 0.0
	var walking := false
	var run := 0.0
	var leaving := false

var world: BusWorld
var traffic: Traffic
var queue: Array[Queuer] = []
var extra: Array = []          ## Drivers of other players' buses: [Transform3D, kind, seed, pose].
var _nodes: Array[MultiMeshInstance3D] = []
var _bufs: Array[PackedFloat32Array] = []
var _pick := PackedFloat32Array()   # x y z yaw seed near? of the walkers in range
var _clock := 0.0
var _wait := 0.0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for k in People.KINDS:
		for near: bool in [true, false]:
			var n := People.holder(k, near, self)
			n.custom_aabb = AABB(Vector3(-9000, -100, -9000), Vector3(18000, 400, 18000))
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_nodes.append(n)
			_bufs.append(PackedFloat32Array())

func _choose(eye: Vector3) -> void:
	var found: Array = []
	for ch: BusWorld.Chunk in world.chunks.values():
		var p := ch.people
		var o := ch.root.position if ch.root else Vector3.ZERO
		if ch.root == null or p.is_empty() or absf(o.x + world.size * 0.5 - eye.x) > world.size * 0.5 + FAR or absf(o.z + world.size * 0.5 - eye.z) > world.size * 0.5 + FAR:
			continue
		for i in range(0, p.size(), 5):
			var at := o + Vector3(p[i], p[i + 1], p[i + 2])
			var d := at.distance_to(eye)
			if d < FAR + 8.0 and p[i + 4] < world.density:
				found.append([d, at, p[i + 3], p[i + 4]])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_pick = PackedFloat32Array()
	for i in mini(found.size(), MAX_FAR):
		var q: Array = found[i]
		_pick.append_array([q[1].x, q[1].y, q[1].z, q[2], q[3]])

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or world == null:
		return
	var eye := cam.global_position
	_clock += delta
	_wait -= delta
	if _wait <= 0.0:
		_wait = 0.4
		_choose(eye)
	for b in _bufs:
		b.clear()
	var close := 0
	for i in range(0, _pick.size(), 5):
		var s := _pick[i + 4]
		var kind := int(s * 8.0) % 8
		var r := fmod(s * 53.0, 1.0)
		var x := Transform3D(Basis(Vector3.UP, _pick[i + 3]), Vector3(_pick[i], _pick[i + 1], _pick[i + 2]))
		var a := 0.0
		var b := 0.0
		var t := 0.0
		if r < 0.36:     # Stands about, some with a phone.
			x = x * Transform3D(Basis(Vector3.UP, r * 60.0), Vector3(0, 0, (r - 0.18) * 30.0))
			a = People.STAND[int(r * 1000.0) % 3]
			b = a + 1.0
			t = -0.01 - r
		else:            # Walks up and down the pavement at a steady pace.
			var run := _clock * (1.05 + 0.35 * r) + s * 900.0
			var w := fmod(run, LOOP)
			var half := LOOP * 0.5
			var back := w > half
			w = fmod(w, half)
			var z := minf(w, 14.0) - 7.0
			var turn := maxf(0.0, w - 14.0) * 2.0
			var m := Transform3D(Basis(Vector3.UP, turn), Vector3(-0.5 * cos(turn), 0, -z - 0.5 * sin(turn)))
			x = x * (Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO) * m if back else m)
			var f := fmod(run / People.STRIDE, 1.0) * People.WALK
			a = floorf(f)
			b = fmod(a + 1.0, People.WALK)
			t = f - a
		var d := x.origin.distance_to(eye)
		if d > FAR:
			continue
		var near := d < NEAR and close < MAX_NEAR
		close += int(near)
		People.put(_bufs[kind * 2 + int(not near)], x, People.colour(kind, r), a, b, t, kind)
	for q in queue:
		_step(q, delta)
		var d := q.at.distance_to(eye)
		if d < FAR:
			var x := Transform3D(Basis(Vector3.UP, q.yaw), q.at)
			var slot := q.kind * 2 + int(d > NEAR + 10.0)
			if q.walking:
				var f := fmod(q.run / People.STRIDE, 1.0) * People.WALK
				People.put(_bufs[slot], x, People.colour(q.kind, q.seed_), floorf(f), fmod(floorf(f) + 1.0, People.WALK), f - floorf(f), q.kind)
			else:
				var p: float = People.STAND[int(q.seed_ * 100.0) % 3]
				People.put(_bufs[slot], x, People.colour(q.kind, q.seed_), p, p + 1.0, -0.01 - q.seed_, q.kind)
	for i in range(queue.size() - 1, -1, -1):
		if queue[i].leaving and not queue[i].walking:
			queue.remove_at(i)
	if is_instance_valid(traffic):
		for car in traffic.cars:
			if not car.active or car.crew.is_empty():
				continue
			var d := car.body.global_position.distance_to(eye)
			if d > 95.0:
				continue
			var x := car.body.get_global_transform_interpolated()
			for c: Array in car.crew:   # [seat, figure, pose, seed]
				People.put(_bufs[c[1] * 2 + int(d > 17.0)], x * Transform3D(Basis.IDENTITY, c[0]), People.colour(c[1], c[3]), c[2], c[2], 0.0, c[1])
	for e: Array in extra:
		if e[0].origin.distance_to(eye) < 95.0:
			People.put(_bufs[e[1] * 2 + int(e[0].origin.distance_to(eye) > 17.0)], e[0], People.colour(e[1], e[2]), e[3], e[3], 0.0, e[1])
	for i in _nodes.size():
		People.fill(_nodes[i], _bufs[i])

func _step(q: Queuer, delta: float) -> void:
	var way := q.goal - q.at
	way.y = 0.0
	q.walking = way.length() > 0.08
	if q.walking:
		var go := minf(way.length(), 1.35 * delta)
		q.at += way.normalized() * go
		q.at.y = move_toward(q.at.y, q.goal.y, delta)
		q.run += go
		q.yaw = lerp_angle(q.yaw, atan2(-way.x, -way.z), 1.0 - exp(-9.0 * delta))

## People waiting in line at a stop. `line` maps the place in the line to a spot in the world.
func wait_at(count: int, line: Callable) -> void:
	queue.clear()
	for i in count:
		var q := Queuer.new()
		q.seed_ = fmod(i * 0.618 + 0.13, 1.0)
		q.kind = (i * 5 + 2) % 8
		var x: Transform3D = line.call(i)
		q.at = x.origin
		q.goal = x.origin
		q.yaw = x.basis.get_euler().y
		queue.append(q)

## The first in line walks to the door, the others move up.
func board(door: Vector3, line: Callable) -> void:
	var k := 0
	var gone := false
	for q in queue:
		if q.leaving:
			continue
		if not gone:
			q.leaving = true
			q.goal = door
			gone = true
		else:
			q.goal = (line.call(k) as Transform3D).origin
			k += 1

## Somebody gets off at the door and walks away.
func alight(door: Vector3, away: Vector3, seed_: float) -> void:
	var q := Queuer.new()
	q.seed_ = seed_
	q.kind = int(seed_ * 800.0) % 8
	q.at = door
	q.goal = away
	q.leaving = true
	queue.append(q)
