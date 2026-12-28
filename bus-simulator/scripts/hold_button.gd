class_name HoldButton
extends Control
## Touch button that tracks fingers itself. Godot's Button only follows one finger,
## which would make it impossible to steer and accelerate together.

signal changed(pressed: bool)

var caption := ""
var tint := Color(0.05, 0.08, 0.13, 0.6)
var font_px := 24
var glow := false:      ## Pulses, to show what to press next
	set(v):
		if v != glow:
			glow = v
			queue_redraw()
var _fingers := {}

func _init(p_caption := "", p_size := Vector2(120, 120), p_tint := Color(0.05, 0.08, 0.13, 0.6), px := 24) -> void:
	caption = p_caption
	size = p_size
	custom_minimum_size = p_size
	tint = p_tint
	font_px = px
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func is_held() -> bool:
	return not _fingers.is_empty()

func release() -> void:
	if is_held():
		_fingers.clear()
		_notify()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED]:
		release()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		release()

func _input(event: InputEvent) -> void:
	var inside := false
	var index := 0
	if event is InputEventScreenTouch:
		index = event.index
		inside = event.pressed and get_global_rect().has_point(event.position)
	elif event is InputEventScreenDrag:
		index = event.index
		inside = get_global_rect().has_point(event.position)
	else:
		return
	if not is_visible_in_tree():
		return
	var before := is_held()
	if inside:
		_fingers[index] = true
	else:
		_fingers.erase(index)
	if before != is_held():
		_notify()

func _notify() -> void:
	queue_redraw()
	changed.emit(is_held())

func set_caption(t: String) -> void:
	if t != caption:
		caption = t
		queue_redraw()

func _process(_delta: float) -> void:
	if glow:
		queue_redraw()

func _draw() -> void:
	var c := tint.lightened(0.35) if is_held() else tint
	if glow and not is_held():
		c = tint.lerp(Color(0.95, 0.62, 0.05, 0.9), 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.007))
	var s := Ui.box(c, 22)
	s.set_border_width_all(2)
	s.border_color = Color(1, 1, 1, 0.45)
	draw_style_box(s, Rect2(Vector2.ZERO, size))
	if caption in ["<", ">"]:
		var d := -1.0 if caption == "<" else 1.0
		var m := size * 0.5
		var h := size.y * 0.24
		draw_colored_polygon(PackedVector2Array([m + Vector2(h * d, 0), m + Vector2(-h * 0.7 * d, -h), m + Vector2(-h * 0.7 * d, h)]), Color.WHITE)
		return
	var font := get_theme_default_font()
	var w := font.get_string_size(tr(caption), HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x
	draw_string(font, Vector2((size.x - w) * 0.5, size.y * 0.5 + font_px * 0.36), tr(caption), HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, Color.WHITE)
