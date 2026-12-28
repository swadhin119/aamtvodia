class_name Game
extends Node3D
## Game flow: menu, garage, missions, HUD, map and saved progress.

enum Stage {MENU, FREE, TO_START, BOARDING, DRIVING, ALIGHTING, DONE, LINE}

const MISSION_PARCELS := 3
const MISSION_FEE := 30             ## ₹ per parcel
static var VERSION: String = ProjectSettings.get_setting("application/config/version")
const SAVE_PATH := "user://save.json"
## Mission files use timetable minutes; one of those is this many real seconds.
const SECONDS_PER_MINUTE := 12.0
const CRASH_FINE := 100
const SECONDS_PER_PASSENGER := 0.2
const LOOKS := [["Day", "day"], ["Sunset", "sunset"], ["Night", "night"], ["Rain", "rain"], ["Night rain", "night_rain"], ["Day and night", "day"]]
## How far the on-screen wheel turns and how far the phone tilts to full lock, in degrees.
const WHEEL_LOCK := [230.0, 150.0, 105.0]
const TILT_LOCK := [36.0, 26.0, 18.0]
enum {WHEEL, BUTTONS, TILT}
enum {KEY, AUTO}                   ## options["start"]
const LEVELS := ["Low", "Medium", "High", "Ultra"]

var career := Career.new()
var shift: Shift                   ## The career trip under way
var missions: Array = []
var buses: Array = []
var coins := 0
var owned: Array = ["city"]
var selected := "city"
var trial := ""                    ## A bus of the shop that is looked at or driven for free
var paints := {}
var options := {"quality": 1, "sound": true, "fps": false, "language": "en", "look": 0, "horn": 0, "name": "", "steer": 0, "sense": 1, "start": 0, "room": 0}

var world: BusWorld
var sky: SkyRig
var bus: BusController
var traffic: Traffic
var camera: FollowCamera
var ambience: Ambience
var crowd: Crowd
var net: Net
var friends := {}                 ## Player id -> RemoteBus
var stage := Stage.MENU
var mission: Dictionary = {}
var time_left := 0.0
var aboard := 0.0
var crashes := 0
var goal := ""
var busy := false
var route_m := 0.0

var _ui: Control
var _hud: Control
var _menu: Control
var _map_screen: Control
var _dialog: Control
var _cover: ColorRect
var _speed: Label
var _gear: Label
var _title: Label
var _task: Label
var _timer: Label
var _toast: Label
var _fps: Label
var _toast_time := 0.0
var _mini: MapView
var _nav: MapView
var _big: MapView
var _route_edge := -1
var _indoors := 0.0
var _was_dark := false
var _signal_buttons := {}
var _wheel: SteeringWheel
var _tilt := 0.0
var _starting_up := false          ## From taking the seat until the handbrake is released
var _steps: PanelContainer
var _step: Label
var _queue_at := ""
var _queued := -1                  ## Stop of the line whose queue is standing
var _run := 0                      ## Shift of the room this player drives
var _team_paid := true
var _last_at := Vector3.INF
var _pay_line: Label               ## Results of the others, in the report
var _pay_note := ""
var _table: Label
var _call_button: Button
var _loads := 0                    ## Parcels on board or delivered in a mission
var _skip_button: Button           ## Leaves the rest of the parcels at the stop
var _pump_button: Button           ## On the full map
var _yard_button: Button           ## At a fuel station
var cargo: Cargo
var _pump := ""                    ## Fuel station the bus stands at
var _work := {}                    ## What is being done to the bus there: what, have, add, cost, secs, t
var _hose: MeshInstance3D
var _work_sound: AudioStreamPlayer3D
var _warned := {}
var _bay: MeshInstance3D
var _tell := 0.0                   ## Until the next position packet
var _moved_at_once := false
var _arrived := {}
var _status: Label                ## On the multiplayer page
var _games: VBoxContainer
var _games_shown := "-"

func _ready() -> void:
	Strings.install()
	missions = _load("res://data/missions.json").get("missions", []).filter(func(m: Dictionary) -> bool: return m.get("enabled", true))
	Career.install(_load("res://data/career.json"))
	buses = _load("res://data/buses.json").get("buses", [])
	var save := _load(SAVE_PATH)
	coins = int(save.get("coins", 0))
	owned = save.get("owned", ["city"])
	selected = save.get("selected", "city")
	paints = save.get("paints", {})
	career.active = selected   # So that an older save's diesel goes to the bus in use.
	career.from_dict(save.get("career", {}))
	owned = owned.filter(func(id: Variant) -> bool: return id is String and (career.used.has(id) and not model(career.used[id]["model"]).is_empty() or not model(id).is_empty()))
	if owned.is_empty():
		owned = ["city"]
	if not owned.has(selected):
		selected = owned[0]
	career.active = selected
	options.merge(save.get("options", {}), true)
	TranslationServer.set_locale(options["language"])
	Sounds.setup_mixer()
	AudioServer.set_bus_mute(0, not options["sound"])
	sky = SkyRig.new()
	add_child(sky)
	world = BusWorld.new()
	add_child(world)
	sky.set_quality(int(options["quality"]), world)
	camera = FollowCamera.new()
	camera.world = world
	add_child(camera)
	camera.make_current()
	crowd = Crowd.new()
	crowd.world = world
	add_child(crowd)
	cargo = Cargo.new()
	add_child(cargo)
	cargo.moved.connect(_parcel_moved)
	_hose = MeshInstance3D.new()
	_hose.mesh = ImmediateMesh.new()
	_hose.material_override = Mats.std(Color(0.03, 0.03, 0.035), 0.6)
	_hose.visible = false
	add_child(_hose)
	_work_sound = Sounds.spot(self, "pump", Vector3.ZERO, "World", 6.0, 60.0)
	ambience = Ambience.new()
	ambience.world = world
	add_child(ambience)
	net = Net.new()
	add_child(net)
	net.opened.connect(_room_opened)
	net.closed.connect(_room_closed)
	net.joined.connect(_friend_joined)
	net.left.connect(_friend_left)
	net.host_changed.connect(_room_changed)
	net.shift_called.connect(func() -> void: _shift_called())
	_build_bay()
	_build_ui()
	show_menu()

func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"coins": coins, "owned": owned, "selected": selected, "paints": paints, "options": options, "career": career.to_dict()}))

func _notification(what: int) -> void:
	if not is_node_ready() or busy:
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _map_screen.visible:
			toggle_map()
		elif stage == Stage.MENU:
			if _menu.get_meta("page", "home") == "home":
				get_tree().quit()
			else:
				_page("career" if _menu.get_meta("page") in ["bank", "market", "workshop"] else "home")
		elif stage != Stage.DONE:
			toggle_pause()
	elif what == NOTIFICATION_APPLICATION_PAUSED and net.phase != Net.OPEN and stage not in [Stage.MENU, Stage.DONE] and not get_tree().paused:
		toggle_pause()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not event.is_pressed() and event.keycode == KEY_K and is_instance_valid(bus) and bus.key == 2:
		_key_pressed(false)
	if event is InputEventScreenDrag and not _wheel.holds(event.index) and not _on_control(event.position):
		camera.drag(event.relative)
	if not event is InputEventKey or not event.is_pressed() or event.is_echo() or stage in [Stage.MENU, Stage.DONE] or busy:
		return
	match (event as InputEventKey).keycode:
		KEY_C: camera.next_mode()
		KEY_R: recover()
		KEY_M: toggle_map()
		KEY_K: _key_pressed(true)
		KEY_P: bus.set_parking(not bus.parking)
		KEY_L: bus.set_headlights(not bus.headlights)
		KEY_Q: bus.set_signal(-1)
		KEY_E: bus.set_signal(1)
		KEY_ESCAPE: toggle_pause()

func _on_control(p: Vector2) -> bool:
	if not _hud.visible:
		return false
	for c in _hud.get_children():
		if c is HoldButton and c.visible and (c as Control).get_global_rect().grow(20).has_point(p):
			return true
	return _wheel.visible and _wheel.get_global_rect().has_point(p)

# --- Level -----------------------------------------------------------------

func model(id: String) -> Dictionary:
	for b: Dictionary in buses:
		if b["id"] == id:
			return b
	return {}

func bus_spec(id: String) -> Dictionary:
	var u: Dictionary = career.used.get(id, {})
	var s := model(u.get("model", id)).duplicate()
	if s.is_empty():
		return buses[0]
	if not u.is_empty():   # Faded, tired and a little slower
		s.merge({"id": id, "color": u["color"], "gloss": 0.42, "metallic": 0.25, "wear": 0.7 + 0.05 * u["age"], "torque_nm": s["torque_nm"] * (1.0 - 0.015 * u["age"])}, true)
	s.merge(paints.get(id, {}), true)
	return s

## Name with the age of a second-hand bus
func bus_name(id: String) -> String:
	return tr(bus_spec(id)["name"]) + ("  (%d %s)" % [career.age(id), tr("years old")] if career.age(id) > 0 else "")

func bus_worth(id: String) -> int:
	return Career.worth(int(bus_spec(id)["price"]), career.age(id), career.car(id)["condition"])

func repair_price() -> int:
	return Career.repair_price(int(bus_spec(selected)["price"]), career.age())

## The free bus stays, so nobody is ever left without one.
func can_sell(id: String) -> bool:
	return owned.has(id) and owned.size() > 1 and int(bus_spec(id)["price"]) > 0

func sell_bus(id: String) -> void:
	if can_sell(id):
		coins += bus_worth(id)
		_give_up(id)

func _give_up(id: String) -> void:
	owned.erase(id)
	career.drop(id)
	paints.erase(id)
	if selected == id:
		choose_bus(owned[0])
	_save()

## Buys a second-hand offer or a new bus, `on_loan` with a down payment.
func buy_bus(price: int, take: Callable, on_loan: bool) -> bool:
	if owned.size() >= Career.MAX_FLEET:
		return false
	if on_loan:
		if not career.can_finance(price, coins):
			return false
		career.borrow(price - Career.finance(price), 1)
		coins -= Career.finance(price)
	elif coins < price:
		return false
	else:
		coins -= price
	take.call()
	_save()
	return true

func buy_used(o: Dictionary, on_loan: bool) -> bool:
	return buy_bus(o["price"], func() -> void:
		career.add_used(o)
		owned.append(o["id"]), on_loan)

func buy_new(id: String, on_loan: bool) -> bool:
	return not owned.has(id) and buy_bus(int(model(id)["price"]), func() -> void: owned.append(id), on_loan)

func can_drive(m: Dictionary) -> bool:
	return needs_bus(m) == ""

## Name of the bus a mission asks for, or "" if the one in use will do.
func needs_bus(m: Dictionary) -> String:
	var need: String = m.get("required_bus", "Any Coach")
	if need != "Any Coach" and bus_spec(selected)["name"] != need:
		return need
	return "" if int(m["passengers"]) <= int(Bodies.of(bus_spec(selected).get("body", "coach"))["seats"]) else "Bigger bus"

func _spawn(at: Transform3D, cars: int) -> void:
	crowd.queue.clear()
	cargo.reset(null)
	_stop_work()
	_pump = ""
	for f: RemoteBus in friends.values():
		f.queue_free()
	friends = {}
	for n: Node in [bus, traffic]:
		if is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_new_bus(at)
	world.stream_now(at.origin)
	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(world, bus, roundi(cars * SkyRig.QUALITY[sky.quality]["cars"]))
	for v: MapView in [_mini, _nav, _big]:
		v.world = world
		v.traffic = traffic
	crowd.traffic = traffic
	_was_dark = sky.is_dark()

func at_wheel() -> String:
	return trial if trial != "" else selected

## Puts the bus behind the menu in the place of the one that stands there.
func _swap_bus() -> void:
	var s := bus_spec(at_wheel())
	if bus.kind != s.get("body", "coach"):
		var at := bus.global_transform
		remove_child(bus)
		bus.queue_free()
		_new_bus(at)
		_show_off()
	bus.paint(Color(s["color"]), Color(s["accent"]), s["metallic"], s.get("gloss", 0.75))
	bus.set_wear(s.get("wear", 0.6))

## Builds the bus in use and hands it to everything that watches it.
func _new_bus(at: Transform3D) -> void:
	bus = BusController.new()
	add_child(bus)
	bus.setup(world, bus_spec(at_wheel()))
	bus.place(at)
	cargo.reset(bus)
	bus.crashed.connect(_on_crash)
	bus.refused.connect(func(why: String) -> void:
		toast(tr({"engine": "Start the engine first", "parking": "Release the handbrake (P)", "door": "Wait until the door is closed"}[why])))
	bus.set_headlights(sky.is_dark())
	bus.set_probe(SkyRig.QUALITY[sky.quality]["probe"])
	var vp := SubViewport.new()
	vp.size = Vector2i(384, 243)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_nav = MapView.new()
	_nav.round_corners = false
	_nav.size = vp.size
	_nav.scale_ = 0.75
	vp.add_child(_nav)
	bus.attach_nav(vp)
	for v: MapView in [_mini, _nav, _big]:
		v.world = world
		v.bus = bus
	if is_instance_valid(traffic):
		traffic.bus = bus
		_nav.traffic = traffic
	camera.target = bus
	bus.wipers = world.wet > 0.3
	bus.audio.horn_kind = int(options["horn"])
	ambience.bus = bus

