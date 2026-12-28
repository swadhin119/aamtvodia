class_name BusController
extends CharacterBody3D
## Player bus of any of the models in Bodies. The nose points along -Z. Collisions move the root in the horizontal plane;
## height, pitch and roll come from the ground under each axle through a spring model.
## Forces are real: engine torque through the gearbox, drag, slope, air brakes and tyre grip.

signal crashed(impact: float)
signal refused(why: String)   ## The driver wants to go but the engine is off, the parking brake is on or the door is open.
signal sounded(what: String, strength: float)  ## One-off mechanical events, for BusAudio.

const MAX_STEER := deg_to_rad(50.0)
const GRAVITY := 9.81
const CRANK := 1.2             ## Seconds on the starter until the engine catches
const PARCEL := 40.0           ## kg

@export var max_speed_kmh: float = 80.0
@export var empty_mass: float = 12800.0
@export var braking: float = 6.2       ## Full-pedal deceleration on dry asphalt, m/s².
@export var reverse_speed_kmh: float = 18.0

var world: BusWorld
var kind := "coach"
var shape: Dictionary = Bodies.ALL["coach"]
var seats := 40
var wheelbase := 6.4
var axles: Array = [-3.4, 2.95, 4.2]
var tread := 1.0               ## What worn tyres leave of the grip
var bite := 1.0                ## What worn brakes leave of the braking
var oil_low := false
var parcels := 0
var hatch_open := false
var hatch := 0.0
var current_speed_kmh := 0.0
var steer_angle := 0.0
var gear := "N"
var rpm := 0.0                 # 0 at idle, 1 at the governor
var train := Powertrain.new()
var throttle := 0.0
var wheel := 0.0               # Steering wheel or tilt, -1 left .. 1 right; keys and buttons win over it
var brake_air := 0.0           # Pressure in the brake chambers, 0..1
var air := 1.0                 # Pressure in the tanks, 0..1
var grip := 0.75
var ground_kind := 0           # 0 asphalt, 1 paving, 2 loose
var slip := 0.0                # How far the tyres are past their grip, 0..1
var jolt := 0.0                # Vertical shake right now, for camera and sounds
var signal_side := 0           # -1 left, 1 right, 2 hazards
var signal_lit := false
var door := 0.0
var door_open := false
var wipers := false
var key := 1                   # Ignition lock: 0 off, 1 on, 2 start
var parking := false           # Spring brake
var riders := 0
var headlights := false
var inside := false
var nav: SubViewport
var _touch := {"accelerate": false, "brake": false, "steer_left": false, "steer_right": false}
var _body: Node3D
var _cockpit: Node3D
var _steering: Node3D
var _needles: Array[Node3D] = []
var _wheels: Array = []   # [pivot, spinner, x, z, steers]
var _paint: Array[ShaderMaterial] = []
var _spots: Array[Light3D] = []
var _cabin_light: OmniLight3D
var _dash_light: OmniLight3D
var _beam: MeshInstance3D
var _riders: Array[MultiMeshInstance3D] = []
var _driver: MultiMeshInstance3D
var _close := true
var _board: Label3D
var _probe: ReflectionProbe
var audio: BusAudio
var _hit_cooldown := 0.0
var _brake_glow := 0.0
var _spring := Vector3.ZERO      # heave, pitch, roll
var _spring_v := Vector3.ZERO
var _last_v := 0.0
var _smooth_y := 0.0
var _heave_ref := 0.0
var _hold := 0.0
var _signal_t := 0.0
var _turned := false
var _wiper_t := 0.0
var _leaf: Array[MeshInstance3D] = []
var _flap: Array[MeshInstance3D] = []
var _bay: Node3D               ## Inside of the luggage bay; nothing on a bus that carries it on the roof
var _wiper_arms: Array[Node3D] = []
var _was_braking := false
var _torque := 1050.0
var _crank_t := 0.0
var _lamp_test := 0.0
var _asked := 0.0
var _key: Node3D
var _lever: Node3D
var _tell: Array[StandardMaterial3D] = []

func setup(p_world: BusWorld, spec: Dictionary) -> void:
	world = p_world
	use_body(spec.get("body", "coach"))
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	max_speed_kmh = spec["max_speed_kmh"]
	_torque = spec.get("torque_nm", 1050.0)
	train.peak_torque = spec.get("torque_nm", 1050.0)
	empty_mass = spec.get("mass", shape["mass"])
	_build()
	paint(Color(spec["color"]), Color(spec["accent"]), spec.get("metallic", 0.6), spec.get("gloss", 0.75))
	set_wear(spec.get("wear", 0.6))
	audio = BusAudio.new()
	add_child(audio)
	audio.setup(self)

