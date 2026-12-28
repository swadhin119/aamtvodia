class_name FollowCamera
extends Camera3D
## Chase, cockpit, side and top views. Drag on the screen to look around.

enum Mode {CHASE, COCKPIT, SIDE, TOP}

var target: BusController
var world: BusWorld
var mode := Mode.CHASE
var showroom := false
var look := Vector2.ZERO
var _idle := 0.0
var _yaw := 0.0
var _orbit := 0.0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	far = 7000.0

func next_mode() -> void:
	set_mode((mode + 1) % 4 as Mode)

func set_mode(m: Mode) -> void:
	mode = m
	look = Vector2.ZERO
	fov = 68.0 if m == Mode.COCKPIT else 58.0
	near = 0.06 if m == Mode.COCKPIT else 0.3
	if is_instance_valid(target):
		target.set_inside(m == Mode.COCKPIT)

func snap() -> void:
	if is_instance_valid(target):
		_yaw = target.global_rotation.y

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
		var a := t.basis.get_euler().y + PI - 0.60 + sin(_orbit) * 0.25 + look.x
		global_position = t.origin + Vector3(sin(a) * 13.0, 2.3 + look.y * 3.0, cos(a) * 13.0)
		look_at(t.origin + Vector3.UP * 1.75)
		h_offset = 0.0
		return
	_idle += delta
	if _idle > 1.5 and absf(target.current_speed_kmh) > 3.0:
		look = look.lerp(Vector2.ZERO, 1.0 - exp(-3.0 * delta))
	match mode:
		Mode.COCKPIT:
			var b: Node3D = target._body
			global_transform = t * b.transform * Transform3D(Basis.from_euler(Vector3(-0.21 + look.y, 0.10 + look.x, 0)), BusController.EYE)
		Mode.TOP:
			global_position = t.origin + Vector3(0, 46, 0) - t.basis.z * 8.0
			look_at(t.origin - t.basis.z * 8.0, -t.basis.z)
		_:
			_yaw = lerp_angle(_yaw, t.basis.get_euler().y, 1.0 - exp(-3.2 * delta))
			var y := _yaw + look.x + (PI * 0.62 if mode == Mode.SIDE else 0.0)
			var r := Basis(Vector3.UP, y) * Basis(Vector3.RIGHT, look.y - 0.02)
			var p := t.origin + Vector3.UP * 2.6 + r * Vector3(0, 1.7, 15.5 if mode == Mode.CHASE else 13.0)
			if world:
				p.y = maxf(p.y, world.surface(p.x, p.z) + 0.6)
			global_position = p
			look_at(t.origin + Vector3.UP * 2.3)