## A point beside the bus, on the ground or pavement there.
func _kerb(local: Vector3) -> Vector3:
	var p := bus.global_transform * local
	p.y = world.surface(p.x, p.z) + (0.14 if local.x < -2.0 else 0.02)
	return p

## Place in the queue at the stop where people wait now.
func _in_line(i: int) -> Transform3D:
	var stop := _spot(_queue_at)
	var p := stop * Vector3(-3.1 - 0.25 * (i % 2), 0, -4.6 + i * 0.62)
	p.y = world.surface(p.x, p.z) + 0.14
	return Transform3D(stop.basis * Basis(Vector3.UP, -0.9 + 0.7 * fmod(i * 0.618, 1.0)), p)

func _spot(place: String, back := 0.0) -> Transform3D:
	var p: Dictionary = world.places[place]
	var e: int = p["edge"]
	var s := clampf(p["s"] - back * p["dir"], world.trim(e, false) + 8.0, world.edges[e]["len"] - world.trim(e, true) - 8.0)
	return world.lane_xform(e, s, int(p["dir"]))

func _begin(s: Stage, at: Transform3D, cars: int, look: String, foggy: bool) -> void:
	busy = true
	_cover.visible = true
	_hud.visible = false
	_menu.visible = false
	_map_screen.visible = false
	_clear_dialog()
	get_tree().paused = false
	# Two frames, so the loading cover is really on screen before the heavy work starts.
	await get_tree().process_frame
	await get_tree().process_frame
	world.wet = 1.0 if look.contains("rain") else 0.0
	sky.set_look(look, foggy, 235.0 if s == Stage.MENU else 35.0)
	_spawn(at, cars)
	stage = s
	shift = null
	crashes = 0
	aboard = 0.0
	camera.showroom = s == Stage.MENU
	camera.set_mode(FollowCamera.Mode.CHASE)
	camera.snap()
	_hud.visible = s != Stage.MENU
	_menu.visible = s == Stage.MENU
	camera.at_key = false
	_starting_up = false
	if s != Stage.MENU:
		if int(options["start"]) == KEY:
			bus.park_up()
			_starting_up = true
			camera.set_mode(FollowCamera.Mode.COCKPIT)
			camera.at_key = true
		else:
			bus.start_engine()
	_cover.visible = false
	busy = false

func start_free() -> void:
	net.leave()
	mission = {}
	await _begin(Stage.FREE, _spot("Bhubaneswar Bus Terminal"), 22, LOOKS[int(options["look"])][1], false)
	if int(options["look"]) == LOOKS.size() - 1:
		sky.start_clock(9.0)
	set_goal("")
	bus.set_board("Free Drive")
	toast(tr("Fuel stations are red on the map."))

## Free drive that begins just before a fuel station.
func visit_pump() -> void:
	await start_free()
	bus.place(_spot("City Fuel Pump", 60.0))
	world.stream_now(bus.global_position)
	traffic.clear_near(bus.global_position)
	camera.snap()
	_moved_at_once = true
	_last_at = Vector3.INF
	set_goal("City Fuel Pump")
	toast(tr("Stop inside the marked bay"))

func nearest_pump() -> String:
	var here := Vector2(bus.global_position.x, bus.global_position.z)
	var best := ""
	var far := INF
	for n: String in world.places:
		var p: Dictionary = world.places[n]
		var d := here.distance_to(Vector2(p["pos"][0], p["pos"][1]))
		if p["icon"] == "pump" and d < far:
			best = n
			far = d
	return best

func start_mission(m: Dictionary) -> void:
	net.leave()
	mission = m
	var cars: int = {"Light": 14, "Normal": 22, "Heavy": 30}.get(m.get("traffic", "Normal"), 22)
	var look: String = m.get("time", "day")
	if m.get("weather") == "Rain":
		look = "night_rain" if look == "night" else "rain"
	await _begin(Stage.TO_START, _spot(m["start"], 48.0), cars, look, m.get("weather") == "Fog")
	time_left = float(m["time_limit_minutes"]) * SECONDS_PER_MINUTE
	set_goal(m["start"])
	_queue_at = m["start"]
	crowd.wait_at(mini(int(m["passengers"]), 18), _in_line)
	_loads = 0
	cargo.pile(MISSION_PARCELS, _spot(m["start"]))
	bus.set_board((m["destination"] as String).trim_suffix(" Bus Stand"))
	toast(tr("Stop inside the marked bay"))

func recover() -> void:
	var h := world.nearest(Vector2(bus.global_position.x, bus.global_position.z), 8)
	if h.is_empty():
		return
	var fwd := Vector2(-bus.global_basis.z.x, -bus.global_basis.z.z)
	var x := world.lane_xform(h["edge"], h["s"], 1 if fwd.dot(h["dir"]) >= 0.0 else -1)
	if shift and not shift.over and stage == Stage.LINE:
		shift.resets += 1
	_last_at = Vector3.INF
	traffic.clear_near(x.origin)
	bus.place(x)
	camera.snap()
	_moved_at_once = true
	for f: RemoteBus in friends.values():
		f.become_ghost()

func set_goal(n: String) -> void:
	goal = n
	_route_edge = -1
	for v: MapView in [_mini, _nav, _big]:
		v.goal = n
		v.path = PackedVector2Array()
	_bay.visible = n != ""
	if n != "":
		var x := _spot(n)
		_bay.global_transform = x.translated(Vector3.UP * 0.05)
	_update_route()

func _update_route() -> void:
	if goal == "":
		route_m = 0.0
		return
	var here := Vector2(bus.global_position.x, bus.global_position.z)
	var h := world.nearest(here, 6)
	if h.is_empty():
		return
	var place: Dictionary = world.places[goal]
	var r := world.route(here, Vector2(-bus.global_basis.z.x, -bus.global_basis.z.z), place)
	if r.is_empty():
		return
	var p := world.route_path(r, here, place)
	route_m = 0.0
	for i in range(1, p.size()):
		route_m += p[i].distance_to(p[i - 1])
	for v: MapView in [_mini, _nav, _big]:
		v.path = p

func _on_crash(_impact: float) -> void:
	if stage == Stage.LINE and shift and not shift.over:
		shift.crash()
		career.condition -= clampf(_impact * 0.8, 2.0, 12.0) * (1.0 - Career.COVER if shift.insured else 1.0)
		_fit_bus()
		toast("%s ₹%d" % [tr("Crash! Fine:"), shift.each_fine()])
	elif stage == Stage.FREE:
		toast(tr("Crash!"))
	elif stage in [Stage.TO_START, Stage.BOARDING, Stage.DRIVING]:
		crashes += 1
		toast("%s ₹%d" % [tr("Crash! Fine:"), CRASH_FINE])

func at_stop(n: String) -> bool:
	var rel := _spot(n).affine_inverse() * bus.global_position
	# In a room the buses queue; those behind the first use the same stop.
	var behind := 38.0 if stage == Stage.LINE and net.phase == Net.OPEN else 8.0
	return absf(rel.x) < 2.6 and rel.z > -8.0 and rel.z < behind and absf(bus.current_speed_kmh) < 1.0

func reward() -> int:
	var full := int(mission["reward"])
	return maxi(full / 4, full - crashes * CRASH_FINE) + _loads * MISSION_FEE

func _physics_process(delta: float) -> void:
	if busy or not is_instance_valid(bus):
		return
	world.stream(bus.global_position)
	if net.phase == Net.OPEN:
		_drive_together(delta)
	if stage in [Stage.MENU, Stage.DONE]:
		return
	var p := bus.global_position
	if absf(p.x) > world.half - 60.0 or absf(p.z) > world.half - 60.0 or world.surface(p.x, p.z) < 0.4:
		recover()
		toast(tr("Back on the road"))
	if goal != "" and Engine.get_physics_frames() % 60 == 0:
		_update_route()
	if stage in [Stage.FREE, Stage.LINE]:
		_at_the_pump(delta)
	if stage == Stage.FREE:
		if goal != "" and at_stop(goal):
			if net.phase != Net.OPEN:
				toast(tr("Arrived!"))
			if net.phase != Net.OPEN:
				set_goal("")
			elif not _arrived.has(net.me):
				_arrived[net.me] = true
				toast(tr("Arrived!") if _arrived.size() > 1 else tr("You arrived first!"))
		return
	if stage == Stage.LINE:
		_run_line(delta)
		return
	var total := float(mission["passengers"])
	match stage:
		Stage.TO_START:
			if at_stop(mission["start"]):
				stage = Stage.BOARDING
				bus.set_door(true)
				cargo.begin(0, MISSION_PARCELS)
		Stage.BOARDING:
			if bus.door >= 1.0:
				var was := int(aboard)
				aboard = minf(total, aboard + delta / SECONDS_PER_PASSENGER)
				if int(aboard) != was:
					bus.set_riders(int(aboard))
					crowd.board(_kerb(bus.shape["door"]), _in_line)
				if aboard >= total and not cargo.busy:
					stage = Stage.DRIVING
					bus.set_door(false)
					set_goal(mission["destination"])
					toast(tr("All aboard!"))
		Stage.DRIVING:
			if at_stop(mission["destination"]):
				stage = Stage.ALIGHTING
				bus.set_door(true)
				cargo.begin(_loads, 0)
		Stage.ALIGHTING:
			if bus.door >= 1.0:
				var was := int(aboard)
				aboard = maxf(0.0, aboard - delta / SECONDS_PER_PASSENGER)
				if int(aboard) != was:
					bus.set_riders(int(aboard))
					crowd.alight(_kerb(bus.shape["door"]), _kerb(Vector3(-4.0 - was % 3, 0, -9.0 + was * 0.7)), fmod(was * 0.618, 1.0))
				if aboard <= 0.0 and not cargo.busy:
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
	_map_screen.visible = false
	get_tree().paused = true
	var lines: Array[String] = []
	if won:
		coins += reward()
		_save()
		lines = ["%s: %s" % [tr("Time left"), _clock(time_left)], "%s: %d" % [tr("Crashes"), crashes], "%s: %d   ₹%d" % [tr("Parcels delivered"), _loads, _loads * MISSION_FEE], "%s: ₹%d" % [tr("Earned"), reward()]]
	else:
		lines = [tr("Time ran out.")]
	_show_dialog("Mission complete!" if won else "Mission failed", lines, [
		Ui.button("Play again", start_mission.bind(mission)), Ui.button("Menu", show_menu, Ui.SLATE)])

func toggle_pause() -> void:
	if net.phase == Net.OPEN:   # The others drive on, so nothing stops here; the bus just gets no gas.
		if is_instance_valid(_dialog):
			_clear_dialog()
			_hud.visible = true
			return
		_map_screen.visible = false
		_hud.visible = false
		bus.release_all()
		var names: Array = [_room_line(), profile_name() + "  (%s)" % tr("you")]
		for q: Net.Peer in net.peers.values():
			names.append(q.name)
		_show_dialog("Multiplayer", names, [Ui.button("Resume", toggle_pause, Ui.GREEN), Ui.button("Leave room", show_menu, Ui.SLATE)])
		return
	if get_tree().paused:
		get_tree().paused = false
		_clear_dialog()
		_hud.visible = true
		return
	_map_screen.visible = false
	bus.release_all()
	_hud.visible = false
	get_tree().paused = true
	var again := start_line.bind(shift.index) if stage == Stage.LINE else start_free if mission.is_empty() else start_mission.bind(mission)
	_show_dialog("Paused", [], [Ui.button("Resume", toggle_pause, Ui.GREEN), Ui.button("Restart", again), Ui.button("Menu", show_menu, Ui.SLATE)])

func toggle_map() -> void:
	_map_screen.visible = not _map_screen.visible
	_hud.visible = not _map_screen.visible
	get_tree().paused = _map_screen.visible and net.phase != Net.OPEN
	if _map_screen.visible:
		_pump_button.visible = stage == Stage.FREE and (net.phase != Net.OPEN or net.hosting)
		bus.release_all()
		_big.centre = Vector2(bus.global_position.x, bus.global_position.z)
		_big.scale_ = 0.3

func _clock(s: float) -> String:
	var t := maxi(0, ceili(s))
	return "%d:%02d" % [t / 60, t % 60]

## Glowing outline of the bay to stop in.
func _build_bay() -> void:
	_bay = MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(3.3, 17)
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type spatial; render_mode unshaded, blend_mix, depth_draw_never, cull_disabled; void fragment() { vec2 e = min(UV, 1.0 - UV) * vec2(3.3, 17.0); float b = step(min(e.x, e.y), 0.16); float s = step(0.5, fract(UV.y * 5.0 + TIME * 0.7)) * 0.16; ALBEDO = vec3(0.12, 0.95, 0.45); ALPHA = max(b * 0.95, s); }"
	q.material = m
	_bay.mesh = q
	_bay.visible = false
	_bay.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_bay)

