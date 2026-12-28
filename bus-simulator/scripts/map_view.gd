class_name MapView
extends Control
## Draws the road network. Used three ways: corner minimap, dashboard GPS and the full map screen,
## where it can be dragged, pinched and tapped to set a destination.

signal picked(place: String)

const ROAD := {"highway": Color(0.93, 0.66, 0.28), "avenue": Color(0.78, 0.80, 0.85), "street": Color(0.55, 0.57, 0.64), "rural": Color(0.66, 0.66, 0.62)}
const WIDTH := {"highway": 20.0, "avenue": 19.0, "street": 12.0, "rural": 10.0}

var world: BusWorld
var bus: BusController
var traffic: Traffic
var others: Array = []      ## Buses of other players
var path := PackedVector2Array()
var goal := ""
var scale_ := 0.32          # Pixels per metre
var centre := Vector2.ZERO
var full := false
var heading_up := true
var round_corners := true
var _touches := {}
var _moved := 0.0
var _back := StyleBoxFlat.new()
var _img: Texture2D

func _ready() -> void:
	clip_contents = true
	_img = load("res://assets/world/map.png")
	_back = Ui.box(Color(0.11, 0.12, 0.16), 14 if round_corners else 0)

func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()

func _angle() -> float:
	return bus.global_rotation.y if heading_up and not full else 0.0

