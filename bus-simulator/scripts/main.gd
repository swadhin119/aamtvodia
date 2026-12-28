class_name Game
extends Node3D
## Game flow: menu, mission stages, HUD and saved progress.

enum Stage {MENU, FREE, TO_START, BOARDING, DRIVING, ALIGHTING, DONE}

const SAVE_PATH := "user://save.json"
## Mission files use timetable minutes; one of those is this many real seconds.
const SECONDS_PER_MINUTE := 6.0
const CRASH_FINE := 100
const SECONDS_PER_PASSENGER := 0.2

var missions: Array = []
var buses: Array = []
var coins := 0
var owned: Array = ["city"]
var selected := "city"

var world: BusWorld
var bus: BusController
var traffic: Traffic
var camera: FollowCamera
var stage := Stage.MENU
var mission: Dictionary = {}
var time_left := 0.0
var aboard := 0.0
var crashes := 0

var _ui: Control
var _hud: Control
var _menu: Control
var _dialog: Control
var _speed: Label
var _gear: Label
var _title: Label
var _task: Label
var _timer: Label
var _toast: Label
var _toast_time := 0.0
var _map: Minimap

func _ready() -> void:
	missions = _load("res://data/missions.json").get("missions", []).filter(func(m: Dictionary) -> bool: return m.get("enabled", true))
	buses = _load("res://data/buses.json").get("buses", [])
	var save := _load(SAVE_PATH)
	coins = int(save.get("coins", 0))
	owned = save.get("owned", ["city"])
	selected = save.get("selected", "city")
	camera = FollowCamera.new()
	add_child(camera)
	camera.make_current()
	_build_ui()
	show_menu()

func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}

func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"coins": coins, "owned": owned, "selected": selected}))

func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if stage == Stage.MENU:
			get_tree().quit()
		elif stage != Stage.DONE:
			toggle_pause()
	elif what == NOTIFICATION_APPLICATION_PAUSED and stage not in [Stage.MENU, Stage.DONE] and not get_tree().paused:
		toggle_pause()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or stage in [Stage.MENU, Stage.DONE]:
		return
	match (event as InputEventKey).keycode:
		KEY_C: camera.next_mode()
		KEY_R: recover()
		KEY_ESCAPE: toggle_pause()

# --- Level -----------------------------------------------------------------

func bus_spec(id: String) -> Dictionary:
	for b: Dictionary in buses:
		if b["id"] == id:
			return b
	return buses[0]

func can_drive(m: Dictionary) -> bool:
	var need: String = m.get("required_bus", "Any Coach")
	return need == "Any Coach" or bus_spec(selected)["name"] == need

func _load_level(region: String, foggy: bool, cars: int) -> void:
	for n: Node in [world, bus, traffic]:
		if is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	world = BusWorld.new()
	add_child(world)
	world.setup(region, foggy)
	bus = BusController.new()
	add_child(bus)
	bus.setup(bus_spec(selected), -world.side)
	bus.place(_lane(10.0))
	bus.crashed.connect(_on_crash)
	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(world, bus, cars)

func _lane(offset: float) -> Transform3D:
	return world.road_xform(offset, world.side * BusWorld.LANE)

func _start(s: Stage) -> void:
	get_tree().paused = false
	_clear_dialog()
	_menu.visible = false
	_hud.visible = true
	stage = s
	crashes = 0
	aboard = 0.0
	camera.target = bus
	camera.driver_side = -world.side
	camera.set_mode(FollowCamera.Mode.CHASE)
	camera.snap()
	_map.setup(world, bus, traffic)

func start_free() -> void:
	mission = {}
	_load_level("India", false, 10)
	_start(Stage.FREE)
	_map.goal = ""

func start_mission(m: Dictionary) -> void:
	mission = m
	var cars: int = {"Light": 6, "Normal": 10, "Heavy": 16}.get(m.get("traffic", "Normal"), 10)
	_load_level(m.get("region", "India"), m.get("weather", "Clear") == "Fog", cars)
	world.add_stop("start", 70.0, m["start"], Ui.GREEN)
	world.add_stop("end", world.length * 0.8, m["destination"], Ui.AMBER)
	time_left = float(m["time_limit_minutes"]) * SECONDS_PER_MINUTE
	_start(Stage.TO_START)
	_map.goal = "start"
	toast("Stop inside the green box to pick up passengers")

