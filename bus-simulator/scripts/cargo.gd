class_name Cargo
extends Node3D
## Parcels at the stops and the porter who carries them, one at a time on his head, between the
## pavement and the luggage bay (or up to the roof of the mini bus). Shift does the counting.

signal moved(on: bool)         ## A parcel has gone on board or has been put down.

const PACE := 1.9              ## m/s
const LIFT := 0.45             ## Seconds to pick up or put down
const PORTER := 3              ## Figure in People

var bus: BusController
var busy := false
var _pile: Array[MeshInstance3D] = []
var _stowed: Array[MeshInstance3D] = []
var _jobs: Array[bool] = []    ## true: on board, false: off
var _man: MultiMeshInstance3D
var _here := false
var _at := Vector3.ZERO
var _yaw := 0.0
var _run := 0.0
var _path: Array[Vector3] = []
var _held: MeshInstance3D
var _wait := 0.0
var _taken := 0                ## Parcels put down on this pavement, for their places
var _said: AudioStreamPlayer3D

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_man = People.holder(PORTER, true, self)
	_man.custom_aabb = AABB(Vector3(-9000, -100, -9000), Vector3(18000, 400, 18000))
	_man.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_said = Sounds.spot(self, "parcel", Vector3.ZERO, "World", 5.0, 60.0)

func reset(p_bus: BusController) -> void:
	for m in _pile + _stowed:
		if is_instance_valid(m):
			m.queue_free()
	if is_instance_valid(_held):
		_held.queue_free()
	_held = null
	_pile.clear()
	_stowed.clear()
	_jobs.clear()
	_path.clear()
	busy = false
	_here = false
	_man.visible = false
	bus = p_bus

func _box(i: int) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = Mats.mesh(["cargo_a", "cargo_b", "cargo_c"][(i * 7 + i / 3) % 3])
	return m

func _spot(local: Vector3) -> Vector3:
	return ground(bus.global_transform * local, local.x < -2.0)

func ground(p: Vector3, kerb: bool) -> Vector3:
	p.y = bus.world.surface(p.x, p.z) + (0.14 if kerb else 0.02)
	return p

## Parcels that wait at a stop, stacked where a well-parked bus of this model opens its bay.
func pile(count: int, stop: Transform3D) -> void:
	for m in _pile:
		m.queue_free()
	_pile.clear()
	_taken = 0
	_here = false
	var base: Vector3 = bus.shape["stack_at"]
	for i in count:
		var m := _box(i + int(absf(stop.origin.x)))
		add_child(m)
		m.global_transform = Transform3D(stop.basis * Basis(Vector3.UP, PI * 0.5 + i * 0.4), ground(stop * (base + Vector3(-0.1 * (i % 2), 0, (i / 2) * 0.62)), true) + Vector3.UP * (0.37 if i % 2 else 0.0))
		_pile.append(m)

## `off` parcels to be put down here, then `on` from the pavement.
func begin(off: int, on: int) -> void:
	_jobs.clear()
	for i in off:
		_jobs.append(false)
	for i in on:
		_jobs.append(true)
	busy = not _jobs.is_empty()
	if busy:
		_here = true
		_at = _spot(bus.shape["stack_at"] + Vector3(-0.5, 0, -0.5))
		_yaw = bus.global_rotation.y - PI * 0.5
		bus.hatch_open = true
		_wait = 0.0
		_go(_jobs[0], false)

func loading() -> bool:
	return busy and _jobs.has(true)

## No more loading; what is in his hands still goes on board.
func skip() -> void:
	var holding := _held != null
	_jobs = _jobs.filter(func(j: bool) -> bool: return not j)
	if holding and (_jobs.is_empty() or _held.get_meta("on", false)):
		_jobs.push_front(true)
	if _jobs.is_empty():
		_finish()
	elif not holding:
		_go(_jobs[0], false)

func _finish() -> void:
	busy = false
	_path.clear()
	if is_instance_valid(bus):
		bus.hatch_open = false