# --- HUD -------------------------------------------------------------------

## One button does it all: key in, hold for the starter, and off again when standing.
func _key_pressed(on: bool) -> void:
	if not is_instance_valid(bus):
		return
	if not on:
		if bus.key == 2:
			bus.turn_key(1)
	elif bus.key == 0:
		bus.turn_key(1)
	elif not bus.train.running:
		bus.turn_key(2)
	elif absf(bus.current_speed_kmh) < 2.0:
		bus.turn_key(0)
	else:
		toast(tr("Stop the bus first"))

func _show_steps() -> void:
	var k: HoldButton = _hud.get_node("key")
	var p: HoldButton = _hud.get_node("parking")
	k.set_caption("KEY" if bus.key == 0 else "STOP" if bus.train.running else "START")
	var n := 1 if bus.key == 0 else 2 if not bus.train.running else 3 if bus.parking else 0
	k.glow = n in [1, 2]
	p.glow = n == 3
	p.tint = Color(0.6, 0.10, 0.08, 0.75) if bus.parking else Color(0.05, 0.08, 0.13, 0.5)
	_steps.visible = n > 0
	if n > 0:
		_step.text = "%d / 3   %s" % [n, tr(["Turn the key: tap KEY", "Hold START until the engine runs", "Release the handbrake: tap P"][n - 1])]
	elif _starting_up:
		_starting_up = false
		camera.at_key = false
		if camera.mode == FollowCamera.Mode.COCKPIT:
			camera.set_mode(FollowCamera.Mode.CHASE)
			camera.snap()
		toast(tr("Ready. Have a safe trip!"))

func toast(text: String) -> void:
	_toast.text = text
	_toast_time = 3.5

func _process(delta: float) -> void:
	if _games:
		_list_games()
	_fps.visible = options["fps"]
	if options["fps"]:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_show_team()
	_skip_button.visible = stage in [Stage.LINE, Stage.BOARDING] and cargo.loading()
	_yard_button.visible = _yard_button.visible and stage in [Stage.FREE, Stage.LINE]
	if busy or not is_instance_valid(bus):
		return
	_indoors = move_toward(_indoors, 1.0 - bus.door * 0.45 if camera.mode == FollowCamera.Mode.COCKPIT and not camera.showroom else 0.0, delta * 5.0)
	ambience.dark = sky.night
	if sky.clock >= 0.0 and sky.is_dark() != _was_dark:
		_was_dark = sky.is_dark()
		bus.set_headlights(_was_dark)
	Sounds.muffle(_indoors)
	Sounds.ear = camera.global_position
	sky.follow(camera, camera.mode == FollowCamera.Mode.COCKPIT and not camera.showroom)
	_steer(delta)
	if not _hud.visible:
		return
	_show_steps()
	_toast_time -= delta
	_toast.modulate.a = clampf(_toast_time * 2.0, 0.0, 1.0)
	_speed.text = str(roundi(absf(bus.current_speed_kmh)))
	for side: int in _signal_buttons:
		(_signal_buttons[side] as Button).modulate = Color(2.2, 1.5, 0.3) if bus.signal_lit and bus.signal_side in [side, 2] else Color.WHITE
	_gear.text = "km/h   %s %s" % [tr("Gear"), bus.gear]
	_timer.visible = stage != Stage.FREE
	var dist := "" if route_m <= 0.0 else "   %.1f km" % (route_m / 1000.0) if route_m > 950.0 else "   %d m" % (roundi(route_m / 10.0) * 10)
	if stage == Stage.FREE:
		_title.text = _work_line() if not _work.is_empty() else tr("Free Drive") if net.phase != Net.OPEN else _room_line()
		_task.text = tr("Explore the whole map") if goal == "" else tr(goal) + dist
		return
	if stage == Stage.LINE:
		_show_line(dist)
		return
	_title.text = tr(mission["name"])
	_timer.text = _clock(time_left)
	_timer.add_theme_color_override("font_color", Color(1, 0.4, 0.35) if time_left < 30.0 else Color.WHITE)
	match stage:
		Stage.TO_START: _task.text = "%s: %s" % [tr("Pick up at"), tr(mission["start"])]
		Stage.BOARDING: _task.text = "%s: %d" % [tr("Loading parcels"), cargo._jobs.size()] if aboard >= float(mission["passengers"]) else "%s %d / %d" % [tr("Boarding"), int(aboard), int(mission["passengers"])]
		Stage.DRIVING: _task.text = tr(mission["destination"]) + dist
		Stage.ALIGHTING: _task.text = "%s: %d" % [tr("Unloading parcels"), cargo._jobs.size()] if aboard <= 0.0 else "%s: %d" % [tr("Getting off"), ceili(aboard)]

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

	var dash := Ui.panel()
	dash.position = Vector2(20, 14)
	dash.custom_minimum_size = Vector2(176, 0)
	var col := Ui.column(-14)
	_speed = Ui.label("0", 60)
	_gear = Ui.label("", 21, Ui.AMBER)
	col.add_child(_speed)
	col.add_child(_gear)
	dash.add_child(col)
	_hud.add_child(dash)
	_table = Ui.label("", 19)
	_table.position = Vector2(22, 140)
	_table.max_lines_visible = 7       # The blinker buttons begin below.
	_table.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_table.add_theme_constant_override("outline_size", 6)
	_table.add_theme_color_override("font_outline_color", Ui.NAVY)
	_hud.add_child(_table)
	var info := Ui.panel()
	info.position = Vector2(210, 14)
	info.custom_minimum_size = Vector2(400, 0)
	var r := Ui.row(26)
	var texts := Ui.column(-4)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = Ui.label("", 19, Color(0.72, 0.80, 0.90))
	_task = Ui.label("", 26)
	texts.add_child(_title)
	texts.add_child(_task)
	_timer = Ui.label("", 42)
	r.add_child(texts)
	r.add_child(_timer)
	info.add_child(r)
	_hud.add_child(info)

	_mini = MapView.new()
	_mini.size = Vector2(216, 186)
	_mini.scale_ = 0.36
	_pin(_mini, Vector2(1, 0), Vector2(-234, 14))
	_mini.mouse_filter = Control.MOUSE_FILTER_STOP
	_mini.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			toggle_map())
	var y := 14.0
	for item: Array in [["Pause", toggle_pause], ["View", func() -> void: camera.next_mode()], ["Reset", recover], ["Lights", func() -> void: bus.set_headlights(not bus.headlights)]]:
		var b := Ui.button(item[0], item[1], Ui.GLASS, 19)
		for st: String in ["normal", "hover", "pressed"]:
			var sb: StyleBoxFlat = b.get_theme_stylebox(st)
			sb.content_margin_left = 6
			sb.content_margin_right = 6
			sb.shadow_size = 0
		b.custom_minimum_size = Vector2(92, 52)
		b.size = Vector2(92, 52)
		_pin(b, Vector2(1, 0), Vector2(-336, y))
		y += 58.0
	_hold("<", Vector2(0, 1), Vector2(24, -164), Vector2(140, 140), "steer_left")
	_hold(">", Vector2(0, 1), Vector2(180, -164), Vector2(140, 140), "steer_right")
	_hold("BRAKE", Vector2(1, 1), Vector2(-320, -144), Vector2(140, 120), "brake", Color(0.6, 0.10, 0.08, 0.6), 28)
	_hold("GO", Vector2(1, 1), Vector2(-164, -204), Vector2(140, 180), "accelerate", Color(0.08, 0.5, 0.24, 0.6), 38)
	_hold("HORN", Vector2(1, 1), Vector2(-320, -226), Vector2(140, 70), "horn")
	_hold("P", Vector2(1, 1), Vector2(-320, -308), Vector2(140, 70), "parking", Color(0.05, 0.08, 0.13, 0.5), 38)
	_hold("KEY", Vector2(1, 1), Vector2(-164, -308), Vector2(140, 92), "key", Color(0.10, 0.20, 0.34, 0.75), 30)
	_steps = Ui.panel(Color(0.05, 0.07, 0.11, 0.88), 18, 8)
	_step = Ui.label("", 28, Ui.AMBER)
	_steps.add_child(_step)
	_steps.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_steps.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_steps.offset_top = -92
	_steps.offset_bottom = -36
	_hud.add_child(_steps)
	for item: Array in [["<<", -1, 24.0], [">>", 1, 180.0]]:
		var s := Ui.button(item[0], func() -> void: bus.set_signal(item[1]), Ui.GLASS, 24)
		s.size = Vector2(140, 48)
		s.custom_minimum_size = s.size
		_pin(s, Vector2(0, 1), Vector2(item[2], -222))
		_signal_buttons[item[1]] = s
	_wheel = SteeringWheel.new(280.0)
	_pin(_wheel, Vector2(0, 1), Vector2(28, -296))
	apply_steering()
	_call_button = Ui.button("Start shift", _pick_line, Ui.GREEN, 24)
	_call_button.size = Vector2(230, 62)
	_pin(_call_button, Vector2(0.5, 0), Vector2(-115, 160))
	_skip_button = Ui.button("Leave the parcels", func() -> void: cargo.skip(), Ui.SLATE, 22)
	_skip_button.size = Vector2(270, 58)
	_pin(_skip_button, Vector2(0.5, 0), Vector2(-135, 160))
	_yard_button = Ui.button("Fuel and workshop", _open_yard, Ui.GREEN, 24)
	_yard_button.size = Vector2(290, 62)
	_pin(_yard_button, Vector2(0.5, 0), Vector2(-145, 230))
	_toast = Ui.label("", 30, Ui.AMBER)
	_toast.add_theme_constant_override("outline_size", 10)
	_toast.add_theme_color_override("font_outline_color", Ui.NAVY)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 112
	_hud.add_child(_toast)

	_build_map_screen()
	_menu = _full(Control.new())
	_ui.add_child(_menu)
	_fps = Ui.label("", 20, Ui.GREEN)
	_fps.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_fps.offset_top = -30
	_ui.add_child(_fps)
	_cover = ColorRect.new()
	_cover.color = Ui.NAVY
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var l := Ui.label("Loading", 40, Ui.AMBER)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cover.add_child(l)
	layer.add_child(_cover)

func _build_map_screen() -> void:
	_map_screen = _full(Control.new())
	_map_screen.visible = false
	_ui.add_child(_map_screen)
	_big = MapView.new()
	_big.full = true
	_big.round_corners = false
	_big.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_big.picked.connect(func(n: String) -> void:
		if stage != Stage.FREE:
			return
		if net.phase == Net.OPEN and not net.hosting:
			toast(tr("The host sets the destination"))
			toggle_map()
			return
		set_goal(n)
		if net.phase == Net.OPEN:
			_arrived = {}
			net.goal = world.places.keys().find(n)
			net.send_info())
	_map_screen.add_child(_big)
	var bar := Ui.panel(Color(0.13, 0.13, 0.15, 0.95), 8, 0)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var r := Ui.row()
	r.add_child(Ui.button("Back", toggle_map, Ui.SLATE, 24))
	var t := Ui.label("Map", 30, Ui.AMBER)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(t)
	r.add_child(Ui.grow())
	var hint := Ui.label("Tap a stop to set a route", 22, Color(0.8, 0.85, 0.9))
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(hint)
	_pump_button = Ui.button("Nearest fuel station", func() -> void: _big.picked.emit(nearest_pump()), Color(0.75, 0.2, 0.15), 22)
	r.add_child(_pump_button)
	r.add_child(Ui.button("+", func() -> void: _big.zoom(1.4), Ui.SLATE, 34))
	r.add_child(Ui.button("-", func() -> void: _big.zoom(0.7), Ui.SLATE, 34))
	bar.add_child(r)
	_map_screen.add_child(bar)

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

func _hold(caption: String, anchor: Vector2, at: Vector2, s: Vector2, action: String, tint := Color(0.05, 0.08, 0.13, 0.5), px := 24) -> void:
	var b := HoldButton.new(caption, s, tint, px)
	b.name = action
	_pin(b, anchor, at)
	b.changed.connect(func(on: bool) -> void:
		if not is_instance_valid(bus):
			return
		if action == "key":
			_key_pressed(on)
		elif action == "parking":
			if on:
				bus.set_parking(not bus.parking)
		else:
			bus.set_touch_action(action, on))

func _clear_dialog() -> void:
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = null

func _show_dialog(title: String, lines: Array, buttons: Array) -> void:
	_clear_dialog()
	_dialog = _full(CenterContainer.new())
	_ui.add_child(_dialog)
	var panel := Ui.panel(Color(0.05, 0.07, 0.11, 0.94), 34, 12)
	var col := Ui.column(14)
	col.add_child(Ui.label(title, 46, Ui.AMBER))
	for l: String in lines:
		col.add_child(Ui.label(l, 27))
	var r := Ui.row()
	for b: Button in buttons:
		r.add_child(b)
	col.add_child(r)
	panel.add_child(col)
	_dialog.add_child(panel)

