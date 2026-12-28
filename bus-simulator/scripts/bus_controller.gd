class_name BusController
extends CharacterBody3D
## Player coach. The nose points along -Z. Collisions move the root in the horizontal plane;
## height, pitch and roll come from the ground under each axle through a spring model.

signal crashed(impact: float)

const WHEELBASE := 6.4
const AXLES := [-3.4, 2.95, 4.2]
const MAX_STEER := deg_to_rad(40.0)
const GEAR_TOP := [14.0, 28.0, 42.0, 58.0, 78.0, 999.0]
const EYE := Vector3(0.62, 2.16, -4.33)

@export var max_speed_kmh: float = 80.0
@export var acceleration: float = 2.6
@export var braking: float = 7.0
@export var reverse_speed_kmh: float = 18.0

var world: BusWorld
var current_speed_kmh := 0.0
var steer_angle := 0.0
var gear := "N"
var rpm := 0.0
var headlights := false
var inside := false
var nav: SubViewport
var _touch := {"accelerate": false, "brake": false, "steer_left": false, "steer_right": false}
var _body: Node3D
var _cockpit: Node3D
var _steering: Node3D
var _needles: Array[Node3D] = []
var _wheels: Array = []   # [pivot, spinner, x, z, steers]
var _paint: Array[ShaderMaterial] = []
var _spots: Array[Light3D] = []
var _cabin_light: OmniLight3D
var _dash_light: OmniLight3D
var _beam: MeshInstance3D
var _riders: MultiMeshInstance3D
var _board: Label3D
var _probe: ReflectionProbe
var _engine: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _tyres: AudioStreamPlayer
var _hit_cooldown := 0.0
var _brake_glow := 0.0
var _spring := Vector3.ZERO      # heave, pitch, roll
var _spring_v := Vector3.ZERO
var _last_v := 0.0
var _smooth_y := 0.0

func setup(p_world: BusWorld, spec: Dictionary) -> void:
	world = p_world
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	max_speed_kmh = spec["max_speed_kmh"]
	acceleration = spec["acceleration"]
	_build()
	paint(Color(spec["color"]), Color(spec["accent"]), spec.get("metallic", 0.6))
	_engine = _player(Tones.engine(), -14.0)
	_horn = _player(Tones.horn(), -8.0)
	_tyres = _player(Tones.noise(), -60.0)

func start_engine() -> void:
	_engine.play()
	_tyres.play()

func stop_engine() -> void:
	_engine.stop()
	_tyres.stop()

func paint(color: Color, accent: Color, metallic: float) -> void:
	for m in _paint:
		m.set_shader_parameter("paint", color)
		m.set_shader_parameter("accent", accent)
		m.set_shader_parameter("flake", metallic)

func set_touch_action(action: String, pressed: bool) -> void:
	if action == "horn":
		if pressed:
			_horn.play()
		else:
			_horn.stop()
	elif _touch.has(action):
		_touch[action] = pressed

func release_all() -> void:
	for k: String in _touch:
		_touch[k] = false
	_horn.stop()

func place(xform: Transform3D) -> void:
	global_transform = xform
	velocity = Vector3.ZERO
	current_speed_kmh = 0.0
	steer_angle = 0.0
	_last_v = 0.0
	_spring = Vector3.ZERO
	_spring_v = Vector3.ZERO
	_smooth_y = world.surface(xform.origin.x, xform.origin.z)
	global_position.y = _smooth_y
	_suspend(0.016, 0.0, 0.0)
	reset_physics_interpolation()

func set_headlights(on: bool) -> void:
	headlights = on
	for s in _spots:
		s.visible = on
	_cabin_light.visible = on
	_beam.visible = on
	for m in _paint:
		m.set_shader_parameter("head", 1.0 if on else 0.0)
		m.set_shader_parameter("cabin", 1.0 if on else 0.0)

func set_inside(on: bool) -> void:
	inside = on
	_cockpit.visible = on
	_dash_light.visible = on
	if nav:
		nav.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

func set_probe(on: bool) -> void:
	_probe.visible = on
	# Inside its box the probe also decides the ambient light; keep it equal to the world's.
	var env := get_world_3d().environment
	if env:
		_probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		_probe.ambient_color = env.ambient_light_color
		_probe.ambient_color_energy = env.ambient_light_energy * 0.6

