extends Node
## Plays the real game through its touch input. Run:
##   godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- <mission index | ui | stream | physics | people>
## Multiplayer needs two of them at once, in real time (no --fixed-fps):  net_host lan <file>  and  net_join lan <file>;
## `web` in place of `lan` goes through tests/broker.py on port 9001. The file passes the room code on.

var game: Game
var held := {}
var ticks := 0
var region_fail := false
var crash_total := 0

var path := PackedVector2Array()
var at := 0
var _behind := 0

func _ready() -> void:
	DirAccess.remove_absolute(Game.SAVE_PATH)
	game = load("res://scenes/Main.tscn").instantiate()
	add_child(game)
	while game.busy or game.bus == null:
		await get_tree().process_frame
	game.options["steer"] = Game.BUTTONS   # The autopilot drives with the arrow buttons.
	game.options["start"] = Game.AUTO
	game.apply_steering()
	var arg := OS.get_cmdline_user_args()[0]
	if arg == "ui":
		await _ui_checks()
	elif arg == "physics":
		await _physics_checks()
	elif arg.begins_with("line"):
		var part := arg.trim_prefix("line").split("_")
		await _line_checks(int(part[0]), int(part[1]) if part.size() > 1 else 0, int(part[2]) if part.size() > 2 else 99)
	elif arg == "career":
		await _career_checks()
	elif arg == "bodies":
		await _body_checks()
	elif arg == "people":
		await _people_checks()
	elif arg.begins_with("net_c"):
		await _room_career(arg == "net_chost", OS.get_cmdline_user_args()[1], OS.get_cmdline_user_args()[2])
	elif arg.begins_with("net_"):
		await _net_checks(arg == "net_host", OS.get_cmdline_user_args()[1], OS.get_cmdline_user_args()[2])
	elif arg == "stream":
		await _streaming()
	else:
		await _mission(int(arg))
	print("RESULT %s %s" % [arg, "FAIL" if region_fail else "PASS"])
	get_tree().quit(1 if region_fail else 0)

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	region_fail = region_fail or not ok

func touch(action: String, on: bool) -> void:
	if held.get(action, false) == on:
		return
	held[action] = on
	var b: HoldButton = game._hud.get_node(action)
	var e := InputEventScreenTouch.new()
	e.index = ["steer_left", "steer_right", "accelerate", "brake"].find(action)
	e.position = get_viewport().get_screen_transform() * b.get_global_rect().get_center()
	e.pressed = on
	Input.parse_input_event(e)

func _dump() -> void:
	var b := game.bus
	print("  bus ", b.global_position, " fwd ", -b.global_basis.z, " path ", path.slice(maxi(0, at - 3), at + 8))
	for i in b.get_slide_collision_count():
		print("  touching ", b.to_local(b.get_slide_collision(i).get_position()), " ", b.get_slide_collision(i).get_position(), PhysicsServer3D.body_get_shape_transform(b.get_slide_collision(i).get_collider_rid(), b.get_slide_collision(i).get_collider_shape_index()).origin, " size ", PhysicsServer3D.shape_get_data(PhysicsServer3D.body_get_shape(b.get_slide_collision(i).get_collider_rid(), b.get_slide_collision(i).get_collider_shape_index())))
	for car in game.traffic.cars:
		var r := b.global_transform.affine_inverse() * car.body.global_position
		if car.active and r.length() < 35.0:
			print("  car ", car.kind, " at ", r.round(), " v=", snappedf(car.speed, 0.1), " stuck=", snappedf(car.stuck, 1), " heading=", snappedf(b.global_basis.z.signed_angle_to(car.body.global_basis.z, Vector3.UP), 0.1), " holds=", car.holding)

var dbg := []
func _press(n: String, on: bool) -> void:
	_finger(5, (game._hud.get_node(n) as Control).get_global_rect().get_center(), on)

func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await get_tree().physics_frame

## Key, starter, handbrake: nothing moves before all three are done, through the buttons on the screen.
func _key_checks() -> void:
	game.options["start"] = Game.KEY
	await game.start_free()
	var b := game.bus
	var from := b.global_position
	check(b.key == 0 and b.parking and not b.train.running and game.camera.mode == FollowCamera.Mode.COCKPIT, "the drive begins in the driver's seat, key out, handbrake on")
	await _wait(0.1)
	check(game._steps.visible and game._hud.get_node("key").glow, "the key button is pointed out")
	touch("accelerate", true)
	await _wait(1.0)
	check(b.global_position.distance_to(from) < 0.05 and game._toast.text == tr("Start the engine first"), "no engine, no movement")
	touch("accelerate", false)
	_press("key", true)
	await _wait(0.1)
	_press("key", false)
	await _wait(0.6)
	check(b.key == 1 and not b.train.running and b._key.visible and b._tell[0].albedo_color.r > 1.0, "first tap: key on, battery lamp lit")
	_press("key", true)
	await _wait(0.4)
	_press("key", false)
	await _wait(1.5)
	check(b.key == 1 and not b.train.running, "letting go of the starter too early does not start it")
	_press("key", true)
	await _wait(1.6)
	check(b.train.running and b.key == 2, "holding it does")
	_press("key", false)
	await _wait(0.5)
	check(b.key == 1 and b.train.running and b.train.rpm > 500.0, "the key springs back, the engine idles (%d rpm)" % int(b.train.rpm))
	touch("accelerate", true)
	await _wait(1.0)
	check(b.global_position.distance_to(from) < 0.05, "the handbrake holds")
	touch("accelerate", false)
	_press("parking", true)
	await _wait(0.1)
	_press("parking", false)
	await _wait(0.2)
	check(not b.parking and game.camera.mode == FollowCamera.Mode.CHASE and not game._steps.visible, "handbrake off: outside view, ready")
	touch("accelerate", true)
	await _wait(3.0)
	check(b.current_speed_kmh > 5.0, "now it drives (%.0f km/h)" % b.current_speed_kmh)
	_press("key", true)
	await _wait(0.1)
	_press("key", false)
	check(b.train.running, "the engine cannot be switched off while driving")
	touch("accelerate", false)
	_press("parking", true)
	await _wait(0.1)
	_press("parking", false)
	await _wait(4.0)
	_press("key", true)
	await _wait(0.1)
	_press("key", false)
	check(absf(b.current_speed_kmh) < 0.1 and b.key == 0 and not b.train.running, "handbrake stops it, the key switches it off")
	for n: String in ["key", "parking", "horn", "brake", "accelerate"]:
		for m: String in ["key", "parking", "horn", "brake", "accelerate"]:
			if n < m:
				check(not (game._hud.get_node(n) as Control).get_global_rect().intersects((game._hud.get_node(m) as Control).get_global_rect()), "%s and %s do not overlap" % [n, m])
	game.options["start"] = Game.AUTO

