class_name Ui
extends RefCounted
## Shared look for the HUD and menus.

const AMBER := Color(1.0, 0.77, 0.08)
const GREEN := Color(0.3, 0.85, 0.5)
const CYAN := Color(0.25, 0.8, 0.95)
const BLUE := Color(0.13, 0.36, 0.80)
const VIOLET := Color(0.42, 0.16, 0.70)
const SLATE := Color(0.27, 0.33, 0.44)
const NAVY := Color(0.05, 0.07, 0.11)
const GLASS := Color(0.04, 0.05, 0.08, 0.72)

static func box(color: Color, radius := 10, pad := 0) -> StyleBoxFlat:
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

## Slanted arcade-style button with a lit edge.
static func button(text: String, action: Callable, color := AMBER, px := 26, slant := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 64)
	b.add_theme_font_size_override("font_size", px)
	var ink := NAVY if color.get_luminance() > 0.4 else Color.WHITE
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.45))
	for st: Array in [["normal", color], ["hover", color.lightened(0.08)], ["pressed", color.darkened(0.25)], ["disabled", Color(0.2, 0.22, 0.28, 0.9)]]:
		var s := box(st[1], 4, 10)
		s.skew = Vector2(slant, 0)
		s.border_width_bottom = 4
		s.border_width_top = 1
		s.border_color = (st[1] as Color).lightened(0.35)
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = 5
		s.content_margin_left = 22
		s.content_margin_right = 22
		b.add_theme_stylebox_override(st[0], s)
	b.pressed.connect(action)
	return b

static func panel(color := GLASS, pad := 14, radius := 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(color, radius, pad))
	return p

static func row(gap := 14) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", gap)
	return r

static func column(gap := 12) -> VBoxContainer:
	var r := VBoxContainer.new()
	r.add_theme_constant_override("separation", gap)
	return r

static func grow() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c