func set_riders(n: int) -> void:
	_riders.multimesh.visible_instance_count = clampi(n, 0, _riders.multimesh.instance_count)

func set_board(text: String) -> void:
	_board.text = text.to_upper()

func _held(action: String, key_a: Key, key_b: Key) -> bool:
	return _touch[action] or Input.is_key_pressed(key_a) or Input.is_key_pressed(key_b)

func _physics_process(delta: float) -> void:
	var gas := _held("accelerate", KEY_W, KEY_UP)
	var brake := _held("brake", KEY_S, KEY_DOWN)
	var steer := float(_held("steer_right", KEY_D, KEY_RIGHT)) - float(_held("steer_left", KEY_A, KEY_LEFT))
	var k := delta * 3.6
	if brake and current_speed_kmh > 0.0:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, braking * k)
	elif gas and current_speed_kmh < 0.0:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, braking * k)
	elif gas:
		# Pull fades towards top speed, so the bus feels heavy.
		var pull := lerpf(1.0, 0.25, clampf(current_speed_kmh / max_speed_kmh, 0.0, 1.0))
		current_speed_kmh = move_toward(current_speed_kmh, max_speed_kmh, acceleration * pull * k)
	elif brake:
		current_speed_kmh = move_toward(current_speed_kmh, -reverse_speed_kmh, acceleration * 0.6 * k)
	else:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, 0.8 * k)

	var v := current_speed_kmh / 3.6
	# Limit steering with speed so sideways grip stays near 4 m/s².
	var limit := minf(MAX_STEER, atan(WHEELBASE * 4.0 / maxf(v * v, 0.01)))
	steer_angle = move_toward(steer_angle, steer * limit, delta * (0.9 if steer != 0.0 else 1.5))
	steer_angle = clampf(steer_angle, -limit, limit)
	var yaw := v / WHEELBASE * tan(steer_angle)
	# Turn about the rear axle, as a real bus does.
	var rear := global_transform * Vector3(0, 0, AXLES[1])
	rotate_y(-yaw * delta)
	global_position += (rear - global_transform * Vector3(0, 0, AXLES[1])) * Vector3(1, 0, 1)

	var fwd := -global_transform.basis.z
	# Open ground drags, and steep slopes stop the bus.
	var ahead := world.surface(global_position.x + fwd.x * signf(v) * 7.0, global_position.z + fwd.z * signf(v) * 7.0)
	var climb := (ahead - _smooth_y) / 7.0
	if climb > 0.35:
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, 14.0 * k)
	velocity = fwd * v
	var wanted := velocity
	move_and_slide()
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		var impact := -wanted.dot(n)
		if absf(n.y) > 0.5 or impact <= 0.0:
			continue
		current_speed_kmh = move_toward(current_speed_kmh, 0.0, impact * 3.6)
		_spring_v.y += impact * 0.02
		if impact > 2.0 and _hit_cooldown <= 0.0:
			_hit_cooldown = 1.5
			crashed.emit(impact)
	_suspend(delta, (v - _last_v) / delta, v * yaw)
	_last_v = v
	_update_visuals(delta, v, gas, brake)

func _suspend(delta: float, accel: float, lateral: float) -> void:
	var o := global_position
	var right := global_basis.x
	var back := global_basis.z
	var f := world.surface(o.x + back.x * AXLES[0], o.z + back.z * AXLES[0])
	var r := world.surface(o.x + back.x * 3.5, o.z + back.z * 3.5)
	var a := world.surface(o.x - right.x * 1.1, o.z - right.z * 1.1)
	var b := world.surface(o.x + right.x * 1.1, o.z + right.z * 1.1)
	_smooth_y = lerpf(_smooth_y, (f + r) * 0.5, 1.0 - exp(-14.0 * delta))
	global_position.y = _smooth_y
	var bump := (sin(o.x * 1.7) + sin(o.z * 2.3)) * 0.0015 * minf(absf(_last_v), 15.0)
	var want := Vector3(bump * 0.4, atan((f - r) / 6.9) + clampf(accel, -8.0, 4.0) * 0.0042, atan((b - a) / 2.2) + clampf(lateral, -4.0, 4.0) * 0.010)
	_spring_v += ((want - _spring) * 90.0 - _spring_v * 9.5) * delta
	_spring += _spring_v * delta
	_body.position.y = _spring.x
	_body.rotation = Vector3(_spring.y, 0, _spring.z)
	for w: Array in _wheels:
		var p: Vector3 = o + right * w[2] + back * w[3]
		w[0].position.y = lerpf(w[0].position.y, world.surface(p.x, p.z) - _smooth_y + 0.5, 1.0 - exp(-30.0 * delta))

