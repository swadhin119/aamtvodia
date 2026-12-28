class_name Bodies
extends RefCounted
## Measures of the bus models: where the wheels, the driver, the seats, the door and the lamps are.
## The same numbers built the meshes in tools/build_bus.py. Metres; the nose points along -Z.

const NAMES := ["coach", "mini", "sleeper"]    ## The place in this list is what other players are sent.
const ALL := {
	"coach": {"tex": "bus", "body": "bus_body", "cabin": "bus_cabin", "pit": "bus_cockpit", "half": 6.0, "wide": 1.275, "tall": 3.5,
		"wheelbase": 6.4, "axles": [-3.4, 2.95, 4.2], "rear": 3.5, "radius": 0.5, "track": 1.08, "mass": 12800.0, "area": 8.2,
		"seats": 40, "driver": Vector3(0.62, 0.84, -4.18), "eye": Vector3(0.62, 2.16, -4.33), "pit_at": Vector3.ZERO, "pit_in": 0.0,
		"door": Vector3(-1.25, 0.35, -4.95), "door_zone": Vector4(-5.64, -4.60, 0.50, 3.0), "slide": 0.92,
		"hatch": Vector4(-1.40, -0.25, 0.42, 1.42), "parcels": 12, "load_at": Vector3(-1.78, 0, -0.82), "stack_at": Vector3(-2.40, 0, 0.3),
		"board": Vector3(0, 3.185, -5.66), "board_px": 0.0032, "lamps": Vector3(0.95, 0.95, -6.1), "engine": Vector3(0, 0.9, 5.2), "pitch": 1.0, "light": Vector3(0, 2.45, -1.2), "filler": Vector3(-1.30, 0.95, 2.0)},
	"mini": {"tex": "mini", "body": "mini_body", "cabin": "mini_cabin", "pit": "mini_cockpit", "half": 3.8, "wide": 1.15, "tall": 3.2,
		"wheelbase": 4.3, "axles": [-2.75, 1.55], "rear": 1.55, "radius": 0.42, "track": 0.96, "mass": 5200.0, "area": 5.6,
		"seats": 25, "driver": Vector3(0.495, 0.84, -1.98), "eye": Vector3(0.495, 2.12, -2.13), "pit_at": Vector3(0, 0, 2.2), "pit_in": 0.125,
		"door": Vector3(-1.13, 0.35, -1.67), "door_zone": Vector4(-2.15, -1.18, 0.45, 2.45), "slide": 0.95,
		"hatch": Vector4(0, 0, 1, 0), "parcels": 8, "load_at": Vector3(0.63, 0, 4.45), "stack_at": Vector3(-2.35, 0, 2.4),
		"board": Vector3(0, 2.632, -3.40), "board_px": 0.0024, "lamps": Vector3(0.79, 0.86, -3.85), "engine": Vector3(0, 0.9, -2.7), "pitch": 1.22, "light": Vector3(0, 2.2, 0.4), "filler": Vector3(-1.17, 0.72, 0.36)},
	"sleeper": {"tex": "sleeper", "body": "sleeper_body", "cabin": "sleeper_cabin", "pit": "bus_cockpit", "half": 6.0, "wide": 1.275, "tall": 3.95,
		"wheelbase": 6.5, "axles": [-3.4, 3.1], "rear": 3.1, "radius": 0.5, "track": 1.08, "mass": 13900.0, "area": 9.1,
		"seats": 30, "driver": Vector3(0.62, 0.84, -4.18), "eye": Vector3(0.62, 2.16, -4.33), "pit_at": Vector3.ZERO, "pit_in": 0.0,
		"door": Vector3(-1.25, 0.35, -4.95), "door_zone": Vector4(-5.64, -4.60, 0.50, 3.0), "slide": 0.92,
		"hatch": Vector4(-1.40, -0.25, 0.42, 1.42), "parcels": 16, "load_at": Vector3(-1.78, 0, -0.82), "stack_at": Vector3(-2.40, 0, 0.3),
		"board": Vector3(0, 3.185, -5.66), "board_px": 0.0032, "lamps": Vector3(1.08, 0.93, -6.1), "engine": Vector3(0, 0.9, 5.2), "pitch": 0.96, "light": Vector3(-0.22, 2.7, -0.6), "lit": 2.4, "filler": Vector3(-1.30, 0.95, 1.6)},
}

static func of(kind: String) -> Dictionary:
	return ALL[kind if ALL.has(kind) else "coach"]

## Where passenger i sits or lies: feet of the figure, which looks along -Z when upright.
static func seat(kind: String, i: int) -> Transform3D:
	match kind:
		"mini":
			if i >= 20:   # Bench across the back
				return Transform3D(Basis.IDENTITY, Vector3(-0.83 + (i - 20) * 0.415, 0.86, 3.12))
			return Transform3D(Basis.IDENTITY, Vector3([-0.83, -0.43, 0.43, 0.83][i % 4], 0.86, -0.70 + (i / 4) * 0.76))
		"sleeper":        # On the back, head towards the front: three below and three above in each of five bays
			var x: float = [-0.82, 0.33, 0.87][i % 3]
			var y := 1.37 if i % 6 < 3 else 2.60
			return Transform3D(Basis(Vector3.LEFT, Vector3.FORWARD, Vector3.DOWN), Vector3(x, y, -1.74 + (i / 6) * 1.82))
	return Transform3D(Basis.IDENTITY, Vector3([-0.96, -0.50, 0.50, 0.96][i % 4], 0.86, -2.93 + (i / 4) * 0.87))