## Shows the chosen way to steer.
func apply_steering() -> void:
	var way := int(options["steer"])
	var sense := clampi(int(options["sense"]), 0, 2)
	_wheel.visible = way != BUTTONS
	_wheel.follow = way == TILT
	_wheel.lock = deg_to_rad(WHEEL_LOCK[sense])
	_wheel.centre()
	_tilt = 0.0
	for n: String in ["steer_left", "steer_right"]:
		(_hud.get_node(n) as Control).visible = way == BUTTONS
	for side: int in _signal_buttons:   # The indicators sit right above whatever is there.
		var b: Control = _signal_buttons[side]
		b.offset_top = -222.0 if way == BUTTONS else -374.0
		b.offset_bottom = b.offset_top + 48.0

func _steer(delta: float) -> void:
	if int(options["steer"]) == TILT:
		# Gravity runs towards the lower edge of the screen; how far it leans sideways is the turn.
		var g := Input.get_accelerometer()
		var lean := rad_to_deg(atan2(g.x, Vector2(g.y, g.z).length())) if g.length() > 3.0 else 0.0
		lean = signf(lean) * maxf(0.0, absf(lean) - 2.0)
		_tilt = lerpf(_tilt, clampf(lean / TILT_LOCK[clampi(int(options["sense"]), 0, 2)], -1.0, 1.0), 1.0 - exp(-9.0 * delta))
		_wheel.turned = _tilt * _wheel.lock
	bus.wheel = _wheel.value() if _wheel.is_visible_in_tree() else 0.0

# --- Menu ------------------------------------------------------------------

func show_menu() -> void:
	net.leave()
	if stage == Stage.LINE:   # Diesel and dents stay, the fares are lost.
		_save()
	mission = {}
	trial = ""
	var h := world.nearest(Vector2(1400, 70), 3)
	await _begin(Stage.MENU, world.lane_xform(h["edge"], h["s"], 1), 14, "sunset", false)
	set_goal("")
	_show_off()
	_page("home" if options.get("seen", "") == VERSION else "new")   # Once after every update

## The bus as it stands behind the menu
func _show_off() -> void:
	bus.set_board("Puri Express")
	bus.set_headlights(true)
	bus.set_riders(14)
	bus.set_physics_process(false)

func _page(n: String) -> void:
	net.listen(n == "multi")
	if n != "multi" and net.phase == Net.OPENING:
		net.leave()
	_status = null
	_games = null
	_menu.set_meta("page", n)
	camera.look = Vector2.ZERO
	if n != "garage" and trial != "" and stage == Stage.MENU and not busy:
		trial = ""
		_swap_bus()
	for c in _menu.get_children():
		_menu.remove_child(c)
		c.queue_free()
	var shade := TextureRect.new()
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(0, 0, 0, 0.55))
	g.gradient.set_color(1, Color(0, 0, 0, 0.7))
	g.gradient.add_point(0.25, Color(0, 0, 0, 0.0))
	g.gradient.add_point(0.65, Color(0, 0, 0, 0.0))
	g.fill_to = Vector2(0, 1)
	shade.texture = g
	_menu.add_child(_full(shade))
	var frame := MarginContainer.new()
	for m: String in ["left", "right", "top", "bottom"]:
		frame.add_theme_constant_override("margin_" + m, 26)
	_menu.add_child(_full(frame))
	var col := Ui.column(14)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(col)
	var top := Ui.row()
	if n != "home":
		top.add_child(Ui.button("Back", _page.bind("career" if n in ["bank", "market", "workshop"] else "home"), Ui.SLATE, 26, -0.25))
	var title := Ui.label({"home": "ULTIMATE BUS SIMULATOR", "play": "Choose a mission", "garage": "Garage", "settings": "Settings", "multi": "Multiplayer", "career": "Career", "bank": "Bank", "market": "Bus market", "workshop": "Workshop", "new": "What's new"}[n], 48)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	top.add_child(title)
	top.add_child(Ui.grow())
	var purse := Ui.panel(Color(0.04, 0.05, 0.08, 0.85), 12, 6)
	purse.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	purse.add_child(Ui.label("₹ %d" % coins, 32, Ui.AMBER))
	top.add_child(purse)
	col.add_child(top)
	match n:
		"new": _page_new(col)
		"home":
			var tag := Ui.label("v" + VERSION, 22, Color(1, 1, 1, 0.75))
			tag.name = "version"
			col.add_child(tag)
			col.add_child(Ui.grow())
			var r := Ui.row(20)
			var left := GridContainer.new()
			left.columns = 3
			left.size_flags_vertical = Control.SIZE_SHRINK_END
			left.add_theme_constant_override("h_separation", 20)
			left.add_theme_constant_override("v_separation", 12)
			for item: Array in [["What's new", _page.bind("new"), Color(0.80, 0.22, 0.16)], ["Workshop", _page.bind("workshop"), Ui.BLUE], ["Garage", _page.bind("garage"), Ui.BLUE],
					["Settings", _page.bind("settings"), Ui.SLATE], ["हिन्दी" if options["language"] == "en" else "English", _toggle_language, Ui.VIOLET]]:
				left.add_child(_big_button(item[0], item[1], item[2]))
			r.add_child(left)
			r.add_child(Ui.grow())
			var play := _big_button("Play", _page.bind("play"), Ui.AMBER)
			play.custom_minimum_size = Vector2(300, 92)
			play.add_theme_font_size_override("font_size", 48)
			var duo := Ui.column(12)
			duo.size_flags_vertical = Control.SIZE_SHRINK_END
			var multi := _big_button("Multiplayer", _page.bind("multi"), Ui.GREEN)
			multi.custom_minimum_size = Vector2(300, 66)
			var job := _big_button("Career", _page.bind("career"), Ui.CYAN)
			job.custom_minimum_size = Vector2(300, 66)
			duo.add_child(job)
			duo.add_child(multi)
			duo.add_child(play)
			r.add_child(duo)
			col.add_child(r)
		"play": _page_play(col)
		"garage": _page_garage(col)
		"settings": _page_settings(col)
		"multi": _page_multi(col)
		"career": _page_career(col)
		"bank": _page_bank(col)
		"market": _page_market(col)
		"workshop": _page_workshop(col)

func _big_button(t: String, cb: Callable, color: Color) -> Button:
	var b := Ui.button(t, cb, color, 32)
	b.custom_minimum_size = Vector2(210, 76)
	b.size_flags_vertical = Control.SIZE_SHRINK_END
	return b

func _toggle_language() -> void:
	options["language"] = "hi" if options["language"] == "en" else "en"
	TranslationServer.set_locale(options["language"])
	_save()
	_page("home")

## Everything that came with the last updates, one tap away.
func _page_new(col: VBoxContainer) -> void:
	if options.get("seen", "") != VERSION:
		options["seen"] = VERSION
		_save()
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var cards := Ui.row(18)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	for item: Array in [
		["Mini Bus", "A small bus with 25 seats and a roof carrier. The test drive is free.", "Show", try_bus.bind("mini")],
		["Sleeper Coach", "30 berths in two decks and a luggage bay. The test drive is free.", "Show", try_bus.bind("sleeper")],
		["Fuel station", "Eight on the map. Stop in the bay for diesel, oil, tyres, brakes, repairs and a wash.", "Drive there", visit_pump],
		["Parcels", "A porter loads parcels at the stops, in missions and in the career. They pay extra.", "Start shift", start_line.bind(0)],
		["Workshop", "Oil, engine, tyres, brakes and washing for your bus.", "Open", _page.bind("workshop")]]:
		var card := _card(item[0], tr(item[1]), "", "", item[2], item[3], true)
		card.name = "new_" + (item[0] as String).to_lower().replace(" ", "_")
		cards.add_child(card)

