class_name BusController
extends CharacterBody3D
## Player coach. The nose points along -Z. Collisions move the root in the horizontal plane;
## height, pitch and roll come from the ground under each axle through a spring model.
## Forces are real: engine torque through the gearbox, drag, slope, air brakes and tyre grip.

signal crashed(impact: float)
signal sounded(what: String, strength: float)  ## One-off mechanical events, for BusAudio.

const WHEELBASE := 6.4
const AXLES := [-3.4, 2.95, 4.2]
const MAX_STEER := deg_to_rad(40.0)
const GRAVITY := 9.81
const EYE := Vector3(0.62, 2.16, -4.33)
const DRIVER := Vector3(0.62, 0.84, -4.18)
const SEATS := 40
const DOOR := Vector3(-1.25, 0.35, -4.95)

@export var max_speed_kmh: float = 80.0
@export var empty_mass: float = 12800.0
@export var braking: float = 6.2       ## Full-pedal deceleration on dry asphalt, m/s².
@export var reverse_speed_kmh: float = 18.0

var world: BusWorld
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
var _wiper_arms: Array[Node3D] = []
var _was_braking := false

func setup(p_world: BusWorld, spec: Dictionary) -> void:
	world = p_world
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	max_speed_kmh = spec["max_speed_kmh"]
	train.peak_torque = spec.get("torque_nm", 1050.0)
	empty_mass = spec.get("mass", 12800.0)
	_build()
	paint(Color(spec["color"]), Color(spec["accent"]), spec.get("metallic", 0.6))
	audio = BusAudio.new()
	add_child(audio)
	audio.setup(self)

func start_engine() -> void:
	train.running = true
	audio.start()

func stop_engine() -> void:
	train.running = false
	audio.stop()

func paint(color: Color, accent: Color, metallic: float) -> void:
	for m in _paint:
		m.set_shader_parameter("paint", color)
		m.set_shader_parameter("accent", accent)
		m.set_shader_parameter("flake", metallic)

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
	_cabin_light.light_energy = 0.7 if headlights else 0.25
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
	# Inside its box the probe also decides the ambient light; keep it equal to the world's.
	var env := get_world_3d().environment
	if env:
		_probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		_probe.ambient_color = env.ambient_light_color
		_probe.ambient_color_energy = env.ambient_light_energy * 0.6

func set_signal(side: int) -> void:
	signal_side = 0 if signal_side == side else side
	_signal_t = 0.0
	_turned = false

func set_door(open: bool) -> void:
	if open != door_open:
		door_open = open
		sounded.emit("door_open" if open else "door_close", 1.0)

func mass() -> float:
	return empty_mass + riders * 68.0

func set_riders(n: int) -> void:
	riders = n
	var bufs: Array[PackedFloat32Array] = []
	for k in People.KINDS:
		bufs.append(PackedFloat32Array())
	for i in clampi(n, 0, SEATS):
		var at := (i * 17) % SEATS
		var kind := (i * 5 + 2) % People.KINDS
		var pose: int = People.SIT[(i / 3) % 2]
		People.put(bufs[kind], Transform3D(Basis.IDENTITY, seat(at)), People.colour(kind, fmod(i * 0.618 + 0.07, 1.0)), pose, pose + 1.0, -0.01 - fmod(i * 0.37, 1.0), kind)
	for k in People.KINDS:
		People.fill(_riders[k], bufs[k])