func recover() -> void:
	var o := world.offset_of(bus.global_position)
	traffic.clear_near(o)
	bus.place(_lane(o))
	camera.snap()

func _on_crash(_impact: float) -> void:
	if stage == Stage.FREE:
		toast("Crash!")
	elif stage in [Stage.TO_START, Stage.BOARDING, Stage.DRIVING]:
		crashes += 1
		toast("Crash! Fine: ₹%d" % CRASH_FINE)

func at_stop(key: String) -> bool:
	var rel := _lane(world.stops[key]).affine_inverse() * bus.global_position
	return absf(rel.x) < 2.6 and absf(rel.z) < 7.0 and absf(bus.current_speed_kmh) < 1.0

func reward() -> int:
	var full := int(mission["reward"])
	return maxi(full / 4, full - crashes * CRASH_FINE)

func _physics_process(delta: float) -> void:
	if stage in [Stage.MENU, Stage.DONE]:
		return
	if world.distance_to_road(bus.global_position) > 130.0:
		recover()
		toast("Back on the road")
	if stage == Stage.FREE:
		return
	var total := float(mission["passengers"])
	match stage:
		Stage.TO_START:
			if at_stop("start"):
				stage = Stage.BOARDING
		Stage.BOARDING:
			if at_stop("start"):
				aboard = minf(total, aboard + delta / SECONDS_PER_PASSENGER)
				world.set_crowd("start", 1.0 - aboard / total)
				if aboard >= total:
					stage = Stage.DRIVING
					_map.goal = "end"
					toast("All aboard! Drive to %s" % mission["destination"])
		Stage.DRIVING:
			if at_stop("end"):
				stage = Stage.ALIGHTING
		Stage.ALIGHTING:
			if at_stop("end"):
				aboard = maxf(0.0, aboard - delta / SECONDS_PER_PASSENGER)
				world.set_crowd("end", 1.0 - aboard / total)
				if aboard <= 0.0:
					_finish(true)
	# The clock runs only while driving with passengers.
	if stage == Stage.DRIVING:
		time_left -= delta
		if time_left <= 0.0:
			_finish(false)

func _finish(won: bool) -> void:
	stage = Stage.DONE
	bus.release_all()
	_hud.visible = false
	get_tree().paused = true
	var lines: Array[String] = []
	if won:
		coins += reward()
		_save()
		lines = ["Passengers: %d" % int(mission["passengers"]), "Time left: %s" % _clock(time_left),
			"Crashes: %d" % crashes, "Earned: ₹%d" % reward()]
	else:
		lines = ["Time ran out before %s." % mission["destination"]]
	_show_dialog("Mission complete!" if won else "Mission failed", lines, [
		Ui.button("Play again", start_mission.bind(mission)), Ui.button("Menu", show_menu, Color(0.25, 0.32, 0.45))])

func toggle_pause() -> void:
	if get_tree().paused:
		get_tree().paused = false
		_clear_dialog()
		_hud.visible = true
		return
	bus.release_all()
	_hud.visible = false
	get_tree().paused = true
	var again := start_free if mission.is_empty() else start_mission.bind(mission)
	_show_dialog("Paused", [], [Ui.button("Resume", toggle_pause, Ui.GREEN), Ui.button("Restart", again),
		Ui.button("Menu", show_menu, Color(0.25, 0.32, 0.45))])

func _clock(s: float) -> String:
	var t := maxi(0, ceili(s))
	return "%d:%02d" % [t / 60, t % 60]

# --- UI --------------------------------------------------------------------

func toast(text: String) -> void:
	_toast.text = text
	_toast_time = 3.5

