class_name Shift
extends RefCounted
## One trip along a line: who waits where, who gets off, the timetable and what it earns.

const HALT := 26.0              ## Seconds planned per stop
const GRACE := 20.0             ## This late still counts as on time.
const LATE_FINE := 0.5          ## Stars
const CRASH_FINE := 100
const PORTER := 3.5             ## Seconds per parcel in the timetable
const ROUGH := 0.2              ## What a crash takes off the fee of the parcels on board

var index := 0
var line := {}
var at := 0                     ## Stop we are heading for or standing at
var doors := false
var over := false
var riding: Array[int] = []     ## Per stop: passengers on board who want to get off there
var waiting: Array[int] = []
var due: Array[float] = []      ## Seconds after leaving the first stop
var time := 0.0
var carried := 0
var fares := 0
var crashes := 0
var late := 0
var resets := 0
var comfort := 1.0              ## People pay more for a better bus.
var insured := false
var seats := 40
var space := 12                 ## Parcels the bus can take
var clean := 1.0                ## Nobody tips for a dirty bus.
var parcels: Array = []         ## {from, to, fee, state}: 0 waits, 1 on board, 2 delivered, 3 left behind
var care := 1.0
var freight := 0
var served := 0
var _acc := 0.0
var _off := 0
var _rng := RandomNumberGenerator.new()

func _init(p_index: int, seed_: int) -> void:
	index = p_index
	line = Career.lines[index]
	_rng.seed = seed_
	var n: int = line["stops"].size()
	var t := 0.0
	for i in n:
		riding.append(0)
		waiting.append(_rng.randi_range(int(line["crowd"][0]), int(line["crowd"][1])) if i < n - 1 else 0)
		if i > 0:
			t += line["legs"][i - 1] / float(line["pace"]) + HALT   # Pace: m/s the timetable reckons with
		due.append(t)
	var r := RandomNumberGenerator.new()   # Of its own, so the passengers stay the same.
	r.seed = seed_ * 31 + 5
	for i in n - 1:
		for k in r.randi_range(2 if i == 0 else 0, 4 if i == 0 else 3):
			var to := r.randi_range(i + 1, n - 1)
			parcels.append({"from": i, "to": to, "fee": roundi(20.0 + 22.0 * metres(i, to) / 1000.0), "state": 0})
	for p: Dictionary in parcels:   # The porter needs his time at both ends.
		for k in range(int(p["from"]) + 1, n):
			due[k] += PORTER if k <= int(p["to"]) else 2.0 * PORTER

func metres(a: int, b: int) -> float:
	var m := 0.0
	for i in range(a, b):
		m += line["legs"][i]
	return m

func _where(end: String, state: int) -> Array:
	return parcels.filter(func(p: Dictionary) -> bool: return p[end] == at and p["state"] == state)

func stowed() -> int:
	return parcels.filter(func(p: Dictionary) -> bool: return p["state"] == 1).size()

func to_unload() -> int:
	return _where("to", 1).size()

## Parcels waiting here that will fit once the ones for this stop are out.
func to_load() -> int:
	return mini(_where("from", 0).size(), space - stowed() + to_unload())

## The porter has moved one. Returns the ₹ it brought.
func parcel(on: bool) -> int:
	var here := _where("from", 0) if on else _where("to", 1)
	if here.is_empty():
		return 0
	here[0]["state"] = 1 if on else 2
	var got := 0 if on else roundi(here[0]["fee"] * care)
	freight += got
	return got

func delivered() -> int:
	return parcels.filter(func(p: Dictionary) -> bool: return p["state"] == 2).size()

func crash() -> void:
	crashes += 1
	care = maxf(0.4, care - ROUGH)

func stop() -> String:
	return line["stops"][mini(at, line["stops"].size() - 1)]

func last() -> bool:
	return at == line["stops"].size() - 1

func aboard() -> int:
	var n := 0
	for r in riding:
		n += r
	return n

func left() -> float:
	return due[at] - time

func arrive() -> bool:
	doors = true
	_off = riding[at]
	served = at + 1
	var was_late := at > 0 and left() < -GRACE
	late += int(was_late)
	return not was_late

## While the door is open. Returns "off", "on", "" or "go" when everybody is done.
func serve(delta: float) -> String:
	_acc += delta
	if _acc < 0.2:
		return ""
	_acc = 0.0
	if riding[at] > 0:
		riding[at] -= 1
		return "off"
	if waiting[at] > 0 and aboard() < seats:
		waiting[at] -= 1
		var to := _rng.randi_range(at + 1, riding.size() - 1)
		riding[to] += 1
		carried += 1
		var m := 0.0
		for i in range(at, to):
			m += line["legs"][i]
		fares += roundi((12.0 + 14.0 * m / 1000.0) * comfort)
		return "on"
	return "go"

func depart() -> void:
	doors = false
	for p: Dictionary in _where("from", 0):
		p["state"] = 3
	if last():
		over = true
	else:
		at += 1

func stars() -> float:
	return clampf(5.0 - crashes - LATE_FINE * late - 0.5 * resets, 1.0, 5.0)

func tip() -> int:
	return roundi(fares * maxf(0.0, (stars() - 3.0) * 0.1) * lerpf(0.4, 1.0, smoothstep(0.1, 0.6, clean)))

func fine() -> int:
	return crashes * each_fine()

func each_fine() -> int:
	return roundi(CRASH_FINE * (1.0 - Career.COVER)) if insured else CRASH_FINE

func pay() -> int:
	return maxi(0, fares + freight + tip() - fine())

func xp() -> int:
	var m := 0.0
	for i in mini(maxi(served - 1, 0), line["legs"].size()):
		m += line["legs"][i]
	return roundi((carried * 3 + delivered() * 4 + m * 0.03) * (0.5 + stars() * 0.12))