## Floor point under the hips of a passenger.
static func seat(i: int) -> Vector3:
	return Vector3([-0.96, -0.50, 0.50, 0.96][i % 4], 0.86, -2.93 + (i / 4) * 0.87)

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
	var up_hill := (world.surface(global_position.x + fwd.x * 3.4, global_position.z + fwd.z * 3.4) - world.surface(global_position.x - fwd.x * 3.5, global_position.z - fwd.z * 3.5)) / 6.9
	var drive := train.step(delta, v, throttle, reverse)
	# The driven axles carry about 60 % of the weight; more torque than they can hold spins the wheels.
	var bite := grip * m * GRAVITY * 0.6
	slip = clampf((absf(drive) - bite) / bite, 0.0, 1.0)
	drive = clampf(drive, -bite, bite)
	var rolling: float = [0.009, 0.013, 0.075][ground_kind] * m * GRAVITY
	var resist := rolling + 0.5 * 1.2 * 0.62 * 8.2 * v * v
	var force := drive - m * GRAVITY * clampf(up_hill, -0.4, 0.4)
	if absf(v) > 0.05:
		force -= signf(v) * resist
	elif absf(force) < resist or throttle < 0.05:
		force = 0.0    # Hill holder
		v = 0.0
	v += force / m * delta
	v = move_toward(v, 0.0, minf(brake_air * braking, grip * GRAVITY * 0.95) * delta)
	if signf(v) != signf(current_speed_kmh) and pedal:
		v = 0.0

	# The wheel turns quickly when parking and gently at speed. Past the grip limit the nose runs wide.
	var limit := minf(MAX_STEER, atan(WHEELBASE * minf(4.0, grip * 5.4) / maxf(v * v, 0.01)))
	var rate := lerpf(0.9, 0.42, clampf(absf(v) / 24.0, 0.0, 1.0))
	if smooth:   # The driver's hands set the pace; only the hydraulics hold them back a little.
		rate = lerpf(1.7, 0.75, clampf(absf(v) / 24.0, 0.0, 1.0))
	steer_angle = move_toward(steer_angle, steer * limit, delta * (rate if steer != 0.0 else rate * 1.5))
	steer_angle = clampf(steer_angle, -limit, limit)
	var yaw := v / WHEELBASE * tan(steer_angle)
	var side := absf(v * yaw)
	var hold := grip * GRAVITY * (0.78 if brake_air < 0.5 else 0.62)
	if side > hold:
		yaw *= hold / side
		slip = maxf(slip, clampf((side - hold) / 2.0, 0.0, 1.0))
	if brake_air > 0.9 and v > 6.0 and grip < 0.6:
		slip = maxf(slip, 0.4)
	# Turn about the rear axle, as a real bus does.
	var rear := global_transform * Vector3(0, 0, AXLES[1])
	rotate_y(-yaw * delta)
	global_position += (rear - global_transform * Vector3(0, 0, AXLES[1])) * Vector3(1, 0, 1)

	fwd = -global_transform.basis.z
	# Steep banks stop the bus.
	var ahead := world.surface(global_position.x + fwd.x * signf(v) * 7.0, global_position.z + fwd.z * signf(v) * 7.0)
	if (ahead - _smooth_y) / 7.0 > 0.35:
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
	grip = [0.75, 0.68, 0.45][ground_kind] - world.wet * 0.2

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
	var f := world.wheel_height(o.x + back.x * AXLES[0], o.z + back.z * AXLES[0])
	var r := world.wheel_height(o.x + back.x * 3.5, o.z + back.z * 3.5)
	var a := world.wheel_height(o.x - right.x * 1.1, o.z - right.z * 1.1)
	var b := world.wheel_height(o.x + right.x * 1.1, o.z + right.z * 1.1)
	var level := (f + r) * 0.5
	_smooth_y = lerpf(_smooth_y, level, 1.0 - exp(-14.0 * delta))
	global_position.y = _smooth_y
	# Air springs: about 1.3 Hz in heave and pitch, slower in roll, firmer in rebound than in compression.
	var v := absf(_last_v)
	var rough: float = [0.0011, 0.0022, 0.010][ground_kind] * minf(v, 16.0) / 8.0
	var bump := (sin(o.x * 1.7 + o.z * 0.6) + sin(o.z * 2.3 - o.x * 0.4) + 0.6 * sin((o.x + o.z) * 5.1)) * rough
	var heavy := 12800.0 / mass()
	var want := Vector3(bump - riders * 0.0007, atan((f - r) / 6.9) + clampf(accel, -8.0, 4.0) * 0.0050, atan((b - a) / 2.2) + clampf(lateral, -5.0, 5.0) * 0.0115 + bump * 0.35)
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
		w[0].position.y = lerpf(w[0].position.y, clampf(world.wheel_height(p.x, p.z) - _smooth_y, -0.16, 0.16) + 0.5, 1.0 - exp(-30.0 * delta))