func _process(delta: float) -> void:
	if not _hud.visible:
		return
	_toast_time -= delta
	_toast.modulate.a = clampf(_toast_time * 2.0, 0.0, 1.0)
	_speed.text = str(roundi(absf(bus.current_speed_kmh)))
	_gear.text = "km/h   Gear %s" % bus.gear
	_timer.visible = stage != Stage.FREE
	if stage == Stage.FREE:
		_title.text = "Free drive"
		_task.text = "Explore the road, no time limit"
		return
	_title.text = mission["name"]
	_timer.text = _clock(time_left)
	_timer.add_theme_color_override("font_color", Color(1, 0.4, 0.35) if time_left < 30.0 else Color.WHITE)
	var here := world.offset_of(bus.global_position)
	match stage:
		Stage.TO_START:
			_task.text = "Pick up at %s" % mission["start"]
		Stage.BOARDING:
			_task.text = "Boarding %d / %d" % [int(aboard), int(mission["passengers"])]
		Stage.DRIVING:
			_task.text = "%s   %d m" % [mission["destination"], int(fposmod(world.stops["end"] - here, world.length))]
		Stage.ALIGHTING:
			_task.text = "Passengers getting off: %d left" % ceili(aboard)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_ui = Control.new()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)
	_fit_safe_area()
	get_viewport().size_changed.connect(_fit_safe_area)

	_hud = _full(Control.new())
	_ui.add_child(_hud)
	var dash := PanelContainer.new()
	dash.add_theme_stylebox_override("panel", Ui.box(Color(0.05, 0.08, 0.13, 0.75), 14, 12))
	dash.position = Vector2(20, 16)
	dash.custom_minimum_size = Vector2(190, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -6)
	_speed = Ui.label("0", 52)
	_gear = Ui.label("", 20, Ui.AMBER)
	col.add_child(_speed)
	col.add_child(_gear)
	dash.add_child(col)
	_hud.add_child(dash)

	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", Ui.box(Color(0.05, 0.08, 0.13, 0.75), 14, 12))
	info.position = Vector2(226, 16)
	info.custom_minimum_size = Vector2(430, 0)
	var row := HBoxContainer.new()
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = Ui.label("", 18, Color(0.75, 0.82, 0.92))
	_task = Ui.label("", 24)
	texts.add_child(_title)
	texts.add_child(_task)
	_timer = Ui.label("", 38)
	row.add_theme_constant_override("separation", 24)
	row.add_child(texts)
	row.add_child(_timer)
	info.add_child(row)
	_hud.add_child(info)

	_map = Minimap.new()
	_map.size = Vector2(190, 190)
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pin(_map, Vector2(1, 0), Vector2(-210, 16))

	var small := Vector2(92, 62)
	var y := 16.0
	for item: Array in [["Pause", toggle_pause], ["View", func() -> void: camera.next_mode()], ["Reset", recover]]:
		var b := Ui.button(item[0], item[1], Color(0.05, 0.08, 0.13, 0.75), 20)
		b.custom_minimum_size = small
		b.size = small
		_pin(b, Vector2(1, 0), Vector2(-314, y))
		y += 66.0
	_hold("<", Vector2(0, 1), Vector2(24, -164), Vector2(140, 140), "steer_left")
	_hold(">", Vector2(0, 1), Vector2(180, -164), Vector2(140, 140), "steer_right")
	_hold("BRAKE", Vector2(1, 1), Vector2(-320, -144), Vector2(140, 120), "brake", Color(0.6, 0.12, 0.1, 0.7))
	_hold("GO", Vector2(1, 1), Vector2(-164, -204), Vector2(140, 180), "accelerate", Color(0.1, 0.5, 0.25, 0.7), 34)
	_hold("HORN", Vector2(1, 1), Vector2(-320, -234), Vector2(140, 74), "horn")

	_toast = Ui.label("", 26, Ui.AMBER)
	_toast.add_theme_constant_override("outline_size", 10)
	_toast.add_theme_color_override("font_outline_color", Ui.NAVY)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 120
	_hud.add_child(_toast)

	_menu = _full(Control.new())
	_ui.add_child(_menu)

func _fit_safe_area() -> void:
	var view := get_viewport().get_visible_rect().size
	var left := 0.0
	var right := 0.0
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		if win.x > 0.0 and safe.size.x > 0:
			left = clampf(safe.position.x / win.x, 0.0, 0.1) * view.x
			right = clampf((win.x - safe.end.x) / win.x, 0.0, 0.1) * view.x
	_ui.position = Vector2(left, 0)
	_ui.size = Vector2(view.x - left - right, view.y)

