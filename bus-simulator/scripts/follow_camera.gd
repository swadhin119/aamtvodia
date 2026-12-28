class_name FollowCamera
extends Camera3D
## Chase, cockpit, side and top views. Drag on the screen to look around.

enum Mode {CHASE, COCKPIT, SIDE, TOP}

var target: BusController
var world: BusWorld
var mode := Mode.CHASE
var showroom := false
var at_key := false         ## Leaning towards the ignition lock
var _lean := 0.0
var look := Vector2.ZERO
var _idle := 0.0
var _yaw := 0.0
var _orbit := 0.0
var _head := Vector3.ZERO      # Driver's head: moves against acceleration, damped by the seat
var _head_v := Vector3.ZERO
var _reach := 15.5
var _time := 0.0
var _last := 0.0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	far = 7000.0

func next_mode() -> void:
	set_mode((mode + 1) % 4 as Mode)

func set_mode(m: Mode) -> void:
	mode = m
	look = Vector2.ZERO
	fov = 62.0 if m == Mode.COCKPIT else 50.0
	near = 0.06 if m == Mode.COCKPIT else 0.3
	if is_instance_valid(target):
		target.set_inside(m == Mode.COCKPIT)

func snap() -> void:
	if is_instance_valid(target):
		_yaw = target.global_rotation.y
		_head = Vector3.ZERO
		_head_v = Vector3.ZERO

func drag(d: Vector2) -> void:
	look.x = clampf(look.x - d.x * 0.004, -2.6, 2.6)
	look.y = clampf(look.y - d.y * 0.003, -0.6, 0.5)
	_idle = 0.0

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	var t := target.get_global_transform_interpolated()
	if showroom:
		_orbit += delta * 0.12
		var r: float = 6.4 + target.shape["half"] * 1.1
		var a := t.basis.get_euler().y + PI - 0.60 + sin(_orbit) * 0.25 + look.x
		global_position = t.origin + Vector3(sin(a) * r, 2.3 + look.y * 3.0, cos(a) * r)
		look_at(t.origin + Vector3.UP * 1.75)
		h_offset = 0.0
		return
	_idle += delta
	if _idle > 1.5 and absf(target.current_speed_kmh) > 3.0:
		look = look.lerp(Vector2.ZERO, 1.0 - exp(-3.0 * delta))
	match mode:
		Mode.COCKPIT:
			var b: Node3D = target._body
			_time += delta
			var v := target.current_speed_kmh / 3.6
			var pull := clampf((v - _last) / maxf(delta, 0.004), -7.0, 4.0)
			_last = v
			var lean := v * v / target.wheelbase * tan(target.steer_angle)
			var want := Vector3(-clampf(lean, -4.0, 4.0) * 0.009, -target.jolt * 0.012, pull * 0.010)
			for i in 2:   # Half steps keep the spring stable at low frame rates.
				_head_v += ((want - _head) * 70.0 - _head_v * 11.0) * delta * 0.5
				_head += _head_v * delta * 0.5
			# Idle tremor of the diesel and road buzz: fractions of a millimetre.
			var buzz := 0.0005 * (1.0 - clampf((target.train.rpm - 650.0) / 700.0, 0.0, 0.8)) + 0.0009 * clampf(v / 22.0, 0.0, 1.0) + target.jolt * 0.002
			var tremble := Vector3(sin(_time * 61.0), sin(_time * 73.0 + 1.0) * 1.4, 0.0) * buzz
			var turn := clampf(target.steer_angle, -0.6, 0.6) * -0.22
			_lean = move_toward(_lean, float(at_key), delta * 1.8)
			var k := smoothstep(0.0, 1.0, _lean)
			fov = lerpf(62.0, 46.0, k)
			turn -= 0.30 * k
			global_transform = t * b.transform * Transform3D(Basis.from_euler(Vector3(-0.21 - 0.29 * k + look.y + _head.z * 0.35, 0.10 + look.x + turn, -target._body.rotation.z * 0.5)), target.shape["eye"] + _head + tremble)
		Mode.TOP:
			global_position = t.origin + Vector3(0, 46, 0) - t.basis.z * 8.0
			look_at(t.origin - t.basis.z * 8.0, -t.basis.z)
		_:
			_yaw = lerp_angle(_yaw, t.basis.get_euler().y, 1.0 - exp(-3.2 * delta))
			var y := _yaw + look.x + (PI * 0.62 if mode == Mode.SIDE else 0.0)
			_reach = lerpf(_reach, 11.5 + target.shape["half"] + absf(target.current_speed_kmh) * 0.022, 1.0 - exp(-1.6 * delta))
			var r := Basis(Vector3.UP, y) * Basis(Vector3.RIGHT, look.y - 0.02)
			var p := t.origin + Vector3.UP * 2.6 + r * Vector3(0, 1.7, _reach if mode == Mode.CHASE else 8.5 + target.shape["half"])
			if world:
				p.y = maxf(p.y, world.surface(p.x, p.z) + 0.6)
			global_position = p
			look_at(t.origin + Vector3.UP * 2.2 - t.basis.z * 1.5)