## Which model this is. Before _build().
func use_body(k: String) -> void:
	kind = k if Bodies.ALL.has(k) else "coach"
	shape = Bodies.of(kind)
	seats = shape["seats"]
	wheelbase = shape["wheelbase"]
	axles = shape["axles"]

## Engine running, ready to go.
func start_engine() -> void:
	key = 1
	parking = false
	train.running = true
	train.reset()
	audio.wake()
	audio.crank()

## As a bus is left for the night: no key, parking brake on.
func park_up() -> void:
	key = 0
	parking = true
	train.running = false
	train.reset()
	audio.wake()

## 1 is a bus in good order.
func set_pull(k: float) -> void:
	train.peak_torque = _torque * k

func ready_to_go() -> bool:
	return train.running and not parking

func turn_key(to: int) -> void:
	if to == key or (to == 2 and train.running):
		return
	if to == 0:
		if train.running:
			audio.cut()
		train.running = false
		sounded.emit("key_turn", 1.0)
	elif to == 2:
		_crank_t = 0.0
		audio.crank()
	elif key == 0:
		_lamp_test = 1.6
		sounded.emit("key_in", 1.0)
		sounded.emit("chime", 1.0)
	elif not train.running:   # Let go of the starter too early.
		audio.cut()
	key = to

func set_parking(on: bool) -> void:
	if on != parking:
		parking = on
		sounded.emit("air_purge" if on else "brake_release", 0.8)

func paint(color: Color, accent: Color, metallic: float, gloss := 0.75) -> void:
	for m in _paint:
		m.set_shader_parameter("paint", color)
		m.set_shader_parameter("accent", accent)
		m.set_shader_parameter("flake", metallic)
		m.set_shader_parameter("gloss", gloss)

## Dust and scratches, 0.6 on a bus in daily use
func set_wear(k: float) -> void:
	for m in _paint:
		m.set_shader_parameter("wear", k)

func set_touch_action(action: String, pressed: bool) -> void:
	if action == "horn":
		audio.horn(pressed)
	elif _touch.has(action):
		_touch[action] = pressed

func release_all() -> void:
	for k: String in _touch:
		_touch[k] = false
	wheel = 0.0
	audio.horn(false)

func place(xform: Transform3D) -> void:
	global_transform = xform
	velocity = Vector3.ZERO
	current_speed_kmh = 0.0
	steer_angle = 0.0
	throttle = 0.0
	brake_air = 0.0
	train.reset()
	_last_v = 0.0
	_spring = Vector3.ZERO
	_spring_v = Vector3.ZERO
	_smooth_y = world.surface(xform.origin.x, xform.origin.z)
	global_position.y = _smooth_y
	_suspend(0.016, 0.0, 0.0)
	reset_physics_interpolation()

func set_headlights(on: bool) -> void:
	headlights = on
	for s in _spots:
		s.visible = on
	_light_cabin()
	_beam.visible = on
	for m in _paint:
		m.set_shader_parameter("head", 1.0 if on else 0.0)
		m.set_shader_parameter("cabin", 1.0 if on else 0.0)

## The lamp overhead is on with the headlights. By day it only stands in for light bouncing around the cabin.
func _light_cabin() -> void:
	_cabin_light.visible = headlights or inside
	_cabin_light.light_energy = (0.7 if headlights else 0.25) * shape.get("lit", 1.0)
	_cabin_light.light_color = Color(1.0, 0.88, 0.7) if headlights else Color(0.95, 0.97, 1.0)

func set_inside(on: bool) -> void:
	inside = on
	_light_cabin()
	_cockpit.visible = on
	_driver.visible = not on
	_dash_light.visible = on
	if nav:
		nav.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

func set_probe(on: bool) -> void:
	_probe.visible = on
	# On a wet road the whole street in front must show in the puddles, not only what the paint reflects.
	var street := world.wet > 0.3
	_probe.size = Vector3(68, 44, 130) if street else Vector3(16, 14, 22)
	_probe.box_projection = street
	_probe.blend_distance = 14.0 if street else 1.0
	# Inside its box the probe also decides the ambient light; keep it equal to the world's.
	var env := get_world_3d().environment
	if env:
		_probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		_probe.ambient_color = env.ambient_light_color
		_probe.ambient_color_energy = env.ambient_light_energy * (1.7 if street else 0.6)