func _page_play(col: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var cards := Ui.row(18)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	var free := _card("Free Drive", tr("Explore the whole map"), tr("No timer, no fines"), "", "Drive", start_free, true)
	var look := Ui.button("%s: %s" % [tr("Weather"), tr(LOOKS[int(options["look"])][0])], func() -> void: pass, Ui.SLATE, 22)
	look.pressed.connect(func() -> void:
		options["look"] = (int(options["look"]) + 1) % LOOKS.size()
		look.text = "%s: %s" % [tr("Weather"), tr(LOOKS[int(options["look"])][0])]
		_save())
	free.get_child(0).add_child(look)
	free.get_child(0).move_child(look, free.get_child(0).get_child_count() - 2)
	for m: Dictionary in missions:
		var when: String = {"day": "Day", "sunset": "Sunset", "night": "Night"}.get(m.get("time", "day"), "Day")
		cards.add_child(_card(m["name"], "%s  >  %s" % [tr(m["start"]), tr(m["destination"])],
			"%s   %s   %s\n%d %s" % [tr(m["difficulty"]), tr(m["weather"]), tr(when), int(m["passengers"]), tr("passengers")],
			"%s ₹%d   %s %s" % [tr("Reward"), int(m["reward"]), tr("Time"), _clock(float(m["time_limit_minutes"]) * SECONDS_PER_MINUTE)],
			"Start" if can_drive(m) else "%s: %s" % [tr("Needs"), tr(needs_bus(m))], start_mission.bind(m), can_drive(m)))
	cards.add_child(free)

func _card(title: String, a: String, b: String, c: String, action: String, cb: Callable, enabled: bool) -> PanelContainer:
	var p := Ui.panel(Color(0.04, 0.06, 0.1, 0.86), 20, 10)
	p.custom_minimum_size = Vector2(350, 0)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var col := Ui.column(10)
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	for item: Array in [[title, 30, Ui.AMBER], [a, 22, Color.WHITE], [b, 20, Color(0.72, 0.80, 0.90)], [c, 22, Ui.GREEN]]:
		if item[0] == "":
			continue
		var l := Ui.label(item[0], item[1], item[2])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 310
		col.add_child(l)
	var btn := Ui.button(action, cb, Ui.AMBER, 24)
	btn.disabled = not enabled
	btn.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(btn)
	p.add_child(col)
	return p

func _page_garage(col: VBoxContainer) -> void:
	var mid := Ui.row()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(Ui.grow())
	var p := Ui.panel(Color(0.04, 0.06, 0.1, 0.8), 18, 10)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tools := Ui.column(4)
	tools.custom_minimum_size.x = 330
	var spec := bus_spec(at_wheel())
	if trial != "":
		tools.add_child(Ui.label(bus_name(trial), 32, Ui.AMBER))
	tools.add_child(Ui.label("%s: %d km/h" % [tr("Top speed"), int(spec["max_speed_kmh"])], 24, Ui.GREEN))
	tools.add_child(Ui.label("%s: %d     %s: %d" % [tr("Seats"), bus.seats, tr("Parcels"), int(bus.shape["parcels"])], 20, Color(0.72, 0.80, 0.90)))
	if trial != "":
		_offer(tools, spec)
	var c := Color(spec["color"])
	var sliders: Array[HSlider] = []
	for item: Array in [["Colour", c.h], ["Shade", c.s], ["Brightness", c.v], ["Metallic", spec.get("metallic", 0.6)], ["Gloss", spec.get("gloss", 0.75)]]:
		if trial != "":
			break
		tools.add_child(Ui.label(item[0], 22))
		var s := HSlider.new()
		s.max_value = 1.0
		s.step = 0.01
		s.value = item[1]
		s.custom_minimum_size.y = 40
		tools.add_child(s)
		sliders.append(s)
	for s in sliders:
		s.value_changed.connect(func(_v: float) -> void:
			var n := Color.from_hsv(minf(sliders[0].value, 0.999), sliders[1].value, sliders[2].value)
			paints[selected] = {"color": n.to_html(false), "metallic": sliders[3].value, "gloss": sliders[4].value}
			bus.paint(n, Color(spec["accent"]), sliders[3].value, sliders[4].value))
		s.drag_ended.connect(func(_c: bool) -> void: _save())
	p.add_child(tools)
	mid.add_child(p)
	col.add_child(mid)
	var r := Ui.row(18)
	var shop: Array = buses.map(func(b: Dictionary) -> String: return b["id"]).filter(func(i: String) -> bool: return not owned.has(i))
	var own_body := func(i: String) -> bool: return bus_spec(i).has("body")
	shop = shop.filter(own_body) + shop.filter(func(i: String) -> bool: return not own_body.call(i))   # Other models first
	for id: String in owned + shop:
		var b := bus_spec(id)
		var tag := tr("Selected") if id == selected else tr("Select") if owned.has(id) else "₹%d" % int(b["price"])
		var btn := _big_button("%s   %s" % [bus_name(id), tag], choose_bus.bind(id) if owned.has(id) else try_bus.bind(id), Ui.GREEN if id == at_wheel() else Ui.BLUE if owned.has(id) else Ui.VIOLET)
		btn.name = "bus_" + id
		btn.add_theme_font_size_override("font_size", 26)
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		r.add_child(btn)
	var strip := ScrollContainer.new()
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip.custom_minimum_size.y = 92
	strip.add_child(r)
	col.add_child(strip)

## Price, purchase and test drive of a bus that is not the player's yet
func _offer(tools: VBoxContainer, spec: Dictionary) -> void:
	var price := int(spec["price"])
	tools.add_child(Ui.label("%s: +%d%%" % [tr("Fares"), roundi((float(spec.get("comfort", 1.0)) - 1.0) * 100.0)], 20, Color(0.72, 0.80, 0.90)))
	var go := Ui.button("Test drive (free)", start_free, Ui.AMBER, 26)
	go.name = "test_drive"
	go.custom_minimum_size.y = 70
	tools.add_child(go)
	var buy := Ui.button("%s ₹%d" % [tr("Buy"), price], choose_bus.bind(trial), Ui.GREEN, 26)
	buy.name = "buy"
	buy.custom_minimum_size.y = 70
	buy.disabled = coins < price or owned.size() >= Career.MAX_FLEET
	tools.add_child(buy)
	if coins < price:
		tools.add_child(Ui.label("%s ₹%d" % [tr("Still needed:"), price - coins], 20, Color(1.0, 0.6, 0.45)))
		tools.add_child(Ui.label("Or on a loan: Career > Bus market", 18, Color(0.72, 0.80, 0.90)))

## Shows a bus of the shop in the garage, whatever there is in the purse.
func try_bus(id: String) -> void:
	trial = "" if owned.has(id) else id
	if owned.has(id):
		choose_bus(id)
		return
	_swap_bus()
	_page("garage")

func choose_bus(id: String) -> void:
	if not owned.has(id) and not buy_new(id, false):
		return
	selected = id
	trial = ""
	career.active = id
	_save()
	if stage == Stage.MENU and is_instance_valid(bus):
		_swap_bus()
	if stage == Stage.MENU:
		_page("garage")

func _page_settings(col: VBoxContainer) -> void:
	var centre := CenterContainer.new()
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := Ui.panel(Color(0.04, 0.06, 0.1, 0.88), 26, 10)
	var list := Ui.column(14)
	var g := Ui.row(10)
	g.add_child(_wide("Graphics"))
	for i in LEVELS.size():
		var b := Ui.button(LEVELS[i], func() -> void:
			options["quality"] = i
			sky.set_quality(i, world)
			bus.set_probe(SkyRig.QUALITY[i]["probe"])
			_save()
			_page("settings"), Ui.AMBER if int(options["quality"]) == i else Ui.SLATE, 22)
		b.custom_minimum_size.x = 130
		g.add_child(b)
	list.add_child(g)
	var h := Ui.row(10)
	h.add_child(_wide("Horn"))
	for i in 4:
		var hb := Ui.button(["Air", "Electric", "Low", "Musical"][i], func() -> void:
			options["horn"] = i
			bus.audio.horn_kind = i
			bus.audio.horn(true)
			get_tree().create_timer(0.7).timeout.connect(func() -> void:
				if is_instance_valid(bus):
					bus.audio.horn(false))
			_save()
			_page("settings"), Ui.AMBER if int(options["horn"]) == i else Ui.SLATE, 22)
		hb.custom_minimum_size.x = 130
		h.add_child(hb)
	list.add_child(h)
	for item: Array in [["Steering", "steer", ["Wheel", "Buttons", "Tilt"]], ["Sensitivity", "sense", ["Low", "Medium", "High"]], ["Starting", "start", ["Key", "Auto"]]]:
		var sr := Ui.row(10)
		sr.add_child(_wide(item[0]))
		for i in item[2].size():
			var sb := Ui.button(item[2][i], func() -> void:
				options[item[1]] = i
				apply_steering()
				_save()
				_page("settings"), Ui.AMBER if int(options[item[1]]) == i else Ui.SLATE, 22)
			sb.custom_minimum_size.x = 130
			sr.add_child(sb)
		list.add_child(sr)
	for item: Array in [["Sound", "sound"], ["Show FPS", "fps"]]:
		var r := Ui.row(10)
		r.add_child(_wide(item[0]))
		r.add_child(Ui.button("On" if options[item[1]] else "Off", func() -> void:
			options[item[1]] = not options[item[1]]
			AudioServer.set_bus_mute(0, not options["sound"])
			_save()
			_page("settings"), Ui.GREEN if options[item[1]] else Ui.SLATE, 22))
		list.add_child(r)
	p.add_child(list)
	centre.add_child(p)
	col.add_child(centre)

func _wide(t: String) -> Label:
	var l := Ui.label(t, 28)
	l.custom_minimum_size.x = 190
	return l

# --- Career ----------------------------------------------------------------

func start_line(i: int) -> void:
	net.leave()
	mission = {}
	var stops: Array = Career.lines[i]["stops"]
	await _begin(Stage.LINE, _spot(stops[0], 48.0), 22, career.weather(), false)
	_take_line(i, career.day * 977 + i)

func _take_line(i: int, seed_: int) -> void:
	shift = Shift.new(i, seed_)
	shift.comfort = bus_spec(selected).get("comfort", 1.0)
	shift.insured = career.insured
	shift.seats = bus.seats
	shift.space = bus.shape["parcels"]
	shift.clean = career.clean / 100.0
	cargo.reset(bus)
	bus.parcels = 0
	_warned = {}
	stage = Stage.LINE
	_queued = -1
	_last_at = Vector3.INF
	bus.set_door(false)
	bus.set_riders(0)
	_fit_bus()
	bus.set_board((shift.line["stops"][-1] as String).trim_suffix(" Bus Stand"))
	_next_stop()
	toast(tr("Stop inside the marked bay"))

func _next_stop() -> void:
	set_goal(shift.stop())
	if _queued < 0:
		_line_up()

## People come to the next stop once those of the last one are out of sight.
func _line_up() -> void:
	_queued = shift.at
	_queue_at = shift.stop()
	crowd.wait_at(mini(shift.waiting[shift.at], 18), _in_line)
	cargo.pile(shift._where("from", 0).size(), _spot(_queue_at))

func _run_line(delta: float) -> void:
	if shift == null or shift.over:
		return
	var here := bus.global_position
	if _last_at != Vector3.INF:
		_burn(minf(here.distance_to(_last_at), 2.0))
	_last_at = here
	if shift.at > 0:
		shift.time += delta
	if not shift.doors:
		if _queued != shift.at and here.distance_to(_spot(_queue_at).origin) > 55.0:
			_line_up()
		if at_stop(shift.stop()):
			if _queued != shift.at:
				_line_up()
			var good := shift.arrive()
			bus.set_door(true)
			cargo.begin(shift.to_unload(), shift.to_load())
			if shift.at > 0:
				toast(tr("On time!") if good else tr("Late. Half a star lost"))
			_tell_job()
		return
	if bus.door < 1.0 or not bus.door_open:
		return
	var what := shift.serve(delta)
	match what:
		"off", "on":
			bus.set_riders(shift.aboard())
			if what == "on":
				crowd.board(_kerb(bus.shape["door"]), _in_line)
			else:
				var k := shift.riding[shift.at]
				crowd.alight(_kerb(bus.shape["door"]), _kerb(Vector3(-4.0 - k % 3, 0, -9.0 + (k % 24) * 0.7)), fmod(k * 0.618, 1.0))
		"go":
			if cargo.busy:
				return
			bus.set_door(false)
			shift.depart()
			_tell_job()
			if shift.over:
				_end_line()
			else:
				_next_stop()

## Diesel and wear for the metres driven. Nobody gets stranded: the service van comes for an empty tank or a breakdown.
func _burn(metres: float) -> void:
	var car := career.car()
	car["km"] += metres / 1000.0
	career.roll(metres / 1000.0, world.wet > 0.3, bus.brake_air > 0.5)
	if Engine.get_physics_frames() % 30 == 0:
		_fit_bus()
		_warn()
	if career.tyres <= 0.0:
		var bill := mini(coins, 200)
		coins -= bill
		career.tyres = 25.0
		shift.time += 20.0
		_save()
		toast("%s ₹%d" % [tr("Puncture! A tyre was changed:"), bill])
	if career.condition <= 0.0:
		var bill := mini(coins, 25 * repair_price() + 150)
		coins -= bill
		career.condition = 25.0
		shift.time += 20.0
		_fit_bus()
		_save()
		toast("%s ₹%d" % [tr("Breakdown! The mechanic got the bus going again:"), bill])
	career.fuel -= metres / 1000.0 * Career.PER_KM * float(bus_spec(selected).get("thirst", 1.0))
	if career.fuel <= 0.0:
		var cost := mini(coins, 25 * Career.DIESEL + 150)
		coins -= cost
		career.fuel = 25.0
		_save()
		toast("%s ₹%d" % [tr("Tank empty! The service van brought diesel:"), cost])

func _show_line(dist: String) -> void:
	if shift == null:
		return
	_title.text = _work_line() if not _work.is_empty() else "%s   %d / %d   %s %d%%" % [tr(shift.line["name"]), mini(shift.at + 1, shift.due.size()), shift.due.size(), tr("Diesel"), ceili(career.fuel)]
	_title.add_theme_color_override("font_color", Color(1, 0.45, 0.4) if career.fuel < 15.0 else Color(0.72, 0.80, 0.90))
	if shift.doors and cargo.busy and shift.riding[shift.at] == 0 and (shift.waiting[shift.at] == 0 or shift.aboard() >= shift.seats):
		_task.text = "%s: %d" % [tr("Loading parcels") if cargo.loading() else tr("Unloading parcels"), cargo._jobs.size()]
	elif shift.doors:
		_task.text = "%s: %d" % [tr("Getting off"), shift.riding[shift.at]] if shift.riding[shift.at] > 0 else "%s   %s %d / %d" % [tr("Boarding"), tr("on board"), shift.aboard(), shift.seats]
	else:
		_task.text = tr(shift.stop()) + dist
	var t := shift.left()
	_timer.visible = shift.at > 0
	_timer.text = _clock(t) if t >= 0.0 else "+" + _clock(-t)
	_timer.add_theme_color_override("font_color", Color.WHITE if t > 30.0 else Ui.AMBER if t > -Shift.GRACE else Color(1, 0.4, 0.35))

func _stars(n: float) -> String:
	return "%.1f / 5" % n

func _end_line() -> void:
	var together := net.phase == Net.OPEN
	set_goal("")
	bus.release_all()
	var pay := shift.pay()
	var money := _settle(together)
	var promoted: String = money["promoted"]
	var lines: Array = ["%s: %s     %s: %d     XP +%d" % [tr("Rating"), _stars(shift.stars()), tr("Passengers"), shift.carried, shift.xp()],
		"%s ₹%d   %s ₹%d" % [tr("Fares"), shift.fares, tr("Tips"), shift.tip()] + ("   %s -₹%d" % [tr("Fines"), shift.fine()] if shift.fine() > 0 else "")]
	if not shift.parcels.is_empty():
		lines.append("%s: %d / %d   ₹%d%s" % [tr("Parcels delivered"), shift.delivered(), shift.parcels.size(), shift.freight, "   " + tr("some were damaged") if shift.care < 1.0 else ""])
	var fixed: Array = []
	if money["crew"] > 0:
		fixed.append("%s ₹%d" % [tr("Your drivers earned"), money["crew"]])
	if money["premium"] > 0:
		fixed.append("%s -₹%d" % [tr("Insurance"), money["premium"]])
	if money["emi"] > 0 or money["late"]:
		fixed.append("%s -₹%d%s" % [tr("Loan"), money["emi"], " " + tr("(not paid in full!)") if money["late"] else ""])
	if not fixed.is_empty():
		lines.append("   ".join(fixed))
	lines.append("%s: ₹%d" % [tr("Earned"), pay + money["crew"] - money["premium"] - money["emi"]])
	if money["note"] != "":
		lines.append(money["note"])
	if promoted != "":
		lines.append("%s %s" % [tr("Promoted!"), tr(promoted)])
	if together:
		stage = Stage.FREE      # The room stays open; everybody may drive about until the next shift.
		_team_paid = false
		_hud.visible = false
		_map_screen.visible = false
		var buttons: Array = [Ui.button("Drive on", _close_report, Ui.SLATE)]
		if net.hosting:
			buttons.push_front(Ui.button("Next shift", _pick_line, Ui.GREEN))
		_show_dialog("Shift complete!", lines, buttons)
		_pay_line = Ui.label("", 22, Ui.GREEN)
		_pay_line.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		var col := _dialog.get_child(0).get_child(0)
		col.add_child(_pay_line)
		col.move_child(_pay_line, col.get_child_count() - 2)
		return
	stage = Stage.DONE
	_hud.visible = false
	_map_screen.visible = false
	get_tree().paused = true
	_show_dialog("Shift complete!", lines, [Ui.button("Career", func() -> void:
		await show_menu()
		_page("career")), Ui.button("Menu", show_menu, Ui.SLATE)])

## Everything that is due after a shift: pay, drivers, insurance and the bank.
func _settle(together: bool) -> Dictionary:
	var pay := shift.pay()
	var crew := career.crew_income(owned.size())
	coins += pay + crew
	var promoted := career.book(shift, pay, together)
	var premium := mini(coins, Career.PREMIUM) if shift.insured else 0
	coins -= premium
	var paid := career.pay_emi(coins)
	coins -= paid[0]
	var note := ""
	if career.bank_acts():
		var mine: Array = owned.filter(can_sell)
		mine.sort_custom(func(a: String, b: String) -> bool: return bus_worth(a) > bus_worth(b))
		if not mine.is_empty():
			note = "%s %s" % [tr("The bank took and sold a bus:"), bus_name(mine[0])]
			coins += career.seize(bus_worth(mine[0]))
			_give_up(mine[0])
	elif paid[0] > 0 and career.loan.is_empty():
		note = tr("The loan is paid off!")
	_save()
	return {"promoted": promoted, "crew": crew, "premium": premium, "emi": paid[0], "late": paid[1], "note": note}

func _close_report() -> void:
	_clear_dialog()
	_hud.visible = true

## The host calls a shift for the room.
func _call_shift(i: int) -> void:
	_close_report()
	if net.phase != Net.OPEN or not net.hosting:
		return
	net.call_ = {"line": i, "run": _run % 255 + 1, "seed": randi() & 0xFFFF}
	_shift_called()

func _shift_called() -> void:
	if busy or stage not in [Stage.FREE, Stage.LINE] or net.phase != Net.OPEN or net.call_.is_empty() or _run == int(net.call_["run"]):
		return
	if stage == Stage.LINE and shift and not shift.over:   # The host moved on; what was carried so far still counts.
		_settle(true)
	_run = net.call_["run"]
	_team_paid = true
	get_tree().paused = false
	_map_screen.visible = false
	_close_report()
	var i: int = net.call_["line"]
	# Everybody lines up behind the first stop, in an order all phones agree on.
	var ids: Array = net.peers.keys() + [net.me]
	ids.sort()
	var x := _spot(Career.lines[i]["stops"][0], 48.0 + 15.0 * ids.find(net.me))
	traffic.clear_near(x.origin)
	bus.place(x)
	world.stream_now(x.origin)
	camera.snap()
	_moved_at_once = true
	for f: RemoteBus in friends.values():
		f.become_ghost()
	_take_line(i, int(net.call_["seed"]) + net.me % 100003)
	_tell_job()

func _tell_job() -> void:
	if net.phase != Net.OPEN or not net.career:
		return
	if shift == null:
		net.job = {"rank": career.rank()}
	else:
		net.job = {"line": shift.index, "run": _run, "seed": net.call_.get("seed", 0), "state": 2 if shift.over else 1, "stop": shift.served, "carried": shift.carried, "pay": shift.pay(), "stars": shift.stars(), "rank": career.rank()}
	net.send_job()

## The other players of this shift.
func _mates() -> Array:
	return net.peers.values().filter(func(q: Net.Peer) -> bool: return not q.job.is_empty() and q.job["run"] == _run and q.job["state"] > 0)

func _show_team() -> void:
	var on := net.phase == Net.OPEN and net.career
	_call_button.visible = on and net.hosting and stage == Stage.FREE
	_table.visible = on and _run > 0
	if not on or _run == 0 or shift == null:
		return
	var rows: Array = [[profile_name(), shift.carried, shift.pay(), shift.served, shift.over]]
	var all := shift.over
	var mates := _mates()
	for q: Net.Peer in mates:
		rows.append([q.name, q.job["carried"], q.job["pay"], q.job["stop"], q.job["state"] == 2])
		all = all and q.job["state"] == 2
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2])
	var text := ""
	var sum := 0
	for i in rows.size():
		sum += rows[i][1]
		text += "%d. %s   ₹%d   %d %s   %s\n" % [i + 1, rows[i][0], rows[i][2], rows[i][1], tr("passengers"), tr("done") if rows[i][4] else "%d/%d" % [rows[i][3], shift.due.size()]]
	if _table.text != text:
		_table.text = text
	if all and not _team_paid and not mates.is_empty():
		_team_paid = true
		var bonus := roundi(shift.pay() * career.team_bonus())
		coins += bonus
		career.earned += bonus
		_save()
		_pay_note = "%s ₹%d   (%s %d)" % [tr("Team bonus"), bonus, tr("Team level"), career.team_level()]
		toast(_pay_note)
	if is_instance_valid(_pay_line):
		var note := "%s%s: %d" % [text, tr("Carried together"), sum]
		if not mates.is_empty():
			note += "\n" + (_pay_note if _team_paid else tr("Team bonus when everybody has finished"))
		if rows.size() > 4:
			_pay_line.add_theme_font_size_override("font_size", 17)
		if _pay_line.text != note:
			_pay_line.text = note

