class_name Ui
extends RefCounted
## Shared look for the HUD and menus.

const AMBER := Color(1.0, 0.76, 0.2)
const GREEN := Color(0.3, 0.85, 0.5)
const NAVY := Color(0.07, 0.1, 0.16)

static func box(color: Color, radius := 14, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s

static func label(text: String, px: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	return l

static func button(text: String, action: Callable, color := AMBER, px := 24) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 64)
	b.add_theme_font_size_override("font_size", px)
	var ink := NAVY if color.get_luminance() > 0.4 else Color.WHITE
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_stylebox_override("normal", box(color, 12, 10))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.08), 12, 10))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.2), 12, 10))
	b.add_theme_stylebox_override("disabled", box(Color(0.3, 0.33, 0.4), 12, 10))
	b.pressed.connect(action)
	return b
