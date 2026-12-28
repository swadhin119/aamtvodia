class_name Traffic
extends Node3D
## A fixed pool of vehicles that lives only around the bus. Each follows a lane line that is
## extended edge by edge; one vehicle at a time may cross a junction.

const LANE := 3.5            # As in tools/build_world.py
const NEAR := 110.0
const FAR := 300.0
const KINDS := ["car_sedan", "bike", "auto", "car_hatch", "truck", "bike", "car_suv", "traffic_bus", "auto", "car_hatch", "bike", "tractor", "car_sedan", "car_suv", "auto", "truck"]
## length, width, height, pace (share of the road's usual speed), pull (m/s²), wheel z, wheel radius, distance of the nose from the origin
const SPEC := {
	"car_sedan": [4.5, 1.76, 1.48, 1.08, 2.4, [-1.33, 1.27], [0.315, 0.315], 2.2],
	"car_hatch": [3.8, 1.69, 1.53, 1.0, 2.2, [-1.20, 1.19], [0.30, 0.30], 1.9],
	"car_suv": [4.4, 1.81, 1.76, 1.1, 2.3, [-1.36, 1.34], [0.36, 0.36], 2.2],
	"auto": [2.85, 1.35, 1.8, 0.68, 1.5, [-1.08, 0.95], [0.235, 0.235], 1.5],
	"bike": [2.0, 0.75, 1.7, 1.04, 2.8, [-0.66, 0.64], [0.30, 0.30], 1.0],
	"truck": [7.6, 2.45, 3.3, 0.72, 0.9, [-2.72, 1.55, 2.70], [0.5, 0.5, 0.5], 3.8],
	"tractor": [3.4, 1.85, 2.1, 0.45, 0.8, [-1.25, 0.88], [0.36, 0.68], 1.75],
	"traffic_bus": [12.0, 2.55, 3.5, 0.82, 1.0, [-3.4, 2.95, 4.2], [0.5, 0.5, 0.5], 6.1],
}
## Real fleet colours: mostly white, silver, grey and maroon.
const PAINTS := ["d9dad8", "a9adb0", "5c6063", "d4d5d2", "5a1613", "1f2c44", "2a2c2e", "b8b2a2", "3d4a45", "7a2016"]
const FLEET := {"truck": ["8a4a17", "24456b", "7a1f16", "8d6b1d"], "traffic_bus": ["c9c6bc", "3c5a78", "8a8f92", "6d2a22"], "tractor": ["8e1d14", "1d4f86", "2c5a2a"]}
const LOOPS := {"car_sedan": ["car_petrol", 0.8], "car_hatch": ["car_petrol", 0.9], "car_suv": ["car_petrol", 0.72], "auto": ["auto", 0.8], "bike": ["bike", 0.75], "truck": ["truck", 0.8], "tractor": ["tractor", 0.8], "traffic_bus": ["truck", 0.95]}

const GLASS_NEAR := 45.0  # Closer than this one can look into a car.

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
	var mats: Array[ShaderMaterial] = []
	var run := 0.0            # Metres driven, turns the wheels
	var pull := 2.0
	var width := 1.8
	var shift := 0.0          # Metres right of the lane line, for overtaking
	var aim := 0.0
	var home := 0.0           # Usual place in the lane: two-wheelers keep left
	var turn := 0             # Next junction: -1 left, 1 right
	var signal_to := 0
	var brake := 0.0
	var wait := 0.0           # Time spent behind something slower
	var passing: Car = null
	var panes := -1      # Index in mats of the body paint, for vehicles with see-through glass.
	var open := false
	var over := 0.0
	var clock := 0.0
	var lean := 0.0
	var crew: Array = []      # [seat, figure, pose, seed], drawn by Crowd

var world: BusWorld
var bus: BusController
var others: Array = []     ## Buses of other players; vehicles here keep clear of them too.
var cars: Array[Car] = []
var _busy := {}
var _voices := []   # [player, car, level]
var _honks: Array[AudioStreamPlayer3D] = []
var _honk_wait := 4.0
var _rng := RandomNumberGenerator.new()
var _look := RandomNumberGenerator.new()  # Dirt and paint; kept apart so that models do not change the traffic.

