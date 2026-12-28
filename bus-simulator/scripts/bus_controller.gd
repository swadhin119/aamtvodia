class_name BusController
extends CharacterBody3D
## Player bus. The nose points along -Z. Speeds are km/h, accelerations m/s².

signal crashed(impact: float)

const WHEELBASE := 5.0
const MAX_STEER := deg_to_rad(34.0)
const GEAR_TOP := [14.0, 28.0, 42.0, 58.0, 76.0, 999.0]

@export var max_speed_kmh: float = 80.0
@export var acceleration: float = 2.6
@export var braking: float = 7.5
@export var reverse_speed_kmh: float = 18.0

var current_speed_kmh := 0.0
var steer_angle := 0.0
var gear := "N"
var rpm := 0.0
var shell: Node3D
var interior: Node3D
var _touch := {"accelerate": false, "brake": false, "steer_left": false, "steer_right": false}
var _wheels: Array[Node3D] = []
var _front: Array[Node3D] = []
var _hand_wheel: Node3D
var _brake_mat: StandardMaterial3D
var _engine: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _hit_cooldown := 0.0

func setup(spec: Dictionary, driver_side: float) -> void:
	max_speed_kmh = spec["max_speed_kmh"]
	acceleration = spec["acceleration"]
	floor_snap_length = 0.3
	_build_body(Color(spec["color"]), Color(spec["accent"]), driver_side)
	_engine = _player(_engine_wave(), -14.0)
	_horn = _player(_horn_wave(), -8.0)
	_engine.play()

func set_touch_action(action: String, pressed: bool) -> void:
	if action == "horn":
		if pressed:
			_horn.play()
		else:
			_horn.stop()
	elif _touch.has(action):
		_touch[action] = pressed

func release_all() -> void:
	for k: String in _touch:
		_touch[k] = false
	_horn.stop()

func place(xform: Transform3D) -> void:
	global_transform = xform
	velocity = Vector3.ZERO
	current_speed_kmh = 0.0
	steer_angle = 0.0
	reset_physics_interpolation()

func _held(action: String, key_a: Key, key_b: Key) -> bool:
	return _touch[action] or Input.is_key_pressed(key_a) or Input.is_key_pressed(key_b)

func _physics_process(delta: float) -> void:
	var gas := _held("accelerate", KEY_W, KEY_UP)
	var brake := _held("brake", KEY_S, KEY_DOWN)
	var steer := float(_held("steer_right", KEY_D, KEY_RIGHT)) - float(_held("steer_left", KEY_A, KEY_LEFT))
	var k := delta * 3.6

	if brake and current_speed_kmh > 0.0:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, braking * k)
	elif gas and current_speed_kmh < 0.0:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, braking * k)
	elif gas:
		# Pull fades towards top speed, so the bus feels heavy.
		var pull := lerpf(1.0, 0.25, current_speed_kmh / max_speed_kmh)
		current_speed_kmh = move_toward(current_speed_kmh, max_speed_kmh, acceleration * pull * k)
	elif brake:
		current_speed_kmh = move_toward(current_speed_kmh, -reverse_speed_kmh, acceleration * 0.6 * k)
	else:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, 0.8 * k)

	var v := current_speed_kmh / 3.6
	# Limit steering with speed so sideways grip stays near 4.5 m/s².
	var limit := minf(MAX_STEER, atan(WHEELBASE * 4.5 / maxf(v * v, 0.01)))
	steer_angle = move_toward(steer_angle, steer * limit, delta * (0.9 if steer != 0.0 else 1.4))
	steer_angle = clampf(steer_angle, -limit, limit)
	rotate_y(-v / WHEELBASE * tan(steer_angle) * delta)

	var fwd := -global_transform.basis.z
	var fall := velocity.y - 20.0 * delta if not is_on_floor() else -0.2
	velocity = fwd * v + Vector3.UP * fall
	var wanted := velocity
	move_and_slide()
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if absf(n.y) > 0.5:
			continue
		var impact := -wanted.dot(n)
		if impact <= 0.0:
			continue
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, impact * 3.6)
		if impact > 2.0 and _hit_cooldown <= 0.0:
			_hit_cooldown = 1.5
			crashed.emit(impact)
	_update_visuals(delta, v, gas, brake)