## Way to the pick-up point, or with a parcel to where it goes.
func _go(on: bool, carrying: bool) -> void:
	var to_bus := on == carrying
	_path.clear()
	var load_at: Vector3 = bus.shape["load_at"]
	if load_at.x > 0.0:    # Round the back of the bus
		_path.append(_spot(Vector3(-bus.shape["wide"] - 0.45, 0, load_at.z + 0.1)))
	if to_bus:
		_path.append(_spot(load_at))
	elif on and not _pile.is_empty():
		var p := _pile[-1].global_position
		var away := (bus.global_position - p) * Vector3(1, 0, 1)
		_path.append(ground(p + away.normalized() * 0.45, true))
	else:
		_path.append(_spot(bus.shape["stack_at"] + Vector3(-0.1, 0, 1.4 + (_taken % 6) * 0.5)))

## The man stands somewhere, e.g. while the bus is being serviced.
func stand(at: Vector3, yaw: float) -> void:
	_here = true
	_at = at
	_yaw = yaw

func leave() -> void:
	if not busy:
		_here = false

func _process(delta: float) -> void:
	if not is_instance_valid(bus):
		return
	if busy and (not bus.hatch_open or bus.hatch >= 1.0):
		_step(delta)
	_man.visible = _here
	if not _here:
		return
	var x := Transform3D(Basis(Vector3.UP, _yaw), _at)
	var buf := PackedFloat32Array()
	if busy and _wait <= 0.0 and not _path.is_empty():
		var f := fmod(_run / People.STRIDE, 1.0) * People.WALK
		People.put(buf, x, Color("7f3b2c", 0.3), floorf(f), fmod(floorf(f) + 1.0, People.WALK), f - floorf(f), PORTER)
	else:
		People.put(buf, x, Color("7f3b2c", 0.3), People.STAND[0], People.STAND[0] + 1.0, -0.4, PORTER)
	People.fill(_man, buf)
	if is_instance_valid(_held):
		_held.global_transform = x.translated_local(Vector3(0, 1.74 + 0.012 * sin(_run / People.STRIDE * TAU * 2.0), 0))

func _step(delta: float) -> void:
	if _jobs.is_empty():
		_finish()
		return
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			_act()
		return
	if _path.is_empty():
		_wait = LIFT
		return
	var way := (_path[0] - _at) * Vector3(1, 0, 1)
	var go := minf(way.length(), PACE * delta)
	if way.length() < 0.06:
		_path.pop_front()
		return
	_at += way.normalized() * go
	_at.y = move_toward(_at.y, _path[0].y, delta)
	_run += go
	_yaw = lerp_angle(_yaw, atan2(-way.x, -way.z), 1.0 - exp(-12.0 * delta))

func _act() -> void:
	var on: bool = _jobs[0]
	_said.global_position = _at + Vector3.UP
	_said.play()
	if _held == null:
		if on:
			_held = _pile.pop_back() if not _pile.is_empty() else null
			if _held == null:
				_held = _box(_stowed.size())
				add_child(_held)
		else:
			if not _stowed.is_empty():
				(_stowed.pop_back() as Node).queue_free()
			_held = _box(_stowed.size())
			add_child(_held)
		_held.set_meta("on", on)
		_go(on, true)
		return
	if on:
		_held.reparent(bus._bay if bus._bay else bus._body, false)
		_held.transform = _slot(_stowed.size())
		_held.layers = 2
		_stowed.append(_held)
	else:
		_held.global_transform = Transform3D(Basis(Vector3.UP, _yaw + _taken * 0.5), _at + Basis(Vector3.UP, _yaw) * Vector3(0, 0, -0.45))
		_pile.push_front(_held)
		_taken += 1
	_held = null
	_jobs.pop_front()
	moved.emit(on)
	if _jobs.is_empty():
		_finish()
	else:
		_go(_jobs[0], false)

func _slot(i: int) -> Transform3D:
	var turn := Basis(Vector3.UP, 0.12 * ((i * 5) % 3 - 1))
	if bus._bay == null:   # Roof carrier
		return Transform3D(turn, Vector3([-0.52, 0.12, 0.62][i % 3], 3.045, 2.7 - (i / 3) * 0.66))
	i = i % 8
	return Transform3D(turn * Basis(Vector3.UP, PI * 0.5), Vector3(-0.98 if i % 4 < 2 else -0.52, 0.47 if i < 4 else 0.86, -1.10 if i % 2 else -0.55))