func _update_visuals(delta: float, v: float, gas: bool, brake: bool) -> void:
	for w: Array in _wheels:
		w[1].rotate_object_local(Vector3.RIGHT, -v * delta / 0.5)
		if w[4]:
			w[0].rotation.y = -steer_angle
	_steering.rotation = Vector3(-0.72, 0, 0)
	_steering.rotate_object_local(Vector3.BACK, -steer_angle * 7.0)
	_brake_glow = move_toward(_brake_glow, 1.0 if brake and v >= -0.1 else 0.0, delta * 8.0)
	_paint[0].set_shader_parameter("brake", _brake_glow)
	var speed := absf(current_speed_kmh)
	if current_speed_kmh < -0.5:
		gear = "R"
		rpm = 0.3 + 0.5 * speed / reverse_speed_kmh
	elif speed < 0.5:
		gear = "N"
		rpm = 0.45 if gas else 0.0
	else:
		var low := 0.0
		for i in GEAR_TOP.size():
			var top: float = GEAR_TOP[i] if i < 5 else maxf(max_speed_kmh, 79.0)
			if speed <= top or i == 5:
				gear = str(i + 1)
				rpm = 0.3 + 0.7 * clampf((speed - low) / (top - low), 0.0, 1.0)
				break
			low = top - 6.0
	var ease := minf(1.0, delta * 6.0)
	_needles[0].rotation.z = lerpf(_needles[0].rotation.z, deg_to_rad(135.0 - 270.0 * clampf(speed / 120.0, 0.0, 1.0)), ease)
	_needles[1].rotation.z = lerpf(_needles[1].rotation.z, deg_to_rad(135.0 - 270.0 * (0.2 + rpm * 0.55)), ease)
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.7 + rpm * 1.15, ease)
	_engine.volume_db = lerpf(_engine.volume_db, (-9.0 if gas else -15.0) - (4.0 if inside else 0.0), ease)
	_tyres.volume_db = lerpf(-50.0, -24.0, clampf(speed / 70.0, 0.0, 1.0))
	if _probe.visible and Engine.get_physics_frames() % 30 == 0:
		_probe.position.y = 4.8 + 0.01 * (Engine.get_physics_frames() / 30 % 2)  # A nudge re-captures it.