func setup(p_world: BusWorld, p_bus: BusController, count: int) -> void:
	world = p_world
	bus = p_bus
	_rng.seed = 21
	for i in count:
		var car := Car.new()
		car.kind = KINDS[i % KINDS.size()]
		car.length = SPEC[car.kind][0]
		car.width = SPEC[car.kind][1]
		car.pull = SPEC[car.kind][4]
		car.home = -0.85 if car.kind == "bike" else -0.35 if car.kind == "auto" else 0.0
		car.clock = _rng.randf()
		car.body = _make_car(car, i)
		add_child(car.body)
		cars.append(car)
		_park(car)
	for i in 4:
		_voices.append([Sounds.spot(self, "car_petrol", Vector3.ZERO, "World", 5.0, 75.0), null, 0.0, 0.7])
	for i in 2:
		_honks.append(Sounds.spot(self, "horn_car", Vector3.ZERO, "World", 12.0, 160.0))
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
		if car.kind == "tractor" and e["zone"] != "":
			continue
		car.lane = _rng.randi_range(0, e["n"] - 1) if car.kind.begins_with("car") else e["n"] - 1
		var s: float = h["s"]
		if s < world.trim(car.edge, false) + 8.0 or s > e["len"] - world.trim(car.edge, true) - 14.0:
			continue
		car.path = world.lane_points(car.edge, car.dir, car.lane, s)
		if car.path.size() < 2:
			continue
		var clash := false
		for o in cars:
			clash = clash or (o.active and o.pos.distance_to(car.path[0]) < 11.0 + (o.length + car.length) * 0.5)
		if clash:
			continue
		car.seg = 0
		car.t = 0.0
		car.joints = []
		car.speed = 6.0
		car.stuck = 0.0
		car.cruise = _rng.randf_range(8.0, 12.0) * {"highway": 1.45, "rural": 1.15}.get(e["kind"], 1.0) * SPEC[car.kind][3]
		car.shift = car.home
		car.aim = car.home
		car.passing = null
		car.turn = 0
		car.signal_to = 0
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
	var bend := (car.path[from] - car.path[from - 1]).normalized().cross((next[1] - next[0]).normalized())
	car.joints.append([from, car.path.size() - next.size(), node, opts.size() > 1, 0 if absf(bend) < 0.35 else signi(int(signf(bend)))])