func _pick_line() -> void:
	bus.release_all()
	_hud.visible = false
	var driving: Array = _mates().filter(func(q: Net.Peer) -> bool: return q.job["state"] == 1).map(func(q: Net.Peer) -> String: return q.name)
	var lines: Array = ["%s: %s" % [tr("Still driving"), ", ".join(driving)]] if not driving.is_empty() else []
	_show_dialog("Choose a line", lines, [Ui.button("Back", _close_report, Ui.SLATE)])
	var grid := GridContainer.new()
	grid.columns = 2
	for i in Career.lines.size():
		var l: Dictionary = Career.lines[i]
		var b := Ui.button("%s   %.1f km" % [tr(l["name"]), Career.line_km(l)] if career.open_line(i) else "%s: %s" % [tr(l["name"]), tr(Career.rank_name(int(l["rank"])))], _call_shift.bind(i), Ui.AMBER, 22)
		b.name = "line%d" % i
		b.custom_minimum_size.x = 400
		b.disabled = not career.open_line(i)
		grid.add_child(b)
	var col := _dialog.get_child(0).get_child(0)
	col.add_child(grid)
	col.move_child(grid, col.get_child_count() - 2)

func _page_career(col: VBoxContainer) -> void:
	var r := Ui.row(18)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(r)
	var me := Ui.panel(Color(0.04, 0.06, 0.1, 0.9), 18, 10)
	me.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var c := Ui.column(7)
	c.custom_minimum_size.x = 400
	c.add_child(Ui.label(Career.rank_name(career.rank()), 32, Ui.AMBER))
	var next := career.next_xp()
	c.add_child(_bar(1.0 if next < 0 else inverse_lerp(float(Career.ranks[career.rank()]["xp"]), next, career.xp), Ui.AMBER))
	c.add_child(Ui.label("XP %d%s     %s %s" % [career.xp, " / %d" % next if next > 0 else "", tr("Rating"), _stars(career.stars)], 20))
	c.add_child(Ui.label("%s %d     %s %d     %s %d" % [tr("Shift no."), career.day, tr("Passengers"), career.carried, tr("Team level"), career.team_level()], 20, Color(0.72, 0.80, 0.90)))
	c.add_child(_service_row("fuel", false, _page.bind("career")))
	var bad := career.worst()
	var shop := _state_row(tr(SERVICE[bad[0]][0]), bad[1], Ui.GREEN)
	var into := Ui.button("Workshop", _page.bind("workshop"), Ui.BLUE if bad[1] > 25.0 else Color(0.75, 0.2, 0.15), 21)
	into.name = "workshop"
	into.custom_minimum_size = Vector2(170, 52)
	shop.add_child(into)
	c.add_child(shop)
	var hire := Ui.button("%s ₹%d" % [tr("Hire a driver"), career.crew_price()] if career.can_hire() else tr("All drivers hired") if career.crew >= Career.MAX_CREW else "%s (%s: %s)" % [tr("Hire a driver"), tr("Needs"), tr(Career.rank_name(Career.WAGE_RANK))], func() -> void:
		coins -= career.crew_price()
		career.crew += 1
		_save()
		_page("career"), Ui.VIOLET, 18)
	hire.disabled = not career.can_hire() or coins < career.crew_price()
	hire.custom_minimum_size.y = 50
	c.add_child(hire)
	c.add_child(Ui.label("%s: %d / %d     ₹%d %s" % [tr("Drivers"), career.crew, Career.MAX_CREW, career.crew_income(owned.size()), tr("per shift")], 19, Color(0.72, 0.80, 0.90)))
	var doors := Ui.row(10)
	for item: Array in [["%s%s" % [tr("Bank"), "  -₹%d" % career.loan["emi"] if not career.loan.is_empty() else ""], "bank"], [tr("Bus market"), "market"]]:
		var b := Ui.button(item[0], _page.bind(item[1]), Ui.CYAN, 20)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 52
		doors.add_child(b)
	c.add_child(doors)
	me.add_child(c)
	r.add_child(me)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	r.add_child(scroll)
	var cards := Ui.row(16)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	var look: String = {"day": "Day", "sunset": "Sunset", "rain": "Rain", "night": "Night", "night_rain": "Night rain"}[career.weather()]
	for i in Career.lines.size():
		var l: Dictionary = Career.lines[i]
		var names: Array = l["stops"].map(func(n: String) -> String: return tr(n))
		cards.add_child(_card(l["name"], "  >  ".join(names), "%d %s   %.1f km   %s" % [names.size(), tr("stops"), Career.line_km(l), tr(look)], "",
			"Start shift" if career.open_line(i) else "%s: %s" % [tr("Needs"), tr(Career.rank_name(int(l["rank"])))], start_line.bind(i), career.open_line(i)))

# --- Workshop and fuel stations --------------------------------------------

## What can be done to the bus: name, verb, colour, seconds at a station at most
const SERVICE := {"fuel": ["Diesel", "Fill up", Ui.CYAN, 9.0], "oil": ["Engine oil", "Change oil", Ui.AMBER, 6.0], "condition": ["Engine and body", "Repair", Ui.GREEN, 10.0], "tyres": ["Tyres", "New tyres", Ui.GREEN, 8.0], "brakes": ["Brakes", "New brakes", Ui.GREEN, 8.0], "clean": ["Clean", "Wash", Ui.CYAN, 5.0]}

func service_price(what: String, station: bool) -> int:
	match what:
		"fuel": return Career.PUMP if station else Career.DIESEL
		"condition": return repair_price()
	return maxi(1, roundi(Career.PARTS[what][0] * float(bus_spec(selected).get("upkeep", 1.0))))

## [percent to add, ₹] as far as the money goes
func service_deal(what: String, station: bool) -> Array:
	var have: float = career.get(what)
	return Career.top_up(have, service_price(what, station), coins, maxf(have, career.best()) if what == "condition" else 100.0)

func do_service(what: String, station: bool) -> void:
	var deal := service_deal(what, station)
	coins -= deal[1]
	career.set(what, career.get(what) + deal[0])
	_save()
	_fit_bus()

## Career state of the bus put into the machine: pull, grip, brakes, oil lamp and dirt.
func _fit_bus() -> void:
	bus.set_pull(career.pull())
	bus.tread = career.tread()
	bus.bite = career.bite()
	bus.oil_low = career.oil < 15.0
	bus.set_wear(float(bus_spec(selected).get("wear", 0.6)) * lerpf(1.7, 0.75, career.clean / 100.0))

func _warn() -> void:
	for item: Array in [["fuel", 15.0, "Diesel is low. Fuel stations are red on the map."], ["oil", 15.0, "The engine needs oil. Stop at a fuel station."], ["tyres", 15.0, "The tyres are worn out."], ["brakes", 15.0, "The brakes are worn out."]]:
		if career.get(item[0]) < item[1] and not _warned.has(item[0]):
			_warned[item[0]] = true
			toast(tr(item[2]))
			return

func _state_row(text: String, have: float, color: Color) -> HBoxContainer:
	var line := Ui.row(10)
	var side := Ui.column(3)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_child(Ui.label("%s %d%%" % [text, roundi(have)], 21))
	side.add_child(_bar(have / 100.0, color if have > 25.0 else Color(0.95, 0.3, 0.25)))
	line.add_child(side)
	return line

func _service_row(what: String, station: bool, after: Callable) -> HBoxContainer:
	var item: Array = SERVICE[what]
	var deal := service_deal(what, station)
	var line := _state_row(tr(item[0]), career.get(what), item[2])
	var b := Ui.button("%s ₹%d" % [tr(item[1]), deal[1]], func() -> void:
		if station:
			_start_work(what)
		else:
			do_service(what, false)
		after.call(), Ui.BLUE, 19)
	b.name = what
	b.custom_minimum_size = Vector2(190, 52)
	b.disabled = deal[1] < 1
	line.add_child(b)
	return line