func set_signal(side: int) -> void:
	signal_side = 0 if signal_side == side else side
	_signal_t = 0.0
	_turned = false

func set_door(open: bool) -> void:
	if open != door_open:
		door_open = open
		sounded.emit("door_open" if open else "door_close", 1.0)

func mass() -> float:
	return empty_mass + riders * 68.0 + parcels * PARCEL

func set_riders(n: int) -> void:
	riders = n
	var bufs: Array[PackedFloat32Array] = []
	for k in People.KINDS:
		bufs.append(PackedFloat32Array())
	for i in clampi(n, 0, seats):
		var at := (i * 17) % seats
		var who := (i * 5 + 2) % People.KINDS
		var pose: int = People.STAND[0] if kind == "sleeper" else People.SIT[(i / 3) % 2]
		People.put(bufs[who], Bodies.seat(kind, at), People.colour(who, fmod(i * 0.618 + 0.07, 1.0)), pose, pose + 1.0, -0.01 - fmod(i * 0.37, 1.0), who)
	for k in People.KINDS:
		People.fill(_riders[k], bufs[k])

## Detailed figures only while the camera is close.
func _watch_riders() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var near := inside or cam.global_position.distance_to(global_position) < 9.0
	if near == _close:
		return
	_close = near
	for k in People.KINDS:
		_riders[k].multimesh.mesh = People.mesh(k, near)
	_driver.multimesh.mesh = People.mesh(0, near)

func set_board(text: String) -> void:
	_board.text = text.to_upper()

func _held(action: String, key_a: Key, key_b: Key) -> bool:
	return _touch[action] or Input.is_key_pressed(key_a) or Input.is_key_pressed(key_b)

