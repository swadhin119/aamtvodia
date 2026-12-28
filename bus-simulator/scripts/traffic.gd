class_name Traffic
extends Node3D
## A fixed pool of vehicles that lives only around the bus. Each follows a lane line that is
## extended edge by edge; one vehicle at a time may cross a junction.

const NEAR := 110.0
const FAR := 300.0
const KINDS := ["car_sedan", "car_hatch", "auto", "car_hatch", "car_sedan", "truck", "auto"]
const LENGTH := {"car_sedan": 4.4, "car_hatch": 3.8, "auto": 2.8, "truck": 7.4}
const WIDTH := {"car_sedan": 1.75, "car_hatch": 1.66, "auto": 1.35, "truck": 2.4}
const PAINTS := ["c9ccd0", "e8e9ea", "8c1712", "1c3a6e", "22262b", "7d8288", "b6a37c", "2f5d50"]

class Car:
	var body: AnimatableBody3D
	var kind: String
	var path := PackedVector2Array()
	var seg := 0
	var t := 0.0
	var edge := 0
	var dir := 1
	var lane := 0
	var joints: Array = []     # [point index where a junction starts, index where it ends, node]
	var holding := -1
	var speed := 0.0
	var cruise := 10.0
	var stuck := 0.0
	var length := 4.0
	var active := false
	var pos := Vector2.ZERO
	var fwd := Vector2.UP

var world: BusWorld
var bus: BusController
var cars: Array[Car] = []
var _busy := {}
var _rng := RandomNumberGenerator.new()

func setup(p_world: BusWorld, p_bus: BusController, count: int) -> void:
	world = p_world
	bus = p_bus
	_rng.seed = 21
	for i in count:
		var car := Car.new()
		car.kind = KINDS[i % KINDS.size()]
		car.length = LENGTH[car.kind]
		car.body = _make_car(car.kind, i)
		add_child(car.body)
		cars.append(car)
		_park(car)
	for i in 6:
		_populate(20.0)

func _park(car: Car) -> void:
	_release(car)
	car.active = false
	car.body.visible = false
	car.body.position = Vector3(0, -500, 0)

func _release(car: Car) -> void:
	if car.holding >= 0 and _busy.get(car.holding) == car:
		_busy.erase(car.holding)
	car.holding = -1

func _populate(near: float) -> void:
	var here := Vector2(bus.global_position.x, bus.global_position.z)
	for car in cars:
		if car.active:
			continue
		var a := _rng.randf() * TAU
		var h := world.nearest(here + Vector2(cos(a), sin(a)) * _rng.randf_range(near + 15.0, FAR - 40.0), 2)
		if h.is_empty():
			continue
		var p: Vector2 = h["point"]
		if p.distance_to(here) < near:
			continue
		var e: Dictionary = world.edges[h["edge"]]
		car.edge = h["edge"]
		car.dir = 1 if _rng.randf() < 0.5 else -1
		car.lane = _rng.randi_range(0, e["n"] - 1)
		var s: float = h["s"]
		if s < world.trim(car.edge, false) + 8.0 or s > e["len"] - world.trim(car.edge, true) - 14.0:
			continue
		car.path = world.lane_points(car.edge, car.dir, car.lane, s)
		if car.path.size() < 2:
			continue
		var clash := false
		for o in cars:
			clash = clash or (o.active and o.pos.distance_to(car.path[0]) < 14.0)
		if clash:
			continue
		car.seg = 0
		car.t = 0.0
		car.joints = []
		car.speed = 6.0
		car.stuck = 0.0
		car.cruise = _rng.randf_range(8.0, 12.0) * {"highway": 1.45, "rural": 1.15}.get(e["kind"], 1.0) * (0.75 if car.kind in ["auto", "truck"] else 1.0)
		car.active = true
		car.body.visible = true
		_place(car)
		car.body.reset_physics_interpolation()

func _extend(car: Car) -> void:
	var opts := world.exits(car.edge, car.dir)
	var pick: Array = opts[_rng.randi() % opts.size()]
	var from := car.path.size() - 1
	var node := world.node_of(car.edge, car.dir)
	car.edge = pick[0]
	car.dir = pick[1]
	car.lane = mini(car.lane, world.edges[car.edge]["n"] - 1)
	var next := world.lane_points(car.edge, car.dir, car.lane)
	BusWorld.join(car.path, next)
	car.joints.append([from, car.path.size() - next.size(), node, opts.size() > 1])