func _page_workshop(col: VBoxContainer) -> void:
	_fit_bus()
	var r := Ui.row(18)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(r)
	var c := _panel_column(r, bus_name(selected))
	c.get_parent().size_flags_horizontal = Control.SIZE_FILL
	c.custom_minimum_size.x = 470
	c.add_theme_constant_override("separation", 9)
	for what: String in SERVICE:
		c.add_child(_service_row(what, false, _page.bind("workshop")))
	var sum := 0
	for what: String in SERVICE:
		sum += ceili(((career.best() if what == "condition" else 100.0) - career.get(what)) * service_price(what, false)) if what != "condition" or career.condition < career.best() else 0
	var all := Ui.button("%s ₹%d" % [tr("Everything"), sum], func() -> void:
		for what: String in SERVICE:
			do_service(what, false)
		_page("workshop"), Ui.GREEN, 22)
	all.name = "everything"
	all.disabled = sum < 1 or coins < sum
	c.add_child(all)
	c.add_child(_note("Old oil wears the engine three times as fast. Worn tyres slide, worn brakes stop late, a dirty bus gets fewer tips."))

func _pump_here() -> String:
	if trial != "" or absf(bus.current_speed_kmh) >= 1.0:
		return ""
	for n: String in world.places:
		var p: Dictionary = world.places[n]
		if p["icon"] == "pump" and Vector2(p["pos"][0], p["pos"][1]).distance_to(Vector2(bus.global_position.x, bus.global_position.z)) < 14.0:
			var rel := _spot(n).affine_inverse() * bus.global_position
			if absf(rel.x) < 3.0 and absf(rel.z) < 9.0:
				return n
	return ""

func _at_the_pump(delta: float) -> void:
	if Engine.get_physics_frames() % 10 == 0:
		_pump = _pump_here()
	_yard_button.visible = _pump != "" and _work.is_empty()
	if _work.is_empty():
		return
	if _pump == "":
		_stop_work()
		return
	_work["t"] += delta
	if _work["what"] == "fuel":   # Every litre counts at once; whoever drives off keeps what is in the tank.
		var part := minf(delta / _work["secs"], 1.0 - _work["done"])
		_work["done"] += part
		career.fuel += _work["add"] * part
		_work["owe"] += _work["cost"] * part
		var now_ := mini(floori(_work["owe"] + 0.001), coins)
		coins -= now_
		_work["owe"] -= now_
	if _work["t"] >= _work["secs"]:
		var what: String = _work["what"]
		if what != "fuel":
			do_service(what, true)
		_stop_work()
		_save()
		toast("%s: %d%%" % [tr(SERVICE[what][0]), roundi(career.get(what))])

func _start_work(what: String) -> void:
	var deal := service_deal(what, true)
	if deal[1] < 1 or _pump == "":
		return
	var secs: float = 2.0 + (SERVICE[what][3] - 2.0) * clampf(deal[0] / 80.0, 0.0, 1.0)
	_work = {"what": what, "add": deal[0], "cost": deal[1], "secs": secs, "t": 0.0, "done": 0.0, "owe": 0.0}
	var at: Vector3 = {"fuel": bus.shape["filler"] + Vector3(-0.45, 0, 0.35), "oil": Vector3(-bus.shape["wide"] - 0.5, 0, bus.shape["engine"].z), "condition": Vector3(-bus.shape["wide"] - 0.5, 0, bus.shape["engine"].z), "tyres": Vector3(-bus.shape["wide"] - 0.55, 0, bus.axles[0]), "brakes": Vector3(-bus.shape["wide"] - 0.55, 0, bus.axles[1]), "clean": Vector3(-bus.shape["wide"] - 0.7, 0, 0.4)}[what]
	var p := cargo.ground(bus.global_transform * at, false)
	cargo.stand(p, bus.global_rotation.y - PI * 0.5)
	_work_sound.stream = Sounds.get_wav("pump" if what in ["fuel", "clean"] else "wrench")
	_work_sound.global_position = p + Vector3.UP
	_work_sound.play()
	if what == "fuel":
		_draw_hose()

## From the nearer dispenser down to the ground and up to the filler neck.
func _draw_hose() -> void:
	var place: Dictionary = world.places[_pump]
	var e: Dictionary = world.edges[place["edge"]]
	var x := _spot(_pump)
	var to: Vector3 = bus.global_transform * (bus.shape["filler"] as Vector3)
	var near := Vector3.INF
	for z: float in [4.9, 1.1]:   # Dispensers of the model in tools/build_props.py
		var q := x * Vector3(-(e["half"] + e["walk"] + 5.2 - place["lane"]) + 3.62, 0, z)
		q.y = world.surface(q.x, q.z) + 1.35
		if q.distance_to(to) < near.distance_to(to):
			near = q
	var low := world.surface((near.x + to.x) * 0.5, (near.z + to.z) * 0.5) + 0.12
	var side := (to - near).cross(Vector3.UP).normalized()
	var m: ImmediateMesh = _hose.mesh
	m.clear_surfaces()
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in 21:
		var t := i / 20.0
		var p := near.lerp(to, smoothstep(0.0, 1.0, t))
		p.y = maxf(low, lerpf(near.y, to.y, t) - 5.0 * t * (1.0 - t) * (lerpf(near.y, to.y, t) - low + 0.4))
		var ring: Array = []
		for k in 6:
			ring.append(side * cos(k * TAU / 6.0) * 0.024 + Vector3.UP * sin(k * TAU / 6.0) * 0.024)
		rings.append([p, ring])
	for i in 20:
		for k in 6:
			for c: Array in [[i, k], [i + 1, k], [i + 1, k + 1], [i, k], [i + 1, k + 1], [i, k + 1]]:
				var off: Vector3 = rings[c[0]][1][c[1] % 6]
				m.surface_set_normal(off.normalized())
				m.surface_add_vertex(rings[c[0]][0] + off)
	m.surface_end()
	_hose.visible = true

func _stop_work() -> void:
	_work = {}
	_hose.visible = false
	_work_sound.stop()
	cargo.leave()

func _work_line() -> String:
	return "%s: %s %d%%" % [tr(goal if _pump == "" else _pump), tr(SERVICE[_work["what"]][0]), roundi(career.fuel) if _work["what"] == "fuel" else int(100.0 * _work["t"] / _work["secs"])]

func _open_yard() -> void:
	bus.release_all()
	_hud.visible = false
	_show_dialog(_pump, ["₹ %d" % coins], [Ui.button("Back", _close_report, Ui.SLATE)])
	var list := Ui.column(9)
	list.custom_minimum_size.x = 560
	for what: String in SERVICE:
		list.add_child(_service_row(what, true, _close_report))
	var col := _dialog.get_child(0).get_child(0)
	col.add_child(list)
	col.move_child(list, col.get_child_count() - 2)

func _parcel_moved(on: bool) -> void:
	if stage == Stage.BOARDING:
		_loads += int(on)
		bus.parcels = _loads
	if stage != Stage.LINE or shift == null:
		return
	var got := shift.parcel(on)
	bus.parcels = shift.stowed()
	if got > 0:
		toast("%s +₹%d" % [tr("Parcel delivered"), got])
	_tell_job()

func _page_bank(col: VBoxContainer) -> void:
	var r := Ui.row(18)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(r)
	var c := _panel_column(r, "Loan")
	var soft := Color(0.72, 0.80, 0.90)
	if career.loan.is_empty():
		var most := career.limit()
		var sum := HSlider.new()
		sum.name = "sum"
		sum.min_value = 500
		sum.max_value = most
		sum.step = 100
		sum.value = most / 2
		sum.custom_minimum_size.y = 44
		var shown := Ui.label("", 30)
		c.add_child(shown)
		c.add_child(sum)
		var takes: Array[Button] = []
		for t in Career.TERMS.size():
			var b := Ui.button("", func() -> void:
				if career.borrow(int(sum.value), t):
					coins += int(sum.value)
					_save()
				_page("bank"), Ui.GREEN, 21)
			b.name = "term%d" % t
			takes.append(b)
			c.add_child(b)
		var fresh := func(_v: float) -> void:
			shown.text = "₹%d" % int(sum.value)
			for t in takes.size():
				takes[t].text = "%d %s ₹%d" % [Career.TERMS[t][0], tr("shifts at"), Career.emi(int(sum.value), t)]
		sum.value_changed.connect(fresh)
		fresh.call(0.0)
		c.add_child(_note("%s ₹%d. %s" % [tr("Your limit is"), most, tr("It grows with rank and rating.")]))
	else:
		var l := career.loan
		c.add_child(Ui.label("%s ₹%d" % [tr("Still to pay"), l["left"]], 28))
		c.add_child(_bar(1.0 - float(l["left"]) / l["total"], Ui.GREEN))
		c.add_child(Ui.label("₹%d %s     %s %d" % [l["emi"], tr("per shift"), tr("Shifts left"), career.shifts_left()], 21, soft))
		if l["missed"] > 0:
			c.add_child(Ui.label("%s: %d / %d" % [tr("Missed"), l["missed"], Career.PATIENCE], 22, Color(1, 0.45, 0.4)))
		var price := career.settle_price()
		var b := Ui.button("%s ₹%d" % [tr("Pay off now"), price], func() -> void:
			coins -= price
			career.loan = {}
			_save()
			_page("bank"), Ui.GREEN, 22)
		b.name = "settle"
		b.disabled = coins < price
		c.add_child(b)
	c.add_child(_note("The instalment is taken after every shift. If it is missed three times in a row, the bank sells one of your buses."))
	var safe := _panel_column(r, "Insurance")
	var on := Ui.button("On" if career.insured else "Off", func() -> void:
		career.insured = not career.insured
		_save()
		_page("bank"), Ui.GREEN if career.insured else Ui.SLATE, 24)
	on.name = "insurance"
	safe.add_child(on)
	safe.add_child(Ui.label("₹%d %s" % [Career.PREMIUM, tr("per shift")], 24))
	safe.add_child(_note("Pays 75% of crash fines and of the damage. Counts from the next shift."))
	var sums := _panel_column(r, "Every shift")
	var emi: int = 0 if career.loan.is_empty() else mini(career.loan["emi"], career.loan["left"])
	var premium := Career.PREMIUM if career.insured else 0
	var crew := career.crew_income(owned.size())
	for item: Array in [["Your drivers", crew], ["Insurance", -premium], ["Loan", -emi], ["Total", crew - premium - emi]]:
		var line := Ui.row(10)
		line.add_child(Ui.label(item[0], 23, soft))
		line.add_child(Ui.grow())
		line.add_child(Ui.label("%s₹%d" % ["-" if item[1] < 0 else "", absi(item[1])], 25, Color(1, 0.55, 0.45) if item[1] < 0 else Ui.GREEN if item[1] > 0 else Color.WHITE))
		sums.add_child(line)
	sums.add_child(_note("The fares of your own shift come on top."))

func _page_market(col: VBoxContainer) -> void:
	col.add_child(_note_wide("%s %d. %s" % [tr("Shifts until new offers:"), career.market_left(), tr("A driver with one of your spare buses earns more.")]))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var cards := Ui.row(16)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	for o: Dictionary in career.market(buses):
		var m := model(o["model"])
		cards.add_child(_sale(tr(m["name"]), "%s, %d %s" % [tr("Second-hand"), o["age"], tr("years old")], "%d,000 km   %s %d%%" % [int(o["km"]) / 1000, tr("Bus condition"), int(o["condition"])], m, o["price"], func(on_loan: bool) -> bool: return buy_used(o, on_loan), Color(o["color"]), o["id"]))
	for m: Dictionary in buses:
		if not owned.has(m["id"]):
			cards.add_child(_sale(tr(m["name"]), tr("New"), "0 km   %s 100%%" % tr("Bus condition"), m, int(m["price"]), func(on_loan: bool) -> bool: return buy_new(m["id"], on_loan), Color(m["color"]), m["id"]))
	for id: String in owned:
		var card := _sale_card(bus_name(id), tr("In use") if id == selected else tr("Yours"), "%d km   %s %d%%" % [int(career.car(id)["km"]), tr("Bus condition"), roundi(career.car(id)["condition"])], bus_spec(id), Color(bus_spec(id)["color"]))
		var use := Ui.button("In use" if id == selected else "Drive this bus", func() -> void:
			choose_bus(id)
			_page("market"), Ui.GREEN, 21)
		use.disabled = id == selected
		use.mouse_filter = Control.MOUSE_FILTER_PASS
		card.get_child(0).add_child(use)
		if can_sell(id):
			var sell := Ui.button("%s ₹%d" % [tr("Sell"), bus_worth(id)], func() -> void: pass, Ui.SLATE, 21)
			sell.name = "sell_" + id
			sell.mouse_filter = Control.MOUSE_FILTER_PASS
			sell.pressed.connect(func() -> void:   # Twice, so a slip of the finger sells nothing.
				if sell.has_meta("sure"):
					sell_bus(id)
					_page("market")
				else:
					sell.set_meta("sure", true)
					sell.text = "%s ₹%d" % [tr("Tap again to sell"), bus_worth(id)])
			card.get_child(0).add_child(sell)
		cards.add_child(card)

