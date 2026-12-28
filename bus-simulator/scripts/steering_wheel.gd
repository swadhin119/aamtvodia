class_name SteeringWheel
extends Control
## On-screen steering wheel. It follows the finger that took hold of it round its hub, however far that
## finger wanders, and runs back to the middle when let go. Other fingers stay free for the pedals.

const RETURN := 7.0          ## rad/s

var turned := 0.0            ## Radians from the middle, right is positive
var lock := deg_to_rad(270)  ## Where the wheel stops; smaller is more sensitive
var follow := false          ## Only shows what the tilt of the phone does
var _finger := -1
var _last := 0.0
var _tex: Texture2D

func _init(p_size := 270.0) -> void:
	size = Vector2(p_size, p_size)
	custom_minimum_size = size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tex = load("res://assets/tex/wheel_ui.png")

## -1 full left, 1 full right. Fine around the middle.
func value() -> float:
	var v := clampf(turned / lock, -1.0, 1.0)
	return signf(v) * pow(absf(v), 1.25)

func holds(finger: int) -> bool:
	return _finger == finger

func is_held() -> bool:
	return _finger >= 0

func centre() -> void:
	_finger = -1
	turned = 0.0
	queue_redraw()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED]:
		_finger = -1
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		centre()

func _input(event: InputEvent) -> void:
	if follow or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var arm: Vector2 = event.position - get_global_rect().get_center()
		if not event.pressed or event.canceled:
			if event.index == _finger:
				_finger = -1
		elif _finger < 0 and arm.length() < size.x * 0.56:
			_finger = event.index
			_last = arm.angle()
	elif event is InputEventScreenDrag and event.index == _finger:
		var arm: Vector2 = event.position - get_global_rect().get_center()
		if arm.length() < size.x * 0.10:   # Over the hub the angle means nothing.
			_last = INF
			return
		if _last != INF:
			turned = clampf(turned + angle_difference(_last, arm.angle()), -lock, lock)
		_last = arm.angle()

func _process(delta: float) -> void:
	if _finger < 0 and not follow:
		turned = move_toward(turned, 0.0, RETURN * delta)
	if is_visible_in_tree():
		queue_redraw()

func _draw() -> void:
	draw_set_transform(size * 0.5, turned)
	draw_texture_rect(_tex, Rect2(-size * 0.5, size), false, Color(1, 1, 1, 1.0 if is_held() else 0.85))