func _update_visuals(delta: float, v: float) -> void:
	_watch_riders()
	for w: Array in _wheels:
		w[1].rotate_object_local(Vector3.RIGHT, -v * delta / 0.5)
		if w[4]:
			w[0].rotation.y = -steer_angle
	_steering.rotation = Vector3(-0.72, 0, 0)
	_steering.rotate_object_local(Vector3.BACK, -steer_angle * 7.0)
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
	_needles[1].rotation.z = lerpf(_needles[1].rotation.z, deg_to_rad(135.0 - 270.0 * clampf((train.rpm if train.running else 0.0) / 3000.0, 0.0, 1.0)), ease)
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
			if n in ["bus_cabin", "bus_cockpit"]:
				for i in mi.mesh.get_surface_count():
					if mi.mesh.surface_get_material(i).resource_name == "flat":
						mi.set_surface_override_material(i, Mats.get_mat("interior"))
	return s

func _build() -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.55, 2.4, 12.0)
	col.shape = shape
	col.position.y = 1.9
	add_child(col)
	_body = Node3D.new()
	add_child(_body)
	var hull := _model("bus_body")
	_body.add_child(hull)
	var shell: MeshInstance3D = hull.find_child("shell", true, false)
	for code: String in [Mats.BUS_PAINT, Mats.BUS_INNER, Mats.BUS_GLASS]:
		_paint.append(Mats.shader(code, {"mask": Mats.tex("bus_mask"), "lamp": Mats.tex("bus_lamp"), "nrm": Mats.tex("bus_n")}))
	shell.material_override = _paint[0]
	for i in [1, 2]:
		var extra := _mesh(shell.mesh, _body)
		extra.material_override = _paint[i]
		extra.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The door leaf is the same shell with only the door area drawn, pushed out and forward.
	for i in [0, 2]:
		var m: ShaderMaterial = _paint[i].duplicate()
		m.set_shader_parameter("leaf", true)
		_paint.append(m)
		var leaf := _mesh(shell.mesh, _body)
		leaf.material_override = m
		leaf.visible = false
		_leaf.append(leaf)
	for w: Array in [["wiper_l", -1.02], ["wiper_r", 0.04]]:
		var arm: Node3D = hull.find_child(w[0], true, false)
		if arm:
			arm.set_meta("sweep", 1.45)
			_wiper_arms.append(arm)
	var cabin := _model("bus_cabin")
	_body.add_child(cabin)
	_cockpit = Node3D.new()
	_body.add_child(_cockpit)
	var pit := _model("bus_cockpit")
	_cockpit.add_child(pit)
	_steering = pit.find_child("steering", true, false)
	_steering.position = Vector3(0.62, 1.43, -4.97)
	var needle: Node3D = pit.find_child("needle", true, false)
	needle.get_parent().remove_child(needle)
	var face := Node3D.new()
	face.position = Vector3(0.62, 1.525, -5.262)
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
	for z: float in AXLES:
		for s: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(s * 1.08, 0.5, z)
			add_child(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			var w := _mesh(Mats.mesh("bus_wheel"), spin)
			w.rotation.y = 0.0 if s > 0.0 else PI
			_wheels.append([pivot, spin, s * 1.08, z, z < 0.0])

	_board = Label3D.new()
	_board.font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	_board.font_size = 64
	_board.pixel_size = 0.0032
	_board.width = 520
	_board.modulate = Color(1.6, 0.85, 0.15)
	_board.outline_size = 0
	_board.position = Vector3(0, 3.185, -5.66)
	_board.rotation = Vector3(-0.22, PI, 0)
	_body.add_child(_board)

	for k in People.KINDS:
		_riders.append(People.holder(k, true, _body))
	_driver = People.holder(0, true, _body)
	var crew := PackedFloat32Array()
	People.put(crew, Transform3D(Basis.IDENTITY, DRIVER), Color("a8946a", 0.5), People.DRIVE_BUS, People.DRIVE_BUS, 0.0, 0)
	People.fill(_driver, crew)
	set_riders(0)

	for s: float in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(s * 0.95, 0.95, -6.1)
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
	_beam.position = Vector3(0, 0.14, -19.2)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	_cabin_light = OmniLight3D.new()
	_cabin_light.position = Vector3(0, 2.45, -1.2)
	_cabin_light.omni_range = 9.0
	_cabin_light.light_energy = 0.7
	_cabin_light.light_color = Color(1.0, 0.88, 0.7)
	_cabin_light.visible = false
	_body.add_child(_cabin_light)
	# Stands in for daylight bouncing around the driver's area.
	_dash_light = OmniLight3D.new()
	_dash_light.position = EYE + Vector3(-0.5, 0.5, 0.3)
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