func _physics_process(delta: float) -> void:
	var here := Vector2(bus.global_position.x, bus.global_position.z)
	var bus_f := Vector2(-bus.global_basis.z.x, -bus.global_basis.z.z)
	if Engine.get_physics_frames() % 20 == 0:
		_populate(NEAR)
	for car in cars:
		if not car.active:
			continue
		var away := car.pos.distance_to(here)
		if away > FAR or (car.stuck > 14.0 and away > 45.0) or car.stuck > (13.0 if away < 25.0 and absf(bus.current_speed_kmh) < 1.0 else 30.0):   # The last one: a knot around the bus that nobody can untie.
			_park(car)
			continue
		if car.path.size() - car.seg < 12:
			_extend(car)
		var gap := 999.0
		var lead: Car = null
		var lead_v := 0.0
		for o in cars:
			if o != car and o.active:
				var d := _ahead(car, o.pos, (o.length + car.length) * 0.5, (o.width + car.width) * 0.5 + 0.35, o.fwd)
				if d < gap:
					gap = d
					lead = o
					lead_v = maxf(0.0, o.speed * o.fwd.dot(car.fwd))
		for o in others:
			if is_instance_valid(o) and o.visible:
				var c := Vector2(o.global_position.x, o.global_position.z)
				if c.distance_squared_to(car.pos) < 3600.0:
					for k: float in [-4.5, 0.0, 4.5]:
						var d := _ahead(car, c + o.course * k, car.length * 0.5 + 2.2, 1.35 + car.width * 0.5 + 0.35, Vector2.ZERO)
						if d < gap:
							gap = d
							lead = null
							lead_v = maxf(0.0, o.speed * o.course.dot(car.fwd))
		for k: float in [-4.5, 0.0, 4.5]:
			var d := _ahead(car, here + bus_f * k, car.length * 0.5 + 2.2, 1.35 + car.width * 0.5 + 0.35, Vector2.ZERO)
			if d < gap:
				gap = d
				lead = null
				lead_v = maxf(0.0, bus.current_speed_kmh / 3.6 * bus_f.dot(car.fwd))
		var ahead := (car.pos - here).dot(bus_f) > 7.0 and absf((car.pos - here).cross(bus_f)) < 1.8 and car.fwd.dot(bus_f) > 0.4
		if away < 30.0 and not ahead:   # Whoever is in the lane before the bus already drives on.
			# Give way where the vehicle's own line is about to meet the bus, bends included.
			for i in range(car.seg + 1, mini(car.seg + 6, car.path.size())):
				var q := car.path[i]
				var side := absf((q - here).cross(bus_f))
				var along := (q - here).dot(bus_f)
				if side < 2.6 and along > -7.0 and along < 9.0 + bus.current_speed_kmh / 3.6:
					var d := maxf(0.0, car.pos.distance_to(q) - car.length * 0.5 - 2.0)
					if d <= 0.0 and car.holding >= 0 and car.turn == 0 and along > 8.0:
						break   # Already across the bus's way at a junction: clear it rather than stop there.
					if d < gap:
						gap = d
						lead_v = 0.0
					break
		var want := car.cruise
		_overtake(car, lead, gap, lead_v, delta)
		if not car.joints.is_empty():
			var j: Array = car.joints[0]
			var left: float = (j[0] - car.seg - car.t) * 5.0
			if left < 38.0:
				car.turn = j[4]
			if car.seg >= j[1]:
				_release(car)
				car.joints.pop_front()
				car.turn = 0
			elif left < 26.0:
				if left > 1.0 and car.stuck > 4.0:
					_release(car)
				if left > -2.0:
					want = minf(want, 5.5 + maxf(0.0, left) * 0.25)
				if j[3] and car.holding != j[2]:
					var n: Array = world.nodes[j[2]]
					var taken: Car = _busy.get(j[2])
					var to_node := Vector2(n[0], n[1]) - here
					var bus_in: bool = to_node.length() < n[2] + 5.0
					# A bus that will be there within three seconds goes first; slow vehicles need that long to cross.
					if not bus_in and bus.current_speed_kmh > 8.0 and to_node.normalized().dot(bus_f) > 0.85:
						bus_in = to_node.length() < n[2] + 5.0 + bus.current_speed_kmh / 3.6 * 3.0
					if taken == null and not bus_in and left < 14.0 and gap > left + 3.0:
						_busy[j[2]] = car
						car.holding = j[2]
					elif left < 14.0:
						want = minf(want, maxf(0.0, left - 2.5) * 0.5)
		# Intelligent-driver model: smooth following distance that grows with speed and closing rate.
		var v := car.speed
		var room := 2.2 + v * 1.1 + maxf(0.0, v * (v - lead_v) / (2.0 * sqrt(car.pull * 3.0)))
		var acc := car.pull * (1.0 - pow(v / maxf(want, 0.1), 4.0)) if v < want else -minf(6.5, (v - want) * 2.2)
		if gap < 60.0:
			acc = minf(acc, car.pull * (1.0 - pow(room / maxf(gap, 0.3), 2.0)))
		if gap < 1.2:
			acc = -9.0
		car.speed = maxf(0.0, v + clampf(acc, -9.0, car.pull) * delta)
		car.brake = move_toward(car.brake, 1.0 if acc < -0.9 or car.speed < 0.2 else 0.0, delta * 9.0)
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
		var side_step := clampf(car.speed * 0.16, 0.0, 1.7) * delta
		car.shift = move_toward(car.shift, car.aim, side_step)
		car.run = fmod(car.run + car.speed * delta, 1000.0)
		_place(car)
		_show(car, away, delta)
	_sound(delta)