func _physics_process(delta: float) -> void:
	var gas := _held("accelerate", KEY_W, KEY_UP)
	var brake := _held("brake", KEY_S, KEY_DOWN)
	var steer := float(_held("steer_right", KEY_D, KEY_RIGHT)) - float(_held("steer_left", KEY_A, KEY_LEFT))
	var smooth := steer == 0.0 and absf(wheel) > 0.004
	if smooth:
		steer = clampf(wheel, -1.0, 1.0)
	var v := current_speed_kmh / 3.6
	var m := mass()
	_read_ground()
	# Standing still, a held brake pedal selects reverse after a moment.
	_hold = _hold + delta if brake and not gas and absf(v) < 0.05 else 0.0
	var reverse := v < -0.05 or _hold > 0.45
	if gas and v > -0.05:
		reverse = false
	var pedal := brake if v > 0.05 else (gas if v < -0.05 else false)
	var push := brake if reverse else gas
	if door > 0.02:   # The interlock keeps a bus with an open door where it is.
		push = false
		pedal = true
	_asked = maxf(0.0, _asked - delta)
	if (gas or (reverse and brake)) and _asked <= 0.0 and absf(v) < 0.5 and (not train.running or parking or door > 0.02):
		_asked = 2.5
		refused.emit("engine" if not train.running else "parking" if parking else "door")
	if not train.running or parking:
		push = false
	if key == 2 and not train.running:
		_crank_t += delta
		if _crank_t >= CRANK:
			train.running = true
	train.cranking = key == 2 and not train.running
	throttle = move_toward(throttle, float(push), delta * (1.7 if push else 4.5))
	if v > max_speed_kmh / 3.6 - 1.0 or v < -reverse_speed_kmh / 3.6 + 0.6:
		throttle = minf(throttle, 0.35 if absf(v) < (max_speed_kmh if v > 0.0 else reverse_speed_kmh) / 3.6 else 0.0)
	# Air needs time to fill the chambers and to leave them again.
	if pedal and not _was_braking:
		sounded.emit("brake_apply", 1.0)
	elif not pedal and _was_braking and brake_air > 0.2:
		sounded.emit("brake_release", brake_air)
	_was_braking = pedal
	brake_air = move_toward(brake_air, float(pedal), delta * (2.8 if pedal else 4.5))
	if pedal and brake_air < 1.0:
		air = maxf(0.62, air - delta * 0.10)
	elif air < 1.0:
		air = minf(1.0, air + delta * 0.022)
		if air >= 1.0:
			sounded.emit("air_purge", 1.0)

	var fwd := -global_transform.basis.z
	var up_hill: float = (world.surface(global_position.x - fwd.x * axles[0], global_position.z - fwd.z * axles[0]) - world.surface(global_position.x - fwd.x * shape["rear"], global_position.z - fwd.z * shape["rear"])) / (shape["rear"] - axles[0])
	var drive := train.step(delta, v, throttle, reverse)
	# The driven axles carry about 60 % of the weight; more torque than they can hold spins the wheels.
	var hold_on := grip * m * GRAVITY * 0.6
	slip = clampf((absf(drive) - hold_on) / hold_on, 0.0, 1.0)
	drive = clampf(drive, -hold_on, hold_on)
	var rolling: float = [0.009, 0.013, 0.075][ground_kind] * m * GRAVITY
	var resist: float = rolling + 0.5 * 1.2 * 0.62 * shape["area"] * v * v
	var force := drive - m * GRAVITY * clampf(up_hill, -0.4, 0.4)
	if absf(v) > 0.05:
		force -= signf(v) * resist
	elif absf(force) < resist or throttle < 0.05:
		force = 0.0    # Hill holder
		v = 0.0
	v += force / m * delta
	v = move_toward(v, 0.0, minf(brake_air * braking * bite, grip * GRAVITY * 0.95) * delta)
	if parking:
		v = move_toward(v, 0.0, minf(4.5, grip * GRAVITY * 0.7) * delta)
	if signf(v) != signf(current_speed_kmh) and pedal:
		v = 0.0

	# The wheel turns quickly when parking and gently at speed. Past the grip limit the nose runs wide.
	var limit := minf(MAX_STEER, atan(wheelbase * minf(5.5, grip * 7.2) / maxf(v * v, 0.01)))
	var rate := lerpf(1.5, 0.70, clampf(absf(v) / 24.0, 0.0, 1.0))
	if smooth:   # The driver's hands set the pace; only the hydraulics hold them back a little.
		rate = lerpf(3.0, 1.3, clampf(absf(v) / 24.0, 0.0, 1.0))
	steer_angle = move_toward(steer_angle, steer * limit, delta * (rate if steer != 0.0 else rate * 1.5))
	steer_angle = clampf(steer_angle, -limit, limit)
	var yaw := v / wheelbase * tan(steer_angle)
	var side := absf(v * yaw)
	var hold := grip * GRAVITY * (0.82 if brake_air < 0.5 else 0.66)
	if side > hold:
		yaw *= hold / side
		slip = maxf(slip, clampf((side - hold) / 2.0, 0.0, 1.0))
	if brake_air > 0.9 and v > 6.0 and grip < 0.6:
		slip = maxf(slip, 0.4)
	# Turn about the rear axle, as a real bus does.
	var rear := global_transform * Vector3(0, 0, axles[1])
	rotate_y(-yaw * delta)
	global_position += (rear - global_transform * Vector3(0, 0, axles[1])) * Vector3(1, 0, 1)

	fwd = -global_transform.basis.z
	# Steep banks stop the bus.
	var ahead := world.surface(global_position.x + fwd.x * signf(v) * (shape["half"] + 1.0), global_position.z + fwd.z * signf(v) * (shape["half"] + 1.0))
	if (ahead - _smooth_y) / (shape["half"] + 1.0) > 0.35:
		v = move_toward(v, 0.0, 14.0 * delta)
	velocity = fwd * v
	var wanted := velocity
	move_and_slide()
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		var impact := -wanted.dot(n)
		if absf(n.y) > 0.5 or impact <= 0.0:
			continue
		v = move_toward(v, 0.0, impact)
		_spring_v.y += impact * 0.02
		if impact > 2.0 and _hit_cooldown <= 0.0:
			_hit_cooldown = 1.5
			sounded.emit("crash", clampf(impact / 10.0, 0.3, 1.0))
			crashed.emit(impact)
	current_speed_kmh = v * 3.6
	_suspend(delta, clampf((v - _last_v) / delta, -12.0, 6.0), v * yaw)
	_last_v = v
	_update_signals(delta, steer if absf(steer) > 0.08 else 0.0)
	_update_visuals(delta, v)

func _read_ground() -> void:
	var h := world.nearest(Vector2(global_position.x, global_position.z))
	ground_kind = 2
	if not h.is_empty():
		var e: Dictionary = world.edges[h["edge"]]
		if h["dist"] < e["half"] + 0.3:
			ground_kind = 0
		elif h["dist"] < e["half"] + e["walk"]:
			ground_kind = 1
	grip = ([0.75, 0.68, 0.45][ground_kind] - world.wet * 0.2) * tread

