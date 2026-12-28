class_name Powertrain
extends RefCounted
## Turbo-diesel, clutch and six-speed automated gearbox. Works in SI units and gives a force at the wheels.

signal shifted
signal lifted_off   ## Throttle closed under boost: the turbo dumps its pressure.

const RATIOS := [6.9, 4.13, 2.52, 1.62, 1.0, 0.78]
const REVERSE := 6.3
const FINAL := 4.9
const WHEEL_R := 0.5
const IDLE := 650.0
const GOVERNED := 2300.0
const SHIFT_TIME := 0.55
## Full-load torque as a share of the peak, over rpm.
const CURVE := [[500.0, 0.35], [650.0, 0.5], [900.0, 0.78], [1150.0, 1.0], [1650.0, 1.0], [2000.0, 0.88], [2300.0, 0.70], [2450.0, 0.0]]

var peak_torque := 1050.0
var gear := 1               # 1..6, -1 is reverse
var rpm := IDLE
var boost := 0.0
var load := 0.0             # 0..1, how hard the engine is pulling
var engine_braking := false
var running := false
var cranking := false
var _shift := 0.0
var _wait := 0.0

func reset() -> void:
	gear = 1
	rpm = IDLE if running else 0.0
	boost = 0.0
	load = 0.0
	_shift = 0.0

func ratio() -> float:
	return (REVERSE if gear < 0 else RATIOS[gear - 1]) * FINAL

func torque_at(r: float) -> float:
	for i in range(1, CURVE.size()):
		if r <= CURVE[i][0]:
			return peak_torque * lerpf(CURVE[i - 1][1], CURVE[i][1], clampf((r - CURVE[i - 1][0]) / (CURVE[i][0] - CURVE[i - 1][0]), 0.0, 1.0))
	return 0.0

## v: forward speed in m/s. Returns the drive force in newtons, positive forwards.
func step(delta: float, v: float, throttle: float, reverse: bool) -> float:
	if not running:
		rpm = move_toward(rpm, 210.0 if cranking else 0.0, delta * 900.0)
		load = 0.0
		boost = 0.0
		return 0.0
	if reverse != (gear < 0):
		gear = -1 if reverse else 1
		_shift = 0.0
	var wheel := absf(v) / WHEEL_R * 60.0 / TAU * ratio()
	_wait = maxf(0.0, _wait - delta)
	if _shift > 0.0:
		_shift -= delta
		rpm = lerpf(rpm, clampf(wheel, IDLE, GOVERNED), 1.0 - exp(-7.0 * delta))
		load = move_toward(load, 0.0, delta * 6.0)
		boost = move_toward(boost, 0.0, delta * 1.5)
		return 0.0
	# Below idle speed the clutch slips; it lets the engine rev up a little to pull away.
	var launch := lerpf(IDLE, 1250.0, throttle)
	var slipping := wheel < launch
	var want := launch if slipping else wheel
	rpm = lerpf(rpm, want, 1.0 - exp(-(6.0 if slipping else 18.0) * delta))
	if gear > 0 and _wait <= 0.0:
		var up := lerpf(1350.0, 1950.0, throttle)
		var down := lerpf(850.0, 1150.0, throttle)
		if wheel > up and gear < 6 and throttle > 0.05:
			_change(gear + 1)
		elif wheel < down and gear > 1:
			_change(gear - 1)
	# Boost lags behind demand, so full pull arrives a moment after the pedal.
	var target := throttle * smoothstep(800.0, 1400.0, rpm)
	if throttle < 0.1 and boost > 0.55:
		lifted_off.emit()
		boost = 0.3
	boost = move_toward(boost, target, delta * (0.9 if target > boost else 2.2))
	load = lerpf(load, throttle, 1.0 - exp(-9.0 * delta))
	var pull := torque_at(rpm) * throttle * (0.62 + 0.38 * boost)
	engine_braking = throttle < 0.05 and not slipping
	var drag := (0.09 + 0.10 * rpm / GOVERNED) * 1150.0 if engine_braking else 0.0
	var f := (pull * 0.88 * ratio() - drag * ratio()) / WHEEL_R
	return -f if gear < 0 else f

func _change(to: int) -> void:
	gear = to
	_shift = SHIFT_TIME
	_wait = 1.4
	shifted.emit()
