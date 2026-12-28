extends Node
## Plays the real game through its touch input. Run:
##   godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- <mission index | ui | stream | physics>

var game: Game
var held := {}
var ticks := 0
var region_fail := false
var crash_total := 0

var path := PackedVector2Array()
var at := 0

func _ready() -> void:
	DirAccess.remove_absolute(Game.SAVE_PATH)
	game = load("res://scenes/Main.tscn").instantiate()
	add_child(game)
	while game.busy or game.bus == null:
		await get_tree().process_frame
	var arg := OS.get_cmdline_user_args()[0]
	if arg == "ui":
		await _ui_checks()
	elif arg == "physics":
		await _physics_checks()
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
func _ui_checks() -> void:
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
	check((game.bus.global_position - from).dot(fwd) > 3.0, "bus moves nose first")
	check(game.bus.global_basis.x.dot(fwd) < -0.02 or (-game.bus.global_basis.z).cross(fwd).y > 0.02, "right button turns right")
	touch("steer_right", false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(game.bus._touch["accelerate"] and not game.bus._touch["steer_right"], "lifting one finger keeps the other")
	touch("accelerate", false)
	var here := game.world.nearest(Vector2(1440, 700), 3)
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
	check(first > 0 and most < 40, "loaded chunks stay few (max %d of 400)" % most)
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
	aim.z = minf(aim.z, -1.0) + BusController.AXLES[1] * -1.0
	var need := atan(2.0 * BusController.WHEELBASE * aim.x / (aim.x * aim.x + aim.z * aim.z))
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
	var stop := (game._spot(game.goal).affine_inverse() * b.global_position).z
	var left := maxf(stop, 0.0) if at > path.size() - 16 else 999.0
	var want := minf(cruise, sqrt(maxf(0.0, 2.0 * 2.5 * (left - 0.5))))
	if game.stage in [Game.Stage.BOARDING, Game.Stage.ALIGHTING]:
		want = 0.0
	dbg = [want, cruise, left]
	touch("accelerate", v < want - 0.3)
	touch("brake", v > want + 0.3 or (want < 0.3 and v > 0.05))
