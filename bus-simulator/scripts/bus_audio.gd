class_name BusAudio
extends Node3D
## Everything the player's bus is heard doing. Engine loops at five speeds, light and full load, made
## from a parked coach recording, are cross-faded by rpm; the rest follows speed, surface, air pressure and suspension.

const POINTS := [650.0, 950.0, 1300.0, 1700.0, 2150.0]
const HORNS := ["horn_air", "horn_electric", "horn_low", "horn_melody"]
const MIX := {"brake_apply": 0.35, "brake_release": 0.6, "air_purge": 0.4, "indicator_on": 0.45, "indicator_off": 0.4, "door_open": 0.5, "door_close": 0.5, "thump": 0.7, "crash": 0.8, "shift": 0.45, "turbo_release": 0.42, "creak": 0.25, "key_in": 0.7, "key_turn": 0.6, "chime": 0.35}

var bus: BusController
var horn_kind := 0
var _off: Array[AudioStreamPlayer3D] = []
var _on: Array[AudioStreamPlayer3D] = []
var _turbo: AudioStreamPlayer3D
var _tyres := {}
var _skid: AudioStreamPlayer3D
var _horn: AudioStreamPlayer3D
var _wiper: AudioStreamPlayer
var _rattle: AudioStreamPlayer
var _people: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _shots: Array[AudioStreamPlayer3D] = []
var _cabin_shots: Array[AudioStreamPlayer] = []
var _next := 0
var _starting := 0.0
var _creak := 3.0
var _live := false
var _starter: AudioStreamPlayer3D
var _gain := 0.0

func setup(p_bus: BusController) -> void:
	bus = p_bus
	var tail: Vector3 = bus.shape["engine"]
	for r: float in POINTS:
		_off.append(Sounds.spot(self, "diesel_%d_off" % int(r), tail, "Machine", 9.0, 260.0))
		_on.append(null if r == 650.0 else Sounds.spot(self, "diesel_%d_on" % int(r), tail, "Machine", 9.0, 260.0))
	_turbo = Sounds.spot(self, "turbo", tail, "Machine", 5.0, 90.0)
	for k: String in ["tyre_dry", "tyre_wet", "tyre_gravel"]:
		_tyres[k] = Sounds.spot(self, k, Vector3(0, 0.3, 0.5), "Machine", 7.0, 140.0)
	_skid = Sounds.spot(self, "skid", Vector3(0, 0.2, 2.9), "Machine", 9.0, 160.0)
	_horn = Sounds.spot(self, HORNS[0], Vector3(0, 0.9, 0.2 - bus.shape["half"]), "World", 26.0, 420.0)
	_wiper = Sounds.flat(self, "wiper", "Cabin")
	_rattle = Sounds.flat(self, "cabin_rattle", "Cabin")
	_people = Sounds.flat(self, "passengers", "Cabin")
	_wind = Sounds.flat(self, "wind", "Cabin")
	for i in 4:
		_shots.append(Sounds.spot(self, "", Vector3.ZERO, "Machine", 9.0, 150.0))
	for i in 3:
		var p := AudioStreamPlayer.new()
		p.bus = "Cabin"
		add_child(p)
		_cabin_shots.append(p)
	bus.sounded.connect(_on_event)
	bus.train.shifted.connect(func() -> void: _on_event("shift", 1.0))
	bus.train.lifted_off.connect(func() -> void: _on_event("turbo_release", 0.8))

## The driver is in: doors, air and switches are heard from now on.
func wake() -> void:
	_live = true

func crank() -> void:
	_starting = 1.45
	_starter = _shots[_next % _shots.size()]
	_shot("engine_start", bus.shape["engine"], 0.8, 1.0)

## Key off, or the starter let go before the engine caught.
func cut() -> void:
	if bus.train.running:
		_shot("engine_stop", bus.shape["engine"], 0.6, 1.0)
	elif _starter and _starting > 0.0:
		_starter.stop()
	_starting = 0.0

func horn(on: bool) -> void:
	if not on:
		if horn_kind != 3:
			_horn.stop()
		return
	_horn.stream = Sounds.get_wav(HORNS[horn_kind])
	_horn.volume_db = 0.0
	_horn.play()

func _on_event(what: String, strength: float) -> void:
	if not _live:
		return
	var n := what
	var at := Vector3(0, 0.6, 2.9)
	match what:
		"brake_release": n = "brake_release_%d" % randi_range(1, 3)
		"thump": n = "thump_%d" % randi_range(1, 3)
		"door_open", "door_close": at = bus.shape["door"] + Vector3.UP
		"crash": at = Vector3(0, 1.2, 0.5 - bus.shape["half"])
		"shift", "turbo_release": at = bus.shape["engine"]
		"brake_apply": at = bus.shape["driver"] * Vector3(1, 0.6, 1)
	if what.begins_with("indicator") or what in ["key_in", "key_turn", "chime"]:
		_cabin(n, MIX[what])
		return
	_shot(n, at, MIX[what] * strength, randf_range(0.94, 1.06))
	if what == "thump" and randf() < 0.5:
		_cabin("creak_%d" % randi_range(1, 3), MIX["creak"] * strength)