func _update_signals(delta: float, steer: float) -> void:
	if signal_side == 0:
		signal_lit = false
		return
	var was := signal_lit
	signal_lit = fmod(_signal_t, 0.72) < 0.38
	_signal_t += delta
	if signal_lit != was:
		sounded.emit("indicator_on" if signal_lit else "indicator_off", 1.0)
	# Cancels itself once the turn is finished, like the stalk in a real bus.
	if signal_side != 2:
		if steer_angle * signal_side > 0.12:
			_turned = true
		elif _turned and absf(steer_angle) < 0.04 and steer == 0.0:
			signal_side = 0

func _suspend(delta: float, accel: float, lateral: float) -> void:
	var o := global_position
	var right := global_basis.x
	var back := global_basis.z
	var f := world.wheel_height(o.x + back.x * axles[0], o.z + back.z * axles[0])
	var r := world.wheel_height(o.x + back.x * shape["rear"], o.z + back.z * shape["rear"])
	var a := world.wheel_height(o.x - right.x * 1.1, o.z - right.z * 1.1)
	var b := world.wheel_height(o.x + right.x * 1.1, o.z + right.z * 1.1)
	var level := (f + r) * 0.5
	_smooth_y = lerpf(_smooth_y, level, 1.0 - exp(-14.0 * delta))
	global_position.y = _smooth_y
	# Air springs: about 1.3 Hz in heave and pitch, slower in roll, firmer in rebound than in compression.
	var v := absf(_last_v)
	var rough: float = [0.0011, 0.0022, 0.010][ground_kind] * minf(v, 16.0) / 8.0
	var bump := (sin(o.x * 1.7 + o.z * 0.6) + sin(o.z * 2.3 - o.x * 0.4) + 0.6 * sin((o.x + o.z) * 5.1)) * rough
	var heavy: float = shape["mass"] / mass()
	var want := Vector3(bump - riders * 0.0007, atan((f - r) / (shape["rear"] - axles[0])) + clampf(accel, -8.0, 4.0) * 0.0050, atan((b - a) / 2.2) + clampf(lateral, -5.0, 5.0) * 0.0115 + bump * 0.35)
	var stiff := Vector3(92.0, 74.0, 46.0) * heavy
	var damp := Vector3(8.0, 6.2, 5.0)
	for i in 3:
		var rebound := 1.35 if (_spring_v[i] > 0.0) == (want[i] > _spring[i]) else 1.0
		_spring_v[i] += ((want[i] - _spring[i]) * stiff[i] - _spring_v[i] * damp[i] * rebound) * delta
	_spring += _spring_v * delta
	var shake := absf(level - _heave_ref) / maxf(delta, 0.001)
	_heave_ref = level
	jolt = lerpf(jolt, clampf(shake * 0.5 + rough * v * 3.0, 0.0, 1.0), 0.25)
	if shake > 1.6 and v > 2.5 and _hit_cooldown <= 0.0:
		_hit_cooldown = 0.35
		sounded.emit("thump", clampf(shake * 0.25, 0.3, 1.0))
	_body.position.y = _spring.x
	_body.rotation = Vector3(_spring.y, 0, _spring.z)
	for w: Array in _wheels:
		var p: Vector3 = o + right * w[2] + back * w[3]
		w[0].position.y = lerpf(w[0].position.y, clampf(world.wheel_height(p.x, p.z) - _smooth_y, -0.16, 0.16) + shape["radius"], 1.0 - exp(-30.0 * delta))