func _update_visuals(delta: float, v: float, gas: bool, brake: bool) -> void:
	for w in _wheels:
		w.rotate_object_local(Vector3.RIGHT, -v * delta / 0.52)
	for f in _front:
		f.rotation.y = -steer_angle
	_hand_wheel.rotation.z = -steer_angle * 5.0
	_brake_mat.emission_energy_multiplier = 2.5 if brake and v >= -0.1 else 0.15
	var speed := absf(current_speed_kmh)
	if current_speed_kmh < -0.5:
		gear = "R"
		rpm = 0.3 + 0.5 * speed / reverse_speed_kmh
	elif speed < 0.5:
		gear = "N"
		rpm = 0.45 if gas else 0.0
	else:
		var low := 0.0
		for i in GEAR_TOP.size():
			var top: float = GEAR_TOP[i] if i < 5 else maxf(max_speed_kmh, 77.0)
			if speed <= top or i == 5:
				gear = str(i + 1)
				rpm = 0.3 + 0.7 * clampf((speed - low) / (top - low), 0.0, 1.0)
				break
			low = top - 6.0
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.75 + rpm * 1.3, minf(1.0, delta * 6.0))
	_engine.volume_db = lerpf(_engine.volume_db, -10.0 if gas else -16.0, minf(1.0, delta * 5.0))

