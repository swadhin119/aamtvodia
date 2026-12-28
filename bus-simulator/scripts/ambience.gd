class_name Ambience
extends Node3D
## Background of the place the bus is in: town, open country, night insects, sea, rain and stations.

var world: BusWorld
var bus: BusController
var dark := 0.0
var indoors := 0.0
var _beds := {}
var _station: AudioStreamPlayer3D
var _rain_roof: AudioStreamPlayer
var _mix := {"city": 0.0, "countryside": 0.0, "night": 0.0, "sea": 0.0, "rain_out": 0.0}
var _aim := {"city": 0.0, "countryside": 0.0, "night": 0.0, "sea": 0.0, "rain_out": 0.0}
var _clock := 0.0

func _ready() -> void:
	for n: String in _mix:
		_beds[n] = Sounds.flat(self, n, "World")
	_rain_roof = Sounds.flat(self, "rain_roof", "Cabin")
	_station = Sounds.spot(self, "station", Vector3.ZERO, "World", 14.0, 95.0)

func _process(delta: float) -> void:
	if not is_instance_valid(bus) or world == null:
		return
	_clock -= delta
	if _clock <= 0.0:
		_clock = 0.5
		var p := bus.global_position
		var h := world.nearest(Vector2(p.x, p.z), 3)
		var town := 1.0 if not h.is_empty() and world.edges[h["edge"]]["zone"] != "" and world.edges[h["edge"]]["zone"] != "alpine" else 0.0
		_aim["city"] = 0.42 * town * (1.0 - 0.35 * dark)
		_aim["countryside"] = 0.40 * (1.0 - town * 0.8) * (1.0 - dark) * (1.0 - world.wet)
		_aim["night"] = 0.34 * (1.0 - town * 0.5) * dark * (1.0 - world.wet)
		_aim["rain_out"] = 0.5 * world.wet
		var low := 0
		for i in 8:
			var q := Vector2(p.x, p.z) + Vector2.from_angle(i * PI / 4.0) * 170.0
			low += 1 if world.ground(q.x, q.y) < 0.5 else 0
		_aim["sea"] = minf(low, 4.0) * 0.11
		var best := 90.0
		for n: String in world.places:
			if world.places[n]["icon"] == "pump":
				continue
			var d: Array = world.places[n]["pos"]
			var at := Vector3(d[0], world.surface(d[0], d[1]) + 2.0, d[1])
			if at.distance_to(p) < best:
				best = at.distance_to(p)
				_station.global_position = at
		Sounds.level(_station, 0.7 * (1.0 - 0.5 * dark) if best < 90.0 else 0.0)
	for n: String in _mix:
		_mix[n] = move_toward(_mix[n], _aim[n], delta * 0.25)
		Sounds.level(_beds[n], _mix[n])
	Sounds.level(_rain_roof, world.wet * 0.55)