func _draw() -> void:
	draw_style_box(_back, Rect2(Vector2.ZERO, size))
	if not is_instance_valid(world) or not is_instance_valid(bus):
		return
	var here := Vector2(bus.global_position.x, bus.global_position.z)
	if not full:
		centre = here
	var mid := size * Vector2(0.5, 0.5 if full or not heading_up else 0.66)
	var xf := Transform2D(_angle(), Vector2(scale_, scale_), 0.0, mid) * Transform2D(0.0, -centre)
	draw_set_transform_matrix(xf)
	draw_texture_rect(_img, Rect2(-world.half, -world.half, world.half * 2, world.half * 2), false)
	var reach := size.length() / scale_ * 0.6
	for pass_ in 2:
		for e: Dictionary in world.edges:
			var pts: PackedVector2Array = e["pts"]
			if pts[0].distance_to(centre) > reach + e["len"] and pts[-1].distance_to(centre) > reach + e["len"]:
				continue
			var w: float = maxf(WIDTH[e["kind"]], (2.2 if e["kind"] == "street" else 3.2) / scale_)
			if pass_ == 0:
				draw_polyline(pts, Color(0.08, 0.08, 0.11), w + 3.0 / scale_)
			else:
				draw_polyline(pts, ROAD[e["kind"]], w)
	if path.size() > 1:
		draw_polyline(path, Color(0.15, 0.62, 1.0), maxf(9.0, 5.0 / scale_))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if traffic:
		for car in traffic.cars:
			if car.active and scale_ > 0.2:
				draw_circle(xf * car.pos, 2.5, Color(1, 1, 1, 0.75))
	var font := get_theme_default_font()
	for n: String in world.places:
		var p: Dictionary = world.places[n]
		var q := xf * Vector2(p["pos"][0], p["pos"][1])
		var on := n == goal
		if not full and not on and not Rect2(Vector2.ZERO, size).has_point(q):
			continue
		if on and not full:
			q = q.clamp(Vector2(10, 10), size - Vector2(10, 10))
		var c := Ui.AMBER if p["icon"] == "depot" else Color(0.95, 0.42, 0.32) if p["icon"] == "pump" else Ui.CYAN
		if on:
			c = Ui.GREEN
		var r := (11.0 if full else 6.0) * (1.3 if on else 1.0)
		draw_circle(q, r + 2.5, Color(0.05, 0.06, 0.09))
		draw_circle(q, r, c)
		if full:
			if p["icon"] == "pump":
				draw_rect(Rect2(q - Vector2(5, 6), Vector2(7, 11)), Ui.NAVY)
				draw_rect(Rect2(q - Vector2(3.5, 4.5), Vector2(4, 3)), c)
				draw_polyline(PackedVector2Array([q + Vector2(2, -2), q + Vector2(5, 0), q + Vector2(5, 4)]), Ui.NAVY, 1.6)
			else:
				draw_rect(Rect2(q - Vector2(5, 5), Vector2(10, 8)), Ui.NAVY)
				draw_rect(Rect2(q - Vector2(3.5, 3.5), Vector2(7, 3)), c)
			var t := tr(n)
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
			draw_string_outline(font, q + Vector2(-w * 0.5, 32), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, 7, Color(0.05, 0.06, 0.09))
			draw_string(font, q + Vector2(-w * 0.5, 32), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)
	for o: Variant in others:
		if not is_instance_valid(o) or not o.visible:
			continue
		var q := xf * Vector2(o.global_position.x, o.global_position.z)
		var u: Vector2 = (o.course as Vector2).rotated(_angle()).normalized()
		if not Rect2(Vector2.ZERO, size).has_point(q):
			if full:
				continue
			q = q.clamp(Vector2(9, 9), size - Vector2(9, 9))
		var w := u.orthogonal() * 6.0
		draw_colored_polygon(PackedVector2Array([q + u * 11, q - u * 7 + w, q - u * 3, q - u * 7 - w]), Color(1, 0.85, 0.2))
		draw_polyline(PackedVector2Array([q + u * 11, q - u * 7 + w, q - u * 3, q - u * 7 - w, q + u * 11]), Color(0.05, 0.06, 0.09), 1.5, true)
		if full or q.distance_to(size * 0.5) < size.y:
			draw_string_outline(font, q + Vector2(10, -6), o.peer.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 20 if full else 14, 5, Color(0.05, 0.06, 0.09))
			draw_string(font, q + Vector2(10, -6), o.peer.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 20 if full else 14, Color(1, 0.92, 0.55))
	var f := Vector2(-bus.global_basis.z.x, -bus.global_basis.z.z).rotated(_angle()).normalized()
	var s := f.orthogonal()
	var b := xf * here
	var k := 1.5 if full else 1.0
	draw_colored_polygon(PackedVector2Array([b + f * 14 * k, b - f * 9 * k + s * 9 * k, b - f * 4 * k, b - f * 9 * k - s * 9 * k]), Color(1, 0.32, 0.2))
	draw_polyline(PackedVector2Array([b + f * 14 * k, b - f * 9 * k + s * 9 * k, b - f * 4 * k, b - f * 9 * k - s * 9 * k, b + f * 14 * k]), Color.WHITE, 1.5, true)

func _gui_input(event: InputEvent) -> void:
	if not full:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if _touches.is_empty():
				_moved = 0.0
			_touches[event.index] = event.position
		else:
			if _touches.size() == 1 and _moved < 14.0:
				_tap(event.position)
			_touches.erase(event.index)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_moved += event.relative.length()
		if _touches.size() == 1:
			centre -= event.relative / scale_
		else:
			for o: int in _touches:
				if o != event.index:
					var was: float = (_touches[event.index] as Vector2).distance_to(_touches[o])
					zoom(event.position.distance_to(_touches[o]) / maxf(was, 1.0))
					break
		_touches[event.index] = event.position
		centre = centre.clamp(Vector2.ONE * -world.half, Vector2.ONE * world.half)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(1.15)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(0.87)

func zoom(k: float) -> void:
	scale_ = clampf(scale_ * k, 0.085, 2.0)

func _tap(p: Vector2) -> void:
	var best := 60.0
	var hit := ""
	for n: String in world.places:
		var q: Array = world.places[n]["pos"]
		var d := ((Vector2(q[0], q[1]) - centre) * scale_ + size * 0.5).distance_to(p)
		if d < best:
			best = d
			hit = n
	if hit != "":
		picked.emit(hit)