func _mesh(m: Mesh, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	parent.add_child(mi)
	return mi

func _model(n: String) -> Node3D:
	var s: Node3D = (load("res://assets/models/%s.glb" % n) as PackedScene).instantiate()
	for mi: MeshInstance3D in s.find_children("*", "MeshInstance3D", true, false):
		if mi.name != "shell":
			Mats.dress(mi.mesh)
	return s

func _build() -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.55, 2.4, 12.0)
	col.shape = shape
	col.position.y = 1.9
	add_child(col)
	_body = Node3D.new()
	add_child(_body)
	var hull := _model("bus_body")
	_body.add_child(hull)
	var shell: MeshInstance3D = hull.find_child("shell", true, false)
	for code: String in [Mats.BUS_PAINT, Mats.BUS_INNER, Mats.BUS_GLASS]:
		_paint.append(Mats.shader(code, {"mask": Mats.tex("bus_mask"), "lamp": Mats.tex("bus_lamp"), "nrm": Mats.tex("bus_n")}))
	shell.material_override = _paint[0]
	for i in [1, 2]:
		var extra := _mesh(shell.mesh, _body)
		extra.material_override = _paint[i]
		extra.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cabin := _model("bus_cabin")
	_body.add_child(cabin)
	_cockpit = Node3D.new()
	_body.add_child(_cockpit)
	var pit := _model("bus_cockpit")
	_cockpit.add_child(pit)
	_steering = pit.find_child("steering", true, false)
	_steering.position = Vector3(0.62, 1.43, -4.97)
	var needle: Node3D = pit.find_child("needle", true, false)
	needle.get_parent().remove_child(needle)
	var face := Node3D.new()
	face.position = Vector3(0.62, 1.525, -5.262)
	face.rotation.x = -0.42
	_cockpit.add_child(face)
	for x: float in [-0.132, 0.132]:
		var n: Node3D = needle.duplicate()
		n.position = Vector3(x, -0.003, 0.004)
		n.scale = Vector3.ONE * 0.95
		n.rotation.z = deg_to_rad(135.0)
		face.add_child(n)
		_needles.append(n)
	needle.free()
	for z: float in AXLES:
		for s: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(s * 1.08, 0.5, z)
			add_child(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			var w := _mesh(Mats.mesh("bus_wheel"), spin)
			w.rotation.y = 0.0 if s > 0.0 else PI
			_wheels.append([pivot, spin, s * 1.08, z, z < 0.0])

	_board = Label3D.new()
	_board.font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	_board.font_size = 64
	_board.pixel_size = 0.0032
	_board.width = 520
	_board.modulate = Color(1.6, 0.85, 0.15)
	_board.outline_size = 0
	_board.position = Vector3(0, 3.185, -5.66)
	_board.rotation = Vector3(-0.22, PI, 0)
	_body.add_child(_board)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _sitting()
	mm.instance_count = 40
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in 40:
		var at := (i * 17) % 40
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * rng.randf_range(0.92, 1.0)), Vector3([-0.96, -0.50, 0.50, 0.96][at % 4], 0.84, -2.93 + (at / 4) * 0.87)))
		mm.set_instance_color(i, Color.from_hsv(rng.randf(), 0.6, 0.8))
	_riders = MultiMeshInstance3D.new()
	_riders.multimesh = mm
	_body.add_child(_riders)
	set_riders(0)

	for s: float in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(s * 0.95, 0.95, -6.1)
		spot.rotation = Vector3(-0.085, -s * 0.05, 0)
		spot.spot_range = 62.0
		spot.spot_angle = 34.0
		spot.spot_attenuation = 0.7
		spot.spot_angle_attenuation = 0.8
		spot.light_energy = 26.0
		spot.light_color = Color(0.88, 0.94, 1.0)
		spot.visible = false
		_body.add_child(spot)
		_spots.append(spot)
	# Soft additive glow on the road, so the beams also read on wet asphalt and at Low quality.
	var beam := PlaneMesh.new()
	beam.size = Vector2(9, 26)
	beam.material = Mats.get_mat("beam")
	_beam = _mesh(beam, self)
	_beam.rotation.y = PI
	_beam.position = Vector3(0, 0.14, -19.2)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	_cabin_light = OmniLight3D.new()
	_cabin_light.position = Vector3(0, 2.75, 0.6)
	_cabin_light.omni_range = 6.5
	_cabin_light.light_energy = 0.7
	_cabin_light.light_color = Color(1.0, 0.88, 0.7)
	_cabin_light.visible = false
	_body.add_child(_cabin_light)
	# Stands in for daylight bouncing around the driver's area.
	_dash_light = OmniLight3D.new()
	_dash_light.position = EYE + Vector3(-0.5, 0.5, 0.3)
	_dash_light.omni_range = 3.2
	_dash_light.light_energy = 2.0
	_dash_light.light_specular = 0.2
	_dash_light.light_color = Color(0.9, 0.92, 1.0)
	_dash_light.visible = false
	_body.add_child(_dash_light)
	_probe = ReflectionProbe.new()
	_probe.size = Vector3(16, 14, 22)
	_probe.position = Vector3(0, 4.8, 0)
	_probe.max_distance = 160.0
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_probe.cull_mask = 1
	_probe.visible = false
	add_child(_probe)
	# The bus must not appear inside its own reflection.
	for g: VisualInstance3D in find_children("*", "GeometryInstance3D", true, false):
		g.layers = 2

func _sitting() -> Mesh:
	var m: Mesh = Mats.mesh("person_sit").duplicate()
	for i in m.get_surface_count():
		var mat: Material = m.surface_get_material(i)
		if mat is ShaderMaterial:
			mat = mat.duplicate()
			(mat as ShaderMaterial).set_shader_parameter("walks", false)
			m.surface_set_material(i, mat)
	return m

func attach_nav(vp: SubViewport) -> void:
	nav = vp
	add_child(vp)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.roughness = 0.2
	m.emission_enabled = true
	m.emission_texture = vp.get_texture()
	m.emission_energy_multiplier = 1.0
	for mi: MeshInstance3D in _cockpit.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name == "screen_nav":
				mi.set_surface_override_material(i, m)

func _player(stream: AudioStream, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p