## Pulls out past something slower when the road ahead is straight and empty, then tucks back in.
func _overtake(car: Car, lead: Car, gap: float, lead_v: float, delta: float) -> void:
	var e: Dictionary = world.edges[car.edge]
	if car.passing or car.over > 0.0:
		car.over += delta
		var done := car.passing == null or not car.passing.active or (car.passing.pos - car.pos).dot(car.fwd) < -(car.passing.length + car.length) * 0.5 - 3.0
		if done or car.over > 11.0 or not _clear(car, 28.0, true):
			car.aim = car.home
			car.passing = null
			car.signal_to = -1 if car.shift - car.home > 0.6 else 0
			car.over = 0.0 if car.signal_to == 0 else 0.01
			if not done:
				car.wait = -6.0
		return
	car.wait = car.wait + delta if lead and gap < 20.0 and lead_v < car.cruise * 0.8 else minf(car.wait, 0.0) + delta * float(car.wait < 0.0)
	if car.wait < 1.6 or car.speed < 3.0 or car.length > 9.0 or car.kind == "tractor" or lead == null:
		return
	if e["n"] == 2 and car.lane == 0:   # Already in the fast lane.
		return
	if (e["zone"] != "" and e["n"] == 1) or lead.passing or not _clear(car, 60.0 if e["n"] == 2 else 150.0, false):
		return
	car.passing = lead
	car.over = 0.0
	car.wait = 0.0
	car.aim = LANE
	car.signal_to = 1
	if _rng.randf() < 0.5:
		_honk(car)

## Is the lane to the right free, the road straight and the next junction far enough away?
func _clear(car: Car, need: float, moving: bool) -> bool:
	if not car.joints.is_empty() and (car.joints[0][0] - car.seg) * 5.0 < need * 0.55:
		return false
	var steps := int(minf(need, 80.0) / 5.0)
	if car.seg + steps + 1 >= car.path.size():
		return false
	var d1 := (car.path[car.seg + steps + 1] - car.path[car.seg + steps]).normalized()
	if d1.dot(car.fwd) < (0.90 if moving else 0.985):
		return false
	var right := car.fwd.orthogonal() * -1.0
	var others: Array = [[Vector2(bus.global_position.x, bus.global_position.z), 13.0]]
	for o in cars:
		if o.active and o != car and o != car.passing:
			others.append([o.pos, o.length])
	for o: Array in others:
		var d: Vector2 = o[0] - car.pos
		var x: float = d.dot(car.fwd)
		var y: float = d.dot(right) + car.shift - LANE
		if absf(y) < 1.7 and x > (4.0 if moving else -16.0) and x < need + o[1]:
			return false
	return true

## Lamps, wheels and lean. Far vehicles are updated less often.
func _show(car: Car, away: float, delta: float) -> void:
	if away > 120.0 and (Engine.get_physics_frames() + int(car.clock * 8.0)) % 4 != 0:
		return
	if car.panes >= 0 and car.open != (away < GLASS_NEAR):
		car.open = not car.open
		var skin := car.mats[car.panes]
		skin.set_shader_parameter("open", float(car.open))
		skin.next_pass = Mats.get_mat("veh_glass") if car.open else null
	var side := car.turn if car.turn != 0 else car.signal_to
	var on := side != 0 and fmod(Time.get_ticks_msec() * 0.001 + car.clock, 0.74) < 0.40
	var blink := Vector2(float(on and side < 0), float(on and side > 0))
	for m in car.mats:
		m.set_shader_parameter("dist", car.run)
		m.set_shader_parameter("brake", car.brake)
		m.set_shader_parameter("blink", blink)

func _honk(car: Car) -> void:
	for p in _honks:
		if not p.playing:
			p.stream = Sounds.get_wav({"auto": "horn_auto", "bike": "horn_bike", "truck": "horn_truck", "traffic_bus": "horn_truck", "tractor": "horn_truck"}.get(car.kind, "horn_car"))
			p.global_position = car.body.global_position + Vector3.UP
			p.pitch_scale = 0.94 + car.clock * 0.12
			p.volume_db = -5.0
			p.play()
			return