func _sale_card(title: String, a: String, b: String, m: Dictionary, color: Color) -> PanelContainer:
	var p := Ui.panel(Color(0.04, 0.06, 0.1, 0.88), 18, 10)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var c := Ui.column(8)
	c.mouse_filter = Control.MOUSE_FILTER_PASS
	c.custom_minimum_size.x = 330
	var chip := Panel.new()
	chip.custom_minimum_size.y = 14
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", Ui.box(color, 5))
	c.add_child(chip)
	c.add_child(Ui.label(title, 26, Ui.AMBER))
	c.add_child(Ui.label(a, 21))
	c.add_child(Ui.label(b, 19, Color(0.72, 0.80, 0.90)))
	c.add_child(Ui.label("%d km/h   %s +%d%%   %s %d" % [int(m["max_speed_kmh"]), tr("Fares"), roundi((m.get("comfort", 1.0) - 1.0) * 100.0), tr("Seats"), Bodies.of(m.get("body", "coach"))["seats"]], 19, Color(0.72, 0.80, 0.90)))
	p.add_child(c)
	return p

func _sale(title: String, a: String, b: String, m: Dictionary, price: int, buy: Callable, color: Color, id: String) -> PanelContainer:
	var p := _sale_card(title, a, b, m, color)
	var room := owned.size() < Career.MAX_FLEET
	var cash := Ui.button("%s ₹%d" % [tr("Buy"), price], func() -> void:
		buy.call(false)
		_page("market"), Ui.AMBER, 22)
	cash.name = "buy_" + id
	cash.disabled = coins < price or not room
	var part := price - Career.finance(price)
	var why := "%s ₹%d + ₹%d x %d" % [tr("On loan"), Career.finance(price), Career.emi(part, 1), Career.TERMS[1][0]]
	if not career.loan.is_empty():
		why = tr("One loan at a time")
	elif part > career.limit():
		why = tr("Over your loan limit")
	var owe := Ui.button(why, func() -> void:
		buy.call(true)
		_page("market"), Ui.BLUE, 19)
	owe.name = "loan_" + id
	owe.disabled = not career.can_finance(price, coins) or not room
	for k: Button in [cash, owe]:
		k.mouse_filter = Control.MOUSE_FILTER_PASS
		p.get_child(0).add_child(k)
	return p

func _note_wide(text: String) -> Label:
	var l := _note(text)
	l.add_theme_font_size_override("font_size", 21)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Ui.NAVY)
	return l

func _bar(part: float, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.max_value = 1.0
	b.step = 0.001
	b.value = part
	b.show_percentage = false
	b.custom_minimum_size.y = 12
	b.add_theme_stylebox_override("background", Ui.box(Color(1, 1, 1, 0.14), 6))
	b.add_theme_stylebox_override("fill", Ui.box(color, 6))
	return b

# --- Multiplayer -----------------------------------------------------------

func profile_name() -> String:
	var n := Net.clean_name(str(options.get("name", "")))
	return n if n != "" else "Driver"

func _room_line() -> String:
	return "%s %s   %d %s" % [tr("Room") if net.online else "Wi-Fi", net.code, net.peers.size() + 1, tr("players")]

func _set_profile() -> void:
	var s := bus_spec(selected)
	net.profile.name = profile_name()
	net.profile.color = Color(s["color"])
	net.profile.accent = Color(s["accent"])
	net.profile.metallic = clampf(float(s.get("metallic", 0.6)), 0.0, 1.0)
	net.profile.horn = int(options["horn"])
	net.profile.body = maxi(0, Bodies.NAMES.find(s.get("body", "coach")))

func _page_multi(col: VBoxContainer) -> void:
	var r := Ui.row(18)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var who := _panel_column(r, "Your name")
	var edit := _entry(profile_name() if options.get("name", "") != "" else "", "Driver", 14)
	edit.text_changed.connect(func(t: String) -> void:
		options["name"] = Net.clean_name(t)
		_save())
	who.add_child(edit)
	var look := Ui.button("%s: %s" % [tr("Weather"), tr(LOOKS[int(options["look"])][0])], func() -> void: pass, Ui.SLATE, 22)
	look.pressed.connect(func() -> void:
		options["look"] = (int(options["look"]) + 1) % LOOKS.size()
		look.text = "%s: %s" % [tr("Weather"), tr(LOOKS[int(options["look"])][0])]
		_save())
	who.add_child(look)
	var way := Ui.button("%s: %s" % [tr("Mode"), tr("Career" if options["room"] == 1 else "Free Drive")], func() -> void: pass, Ui.CYAN if options["room"] == 1 else Ui.SLATE, 22)
	way.pressed.connect(func() -> void:
		options["room"] = 1 - int(options["room"])
		_save()
		_page("multi"))
	who.add_child(way)
	who.add_child(_note("Career: the host starts a shift, everybody drives the same line and earns for their own career. If all finish, there is a team bonus.") if options["room"] == 1 else _note("Up to 8 players drive on the same map. The host picks weather and destination. Other traffic is different on every phone."))

	var lan := _panel_column(r, "Same Wi-Fi or hotspot")
	lan.add_child(Ui.button("Host a game", func() -> void:
		_set_profile()
		if net.host_lan():
			net.look = int(options["look"])
			net.career = int(options["room"]) == 1
			_enter_room()
		else:
			_say("Could not open the room"), Ui.GREEN, 24))
	_games = Ui.column(6)
	_games_shown = "-"
	lan.add_child(_games)
	var ip := _entry("", "192.168.", 15)
	ip.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	lan.add_child(ip)
	lan.add_child(Ui.button("Join by address", func() -> void: _join_lan(ip.text.strip_edges()), Ui.BLUE, 22))

	var web := _panel_column(r, "Internet")
	web.add_child(Ui.button("Create a room", func() -> void:
		_set_profile()
		net.host_online()
		net.career = int(options["room"]) == 1
		net.look = int(options["look"])
		_say("Connecting..."), Ui.GREEN, 24))
	var code := _entry("", tr("Room code"), 6)
	web.add_child(code)
	web.add_child(Ui.button("Join room", func() -> void:
		_set_profile()
		if net.join_online(code.text):
			_say("Connecting...")
		else:
			_say("A room code has 6 letters"), Ui.BLUE, 22))
	web.add_child(_note("Uses a free public server. Only your player name, your bus and your shift results are sent, but anyone with the code can see them."))
	col.add_child(r)
	_status = Ui.label("", 28, Ui.AMBER)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_status)

func _panel_column(parent: Control, title: String) -> VBoxContainer:
	var p := Ui.panel(Color(0.04, 0.06, 0.1, 0.88), 18, 10)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var c := Ui.column(12)
	c.custom_minimum_size.x = 330
	c.add_child(Ui.label(title, 28, Ui.AMBER))
	p.add_child(c)
	parent.add_child(p)
	return c

func _entry(text: String, hint: String, longest: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.max_length = longest
	e.custom_minimum_size.y = 56
	e.add_theme_font_size_override("font_size", 26)
	for st: String in ["normal", "focus"]:
		var sb := Ui.box(Color(1, 1, 1, 0.10), 8, 12)
		sb.border_color = Ui.AMBER if st == "focus" else Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		e.add_theme_stylebox_override(st, sb)
	e.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return e

func _note(text: String) -> Label:
	var l := Ui.label(text, 18, Color(0.72, 0.80, 0.90))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 300
	return l

func _say(text: String) -> void:
	if is_instance_valid(_status):
		_status.text = text

func _join_lan(address: String) -> void:
	_set_profile()
	_say("Connecting..." if net.join_lan(address) else "This is not a valid address")

func _list_games() -> void:
	var key := str(net.found.keys()) + str(net.found.values().map(func(v: Array) -> String: return "%s%d" % [v[0], v[1]]))
	if key == _games_shown:
		return
	_games_shown = key
	for c in _games.get_children():
		c.queue_free()
	if net.found.is_empty():
		_games.add_child(_note("Looking for games nearby..."))
	for a: String in net.found.keys().slice(0, 3):
		var b := Ui.button("%s   %d/%d" % [net.found[a][0], net.found[a][1], Net.MAX_PLAYERS], _join_lan.bind(a), Ui.AMBER, 22)
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		_games.add_child(b)

func _room_opened() -> void:
	if net.hosting:
		net.look = int(options["look"])
	_enter_room()

func _look_of(i: int) -> String:
	return LOOKS[clampi(i, 0, LOOKS.size() - 1)][1]

func _enter_room() -> void:
	net.listen(false)
	mission = {}
	_arrived = {}
	busy = true
	_say("Connecting...")
	for i in 90:   # Moments later it is known where the others stand.
		if net.peers.values().all(func(q: Net.Peer) -> bool: return not q.shots.is_empty()):
			break
		await get_tree().process_frame
	busy = false
	if net.phase != Net.OPEN:
		return
	await _begin(Stage.FREE, _free_place(), 18, _look_of(net.look), false)
	if net.phase != Net.OPEN:   # It closed while the map was loading.
		return
	if net.look == LOOKS.size() - 1:
		sky.start_clock(9.0 if net.hosting or net.clock < 0.0 else net.clock)
	bus.set_board(profile_name())
	for id: int in net.peers:
		_friend_joined(id)
	_room_changed()
	net.send_info()
	_run = 0
	if net.career:
		if net.hosting:
			toast(tr("Tap Start shift when everybody is here"))
		elif net.call_.is_empty():
			toast(tr("The host starts the shift"))
		else:
			_shift_called()

## The first spot along the terminal's kerb without another player's bus.
func _free_place() -> Transform3D:
	for i in 12:
		var x := _spot("Bhubaneswar Bus Terminal", i * 15.0)
		var clear := true
		for q: Net.Peer in net.peers.values():
			clear = clear and (q.shots.is_empty() or (q.shots[-1][1] as Vector2).distance_to(Vector2(x.origin.x, x.origin.z)) > 14.0)
		if clear:
			return x
	return _spot("Bhubaneswar Bus Terminal")

func _friend_joined(id: int) -> void:
	if busy or stage not in [Stage.FREE, Stage.LINE] or net.phase != Net.OPEN or friends.has(id):
		return
	var f := RemoteBus.new()
	add_child(f)
	f.setup_remote(world, net, net.peers[id])
	friends[id] = f
	_share_friends()
	toast("%s: %s" % [tr("Joined"), net.peers[id].name])

func _friend_left(id: int) -> void:
	if friends.has(id):
		toast("%s: %s" % [tr("Left"), friends[id].peer.name])
		friends[id].queue_free()
		friends.erase(id)
		_share_friends()

func _share_friends() -> void:
	var list: Array = friends.values()
	traffic.others = list
	for v: MapView in [_mini, _nav, _big]:
		v.others = list

func _room_changed() -> void:
	if busy or stage != Stage.FREE or net.phase != Net.OPEN or net.hosting:
		return
	var names := world.places.keys()
	var to: String = names[net.goal] if net.goal >= 0 and net.goal < names.size() else ""
	if to != goal:
		_arrived = {}
		set_goal(to)
		if to != "":
			toast("%s: %s" % [tr("New destination"), tr(to)])

## The game goes on alone where it is.
func _room_closed(why: String) -> void:
	for id: int in friends.keys():
		_friend_left(id)
	if stage in [Stage.FREE, Stage.LINE] and not busy:
		if is_instance_valid(_dialog):
			_clear_dialog()
			_hud.visible = true
		toast(tr(why))
	else:
		_say(why)

func _drive_together(delta: float) -> void:
	if stage not in [Stage.FREE, Stage.LINE]:
		return
	_tell -= delta
	if _tell <= 0.0:
		_tell = 0.125 if net.online else 0.066
		var flags := int(bus.headlights) | int(bus._was_braking) << 1 | int(bus.signal_side in [-1, 2]) << 2 | int(bus.signal_side in [1, 2]) << 3 | int(bus.door_open) << 4 | int(bus.audio._horn.playing) << 5 | int(bus.wipers) << 6 | int(_moved_at_once) << 7
		_moved_at_once = false
		net.send_state(Vector2(bus.global_position.x, bus.global_position.z), bus.global_rotation.y, bus.current_speed_kmh / 3.6, bus.steer_angle, flags, bus.riders)
	if net.hosting:
		net.clock = sky.clock
	elif net.look == LOOKS.size() - 1 and net.clock >= 0.0 and absf(angle_difference(sky.clock / 24.0 * TAU, net.clock / 24.0 * TAU)) > 0.12:
		sky.start_clock(net.clock)
	for id: int in friends:
		var f: RemoteBus = friends[id]
		f.settle(bus)
		if stage == Stage.FREE and goal != "" and not _arrived.has(id) and absf(f.speed) < 0.5 and f.visible:
			var rel := _spot(goal).affine_inverse() * f.global_position
			if absf(rel.x) < 2.6 and absf(rel.z) < 8.0:
				_arrived[id] = true
				toast("%s %s" % [f.peer.name, tr("arrived first!") if _arrived.size() == 1 else tr("arrived")])