func _build_body(paint: Color, accent: Color, driver_side: float) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.5, 2.8, 9.0)
	col.shape = shape
	col.position.y = 1.75
	add_child(col)
	# The box starts above the ground; this skid carries the bus.
	var skid := CollisionShape3D.new()
	var skid_shape := BoxShape3D.new()
	skid_shape.size = Vector3(2.2, 0.5, 8.0)
	skid.shape = skid_shape
	skid.position.y = 0.25
	add_child(skid)

	var dark := Color(0.1, 0.11, 0.13)
	var chrome := Color(0.75, 0.77, 0.8)
	shell = Node3D.new()
	add_child(shell)
	var kit := MeshKit.new()
	kit.box(Vector3(0, 1.0, 0), Vector3(2.5, 1.1, 9.0), paint)
	kit.box(Vector3(0, 1.62, 0), Vector3(2.52, 0.16, 9.02), accent)
	kit.box(Vector3(0, 2.95, 0), Vector3(2.5, 0.45, 9.0), paint)
	kit.box(Vector3(0, 3.24, 0.3), Vector3(2.2, 0.16, 8.0), Color(0.9, 0.91, 0.92))
	kit.box(Vector3(0, 3.42, 1.6), Vector3(1.5, 0.25, 2.2), Color(0.82, 0.83, 0.85))
	kit.box(Vector3(0, 0.5, 0), Vector3(2.4, 0.2, 8.8), dark)
	for z: float in [-4.45, 4.45]:
		kit.box(Vector3(0, 0.6, z), Vector3(2.54, 0.32, 0.22), dark)
	for x: float in [-1.2, 1.2]:
		for z: float in [-4.35, -2.6, -1.0, 0.6, 2.2, 3.8, 4.4]:
			kit.box(Vector3(x, 2.2, z), Vector3(0.1, 1.1, 0.14), paint.darkened(0.25))
		for z: float in [-2.9, 2.6]:
			kit.box(Vector3(x * 1.035, 0.72, z), Vector3(0.04, 0.85, 1.35), dark)
		kit.box(Vector3(x * 1.2, 2.45, -4.6), Vector3(0.18, 0.5, 0.12), dark)
		kit.box(Vector3(x * 1.1, 2.75, -4.55), Vector3(0.3, 0.06, 0.06), dark)
	kit.box(Vector3(0, 1.05, -4.52), Vector3(1.0, 0.3, 0.04), chrome)
	# Passenger door on the kerb side.
	kit.box(Vector3(-driver_side * 1.27, 1.45, -3.75), Vector3(0.04, 1.85, 0.95), accent.darkened(0.15))
	shell.add_child(kit.instance(0.4, 0.15))
	var glass := MeshKit.new()
	glass.box(Vector3(0, 2.2, 0), Vector3(2.4, 1.1, 8.86), Color(0.09, 0.17, 0.22))
	glass.box(Vector3(0, 2.2, -4.46), Vector3(2.2, 1.0, 0.05), Color(0.16, 0.28, 0.35))
	glass.box(Vector3(-driver_side * 1.3, 1.55, -3.75), Vector3(0.03, 1.4, 0.7), Color(0.12, 0.2, 0.25))
	shell.add_child(glass.instance(0.12, 0.4))
	var board := Label3D.new()
	board.text = "BUS EXPRESS"
	board.font_size = 48
	board.pixel_size = 0.006
	board.modulate = Color(1, 0.8, 0.3)
	board.position = Vector3(0, 2.95, -4.53)
	board.rotation.y = PI
	shell.add_child(board)
	_lamps(Vector3(0.92, 0.98, -4.53), Color(1, 0.96, 0.8), 1.2)
	_brake_mat = _lamps(Vector3(1.0, 1.1, 4.53), Color(0.9, 0.05, 0.03), 0.15)

	for x: float in [-1.1, 1.1]:
		for z: float in [-2.9, 2.6]:
			var pivot := Node3D.new()
			pivot.position = Vector3(x, 0.58, z)
			add_child(pivot)
			var wk := MeshKit.new()
			wk.cylinder(Vector3.ZERO, 0.52, 0.52, 0.34, Color(0.07, 0.07, 0.08), Vector3(0, 0, PI / 2), 18)
			wk.cylinder(Vector3.ZERO, 0.28, 0.28, 0.37, chrome, Vector3(0, 0, PI / 2), 8)
			var w := wk.instance()
			pivot.add_child(w)
			_wheels.append(w)
			if z < 0:
				_front.append(pivot)

	interior = Node3D.new()
	interior.visible = false
	add_child(interior)
	var ik := MeshKit.new()
	ik.box(Vector3(0, 1.2, -4.0), Vector3(2.4, 0.5, 0.8), Color(0.16, 0.17, 0.2))
	ik.box(Vector3(0, 3.15, -3.6), Vector3(2.5, 0.12, 1.8), Color(0.55, 0.56, 0.58))
	for x: float in [-1.2, 1.2]:
		ik.box(Vector3(x, 2.2, -4.35), Vector3(0.12, 2.0, 0.14), Color(0.2, 0.21, 0.24))
	interior.add_child(ik.instance())
	_hand_wheel = Node3D.new()
	var tilt := Node3D.new()
	tilt.position = Vector3(driver_side * 0.6, 1.62, -3.55)
	tilt.rotation.x = -0.9
	interior.add_child(tilt)
	tilt.add_child(_hand_wheel)
	var hk := MeshKit.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.24
	ring.outer_radius = 0.28
	hk.add(ring, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO), dark)
	hk.box(Vector3.ZERO, Vector3(0.5, 0.05, 0.03), dark)
	hk.box(Vector3(0, -0.12, 0), Vector3(0.05, 0.24, 0.03), dark)
	_hand_wheel.add_child(hk.instance(0.6))

func _lamps(pos: Vector3, color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.4, 0.24, 0.06)
	mesh.material = mat
	for s: float in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = Vector3(pos.x * s, pos.y, pos.z)
		shell.add_child(mi)
	return mat

func _player(stream: AudioStream, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p

## One loop of a synthetic diesel note; every partial fits the loop exactly.
func _engine_wave() -> AudioStreamWAV:
	return _wave(8000, func(t: float) -> float:
		var p := TAU * t * 20.0
		var s := sin(p) * 0.5 + sin(p * 0.5) * 0.35 + sin(p * 2.0 + 0.6) * 0.3 + sin(p * 3.0) * 0.16 + sin(p * 5.5) * 0.08
		return s * (0.75 + 0.25 * sin(p * 0.25)) * 0.6)

func _horn_wave() -> AudioStreamWAV:
	return _wave(22050, func(t: float) -> float:
		var a := TAU * t * 370.0
		var b := TAU * t * 466.0
		return (sin(a) + sin(b) + 0.4 * sin(a * 2.0) + 0.4 * sin(b * 3.0)) * 0.28)

func _wave(count: int, f: Callable) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(f.call(float(i) / count), -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = count
	return w