## The few nearest engines are audible; pitch follows speed and the change in distance (Doppler).
func _sound(delta: float) -> void:
	var ear := get_viewport().get_camera_3d()
	if ear == null:
		return
	if Engine.get_physics_frames() % 15 == 0:
		var near: Array = cars.filter(func(c: Car) -> bool: return c.active and c.body.global_position.distance_to(ear.global_position) < 70.0)
		near.sort_custom(func(a: Car, b: Car) -> bool: return a.body.global_position.distance_squared_to(ear.global_position) < b.body.global_position.distance_squared_to(ear.global_position))
		near.resize(mini(near.size(), _voices.size()))
		for v: Array in _voices:
			if v[1] in near:
				near.erase(v[1])
			elif v[2] < 0.05:
				v[1] = null
		for v: Array in _voices:
			if v[1] == null and not near.is_empty():
				v[1] = near.pop_front()
				v[0].stop()
				v[0].stream = Sounds.get_wav(LOOPS[v[1].kind][0])
				v[0].set_meta("d", v[1].body.global_position.distance_to(ear.global_position))
	for v: Array in _voices:
		var car: Car = v[1]
		var there := car != null and car.active and car.body.global_position.distance_to(ear.global_position) < 75.0
		v[2] = move_toward(v[2], 1.0 if there else 0.0, delta * 2.0)
		if car == null:
			Sounds.level(v[0], 0.0)
			continue
		if there:
			v[0].global_position = car.body.global_position + Vector3.UP * 0.7
		var d: float = v[0].global_position.distance_to(ear.global_position)
		var closing := clampf((v[0].get_meta("d", d) - d) / delta, -40.0, 40.0)
		v[0].set_meta("d", d)
		# A gearbox makes revs climb and fall again instead of rising for ever.
		var g := car.speed / 4.6
		var rev := 0.72 + (0.55 * fmod(g, 1.0) + 0.12 * minf(floorf(g), 3.0) if car.speed > 0.4 else 0.0)
		v[3] = lerpf(v[3], rev, 1.0 - exp(-6.0 * delta))
		Sounds.level(v[0], v[2] * (0.30 + 0.30 * clampf(car.speed / 12.0, 0.0, 1.0)) * (1.7 if car.kind in ["truck", "tractor", "traffic_bus", "bike"] else 1.0), LOOPS[car.kind][1] * v[3] * 343.0 / (343.0 - closing))
	_honk_wait -= delta
	if _honk_wait <= 0.0:
		_honk_wait = _rng.randf_range(3.0, 11.0)
		for car in cars:
			if car.active and (car.stuck > 2.0 or car.wait > 2.5) and car.pos.distance_to(Vector2(ear.global_position.x, ear.global_position.z)) < 80.0:
				_honk(car)
				return

func _ahead(car: Car, p: Vector2, reach: float, wide: float, f: Vector2) -> float:
	var d := p - car.pos
	var x: float = d.dot(car.fwd)
	if x < 0.5 or x > 40.0 or (f != Vector2.ZERO and f.dot(car.fwd) < -0.4):
		return 999.0
	return maxf(0.0, x - reach) if absf(d.cross(car.fwd)) < wide else 999.0

func _place(car: Car) -> void:
	var a := car.path[car.seg]
	var b := car.path[mini(car.seg + 1, car.path.size() - 1)]
	var c := car.path[mini(car.seg + 2, car.path.size() - 1)]
	var was := car.fwd
	var d := (b - a).normalized()
	if c.distance_to(b) > 0.1:
		d = d.lerp((c - b).normalized(), car.t).normalized()
	if d.length() > 0.5:
		car.fwd = d
	car.pos = a.lerp(b, car.t) - car.fwd.orthogonal() * car.shift
	# Bikes lean into the bend, tall vehicles roll out of it.
	var rate := was.angle_to(car.fwd) / get_physics_process_delta_time() * car.speed
	car.lean = lerpf(car.lean, clampf(rate, -5.0, 5.0) * (0.085 if car.kind == "bike" else -0.008), 0.08)
	var yaw := car.fwd.rotated(clampf((car.aim - car.shift) * 0.04, -0.07, 0.07) if car.speed > 2.0 else 0.0)
	var y := BusWorld.road_height(car.pos.x, car.pos.y)
	var slope := BusWorld.road_height(car.pos.x + d.x * 2.0, car.pos.y + d.y * 2.0) - y
	car.body.global_transform = Transform3D(Basis.looking_at(Vector3(yaw.x, slope * 0.5, yaw.y)) * Basis(Vector3.BACK, -car.lean), Vector3(car.pos.x, y, car.pos.y))

