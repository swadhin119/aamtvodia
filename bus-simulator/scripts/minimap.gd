class_name Minimap
extends Control
## North-up map of the loop with the bus, traffic and mission stops.

var world: BusWorld
var bus: BusController
var traffic: Traffic
var goal := ""
var _line := PackedVector2Array()
var _min := Vector2.ZERO
var _scale := 1.0

func setup(p_world: BusWorld, p_bus: BusController, p_traffic: Traffic) -> void:
	world = p_world
	bus = p_bus
	traffic = p_traffic
	var pts := PackedVector2Array()
	var rect := Rect2(0, 0, 0, 0)
	for i in 161:
		var p := world.curve.sample_baked(world.length * i / 160.0)
		pts.append(Vector2(p.x, p.z))
		rect = rect.expand(pts[i])
	var inner := size - Vector2(28, 28)
	_scale = minf(inner.x / rect.size.x, inner.y / rect.size.y)
	_min = rect.position - (size / _scale - rect.size) * 0.5
	_line.clear()
	for p in pts:
		_line.append((p - _min) * _scale)

func _to_map(p: Vector3) -> Vector2:
	return ((Vector2(p.x, p.z) - _min) * _scale).clamp(Vector2(5, 5), size - Vector2(5, 5))

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	draw_style_box(Ui.box(Color(0.05, 0.08, 0.13, 0.75), 14), Rect2(Vector2.ZERO, size))
	if not is_instance_valid(world) or not is_instance_valid(bus):
		return
	draw_polyline(_line, Color(0.62, 0.68, 0.76), 5.0, true)
	for car in traffic.cars:
		draw_circle(_to_map(car.body.global_position), 2.5, Color(1, 1, 1, 0.8))
	for key: String in world.stops:
		var p := _to_map(world.road_xform(world.stops[key]).origin)
		draw_circle(p, 8.0 if key == goal else 5.0, Ui.GREEN if key == "start" else Ui.AMBER)
	var b := _to_map(bus.global_position)
	var f := Vector2(-bus.global_basis.z.x, -bus.global_basis.z.z).normalized()
	var r := f.orthogonal()
	draw_colored_polygon(PackedVector2Array([b + f * 11, b - f * 7 + r * 7, b - f * 7 - r * 7]), Color(1, 0.3, 0.22))