func _update_visuals(delta: float, v: float) -> void:
	_watch_riders()
	for w: Array in _wheels:
		w[1].rotate_object_local(Vector3.RIGHT, -v * delta / shape["radius"])
		if w[4]:
			w[0].rotation.y = -steer_angle
	_steering.rotation = Vector3(-0.72, 0, 0)
	_steering.rotate_object_local(Vector3.BACK, -steer_angle * 9.0)
	_brake_glow = move_toward(_brake_glow, 1.0 if _was_braking and v >= -0.1 else 0.0, delta * 8.0)
	var blink := Vector2(float(signal_lit and signal_side in [-1, 2]), float(signal_lit and signal_side in [1, 2]))
	for i in [0, 3]:
		_paint[i].set_shader_parameter("brake", _brake_glow)
		_paint[i].set_shader_parameter("blink", blink)
	var was := door
	door = move_toward(door, float(door_open), delta / 1.5)
	if door != was:
		for p in _paint:
			p.set_shader_parameter("door", door)
		for l in _leaf:
			l.visible = door > 0.001
	if hatch != float(hatch_open):
		hatch = move_toward(hatch, float(hatch_open), delta / 1.1)
		for p in _paint:
			p.set_shader_parameter("lift", smoothstep(0.0, 1.0, hatch))
		for l in _flap:
			l.visible = hatch > 0.001
		if _bay:
			_bay.visible = hatch > 0.001
	if wipers or _wiper_t > 0.0:
		_wiper_t += delta
		if _wiper_t >= 1.5:
			_wiper_t = fmod(_wiper_t, 1.5) if wipers else 0.0
		for i in _wiper_arms.size():
			_wiper_arms[i].rotation.z = _wiper_arms[i].get_meta("sweep") * (0.5 - 0.5 * cos(_wiper_t / 1.5 * TAU))
	var speed := absf(current_speed_kmh)
	rpm = clampf((train.rpm - Powertrain.IDLE) / (Powertrain.GOVERNED - Powertrain.IDLE), 0.0, 1.0)
	gear = "R" if train.gear < 0 and speed > 0.3 else "N" if speed < 0.3 and throttle < 0.05 else str(maxi(train.gear, 1))
	var ease := minf(1.0, delta * 9.0)
	_needles[0].rotation.z = lerpf(_needles[0].rotation.z, deg_to_rad(135.0 - 270.0 * clampf(speed / 120.0, 0.0, 1.0)), ease)
	_needles[1].rotation.z = lerpf(_needles[1].rotation.z, deg_to_rad(135.0 - 270.0 * clampf(train.rpm / 3000.0, 0.0, 1.0)), ease)
	_lamp_test = maxf(0.0, _lamp_test - delta) if key > 0 else 0.0
	var test := _lamp_test > 0.0
	if test:   # Both needles sweep round once when the key is turned.
		for n in _needles:
			n.rotation.z = deg_to_rad(135.0 - 270.0 * sin(clampf((1.6 - _lamp_test) / 1.6, 0.0, 1.0) * PI))
	if inside:
		_key.visible = key > 0
		_key.rotation.z = lerp_angle(_key.rotation.z, [0.0, -0.75, -1.4][key], 1.0 - exp(-14.0 * delta))
		_lever.rotation.x = lerpf(_lever.rotation.x, 0.75 if parking else -0.55, 1.0 - exp(-12.0 * delta))
		var on := [key > 0 and not train.running, key > 0 and (oil_low or not train.running), parking and key > 0, door_open and key > 0, test or train.cranking]
		for i in _tell.size():
			_tell[i].albedo_color = Color(1.25, 1.25, 1.25) if test or on[i] else Color(0.10, 0.10, 0.10, 0.8)
	if _probe.visible and Engine.get_physics_frames() % 30 == 0:
		_probe.position.y = 4.8 + 0.01 * (Engine.get_physics_frames() / 30 % 2)  # A nudge re-captures it.