func _physics_process(delta: float) -> void:
	var here := Vector2(bus.global_position.x, bus.global_position.z)
	var bus_f := Vector2(-bus.global_basis.z.x, -bus.global_basis.z.z)
	if Engine.get_physics_frames() % 20 == 0:
		_populate(NEAR)
	for car in cars:
		if not car.active:
			continue
		var away := car.pos.distance_to(here)
		if away > FAR or (car.stuck > 14.0 and away > 45.0):
			_park(car)
			continue
		if car.path.size() - car.seg < 12:
			_extend(car)
		var gap := 999.0
		for o in cars:
			if o != car and o.active:
				gap = minf(gap, _ahead(car, o.pos, (o.length + car.length) * 0.5, 1.7 + (0.6 if o.kind == "truck" else 0.0), o.fwd))
		for k: float in [-4.5, 0.0, 4.5]:
			gap = minf(gap, _ahead(car, here + bus_f * k, car.length * 0.5 + 2.2, 2.3, Vector2.ZERO))
		if away < 30.0:
			# Give way where the vehicle's own line is about to meet the bus, bends included.
			for i in range(car.seg + 1, mini(car.seg + 6, car.path.size())):
				var q := car.path[i]
				var side := absf((q - here).cross(bus_f))
				var along := (q - here).dot(bus_f)
				if side < 2.6 and along > -7.0 and along < 9.0 + bus.current_speed_kmh / 3.6:
					gap = minf(gap, maxf(0.0, car.pos.distance_to(q) - car.length * 0.5 - 2.0))
					break
		var want := car.cruise * clampf((gap - 2.0) / 13.0, 0.0, 1.0)
		if not car.joints.is_empty():
			var j: Array = car.joints[0]
			var left: float = (j[0] - car.seg - car.t) * 5.0
			if car.seg >= j[1]:
				_release(car)
				car.joints.pop_front()
			elif left < 26.0:
				if left > 1.0 and car.stuck > 4.0:
					_release(car)
				if left > -2.0:
					want = minf(want, 5.5 + maxf(0.0, left) * 0.25)
				if j[3] and car.holding != j[2]:
					var n: Array = world.nodes[j[2]]
					var taken: Car = _busy.get(j[2])
					var bus_in: bool = Vector2(n[0], n[1]).distance_to(here) < n[2] + 5.0
					if taken == null and not bus_in and left < 14.0 and gap > left + 3.0:
						_busy[j[2]] = car
						car.holding = j[2]
					elif left < 14.0:
						want = minf(want, maxf(0.0, left - 2.5) * 0.5)
		car.speed = move_toward(car.speed, want, (10.0 if want < car.speed else 2.6) * delta)
		car.stuck = car.stuck + delta if car.speed < 0.3 else 0.0
		var go := car.speed * delta
		while go > 0.0 and car.seg < car.path.size() - 1:
			var l := maxf(0.01, car.path[car.seg].distance_to(car.path[car.seg + 1]))
			if car.t * l + go < l:
				car.t += go / l
				break
			go -= (1.0 - car.t) * l
			car.t = 0.0
			car.seg += 1
		if car.seg > 60:
			car.path = car.path.slice(40)
			car.seg -= 40
			for j: Array in car.joints:
				j[0] -= 40
				j[1] -= 40
		_place(car)

func _ahead(car: Car, p: Vector2, reach: float, wide: float, f: Vector2) -> float:
	var d := p - car.pos
	var x := d.dot(car.fwd)
	if x < 0.5 or x > 40.0 or (f != Vector2.ZERO and f.dot(car.fwd) < -0.4):
		return 999.0
	return maxf(0.0, x - reach) if absf(d.cross(car.fwd)) < wide else 999.0

func _place(car: Car) -> void:
	var a := car.path[car.seg]
	var b := car.path[mini(car.seg + 1, car.path.size() - 1)]
	var c := car.path[mini(car.seg + 2, car.path.size() - 1)]
	car.pos = a.lerp(b, car.t)
	var d := (b - a).normalized()
	if c.distance_to(b) > 0.1:
		d = d.lerp((c - b).normalized(), car.t).normalized()
	if d.length() > 0.5:
		car.fwd = d
	var y := BusWorld.road_height(car.pos.x, car.pos.y)
	var slope := BusWorld.road_height(car.pos.x + d.x * 2.0, car.pos.y + d.y * 2.0) - y
	car.body.global_transform = Transform3D(Basis.looking_at(Vector3(car.fwd.x, slope * 0.5, car.fwd.y)), Vector3(car.pos.x, y, car.pos.y))

## Moves vehicles away from a spot where the bus is about to appear.
func clear_near(p: Vector3) -> void:
	for car in cars:
		if car.active and car.pos.distance_to(Vector2(p.x, p.z)) < 28.0:
			_park(car)

func _make_car(kind: String, i: int) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(WIDTH[kind], 1.8, LENGTH[kind])
	col.shape = shape
	col.position.y = 1.35
	body.add_child(col)
	var mi := MeshInstance3D.new()
	mi.mesh = Mats.mesh(kind)
	body.add_child(mi)
	for k in mi.mesh.get_surface_count():
		if mi.mesh.surface_get_material(k) == Mats.get_mat("car_paint"):
			mi.set_surface_override_material(k, _paint(i % PAINTS.size()))
	var beam := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(5, 13)
	q.material = Mats.get_mat("beam")
	beam.mesh = q
	beam.rotation.y = PI
	beam.position = Vector3(0, 0.12, -LENGTH[kind] * 0.5 - 6.8)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(beam)
	return body

func _paint(i: int) -> Material:
	var key := "car_paint_%d" % i
	if not Mats._lib.has(key):
		var m := Mats.std(Color(PAINTS[i]), 0.28, 0.35)
		m.clearcoat_enabled = true
		m.clearcoat_roughness = 0.06
		Mats._lib[key] = m
	return Mats._lib[key]
