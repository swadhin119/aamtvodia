class_name FollowCamera
extends Camera3D
## Chase, cockpit and top views of the bus. Without a target it orbits for the menu.

enum Mode {CHASE, COCKPIT, TOP}

var target: BusController
var driver_side := 1.0
var mode := Mode.CHASE
var orbit_centre := Vector3.ZERO
var _yaw := 0.0
var _orbit := PI + 0.5

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	near = 0.15
	far = 1500.0

func next_mode() -> void:
	set_mode((mode + 1) % 3 as Mode)

func set_mode(m: Mode) -> void:
	mode = m
	fov = 72.0 if m == Mode.COCKPIT else 62.0
	if is_instance_valid(target):
		target.shell.visible = m != Mode.COCKPIT
		target.interior.visible = m == Mode.COCKPIT

func snap() -> void:
	if is_instance_valid(target):
		_yaw = target.global_rotation.y

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		_orbit += delta * 0.08
		global_position = orbit_centre + Vector3(sin(_orbit) * 17.0, 6.0, cos(_orbit) * 17.0)
		look_at(orbit_centre + Vector3.UP * 2.0)
		return
	var t := target.get_global_transform_interpolated()
	match mode:
		Mode.COCKPIT:
			global_transform = t * Transform3D(Basis(Vector3.RIGHT, -0.08), Vector3(driver_side * 0.6, 2.35, -2.85))
		Mode.TOP:
			global_position = t.origin + Vector3(0, 42, 0) - t.basis.z * 8.0
			look_at(t.origin - t.basis.z * 8.0, -t.basis.z)
		_:
			_yaw = lerp_angle(_yaw, t.basis.get_euler().y, 1.0 - exp(-3.5 * delta))
			global_position = t.origin + Basis(Vector3.UP, _yaw) * Vector3(0, 5.6, 14.0)
			look_at(t.origin + Vector3.UP * 2.2 + Basis(Vector3.UP, _yaw) * Vector3(0, 0, -4))