func _mesh(m: Mesh, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	parent.add_child(mi)
	return mi

func _model(n: String) -> Node3D:
	var s: Node3D = (load("res://assets/models/%s.glb" % n) as PackedScene).instantiate()
	for mi: MeshInstance3D in s.find_children("*", "MeshInstance3D", true, false):
		if mi.name != "shell":
			Mats.dress(mi.mesh)
			if n.ends_with("_cabin") or n.ends_with("_cockpit"):
				for i in mi.mesh.get_surface_count():
					if mi.mesh.surface_get_material(i).resource_name == "flat":
						mi.set_surface_override_material(i, Mats.get_mat("interior"))
	return s

func _build() -> void:
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(shape["wide"] * 2.0, shape["tall"] - 1.1, shape["half"] * 2.0)
	col.shape = box
	col.position.y = shape["tall"] * 0.5 + 0.15
	add_child(col)
	_body = Node3D.new()
	add_child(_body)
	var hull := _model(shape["body"])
	_body.add_child(hull)
	var shell: MeshInstance3D = hull.find_child("shell", true, false)
	for code: String in [Mats.BUS_PAINT, Mats.BUS_INNER, Mats.BUS_GLASS]:
		_paint.append(Mats.shader(code, {"mask": Mats.tex(shape["tex"] + "_mask"), "lamp": Mats.tex(shape["tex"] + "_lamp"), "nrm": Mats.tex(shape["tex"] + "_n"), "door_zone": shape["door_zone"], "hatch": shape["hatch"], "slide_by": shape["slide"], "ends": Vector4(-shape["half"], axles[0], axles[-1], shape["wide"])}))
	shell.material_override = _paint[0]
	for i in [1, 2]:
		var extra := _mesh(shell.mesh, _body)
		extra.material_override = _paint[i]
		extra.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The door leaf is the same shell with only the door area drawn, pushed out and back; the luggage flap swings up.
	var has_bay: bool = shape["hatch"].x < shape["hatch"].y
	for part: Array in [[1, 0, _leaf], [1, 2, _leaf], [2, 0, _flap], [2, 1, _flap]]:
		if part[0] == 2 and not has_bay:
			continue
		var m: ShaderMaterial = _paint[part[1]].duplicate()
		m.set_shader_parameter("leaf", part[0])
		_paint.append(m)
		var leaf := _mesh(shell.mesh, _body)
		leaf.material_override = m
		leaf.visible = false
		part[2].append(leaf)
	if has_bay:
		_bay = Node3D.new()
		_bay.visible = false
		_body.add_child(_bay)
		var z: Vector4 = shape["hatch"]
		var lining := Mats.std(Color(0.10, 0.105, 0.11), 0.85)
		for wall: Array in [[Vector3(-0.72, z.z + 0.03, (z.x + z.y) * 0.5), Vector3(1.0, 0.03, z.y - z.x)], [Vector3(-0.72, z.w - 0.03, (z.x + z.y) * 0.5), Vector3(1.0, 0.03, z.y - z.x)], [Vector3(-0.24, 0.92, (z.x + z.y) * 0.5), Vector3(0.03, 1.0, z.y - z.x)], [Vector3(-0.72, 0.92, z.x), Vector3(1.0, 1.0, 0.03)], [Vector3(-0.72, 0.92, z.y), Vector3(1.0, 1.0, 0.03)]]:
			var slab := BoxMesh.new()
			slab.size = wall[1]
			slab.material = lining
			_mesh(slab, _bay).position = wall[0]
	for w: Array in [["wiper_l", -1.02], ["wiper_r", 0.04]]:
		var arm: Node3D = hull.find_child(w[0], true, false)
		if arm:
			arm.set_meta("sweep", 1.45)
			_wiper_arms.append(arm)
	var pit_at: Vector3 = shape["pit_at"]
	var pit_in: Vector3 = pit_at - Vector3(shape["pit_in"], 0, 0)   # The narrow dash moves the driver in.
	var cabin := _model(shape["cabin"])
	_body.add_child(cabin)
	_cockpit = Node3D.new()
	_body.add_child(_cockpit)
	var pit := _model(shape["pit"])
	_cockpit.add_child(pit)
	_steering = pit.find_child("steering", true, false)
	_steering.position = Vector3(0.62, 1.43, -4.97) + pit_in
	var needle: Node3D = pit.find_child("needle", true, false)
	needle.get_parent().remove_child(needle)
	var face := Node3D.new()
	face.position = Vector3(0.62, 1.525, -5.262) + pit_in
	face.rotation.x = -0.42
	_cockpit.add_child(face)
	for x: float in [-0.132, 0.132]:
		var n: Node3D = needle.duplicate()
		n.position = Vector3(x, -0.003, 0.004)
		n.scale = Vector3.ONE * 0.95
		n.rotation.z = deg_to_rad(135.0)
		face.add_child(n)
		_needles.append(n)
	needle.free()
	for i in 5:   # Tell-tales between the dials: battery, oil, parking brake, door, engine
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = Mats.tex("telltales")
		m.uv1_scale = Vector3(0.2, 1, 1)
		m.uv1_offset = Vector3(i * 0.2, 0, 0)
		var q := QuadMesh.new()
		q.size = Vector2(0.024, 0.024)
		q.material = m
		_mesh(q, face).position = Vector3((i - 2) * 0.026, 0.096 - 0.005 * absi(i - 2), 0.006)
		_tell.append(m)
	# Ignition lock and parking brake on their own panel, right of the dials.
	var panel := Node3D.new()
	panel.position = Vector3(0.985, 1.515, -5.075) + pit_in
	panel.rotation = Vector3(-0.62, -0.55, 0)
	_cockpit.add_child(panel)
	for n: String in ["lock", "key", "park"]:
		var part: Node3D = pit.find_child(n, true, false)
		part.reparent(panel, false)
		part.transform = Transform3D(Basis.IDENTITY, {"lock": Vector3.ZERO, "key": Vector3(-0.045, -0.006, 0.026), "park": Vector3(0.052, -0.008, 0.016)}[n])
	_key = panel.get_node("key")
	_lever = panel.get_node("park")
	for item: Array in [["OFF", -0.045, 0.036], ["ON", -0.012, 0.026], ["START", -0.008, -0.012], ["P", 0.052, 0.046]]:
		var l := Label3D.new()
		l.text = item[0]
		l.font = load("res://assets/fonts/Rajdhani-Bold.ttf")
		l.font_size = 40
		l.outline_size = 0
		l.pixel_size = 0.00028 if item[0] != "P" else 0.0006
		l.modulate = Color(0.9, 0.9, 0.85) if item[0] != "P" else Color(1.0, 0.25, 0.2)
		l.position = Vector3(item[1], item[2], 0.0172)
		panel.add_child(l)
	var radius: float = shape["radius"]
	var track: float = shape["track"]
	for z: float in axles:
		for s: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(s * track, radius, z)
			add_child(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			var w := _mesh(Mats.mesh("bus_wheel"), spin)
			w.rotation.y = 0.0 if s > 0.0 else PI
			w.scale = Vector3.ONE * radius / 0.5
			_wheels.append([pivot, spin, s * track, z, z < 0.0])

	_board = Label3D.new()
	_board.font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	_board.font_size = 64
	_board.pixel_size = shape["board_px"]
	_board.width = 520
	_board.modulate = Color(1.6, 0.85, 0.15)
	_board.outline_size = 0
	_board.position = shape["board"]
	_board.rotation = Vector3(-0.22, PI, 0)
	_body.add_child(_board)

	for k in People.KINDS:
		_riders.append(People.holder(k, true, _body))
	_driver = People.holder(0, true, _body)
	var crew := PackedFloat32Array()
	People.put(crew, Transform3D(Basis.IDENTITY, shape["driver"]), Color("a8946a", 0.5), People.DRIVE_BUS, People.DRIVE_BUS, 0.0, 0)
	People.fill(_driver, crew)
	set_riders(0)

	for s: float in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = shape["lamps"] * Vector3(s, 1, 1)
		spot.rotation = Vector3(-0.085, -s * 0.05, 0)
		spot.spot_range = 62.0
		spot.spot_angle = 34.0
		spot.spot_attenuation = 0.7
		spot.spot_angle_attenuation = 0.8
		spot.light_energy = 26.0
		spot.light_color = Color(0.88, 0.94, 1.0)
		spot.visible = false
		_body.add_child(spot)
		_spots.append(spot)
	# Soft additive glow on the road, so the beams also read on wet asphalt and at Low quality.
	var beam := PlaneMesh.new()
	beam.size = Vector2(9, 26)
	beam.material = Mats.get_mat("beam")
	_beam = _mesh(beam, self)
	_beam.rotation.y = PI
	_beam.position = Vector3(0, 0.14, -13.2 - shape["half"])
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	_cabin_light = OmniLight3D.new()
	_cabin_light.position = shape["light"]
	_cabin_light.omni_range = 9.0
	_cabin_light.light_energy = 0.7
	_cabin_light.light_color = Color(1.0, 0.88, 0.7)
	_cabin_light.visible = false
	_body.add_child(_cabin_light)
	# Stands in for daylight bouncing around the driver's area.
	_dash_light = OmniLight3D.new()
	_dash_light.position = shape["eye"] + Vector3(-0.5, 0.5, 0.3)
	_dash_light.omni_range = 4.2
	_dash_light.light_energy = 3.2
	_dash_light.light_specular = 0.2
	_dash_light.light_color = Color(0.9, 0.92, 1.0)
	_dash_light.visible = false
	_body.add_child(_dash_light)
	_probe = ReflectionProbe.new()
	_probe.size = Vector3(16, 14, 22)
	_probe.position = Vector3(0, 4.8, 0)
	_probe.max_distance = 160.0
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_probe.cull_mask = 1
	_probe.visible = false
	add_child(_probe)
	# The bus must not appear inside its own reflection.
	for g: VisualInstance3D in find_children("*", "GeometryInstance3D", true, false):
		g.layers = 2

func attach_nav(vp: SubViewport) -> void:
	nav = vp
	add_child(vp)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.roughness = 0.2
	m.emission_enabled = true
	m.emission_texture = vp.get_texture()
	m.emission_energy_multiplier = 1.0
	for mi: MeshInstance3D in _cockpit.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name == "screen_nav":
				mi.set_surface_override_material(i, m)