func _shot(n: String, at: Vector3, linear: float, pitch: float) -> void:
	var p := _shots[_next % _shots.size()]
	_next += 1
	p.stream = Sounds.get_wav(n)
	p.position = at
	p.volume_db = linear_to_db(maxf(linear, 0.001))
	p.pitch_scale = pitch
	p.play()

func _cabin(n: String, linear: float) -> void:
	for p in _cabin_shots:
		if not p.playing:
			p.stream = Sounds.get_wav(n)
			p.volume_db = linear_to_db(linear)
			p.pitch_scale = randf_range(0.95, 1.05)
			p.play()
			return

func _process(delta: float) -> void:
	if bus == null:
		return
	_starting = maxf(0.0, _starting - delta)
	_gain = move_toward(_gain, 1.0 if _live and bus.train.running and _starting <= 0.0 else 0.0, delta * (2.5 if bus.train.running else 6.0))
	var r := maxf(bus.train.rpm, 300.0) * (1.0 + 0.006 * sin(Time.get_ticks_msec() * 0.0021) + 0.004 * sin(Time.get_ticks_msec() * 0.0057))
	var load := clampf(bus.train.load, 0.0, 1.0)
	var i := 0
	while i < POINTS.size() - 2 and r > POINTS[i + 1]:
		i += 1
	var x := clampf(log(r / POINTS[i]) / log(POINTS[i + 1] / POINTS[i]), 0.0, 1.0)
	var loud := _gain * lerpf(0.66, 1.2, clampf((r - 650.0) / 1600.0, 0.0, 1.0))
	for k in POINTS.size():
		var w := cos(x * PI * 0.5) if k == i else sin(x * PI * 0.5) if k == i + 1 else 0.0
		var pitch: float = r / POINTS[k] * bus.shape["pitch"]
		var on := _on[k]
		Sounds.level(_off[k], w * loud * (1.0 if on == null else cos(load * PI * 0.5) * 0.8), pitch)
		if on:
			Sounds.level(on, w * loud * sin(load * PI * 0.5), pitch)
	Sounds.level(_turbo, _gain * bus.train.boost * bus.train.boost * 0.16, 0.55 + 0.6 * (r / 2300.0) * (0.5 + 0.5 * bus.train.boost))
	var v := absf(bus.current_speed_kmh) / 3.6
	var roll := clampf(v / 24.0, 0.0, 1.0)
	var wet: float = bus.world.wet
	var loose := bus.ground_kind == 2
	var tone := 0.62 + 0.55 * roll
	Sounds.level(_tyres["tyre_dry"], 0.0 if loose or not _live else pow(roll, 1.3) * 0.55 * (1.0 - 0.6 * wet), tone)
	Sounds.level(_tyres["tyre_wet"], 0.0 if loose or not _live else pow(roll, 1.2) * 0.60 * wet, tone)
	Sounds.level(_tyres["tyre_gravel"], sqrt(clampf(v / 9.0, 0.0, 1.0)) * 0.6 if loose and _live else 0.0, tone + 0.1)
	Sounds.level(_skid, bus.slip * 0.5 * (1.0 - 0.6 * wet) if _live and v > 1.0 and not loose else 0.0, 0.9 + 0.2 * roll)
	Sounds.level(_wiper, 0.35 if bus.wipers and _live else 0.0)
	Sounds.level(_rattle, _gain * clampf(bus.jolt * 1.1 + 0.07 * (1.0 - clampf((r - 650.0) / 500.0, 0.0, 1.0)) + roll * 0.06, 0.0, 0.55), 0.9 + 0.2 * roll)
	Sounds.level(_people, 0.42 * sqrt(minf(1.0, bus.riders / 40.0)) if _live else 0.0)
	Sounds.level(_wind, pow(clampf((v - 9.0) / 20.0, 0.0, 1.0), 1.5) * 0.4 if _live else 0.0, 0.8 + 0.4 * roll)
	# Body panels work now and then while the bus leans.
	_creak -= delta * (0.3 + bus.jolt * 4.0 + absf(bus._spring_v.z) * 6.0)
	if _creak <= 0.0:
		_creak = randf_range(3.0, 9.0)
		if v > 1.5 and _live:
			_cabin("creak_%d" % randi_range(1, 3), 0.14)