## Moves vehicles away from a spot where the bus is about to appear.
func clear_near(p: Vector3) -> void:
	for car in cars:
		if car.active and car.pos.distance_to(Vector2(p.x, p.z)) < 28.0:
			_park(car)

## Who sits in the vehicle. The point is the floor below the hips.
func _crew(car: Car, i: int) -> void:
	var who := i * 0.618
	match car.kind:
		"bike":
			car.crew = [[Vector3(0, 0, 0.16), [2, 1, 0, 2][i % 4], People.RIDE_BIKE, fmod(who, 1.0)]]
			if i % 3 == 1:
				car.crew.append([Vector3(0, 0, 0.52), [7, 6, 1][i % 3], People.PILLION, fmod(who + 0.4, 1.0)])
		"auto":
			car.crew = [[Vector3(0, 0, 0.02), 0, People.DRIVE_AUTO, 0.2], [Vector3(0.29, 0.33, 0.86), [5, 1, 6][i % 3], People.SIT[0], fmod(who, 1.0)]]
			if i % 2 == 0:
				car.crew.append([Vector3(-0.27, 0.33, 0.86), [7, 3][i % 2], People.SIT[1], fmod(who + 0.3, 1.0)])
		"tractor":
			car.crew = [[Vector3(0, 0, 0.60), 3, People.DRIVE_TRACTOR, 0.4]]
		"car_sedan", "car_hatch", "car_suv":
			var z: float = {"car_sedan": 0.16, "car_hatch": 0.10, "car_suv": 0.10}[car.kind]
			var y: float = {"car_sedan": 0.24, "car_hatch": 0.29, "car_suv": 0.42}[car.kind]
			car.crew = [[Vector3(0.37, y, z), [1, 4, 0, 7, 2][i % 5], People.DRIVE_CAR, fmod(who, 1.0)]]
			if i % 2 == 0:
				car.crew.append([Vector3(-0.37, y - 0.20, z + 0.02), [5, 6, 3][i % 3], People.SIT[0], fmod(who + 0.3, 1.0)])

func _make_car(car: Car, i: int) -> AnimatableBody3D:
	var s: Array = SPEC[car.kind]
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(s[1], maxf(1.2, s[2] - 0.45), s[0])
	col.shape = shape
	col.position.y = 0.45 + shape.size.y * 0.5
	body.add_child(col)
	_crew(car, i)
	var paint := Color(FLEET[car.kind][i % FLEET[car.kind].size()] if car.kind in FLEET else PAINTS[(i * 7) % PAINTS.size()])
	var z: Array = s[5]
	var r: Array = s[6]
	for model in Mats.meshes(car.kind):
		var mi := MeshInstance3D.new()
		mi.mesh = model
		body.add_child(mi)
		if model.resource_name.begins_with("inside"):
			mi.visibility_range_end = GLASS_NEAR + 6.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for k in model.get_surface_count():
			var n := model.surface_get_material(k).resource_name
			if n == "clear_glass":
				continue
			if n == "veh":
				car.panes = car.mats.size()
			var m: ShaderMaterial = Mats.shader(Mats.VEH_PARTS) if n == "flat" else Mats.get_mat(n).duplicate()
			m.set_shader_parameter("paint", paint)
			m.set_shader_parameter("grime", _look.randf_range(0.15, 0.5) + (0.3 if car.kind in ["truck", "tractor"] else 0.0))
			m.set_shader_parameter("flake", _look.randf_range(0.0, 0.7))
			m.set_shader_parameter("wheel_z", Vector4(z[0], z[1], z[-1], 0.0))
			m.set_shader_parameter("wheel_r", Vector4(r[0], r[1], r[-1], 1.0))
			mi.set_surface_override_material(k, m)
			car.mats.append(m)
	var beam := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(2.6 if car.kind == "bike" else 5.0, 13)
	q.material = Mats.get_mat("beam")
	beam.mesh = q
	beam.rotation.y = PI
	beam.position = Vector3(0, 0.12, -s[7] - 6.6)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 180.0
	body.add_child(beam)
	return body