func _ui_checks() -> void:
	await _key_checks()
	await game.start_free()
	for i in 5:
		await get_tree().physics_frame
	var from := game.bus.global_position
	var fwd := -game.bus.global_basis.z
	touch("accelerate", true)
	touch("steer_right", true)
	for i in 120:
		await get_tree().physics_frame
	check(game.bus._touch["accelerate"] and game.bus._touch["steer_right"], "two fingers register together")
	check((game.bus.global_position - from).dot(fwd) > 1.5, "bus moves nose first (%.1f m)" % (game.bus.global_position - from).dot(fwd))
	check(game.bus.global_basis.x.dot(fwd) < -0.02 or (-game.bus.global_basis.z).cross(fwd).y > 0.02, "right button turns right")
	touch("steer_right", false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(game.bus._touch["accelerate"] and not game.bus._touch["steer_right"], "lifting one finger keeps the other")
	touch("accelerate", false)
	var here := game.world.nearest(Vector2(1440, 700), 3)
	await _wheel_checks(here)
	game.bus.place(game.world.lane_xform(here["edge"], here["s"], 1))
	game.traffic.set_physics_process(false)
	game.traffic.clear_near(game.bus.global_position)
	game.world.stream_now(game.bus.global_position)
	touch("brake", true)
	for i in 400:
		await get_tree().physics_frame
	check(game.bus.gear == "R", "holding brake selects reverse (%s, %.1f km/h)" % [game.bus.gear, game.bus.current_speed_kmh])
	if game.bus.gear != "R":
		_dump()
	touch("brake", false)
	game.toggle_pause()
	check(get_tree().paused, "pause")
	game.toggle_pause()
	check(not get_tree().paused, "resume")
	# Ram a building: must stop, not pass through, and report a crash.
	game.bus.crashed.connect(func(_i: float) -> void: crash_total += 1)
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(20, 6, 2)
	wall.add_child(cs)
	game.bus.place(game.world.lane_xform(here["edge"], here["s"], 1))
	add_child(wall)
	wall.global_transform = game.bus.global_transform.translated_local(Vector3(0, 3, -40))
	held.clear()
	touch("accelerate", true)
	for i in 600:
		await get_tree().physics_frame
	check(crash_total == 1 and absf(game.bus.current_speed_kmh) < 2.0, "wall stops the bus with one crash (%d)" % crash_total)
	check(wall.to_local(game.bus.global_position).z > 6.0, "no tunnelling")
	game.toggle_map()
	check(game._big.is_visible_in_tree() and get_tree().paused, "full map opens")
	game._big.picked.emit("Alpine Village")
	check(game.goal == "Alpine Village" and game.route_m > 1000.0 and game._big.path.size() > 100, "map tap sets a GPS route (%d m)" % int(game.route_m))
	game.toggle_map()
	check(game._hud.visible and not get_tree().paused, "map closes")
	for q in 4:
		game.sky.set_quality(q, game.world)
	for l: Array in Game.LOOKS:
		game.sky.set_look(l[1])
	for i in 4:
		game.camera.next_mode()
		await get_tree().physics_frame
	check(not game.can_drive(game.missions[1]), "alpine mission locked for City Coach")
	game.coins = 1200
	game.choose_bus("torque")
	check(game.coins == 200 and game.can_drive(game.missions[1]), "buying the coach unlocks it")
	check(game._load(Game.SAVE_PATH).get("selected") == "torque", "progress saved")

## Numbers a real 13 t coach should roughly match, plus the sound layers that must follow them.
func _physics_checks() -> void:
	await game.start_free()
	game.set_physics_process(false)
	game.traffic.set_physics_process(false)
	for car in game.traffic.cars:
		game.traffic._park(car)
	var b := game.bus
	var best := {}
	for e in game.world.edges.size():   # The longest level straight.
		var ed: Dictionary = game.world.edges[e]
		if best.is_empty() or ed["len"] > game.world.edges[best["e"]]["len"]:
			if ed["kind"] == "highway":
				best = {"e": e}
	b.place(game.world.lane_xform(best["e"], 30.0, 1))
	game.world.stream_now(b.global_position)
	b._touch["accelerate"] = true
	var t40 := 0.0
	var gears := {}
	var loud := 0
	for i in 60 * 40:
		await get_tree().physics_frame
		gears[b.train.gear] = true
		if b.current_speed_kmh < 40.0:
			t40 += 1.0 / 60.0
		else:
			break
	check(t40 > 7.0 and t40 < 22.0, "0-40 km/h takes %.1f s" % t40)
	check(gears.size() >= 3, "gearbox works through its gears %s" % [gears.keys()])
	for p in b.audio._on + b.audio._off:
		loud += int(p != null and p.playing)
	check(loud > 0 and loud < 5, "engine blends neighbouring loops only (%d)" % loud)
	b._touch["accelerate"] = false
	b.place(game.world.lane_xform(best["e"], 30.0, 1))
	b.current_speed_kmh = 45.0
	b.train.gear = 4
	var v := b.current_speed_kmh
	var trace := []
	for i in 120:
		await get_tree().physics_frame
		if i % 20 == 0:
			trace.append("%.1f/g%d/%dcol" % [b.current_speed_kmh, b.train.gear, b.get_slide_collision_count()])
	print("coast ", trace)
	check(v - b.current_speed_kmh > 0.8 and v - b.current_speed_kmh < 14.0, "coasting in gear slows gently (%.1f km/h in 2 s)" % (v - b.current_speed_kmh))
	var stops := []
	for wet: float in [0.0, 1.0]:
		game.world.wet = wet
		b.place(game.world.lane_xform(best["e"], 30.0, 1))
		b.current_speed_kmh = 50.0
		b.train.gear = 4
		var from := b.global_position
		b._touch["brake"] = true
		var dip := 0.0
		while b.current_speed_kmh > 0.5:
			await get_tree().physics_frame
			dip = minf(dip, b._spring.y)
		b._touch["brake"] = false
		stops.append(b.global_position.distance_to(from))
		check(dip < -0.01, "nose dives under braking (%.3f rad)" % dip)
	check(stops[0] > 15.0 and stops[0] < 30.0 and stops[1] > stops[0] + 0.5, "50 km/h stops in %.1f m dry, %.1f m wet" % stops)
	b._touch["accelerate"] = true
	b.set_door(true)
	for i in 100:
		await get_tree().physics_frame
	check(absf(b.current_speed_kmh) < 0.1 and b.door == 1.0, "bus stays put while the door is open")
	b._touch["accelerate"] = false
	b.set_door(false)
	b.set_signal(1)
	await get_tree().physics_frame
	check(b.signal_lit, "indicator lights")
	# Full lock at walking pace: the outer corner of a real 12 m coach needs about 21-24 m from kerb to kerb.
	game.world.wet = 0.0
	var open := game._spot("Bhubaneswar Bus Terminal")
	b.place(open)
	game.world.stream_now(b.global_position)
	b.collision_mask = 0
	b.wheel = 1.0
	b._touch["accelerate"] = true
	var spin := 0.0
	var lo := Vector2.INF
	var hi := -Vector2.INF
	var last_yaw := b.rotation.y
	for i in 60 * 40:
		b.wheel = 1.0
		b._touch["accelerate"] = b.current_speed_kmh < 10.0
		await get_tree().physics_frame
		spin += absf(angle_difference(last_yaw, b.rotation.y))
		last_yaw = b.rotation.y
		if b.steer_angle > deg_to_rad(49):
			var front := b.global_transform * Vector3(-1.2, 0, -5.9)
			lo = lo.min(Vector2(front.x, front.z))
			hi = hi.max(Vector2(front.x, front.z))
		if spin > TAU * 1.3:
			break
	b.collision_mask = 1
	b.wheel = 0.0
	b._touch["accelerate"] = false
	check(spin > TAU * 1.25 and hi.x - lo.x > 14.0 and hi.x - lo.x < 24.0, "turning circle %.1f m" % (hi.x - lo.x))
	check(game.world.potholes.size() > 100, "potholes loaded")
	# The moving clock reaches night and back.
	var seen := {}
	for h in 24:
		game.sky.start_clock(h)
		seen[game.sky.is_dark()] = true
	check(seen.size() == 2, "day and night both happen")

## Jumps across the whole map: only what is near may stay loaded, and coming back must rebuild it.
func _streaming() -> void:
	game.set_physics_process(false)  # The game would keep streaming around the parked bus.
	var w := game.world
	var names: Array = w.places.keys()
	var first := 0
	var most := 0
	var nodes_first := 0
	for lap in 2:
		for n: String in names:
			w.stream_now(game._spot(n).origin)
			for i in 30:
				w.stream(game._spot(n).origin)
				await get_tree().process_frame
			most = maxi(most, w.chunks.size())
			if n == names[0]:
				if lap == 0:
					first = w.chunks.size()
					nodes_first = w.get_child_count()
				else:
					check(w.chunks.size() == first and w.get_child_count() == nodes_first, "returning rebuilds the same area (%d chunks, %d nodes)" % [first, nodes_first])
	check(first > 0 and most < 40, "loaded chunks stay few (max %d of 900)" % most)
	for ch: Vector2i in w.chunks:
		check(w._gap(ch, game._spot(names[-1]).origin) < w.radius + 130.0, "chunk %s is near" % ch) if w._gap(ch, game._spot(names[-1]).origin) >= w.radius + 130.0 else null

func _mission(index: int) -> void:
	var m: Dictionary = game.missions[index]
	if index == 1:
		game.coins = 1000
		game.choose_bus("torque")
	var before := game.coins
	await game.start_mission(m)
	game.bus.crashed.connect(func(i: float) -> void:
		print("crash %.1f m/s at tick %d, stage %d" % [i, ticks, game.stage])
		_dump())
	var worst := 0.0
	var slow := 0
	var mem := 0.0
	while game.stage != Game.Stage.DONE and ticks < 60 * 700:
		_autopilot()
		var h := game.world.nearest(Vector2(game.bus.global_position.x, game.bus.global_position.z), 1)
		if not h.is_empty():
			worst = maxf(worst, h["dist"])
		mem = maxf(mem, Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6)
		slow = slow + 1 if absf(game.bus.current_speed_kmh) < 0.5 and game.stage in [Game.Stage.TO_START, Game.Stage.DRIVING] else 0
		if slow == 60 * 25:
			print("stuck at ", game.bus.global_position, " left=", game.route_m, " want=", dbg, " held=", held)
			_dump()
		if slow > 60 * 60:
			break
		ticks += 1
		await get_tree().physics_frame
	print("ticks=%d time_left=%.1f crashes=%d widest=%.1fm mem=%.0fMB pos=%s" % [ticks, game.time_left, game.crashes, worst, mem, game.bus.global_position])
	check(game.stage == Game.Stage.DONE and game.time_left > 0.0, "mission finished in time")
	check(game.coins - before == game.reward(), "reward paid")
	check(game.crashes == 0, "clean drive")
	check(game._loads == Game.MISSION_PARCELS and game.reward() == int(m["reward"]) + 90, "three parcels came along")

var _for := ""
func _autopilot() -> void:
	var b := game.bus
	var here := Vector2(b.global_position.x, b.global_position.z)
	if _for != game.goal:
		_for = game.goal
		var place: Dictionary = game.world.places[game.goal]
		path = game.world.route_path(game.world.route(here, Vector2(-b.global_basis.z.x, -b.global_basis.z.z), place), here, place)
		var last := path[-1]
		var d := (last - path[-2]).normalized()
		for i in range(1, 6):
			path.append(last + d * 5.0 * i)
		at = 0
	while at < path.size() - 7 and path[at].distance_to(here) > path[at + 1].distance_to(here):
		at += 1
	var v := b.current_speed_kmh / 3.6
	var look := 4.5 + v * 0.6
	var i := at
	while i < path.size() - 1 and path[i].distance_to(here) < look:
		i += 1
	var aim := b.global_transform.affine_inverse() * Vector3(path[i].x, b.global_position.y, path[i].y)
	aim.z = minf(aim.z, -1.0) + b.axles[1] * -1.0
	var need := atan(2.0 * b.wheelbase * aim.x / (aim.x * aim.x + aim.z * aim.z))
	touch("steer_right", need - b.steer_angle > 0.02)
	touch("steer_left", need - b.steer_angle < -0.02)
	# Slow for the sharpest bend ahead.
	var cruise := 17.0
	for j in range(at + 1, mini(at + 14, path.size() - 2)):
		var t := absf((path[j] - path[j - 1]).angle_to(path[j + 1] - path[j]))
		cruise = minf(cruise, sqrt(1.6 * maxf(1.0, path[j].distance_to(path[j - 1])) / maxf(t, 0.01)) + maxf(0.0, j - at - 3) * 0.9)
	for car in game.traffic.cars:
		if not car.active:
			continue
		var rel := b.global_transform.affine_inverse() * car.body.global_position
		if rel.z < -4.0 and absf(rel.x - (aim.x / minf(aim.z, -1.0)) * rel.z * 0.6) < 2.8:
			cruise = minf(cruise, maxf(0.0, (-rel.z - 11.0 - car.length * 0.5) * 0.55))
			if car.kind == "tractor" and car.speed > 2.0 and -rel.z < 35.0:
				_behind += 1
				if _behind > 60 * 20:   # A driver would overtake; the autopilot cannot.
					print("overtakes a tractor doing %.0f km/h" % (car.speed * 3.6))
					_behind = 0
					game.traffic.clear_near(car.body.global_position)
	var stop := (game._spot(game.goal).affine_inverse() * b.global_position).z
	var left := maxf(stop, 0.0) if at > path.size() - 16 else 999.0
	var want := minf(cruise, sqrt(maxf(0.0, 2.0 * 2.5 * (left - 0.5))))
	if game.stage in [Game.Stage.BOARDING, Game.Stage.ALIGHTING] or (game.shift and game.shift.doors):
		want = 0.0
	dbg = [want, cruise, left]
	touch("accelerate", v < want - 0.3)
	touch("brake", v > want + 0.3 or (want < 0.3 and v > 0.05))

func _until(what: Callable, seconds: float) -> bool:
	var end := Net.now() + seconds
	while Net.now() < end:
		if what.call():
			return true
		await get_tree().process_frame
	return what.call()

func _people_checks() -> void:
	await game.start_mission(game.missions[0])
	game.traffic.set_physics_process(false)
	for i in 60:
		await get_tree().process_frame
	check(game.crowd.queue.size() > 5, "people wait at the stop (%d)" % game.crowd.queue.size())
	var drawn := 0
	for n: MultiMeshInstance3D in game.crowd._nodes:
		drawn += n.multimesh.instance_count
	check(drawn > 10, "people are drawn (%d)" % drawn)
	game.set_physics_process(false)   # Else the mission starts boarding by itself.
	game.bus.place(game._spot(game.mission["start"]))
	var full := game.crowd.queue.size()
	game.crowd.board(game._kerb(game.bus.shape["door"]), game._in_line)
	for i in 60 * 14:
		await get_tree().process_frame
	check(game.crowd.queue.size() == full - 1, "the first in line gets on and vanishes at the door (%d of %d left)" % [game.crowd.queue.size(), full])
	game.bus.set_riders(23)
	drawn = 0
	for n in game.bus._riders:
		drawn += n.multimesh.instance_count
	check(drawn == 23, "every passenger has a seat (%d)" % drawn)
	var seats := {}
	for i in game.bus.seats:
		seats[Bodies.seat("coach", i).origin] = true
	check(seats.size() == game.bus.seats, "no seat is given twice")
	var crews := game.traffic.cars.filter(func(c: Traffic.Car) -> bool: return not c.crew.is_empty())
	check(crews.size() > 5, "vehicles have drivers (%d)" % crews.size())

func _net_checks(host: bool, way: String, file: String) -> void:
	var net := game.net
	net.brokers = {"A": ["ws://127.0.0.1:9009/mqtt"], "B": ["ws://127.0.0.1:9001/mqtt"]}   # The first one is down on purpose.
	game.options["name"] = "Asha" if host else "Ravi\n\t<b>"
	game.options["look"] = 5 if host else 0
	if not host:
		game.owned.append("mini")
		game.choose_bus("mini")
	game._page("multi")
	game._set_profile()
	if host:
		if way == "lan":
			check(net.host_lan(), "host opens a Wi-Fi room")
			net.look = 5
			await game._enter_room()
		else:
			net.host_online()
			check(await _until(func() -> bool: return net.phase == Net.OPEN and not game.busy and game.stage == Game.Stage.FREE, 20.0), "host opens an internet room (%s), after one dead server" % net.code)
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_string(net.code)
		f.close()
		check(await _until(func() -> bool: return game.friends.size() == 1, 40.0), "the other player shows up")
		if game.friends.is_empty():
			return
		var ravi: RemoteBus = game.friends.values()[0]
		check(ravi.kind == "mini" and ravi.seats == 25, "and drives a mini bus")
		check(ravi.peer.name == "Ravi<b>", "control characters are gone from the name (%s)" % ravi.peer.name)
		game._big.picked.emit("Lake View Point")
		game.bus.set_riders(12)
		game.bus.set_signal(1)
		game.bus.set_headlights(true)
		for car in game.traffic.cars:
			game.traffic._park(car)
		game.traffic.set_physics_process(false)
		game.bus._touch["accelerate"] = true
		await _until(func() -> bool: return false, 6.0)
		game.bus._touch["accelerate"] = false
		game.bus._touch["brake"] = true
		await _until(func() -> bool: return absf(game.bus.current_speed_kmh) < 0.1, 6.0)
		game.bus._touch["brake"] = false
		game.toggle_pause()
		check(not get_tree().paused and is_instance_valid(game._dialog), "the menu does not stop a shared drive")
		game.toggle_pause()
		await _until(func() -> bool: return false, 5.0)
		await game.show_menu()
		check(net.phase == Net.OFF and game.friends.is_empty(), "host leaves")
		await _until(func() -> bool: return false, 1.0)
		return
	check(await _until(func() -> bool: return FileAccess.file_exists(file) and FileAccess.get_file_as_string(file) != "", 40.0), "room is announced")
	if way == "lan":
		check(await _until(func() -> bool: return not net.found.is_empty(), 5.0), "the game is found on the network %s" % [net.found])
		check(net.join_lan("127.0.0.1"), "joining")
	else:
		var code := FileAccess.get_file_as_string(file)
		check(not net.join_online("ZZZZZZ") and not net.join_online("B2"), "bad codes are refused")
		check(net.join_online(" " + code.to_lower()), "joining with %s" % code)
	check(await _until(func() -> bool: return net.phase == Net.OPEN and not game.busy and game.stage == Game.Stage.FREE and game.friends.size() == 1, 25.0), "in the room, host's bus is here")
	if game.friends.is_empty():
		return
	var asha: RemoteBus = game.friends.values()[0]
	check(asha.peer.name == "Asha" and asha.peer.host, "name of the host")
	check(net.look == 5 and game.sky.clock >= 0.0, "weather and clock come from the host")
	check(await _until(func() -> bool: return asha.visible, 5.0), "it stands on the map")
	var gap := asha.global_position.distance_to(game.bus.global_position)
	check(gap > 12.0 and gap < 40.0, "buses start one behind the other (%.1f m)" % gap)
	check(await _until(func() -> bool: return asha.solid, 3.0) and asha.collision_layer == 1, "it is solid")
	game.traffic.set_physics_process(false)
	var from := asha.global_position
	var last := from
	var jumps := 0.0
	var top := 0.0
	var end := Net.now() + 9.0
	while Net.now() < end:
		await get_tree().physics_frame
		jumps = maxf(jumps, last.distance_to(asha.global_position))
		last = asha.global_position
		top = maxf(top, asha.speed)
	check(asha.global_position.distance_to(from) > 8.0 and top > 3.0, "it drives (%.1f m, top %.1f m/s)" % [asha.global_position.distance_to(from), top])
	check(jumps < 1.2, "it glides (largest step %.2f m)" % jumps)
	check(asha.riders == 12 and asha.headlights and asha.signal_side == 1, "passengers, lamps and indicator are seen")
	check(absf(asha.global_position.y - game.world.surface(asha.global_position.x, asha.global_position.z)) < 0.4, "it stands on the road")
	check(game.goal == "Lake View Point", "the host's destination arrives")
	# Whatever strangers send must not get anywhere.
	var r := RandomNumberGenerator.new()
	r.seed = 5
	for i in 4000:
		var p := PackedByteArray([Net.MAGIC, Net.VERSION, r.randi_range(0, 5)])
		for k in r.randi_range(0, 60):
			p.append(r.randi_range(0, 255))
		if r.randf() < 0.5 and p.size() >= 7:
			p.encode_u32(3, asha.peer.id if r.randf() < 0.3 and p[2] == 1 else r.randi_range(2, 90))
		net._take(p, 0)
	check(net.peers.size() < Net.MAX_PLAYERS and net.phase == Net.OPEN, "junk packets do no harm (%d players)" % net.peers.size())
	check(await _until(func() -> bool: return net.phase == Net.OFF, 15.0) and game.friends.is_empty(), "the room closes when the host leaves")
	check(game.stage == Game.Stage.FREE and not get_tree().paused and game._hud.visible, "the drive goes on alone")

func _finger(index: int, at_: Vector2, pressed: bool, drag := false) -> void:
	var e: InputEvent = InputEventScreenDrag.new() if drag else InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_screen_transform() * at_
	if not drag:
		e.pressed = pressed
	Input.parse_input_event(e)

## Turns the on-screen wheel with one finger while another holds GO.
func _wheel_checks(here: Dictionary) -> void:
	game.options["steer"] = Game.WHEEL
	game.apply_steering()
	game.traffic.set_physics_process(false)
	game.bus.place(game.world.lane_xform(here["edge"], here["s"], 1))
	game.world.stream_now(game.bus.global_position)
	game.traffic.clear_near(game.bus.global_position)
	var w := game._wheel
	check(w.is_visible_in_tree() and not game._hud.get_node("steer_left").visible, "the wheel replaces the arrows")
	for b: Control in game._signal_buttons.values():
		check(not b.get_global_rect().intersects(w.get_global_rect()), "wheel and indicator do not overlap")
	var hub := w.get_global_rect().get_center()
	var look := game.camera.look
	for way: float in [1.0, -1.0]:
		var x := game.bus.global_basis.x
		touch("accelerate", true)
		_finger(7, hub + Vector2(0, -110), true)
		await get_tree().process_frame
		for i in 24:   # A quarter turn and a bit, ending outside the wheel.
			_finger(7, hub + Vector2(0, -110.0 - i * 4.0).rotated(way * deg_to_rad(i * 5.0)), true, true)
			await get_tree().physics_frame
		for i in 60:
			await get_tree().physics_frame
		check(absf(w.turned - way * minf(deg_to_rad(115), w.lock)) < 0.1, "wheel follows the finger (%d degrees)" % roundi(rad_to_deg(w.turned)))
		check(game.bus.steer_angle * way > 0.03 and game.bus._touch["accelerate"], "bus steers with it, foot still on GO (%.2f)" % game.bus.steer_angle)
		check((-game.bus.global_basis.z).dot(x) * way > 0.02, "and turns that way")
		_finger(7, hub, false)
		for i in 60:
			await get_tree().physics_frame
		check(w.turned == 0.0 and absf(game.bus.steer_angle) < 0.01, "let go, it runs back to the middle")
	check(game.camera.look.distance_to(look) < 0.01, "turning the wheel does not move the camera")
	touch("accelerate", false)
	game.options["steer"] = Game.TILT
	game.apply_steering()
	for i in 10:
		await get_tree().process_frame
	check(w.visible and w.turned == 0.0, "tilt: no sensor, no turn")
	game.options["steer"] = Game.BUTTONS
	game.apply_steering()

# --- Career ----------------------------------------------------------------

## Drives a whole line at the wheel.
func _line_checks(i: int, first := 0, final := 99) -> void:
	if OS.get_environment("BUS") != "":
		game.owned.append(OS.get_environment("BUS"))
		game.choose_bus(OS.get_environment("BUS"))
	var before := game.coins
	await game.start_line(i)
	var sh := game.shift
	if first > 0:   # A long line is tested in parts.
		sh.at = first
		sh.time = sh.due[first] - 30.0
		game.bus.place(game._spot(sh.stop(), 48.0))
		game.world.stream_now(game.bus.global_position)
		game.traffic.clear_near(game.bus.global_position)
		game._queued = -1
		game._next_stop()
	game.bus.crashed.connect(func(v: float) -> void:
		print("crash %.1f at stop %d" % [v, sh.at])
		_dump())
	var slow := 0
	var seen := -1
	var handled := 0
	while not sh.over and sh.served <= mini(final, 90) and ticks < 60 * 1500:
		_autopilot()
		if seen != sh.served:
			seen = sh.served
			print("stop %d  time %.0f  due %.0f  on board %d" % [sh.served, sh.time, sh.due[mini(sh.at, sh.due.size() - 1)], sh.aboard()])
		slow = slow + 1 if absf(game.bus.current_speed_kmh) < 0.5 and not sh.doors else 0
		if slow == 60 * 40:
			print("stuck")
			_dump()
			break
		ticks += 1
		handled += int(game.cargo.busy)
		await get_tree().physics_frame
	print("porter %.0f s, parcels %s, crashes %d" % [handled / 60.0, sh.parcels.map(func(p: Dictionary) -> int: return p["state"]), sh.crashes])
	print("%s  time %.0f of %.0f  carried %d  fares %d  pay %d  xp %d  stars %.1f  fuel %.1f" % [sh.line["name"], sh.time, sh.due[-1], sh.carried, sh.fares, sh.pay(), sh.xp(), sh.stars(), game.career.fuel])
	check(sh.late == 0, "the timetable can be kept")
	check(sh.crashes == 0, "clean drive")
	if final < 90:
		check(sh.served == final + 1, "driven as far as stop %d" % (final + 1))
		return
	check(sh.over and game.stage == Game.Stage.DONE, "the line is driven to its end")
	check(sh.aboard() == 0 and game.bus.riders == 0 and sh.carried > 5, "everybody got off")
	check(game.coins - before == sh.pay() and game.career.xp == sh.xp(), "pay and XP are booked")
	check(game.career.fuel < 99.0 and game.career.fuel > 55.0, "diesel is used (%.1f %% left)" % game.career.fuel)

## Rules, money, saving and pages; stops are reached by being put there.
func _career_checks() -> void:
	for l: Dictionary in Career.lines:
		for k in l["stops"].size() - 1:
			var x := game._spot(l["stops"][k])
			var from := Vector2(x.origin.x, x.origin.z)
			var to: Dictionary = game.world.places[l["stops"][k + 1]]
			var p := game.world.route_path(game.world.route(from, Vector2(-x.basis.z.x, -x.basis.z.z), to), from, to)
			var m := 0.0
			for q in range(1, p.size()):
				m += p[q].distance_to(p[q - 1])
			check(absf(m - l["legs"][k]) < 30.0, "%s, leg %d is %d m" % [l["name"], k + 1, roundi(m)])
	var c := game.career
	check(c.open_line(0) and not c.open_line(7) and c.rank() == 0, "a trainee gets the easy lines only")
	await game.start_line(0)
	await _hop_to_end(false)
	var pay := game.shift.pay()
	check(game.stage == Game.Stage.DONE and get_tree().paused and is_instance_valid(game._dialog), "report at the end")
	check(game.coins == pay and pay > 300, "paid ₹%d for %d passengers" % [pay, game.shift.carried])
	var saved: Dictionary = game._load(Game.SAVE_PATH)["career"]
	check(int(saved["xp"]) == c.xp and int(saved["trips"]) == 1 and c.day == 2, "career saved")
	# Late and dented: fewer stars, less money.
	var good := Shift.new(0, 5)
	var bad := Shift.new(0, 5)
	bad.time = 9999.0
	bad.crashes = 1
	for s: Shift in [good, bad]:
		while not s.over:
			s.arrive()
			while s.serve(0.3) != "go":
				pass
			s.depart()
	check(good.stars() == 5.0 and bad.stars() == 3.0 and bad.pay() < good.pay() - 100 and bad.xp() < good.xp(), "late and crashed pays less (₹%d, ₹%d)" % [good.pay(), bad.pay()])
	# Never more on board than there are seats, and nobody lost, on any line.
	for i in Career.lines.size():
		for seed_ in 20:
			var s := Shift.new(i, seed_)
			var most := 0
			while not s.over:
				s.arrive()
				while s.serve(0.3) != "go":
					most = maxi(most, s.aboard())
				s.depart()
			if most > s.seats or s.aboard() != 0:
				check(false, "line %d seed %d: %d on board" % [i, seed_, most])
	# Diesel: running dry costs money but never strands anybody.
	await game.start_line(1)
	c.fuel = 0.01
	game.coins = 40
	game._burn(100.0)
	check(c.fuel == 25.0 and game.coins == 0, "empty tank: service van, even without money")
	c.condition = 5.0
	check(c.pull() < 0.7, "a worn bus pulls less")
	await game.show_menu()
	game.coins = 100
	game._page("career")
	var b: Button = game._menu.find_child("fuel", true, false)
	b.pressed.emit()
	check(game.coins == 0 and c.fuel > 33.0 and c.fuel < 33.5, "diesel for the money there is (%.1f %%)" % c.fuel)
	c.xp = 1800
	game.coins = 5000
	check(c.rank() == 3 and c.can_hire() and c.open_line(4), "rank opens lines and drivers")
	c.from_dict({"xp": "x", "fuel": INF, "crew": 900, "stars": -4, "day": null})
	check(c.xp == 0 and c.fuel == 100.0 and c.crew == Career.MAX_CREW and c.stars == 0.0 and c.day == 1, "a broken save does no harm")
	await _bank_checks()
	for lang: String in ["hi", "en"]:
		TranslationServer.set_locale(lang)
		for p: String in ["home", "new", "career", "multi", "bank", "market", "workshop", "garage"]:
			game._page(p)
			await get_tree().process_frame
			await get_tree().process_frame
			var view := game._menu.get_global_rect().grow(1.0)
			for n: Control in game._menu.find_children("*", "Button", true, false):
				var inside := n.get_parent()
				while inside and not inside is ScrollContainer:
					inside = inside.get_parent()
				if inside == null and not view.encloses(n.get_global_rect()):
					check(false, "%s, %s: button off the screen: %s %s" % [lang, p, n.text, n.get_global_rect()])

## Puts the bus at every stop of its shift; the doors and people work as always.
func _hop_to_end(real_time: bool) -> void:
	var sh := game.shift
	game.traffic.set_physics_process(false)
	for car in game.traffic.cars:
		game.traffic._park(car)
	var end := Net.now() + 60.0
	while not sh.over and Net.now() < end:
		if not sh.doors and not game.busy:
			game.bus.place(game._spot(sh.stop(), 15.0 if real_time and not game.net.hosting else 0.0))
			game.world.stream_now(game.bus.global_position)
		if game.cargo.loading():
			game.cargo.skip()
		await get_tree().physics_frame
		await get_tree().physics_frame

func _room_career(host: bool, way: String, file: String) -> void:
	var net := game.net
	net.brokers = {"B": ["ws://127.0.0.1:9001/mqtt"]}
	game.options["name"] = "Asha" if host else "Ravi"
	game.options["room"] = int(host)
	game._page("multi")
	game._set_profile()
	if host:
		if way == "lan":
			net.host_lan()
			net.career = true
			await game._enter_room()
		else:
			net.host_online()
			net.career = true
			check(await _until(func() -> bool: return net.phase == Net.OPEN and not game.busy and game.stage == Game.Stage.FREE, 20.0), "room is open")
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_string(net.code)
		f.close()
		check(await _until(func() -> bool: return game.friends.size() == 1, 40.0), "the other player is here")
		await _until(func() -> bool: return false, 1.5)
		check(game._call_button.is_visible_in_tree(), "the host can start a shift")
		game._pick_line()
		check(not (game._dialog.find_child("line0", true, false) as Button).disabled and (game._dialog.find_child("line7", true, false) as Button).disabled, "only the host's own lines are open")
		(game._dialog.find_child("line0", true, false) as Button).pressed.emit()
	else:
		await _until(func() -> bool: return FileAccess.file_exists(file) and FileAccess.get_file_as_string(file) != "", 40.0)
		check(net.join_lan("127.0.0.1") if way == "lan" else net.join_online(FileAccess.get_file_as_string(file)), "joining")
		check(await _until(func() -> bool: return game.stage == Game.Stage.FREE and not game.busy and net.career, 25.0), "in a career room")
		check(not game._call_button.visible, "only the host starts shifts")
	check(await _until(func() -> bool: return game.stage == Game.Stage.LINE and game.shift != null, 20.0), "the shift starts")
	if game.shift == null:
		return
	check(game.shift.index == 0 and net.peers.size() == 1, "on the host's line")
	var other: RemoteBus = game.friends.values()[0]
	check(await _until(func() -> bool: return other.visible and other.global_position.distance_to(game.bus.global_position) > 10.0 and other.global_position.distance_to(game.bus.global_position) < 40.0, 5.0), "lined up one behind the other")
	if not host:
		await _until(func() -> bool: return false, 3.0)   # Finishes last.
	await _hop_to_end(true)
	var pay := game.shift.pay()
	check(game.shift.over and game.stage == Game.Stage.FREE and not get_tree().paused and is_instance_valid(game._dialog), "report, and the room stays open")
	check(await _until(func() -> bool: return game._team_paid, 25.0), "everybody finished")
	check(game.coins == pay + roundi(pay * 0.15) and game.career.team_trips == 1, "team bonus paid (₹%d + ₹%d)" % [pay, game.coins - pay])
	await get_tree().process_frame
	var mate: Net.Peer = net.peers.values()[0]
	check(game._pay_line.text.contains(mate.name) and game._pay_line.text.contains("₹%d" % mate.job["pay"]) and mate.job["pay"] > 100, "the table shows the other's pay")
	# A second shift; then the host leaves in the middle of it.
	if host:
		await _until(func() -> bool: return false, 2.0)
		game._call_shift(1)
		check(game._run == 2 and game.stage == Game.Stage.LINE, "next shift")
		await _until(func() -> bool: return false, 4.0)
		await game.show_menu()
		check(net.phase == Net.OFF and not net.career, "host leaves")
		await _until(func() -> bool: return false, 1.0)
		return
	check(await _until(func() -> bool: return game._run == 2 and game.shift.index == 1, 15.0) and not is_instance_valid(game._dialog) and game._hud.visible, "the next shift closes the report")
	check(await _until(func() -> bool: return net.phase == Net.OFF, 20.0) and game.stage == Game.Stage.LINE, "host gone: the shift goes on alone")
	await _hop_to_end(false)
	check(game.stage == Game.Stage.DONE and game.career.trips == 2, "and is paid")

func _tap(n: String) -> void:
	(game._menu.find_child(n, true, false) as Button).pressed.emit()

## One shift without driving it: `carried` people, `crashes` dents.
func _quick_shift(fares: int, crashes := 0) -> Dictionary:
	game.shift = Shift.new(0, 1)
	game.shift.insured = game.career.insured
	game.shift.fares = fares
	game.shift.crashes = crashes
	return game._settle(false)

func _bank_checks() -> void:
	var c := game.career
	c.from_dict({"xp": 900, "stars": 4.0})
	game.owned = ["city"]
	game.choose_bus("city")
	game.coins = 100
	# A loan taken on the page, paid back shift by shift.
	check(c.limit() == 8000, "loan limit (₹%d)" % c.limit())
	check(not c.borrow(c.limit() + 100, 0), "no more than the limit")
	game._page("bank")
	(game._menu.find_child("sum", true, false) as HSlider).value = 3000
	_tap("term0")
	check(game.coins == 3100 and c.loan["left"] == 3300 and c.loan["emi"] == 330, "loan of ₹3000 costs 10 x ₹330")
	check(not c.borrow(500, 0), "one loan at a time")
	var again := Career.new()
	again.from_dict(JSON.parse_string(JSON.stringify(c.to_dict())))
	check(again.loan == c.loan, "the loan is in the save")
	var money := _quick_shift(500)
	check(money["emi"] == 330 and game.coins == 3100 + 600 - 330 and c.settle_price() == 2700, "instalment taken, early settlement saves interest (₹%d)" % c.settle_price())
	for i in 8:
		_quick_shift(500)
	money = _quick_shift(500)
	check(c.loan.is_empty() and money["note"] != "" and c.pay_emi(500) == [0, false], "paid off after ten shifts")
	# Second-hand: buy, drive, repair, sell.
	var offers := c.market(game.buses)
	check(offers.size() == 4 and str(offers) == str(c.market(game.buses)), "four offers, the same each time one looks")
	for d in 40:
		c.day = 1 + d * 3
		for o: Dictionary in c.market(game.buses):
			var fresh := int(game.model(o["model"])["price"])
			if o["price"] < 100 or o["price"] > fresh * 0.85 or o["condition"] < 30.0 or Career.worth(fresh, o["age"], o["condition"]) >= o["price"]:
				check(false, "odd offer %s" % o)
	c.day = 4
	offers = c.market(game.buses)
	var o: Dictionary = offers[1]
	game.coins = o["price"] + 1000
	game._page("market")
	_tap("buy_" + o["id"])
	check(game.coins == 1000 and game.owned.has(o["id"]) and c.market(game.buses).size() == 3, "bought: %s, %d years, ₹%d" % [o["model"], o["age"], o["price"]])
	game.choose_bus(o["id"])
	check(c.fuel == 40.0 and c.condition == o["condition"] and game.bus_spec(o["id"])["wear"] > 0.7, "it comes as it is")
	check(c.best() < 100.0 and c.wear() > c.wear("city"), "an old bus wears faster and never is like new")
	c.condition = 80.0
	game.choose_bus("city")
	var file := game._load(Game.SAVE_PATH)
	check(file["owned"].has(o["id"]), "the fleet is saved")
	var back := Career.new()
	back.active = "city"
	back.from_dict(file["career"])
	check(back.used.has(o["id"]) and back.used[o["id"]]["age"] == o["age"], "with its age")
	check(back.car(o["id"])["condition"] == 80.0 and back.condition == 100.0, "each bus with its own state")
	var had := game.coins
	var worth := game.bus_worth(o["id"])
	game._page("market")
	_tap("sell_" + o["id"])
	check(game.coins == had, "one tap sells nothing")
	_tap("sell_" + o["id"])
	check(game.coins == had + worth and game.owned == ["city"] and not c.used.has(o["id"]) and worth < o["price"] + maxf(0.0, 80.0 - o["condition"]) * Career.repair_price(int(game.model(o["model"])["price"]), o["age"]), "repairing and selling is no business: sold for ₹%d" % worth)
	check(not game.can_sell("city"), "the first bus stays")
	# A new bus on a loan, then nothing is paid any more.
	game.coins = 1800
	game._page("market")
	_tap("loan_express")
	check(game.coins == 0 and game.owned.has("express") and c.loan["base"] == 7200, "Express Coach with ₹1800 down")
	game.choose_bus("express")
	for i in 2:
		money = _quick_shift(0)
		check(money["late"] and game.coins == 0 and game.owned.has("express"), "missed once more, nobody goes below zero")
	money = _quick_shift(0)
	check(money["note"] != "" and game.owned == ["city"] and game.selected == "city" and c.active == "city" and c.loan.get("missed", 0) == 0, "after the third the bank sells the bus")
	c.loan = {}
	# Insurance, comfort, drivers with a bus.
	game.coins = 1000
	c.insured = true
	money = _quick_shift(1000, 1)
	check(money["premium"] == 60 and game.shift.fine() == 25, "insurance bears 75 % of the fine")
	c.insured = false
	var plain := Shift.new(0, 5)
	var grand := Shift.new(0, 5)
	grand.comfort = 1.45
	for s: Shift in [plain, grand]:
		while not s.over:
			s.arrive()
			while s.serve(0.3) != "go":
				pass
			s.depart()
	check(grand.fares > plain.fares * 1.4, "a better bus earns more (₹%d, ₹%d)" % [plain.fares, grand.fares])
	c.crew = 3
	check(c.crew_income(1) == 540 and c.crew_income(3) == 840 and c.crew_income(8) == 990, "drivers with a spare bus bring more")
	# Worn out: the mechanic comes.
	game.coins = 30
	c.condition = 0.01
	game._burn(200.0)
	check(c.condition == 25.0 and game.coins == 0, "breakdown: repaired even without money")
	# Broken saves
	c.from_dict({"loan": {"left": "x", "emi": -4, "total": 100}, "used": {"u1": 4, "u2": {"model": "city", "color": "zz"}}, "cars": [1], "gone": {}, "insured": 7})
	check(c.loan.is_empty() and c.used.is_empty() and not c.insured and c.fuel == 100.0, "a broken bank save does no harm")
	game.shift = null
	# Full pages: a big fleet, a loan with missed instalments.
	c.from_dict({"xp": 6500, "stars": 4.6, "crew": 5})
	game.owned = ["city"]
	game.coins = 90000
	for m in c.market(game.buses):
		game.buy_used(m, false)
	c.borrow(9000, 1)
	c.loan["missed"] = 2

## Mini bus and sleeper: models, seats, door, luggage, workshop and fuel station.
func _body_checks() -> void:
	for kind: String in Bodies.NAMES:
		var b: Dictionary = Bodies.of(kind)
		var places := {}
		var inside := true
		for i: int in b["seats"]:
			var at := Bodies.seat(kind, i).origin
			places[at] = true
			inside = inside and absf(at.x) < b["wide"] and absf(at.z) < b["half"] and at.y < b["tall"]
		check(places.size() == b["seats"] and inside, "%s: %d different places inside the bus" % [kind, places.size()])
	# A player without money sees and drives everything that is new.
	check(game._menu.get_meta("page") == "new" and game.options["seen"] == Game.VERSION, "news open by themselves after an update")
	game.coins = 0
	for id: String in ["mini", "sleeper"]:
		(game._menu.find_child("new_" + {"mini": "mini_bus", "sleeper": "sleeper_coach"}[id], true, false).find_children("*", "Button", true, false)[0] as Button).pressed.emit()
		check(game.bus.kind == id and game.selected == "city" and (game._menu.find_child("buy", true, false) as Button).disabled, "%s can be looked at without money" % id)
		if id == "mini":
			game._page("new")
			check(game.bus.kind == "coach" and game.trial == "", "leaving the garage brings the own bus back")
	(game._menu.find_child("test_drive", true, false) as Button).pressed.emit()
	await _until(func() -> bool: return game.stage == Game.Stage.FREE and not game.busy, 20.0)
	check(game.bus.kind == "sleeper" and not game.owned.has("sleeper"), "free test drive")
	await game.show_menu()
	check(game.bus.kind == "coach" and game._menu.get_meta("page") == "home", "then home, with the own bus")
	await game.visit_pump()
	check(game.goal == "City Fuel Pump" and game.nearest_pump() == "City Fuel Pump" and game.route_m < 90.0, "a fuel station one tap away (%.0f m)" % game.route_m)
	game.bus.place(game._spot("City Fuel Pump"))
	await _until(func() -> bool: return game._pump != "", 3.0)
	check(game._yard_button.visible, "its service is offered on arrival")
	game.coins = 100000
	game.owned = ["city", "mini", "sleeper"]
	for id: String in ["mini", "sleeper"]:
		game.selected = id
		game.career.active = id
		await game.start_free()
		game.traffic.set_physics_process(false)
		var bus := game.bus
		check(bus.kind == id and bus._wheels.size() == 4 and bus.seats == Bodies.of(id)["seats"] and bus._body.find_children("shell", "", true, false).size() == 1, "%s has a body of its own" % id)
		var shell: MeshInstance3D = bus._body.find_child("shell", true, false)
		var box := shell.mesh.get_aabb()
		check(absf(box.size.z * 0.5 - bus.shape["half"]) < 0.1 and absf(box.size.x * 0.5 - bus.shape["wide"]) < 0.05 and absf(box.end.y - bus.shape["tall"]) < 0.3, "%s: measures fit the mesh %s" % [id, box])
		bus.set_riders(99)
		var drawn := 0
		for n in bus._riders:
			drawn += n.multimesh.instance_count
		check(drawn == bus.seats, "%s is full with %d" % [id, drawn])
		game.set_physics_process(false)
		var from := bus.global_position
		touch("accelerate", true)
		await _wait(4.0)
		touch("accelerate", false)
		check(bus.current_speed_kmh > 14.0 and from.distance_to(bus.global_position) > 6.0, "%s drives (%.0f km/h)" % [id, bus.current_speed_kmh])
		touch("brake", true)
		await _until(func() -> bool: return bus.current_speed_kmh < 0.5, 6.0)
		touch("brake", false)
		game.set_physics_process(true)
	# Parcels
	await game.start_line(1)
	game.traffic.set_physics_process(false)
	var s := game.shift
	var here := s.to_load()
	check(here >= 2 and game.cargo._pile.size() == here and s.space == 16 and s.seats == 30, "parcels wait at the first stop (%d)" % here)
	game.bus.place(game._spot(s.stop()))
	await _until(func() -> bool: return s.at == 1, 45.0)
	check(s.at == 1 and s.stowed() == here and game.bus.parcels == here and game.cargo._stowed.size() == here and not game.cargo.busy, "the porter loads them (%d) before the bus leaves" % s.stowed())
	var due := s.parcels.filter(func(p: Dictionary) -> bool: return p["to"] == 1 and p["state"] == 1).size()
	s.crash()
	var fees := 0
	for p: Dictionary in s.parcels:
		if p["to"] == 1 and p["state"] == 1:
			fees += roundi(p["fee"] * 0.8)
	game.bus.place(game._spot(s.stop()))
	game.world.stream_now(game.bus.global_position)
	await _until(func() -> bool: return game.cargo.loading() or s.at == 2, 45.0)
	game.cargo.skip()
	await _until(func() -> bool: return s.at == 2, 45.0)
	check(s.delivered() == due and s.freight == fees, "%d delivered for ₹%d, less after a crash" % [due, s.freight])
	# Fuel station
	var c := game.career
	c.from_dict({"cars": {"sleeper": {"fuel": 30, "oil": 5, "tyres": 10, "brakes": 10, "clean": 10, "condition": 60}}})
	c.active = "sleeper"
	check(c.pull() < 0.95 and c.tread() < 0.85 and c.bite() < 0.75 and c.grind() > 2.8 and c.worst()[0] == "oil", "neglect has its price")
	game.bus.place(game._spot("Highway Fuel Pump"))
	game.world.stream_now(game.bus.global_position)
	await _until(func() -> bool: return game._pump != "", 5.0)
	check(game._pump == "Highway Fuel Pump" and game._yard_button.visible, "the station offers its service")
	game.coins = 5000
	game._open_yard()
	(game._dialog.find_child("fuel", true, false) as Button).pressed.emit()
	await _until(func() -> bool: return c.fuel > 60.0, 12.0)
	check(game._hose.visible and game.cargo._here and game.coins < 5000, "diesel runs through the hose")
	await _until(func() -> bool: return game._work.is_empty(), 15.0)
	check(c.fuel > 99.9 and absi(game.coins - (5000 - 70 * Career.PUMP)) <= 1 and not game._hose.visible, "full tank for ₹%d, cheaper than by van" % (5000 - game.coins))
	game._start_work("oil")
	await _until(func() -> bool: return game._work.is_empty(), 12.0)
	check(c.oil > 99.9 and not game.bus.oil_low, "fresh oil")
	game._start_work("tyres")
	game.bus.place(game._spot("Highway Fuel Pump", 60.0))
	await _until(func() -> bool: return game._work.is_empty(), 3.0)
	check(c.tyres < 20.0 and game._work.is_empty(), "driving off ends the work, unpaid")
	var had := game.coins
	c.condition = 95.0
	c.roll(10.0, true, false)
	check(c.clean < 1.0 and c.condition < 92.0 and c.oil < 90.0, "kilometres wear everything")
	var back := Career.new()
	back.active = "sleeper"
	back.from_dict(JSON.parse_string(JSON.stringify(c.to_dict())))
	check(absf(back.oil - c.oil) < 0.01 and absf(back.tyres - c.tyres) < 0.01 and had == game.coins, "the workshop's list is saved")
	c.tyres = 0.001
	game.shift = s
	game._burn(1.0)
	check(c.tyres == 25.0, "puncture: the van changes the tyre")
	await game.show_menu()
	game.coins = 9000
	game._page("workshop")
	(game._menu.find_child("everything", true, false) as Button).pressed.emit()
	check(c.oil == 100.0 and c.tyres == 100.0 and c.brakes == 100.0 and c.clean == 100.0 and c.fuel == 100.0 and c.condition == 100.0, "the workshop puts everything right")
	game.choose_bus("mini")
	check(game.bus.kind == "mini" and game.traffic.bus == game.bus and game.camera.target == game.bus, "the garage shows the bus that was chosen")
	check(not game.can_drive({"passengers": 40}) and game.can_drive({"passengers": 20}), "a small bus takes no big missions")
