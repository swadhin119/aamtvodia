class_name Sounds
extends RefCounted
## Loads the audio set and lays out the mixer: Machine and World get muffled when the camera is indoors.

static var _lib := {}
static var ear := Vector3.ZERO   ## Camera position, refreshed every frame by the game.

static func setup_mixer() -> void:
	if AudioServer.get_bus_index("World") >= 0:
		return
	for n: String in ["Machine", "World", "Cabin"]:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, n)
		AudioServer.set_bus_send(i, "Master")
		if n != "Cabin":
			var f := AudioEffectLowPassFilter.new()
			f.cutoff_hz = 18000.0
			f.resonance = 0.35
			AudioServer.add_bus_effect(i, f)
	var limit := AudioEffectHardLimiter.new()
	limit.ceiling_db = -0.8
	AudioServer.add_bus_effect(0, limit)

## indoors: 0 outside, 1 inside the closed bus.
static func muffle(indoors: float) -> void:
	for item: Array in [["Machine", 1500.0, -3.0], ["World", 900.0, -11.0]]:
		var i := AudioServer.get_bus_index(item[0])
		if i >= 0:
			(AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter).cutoff_hz = lerpf(18000.0, item[1], sqrt(indoors))
			AudioServer.set_bus_volume_db(i, item[2] * indoors)
	var c := AudioServer.get_bus_index("Cabin")
	if c >= 0:
		AudioServer.set_bus_volume_db(c, lerpf(-60.0, 0.0, clampf(indoors * 1.6, 0.0, 1.0)))

static func get_wav(n: String) -> AudioStream:
	if not _lib.has(n):
		_lib[n] = load("res://assets/audio/%s.wav" % n)
	return _lib[n]

static func spot(parent: Node3D, stream: String, at: Vector3, bus: String, size := 8.0, reach := 180.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	if stream != "":
		p.stream = get_wav(stream)
	p.position = at
	p.bus = bus
	p.unit_size = size
	# Never use max_distance: Godot 4.8's mixer corrupts memory when a player on a custom bus is beyond it
	# and its pitch changes. level() silences distant loops instead.
	p.set_meta("reach", reach)
	p.max_db = 6.0
	p.attenuation_filter_cutoff_hz = 6000.0
	parent.add_child(p)
	return p

static func flat(parent: Node, stream: String, bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = get_wav(stream)
	p.bus = bus
	p.volume_db = -80.0
	parent.add_child(p)
	return p

## Sets a loop's level and stops it completely while inaudible, to spare the phone's CPU.
static func level(p: Node, linear: float, pitch := 1.0) -> void:
	if linear < 0.004 or (p is AudioStreamPlayer3D and p.is_inside_tree() and p.global_position.distance_to(ear) > p.get_meta("reach")):
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(linear)
	p.pitch_scale = pitch
	if not p.playing:
		p.play(randf() * p.stream.get_length())
