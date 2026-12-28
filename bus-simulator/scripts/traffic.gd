class_name Traffic
extends Node3D
## Cars that follow the road in both directions and brake for the bus and each other.

class Car:
	var body: AnimatableBody3D
	var offset: float
	var dir: float
	var speed := 0.0
	var cruise: float

var world: BusWorld
var bus: BusController
var cars: Array[Car] = []

func setup(p_world: BusWorld, p_bus: BusController, count: int) -> void:
	world = p_world
	bus = p_bus
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var start := world.offset_of(bus.global_position)
	for i in count:
		var car := Car.new()
		car.dir = 1.0 if i % 2 == 0 else -1.0
		car.offset = fposmod(start + 60.0 + (world.length - 120.0) * i / count, world.length)
		car.cruise = rng.randf_range(8.0, 12.0)
		car.body = _make_car(Color.from_hsv(rng.randf(), rng.randf_range(0.1, 0.8), rng.randf_range(0.4, 0.95)))
		add_child(car.body)
		cars.append(car)
		_apply(car)
		car.body.reset_physics_interpolation()

func _apply(car: Car) -> void:
	var x := world.road_xform(car.offset, world.side * car.dir * BusWorld.LANE)
	if car.dir < 0.0:
		x.basis = x.basis.rotated(Vector3.UP, PI)
	car.body.global_transform = x

func _physics_process(delta: float) -> void:
	for car in cars:
		var gap := 999.0
		for other in cars:
			if other != car and other.dir == car.dir:
				gap = minf(gap, fposmod((other.offset - car.offset) * car.dir, world.length))
		var rel := car.body.global_transform.affine_inverse() * bus.global_position
		if rel.z < 0.0 and absf(rel.x) < 3.2:
			gap = minf(gap, -rel.z - 3.0)
		var want := car.cruise * clampf((gap - 7.0) / 14.0, 0.0, 1.0)
		car.speed = move_toward(car.speed, want, (9.0 if want < car.speed else 2.5) * delta)
		car.offset = fposmod(car.offset + car.dir * car.speed * delta, world.length)
		_apply(car)

## Moves cars away from a spot where the bus is about to appear.
func clear_near(offset: float) -> void:
	for car in cars:
		var d := fposmod(car.offset - offset + world.length * 0.5, world.length) - world.length * 0.5
		if absf(d) < 18.0:
			car.offset = fposmod(offset + 45.0 * car.dir, world.length)
			_apply(car)
			car.body.reset_physics_interpolation()

func _make_car(paint: Color) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.8, 1.4, 4.2)
	col.shape = shape
	col.position.y = 0.95
	body.add_child(col)
	var kit := MeshKit.new()
	kit.box(Vector3(0, 0.75, 0), Vector3(1.8, 0.6, 4.2), paint)
	kit.box(Vector3(0, 1.3, 0.2), Vector3(1.55, 0.55, 2.2), Color(0.1, 0.16, 0.2))
	kit.box(Vector3(0, 1.6, 0.2), Vector3(1.6, 0.08, 2.1), paint)
	for x: float in [-0.65, 0.65]:
		kit.box(Vector3(x, 0.82, -2.11), Vector3(0.35, 0.18, 0.04), Color(1, 0.97, 0.85))
		kit.box(Vector3(x, 0.82, 2.11), Vector3(0.35, 0.18, 0.04), Color(0.8, 0.05, 0.05))
	for x: float in [-0.85, 0.85]:
		for z: float in [-1.3, 1.3]:
			kit.cylinder(Vector3(x, 0.42, z), 0.34, 0.34, 0.22, Color(0.07, 0.07, 0.08), Vector3(0, 0, PI / 2), 12)
	body.add_child(kit.instance(0.45, 0.1))
	return body
