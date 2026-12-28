extends Node
## Plays the real game through its touch input. Run:
##   godot --headless --fixed-fps 60 --path . res://tests/drive_test.tscn -- <mission index | ui>

var game: Game
var held := {}
var ticks := 0
var region_fail := false
var crash_total := 0

func _ready() -> void:
	DirAccess.remove_absolute(Game.SAVE_PATH)
	game = load("res://scenes/Main.tscn").instantiate()
	add_child(game)
	var arg := OS.get_cmdline_user_args()[0]
	if arg == "ui":
		await _ui_checks()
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

func _ui_checks() -> void:
	game.start_free()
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
	touch("brake", true)
	for i in 400:
		await get_tree().physics_frame
	check(game.bus.gear == "R", "holding brake selects reverse")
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
	game.bus.place(game._lane(20.0))
	add_child(wall)
	wall.global_transform = game._lane(60.0).translated(Vector3.UP * 3)
	held.clear()
	touch("accelerate", true)
	for i in 600:
		await get_tree().physics_frame
	check(crash_total == 1 and absf(game.bus.current_speed_kmh) < 2.0, "wall stops the bus with one crash (%d)" % crash_total)
	check(game.world.offset_of(game.bus.global_position) < 58.0, "no tunnelling")
	check(not game.can_drive(game.missions[1]), "alpine mission locked for City Coach")
	game.coins = 1200
	game.choose_bus("torque")
	check(game.coins == 200 and game.can_drive(game.missions[1]), "buying the coach unlocks it")
	check(game._load(Game.SAVE_PATH).get("selected") == "torque", "progress saved")

func _mission(index: int) -> void:
	var m: Dictionary = game.missions[index]
	if index == 1:
		game.coins = 1000
		game.choose_bus("torque")
	var before := game.coins
	game.start_mission(m)
	var worst := 0.0
	while game.stage != Game.Stage.DONE and ticks < 60 * 400:
		_autopilot()
		worst = maxf(worst, game.world.distance_to_road(game.bus.global_position))
		ticks += 1
		await get_tree().physics_frame
	print("ticks=%d route=%dm time_left=%.1f crashes=%d widest=%.1fm" % [ticks, int(game.world.length), game.time_left, game.crashes, worst])
	check(game.stage == Game.Stage.DONE and game.time_left > 0.0, "mission finished in time")
	check(game.coins - before == game.reward(), "reward paid")
	check(game.crashes == 0, "clean drive")

func _autopilot() -> void:
	var b := game.bus
	var w := game.world
	var o := w.offset_of(b.global_position)
	var v := b.current_speed_kmh / 3.6
	var aim := b.global_transform.affine_inverse() * game._lane(o + 9.0 + v * 0.7).origin
	var need := atan(2.0 * BusController.WHEELBASE * aim.x / aim.length_squared())
	touch("steer_right", need - b.steer_angle > 0.02)
	touch("steer_left", need - b.steer_angle < -0.02)
	var goal: float = w.stops["start" if game.stage in [Game.Stage.TO_START, Game.Stage.BOARDING] else "end"]
	var left := fposmod(goal - o + 20.0, w.length) - 20.0
	var cruise := 13.0
	for car in game.traffic.cars:
		var rel := b.global_transform.affine_inverse() * car.body.global_position
		if rel.z < 0.0 and absf(rel.x) < 2.6:
			cruise = minf(cruise, maxf(0.0, (-rel.z - 10.0) * 0.6))
	var want := minf(cruise, sqrt(maxf(0.0, 2.0 * 3.0 * (left - 0.5))))
	if game.stage in [Game.Stage.BOARDING, Game.Stage.ALIGHTING]:
		want = 0.0
	touch("accelerate", v < want - 0.3)
	touch("brake", v > want + 0.3 or (want < 0.3 and v > 0.05))