func _full(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _pin(c: Control, anchor: Vector2, at: Vector2) -> void:
	var s := c.size
	_hud.add_child(c)
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = at.x
	c.offset_top = at.y
	c.offset_right = at.x + s.x
	c.offset_bottom = at.y + s.y

func _hold(caption: String, anchor: Vector2, at: Vector2, s: Vector2, action: String,
		tint := Color(0.05, 0.08, 0.13, 0.6), px := 24) -> void:
	var b := HoldButton.new(caption, s, tint, px)
	b.name = action
	_pin(b, anchor, at)
	b.changed.connect(func(on: bool) -> void:
		if is_instance_valid(bus):
			bus.set_touch_action(action, on))

func _clear_dialog() -> void:
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = null

func _show_dialog(title: String, lines: Array, buttons: Array) -> void:
	_clear_dialog()
	_dialog = _full(CenterContainer.new())
	_ui.add_child(_dialog)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Ui.box(Color(0.07, 0.1, 0.16, 0.94), 22, 34))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.add_child(Ui.label(title, 40, Ui.AMBER))
	for l: String in lines:
		col.add_child(Ui.label(l, 24))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	for b: Button in buttons:
		row.add_child(b)
	col.add_child(row)
	panel.add_child(col)
	_dialog.add_child(panel)

func show_menu() -> void:
	get_tree().paused = false
	_clear_dialog()
	stage = Stage.MENU
	_hud.visible = false
	_load_level("India", false, 6)
	bus.set_physics_process(false)
	bus.release_all()
	bus._engine.stop()
	camera.target = null
	camera.fov = 55.0
	camera.orbit_centre = bus.global_position
	_menu.visible = true
	_fill_menu()

func _fill_menu() -> void:
	for c in _menu.get_children():
		c.queue_free()
	var margin := MarginContainer.new()
	for m: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + m, 32)
	_menu.add_child(_full(margin))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	margin.add_child(col)
	var top := HBoxContainer.new()
	var title := Ui.label("Ultimate Bus Simulator", 46)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_constant_override("outline_size", 12)
	title.add_theme_color_override("font_outline_color", Ui.NAVY)
	top.add_child(title)
	var purse := PanelContainer.new()
	purse.add_theme_stylebox_override("panel", Ui.box(Ui.NAVY, 12, 12))
	purse.add_child(Ui.label("₹%d" % coins, 30, Ui.AMBER))
	top.add_child(purse)
	col.add_child(top)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)

	var garage := HBoxContainer.new()
	garage.add_theme_constant_override("separation", 14)
	for b: Dictionary in buses:
		var id: String = b["id"]
		var text: String = b["name"]
		var color := Color(0.16, 0.21, 0.31, 0.95)
		if id == selected:
			text += "  (selected)"
			color = Ui.GREEN
		elif not owned.has(id):
			text += "  Buy ₹%d" % int(b["price"])
		var btn := Ui.button(text, choose_bus.bind(id), color, 22)
		btn.disabled = not owned.has(id) and coins < int(b["price"])
		garage.add_child(btn)
	col.add_child(garage)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 262
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 16)
	scroll.add_child(cards)
	for m: Dictionary in missions:
		cards.add_child(_card(m["name"], "%s to %s" % [m["start"], m["destination"]],
			"%s   %s   %d passengers" % [m["difficulty"], m["weather"], int(m["passengers"])],
			"Reward ₹%d   Time %s" % [int(m["reward"]), _clock(float(m["time_limit_minutes"]) * SECONDS_PER_MINUTE)],
			"Start" if can_drive(m) else "Needs %s" % m["required_bus"], start_mission.bind(m), can_drive(m)))
	cards.add_child(_card("Free Drive", "City loop with traffic", "No timer, no fines", "Practice freely", "Drive", start_free, true))

func _card(title: String, a: String, b: String, c: String, action: String, cb: Callable, enabled: bool) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Ui.box(Color(0.07, 0.1, 0.16, 0.92), 18, 20))
	p.custom_minimum_size = Vector2(390, 0)
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(Ui.label(title, 26, Ui.AMBER))
	var route := Ui.label(a, 18)
	route.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	route.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(route)
	col.add_child(Ui.label(b, 18, Color(0.75, 0.82, 0.92)))
	col.add_child(Ui.label(c, 18, Color(0.75, 0.82, 0.92)))
	var btn := Ui.button(action, cb, Ui.AMBER, 22)
	btn.disabled = not enabled
	col.add_child(btn)
	p.add_child(col)
	return p

func choose_bus(id: String) -> void:
	if not owned.has(id):
		var price := int(bus_spec(id)["price"])
		if coins < price:
			return
		coins -= price
		owned.append(id)
	selected = id
	_save()
	show_menu()
