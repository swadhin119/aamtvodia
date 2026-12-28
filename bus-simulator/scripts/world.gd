class_name BusWorld
extends Node3D
## Builds one drivable map: a closed road loop, scenery, bus stops and lighting.

const HALF_ROAD := 6.0
const LANE := 3.0
const ROUTES := {
	"India": [Vector2(0, 0), Vector2(0, -160), Vector2(60, -260), Vector2(180, -280), Vector2(270, -200),
		Vector2(250, -80), Vector2(300, 40), Vector2(240, 160), Vector2(120, 180), Vector2(30, 120)],
	"International": [Vector2(0, 0), Vector2(-20, -130), Vector2(50, -230), Vector2(20, -340), Vector2(120, -420),
		Vector2(230, -360), Vector2(200, -250), Vector2(290, -170), Vector2(380, -60), Vector2(300, 50),
		Vector2(180, 20), Vector2(100, 110), Vector2(20, 90)],
}
const BUILDING_SHADER := """
shader_type spatial;
varying vec3 p;
varying vec3 n;
varying vec3 tint;
void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	p = VERTEX * s + vec3(s.x, s.y, s.z) * 0.5;
	n = NORMAL;
	tint = COLOR.rgb;
}
void fragment() {
	float u = abs(n.x) > 0.5 ? p.z : p.x;
	vec2 c = fract(vec2(u / 2.6, p.y / 3.2));
	float w = step(0.22, c.x) * step(c.x, 0.78) * step(0.3, c.y) * step(c.y, 0.78);
	w *= step(abs(n.y), 0.5);
	ALBEDO = mix(tint * tint, vec3(0.03, 0.07, 0.1), w);
	ROUGHNESS = mix(0.95, 0.25, w);
}
"""
const PEAK_SHADER := """
shader_type spatial;
varying float h;
void vertex() { h = VERTEX.y + 0.06 * sin(VERTEX.x * 23.0) + 0.05 * sin(VERTEX.z * 31.0); }
void fragment() {
	ALBEDO = mix(vec3(0.12, 0.17, 0.14), vec3(0.85, 0.9, 0.95), smoothstep(0.02, 0.1, h));
	ROUGHNESS = 1.0;
}
"""

var region := "India"
var curve := Curve3D.new()
var length := 0.0
## +1 when traffic keeps right, -1 when it keeps left (India).
var side := -1.0
var stops := {}
var waiting := {}

func setup(p_region: String, foggy: bool) -> void:
	region = p_region if ROUTES.has(p_region) else "India"
	side = -1.0 if region == "India" else 1.0
	_build_curve()
	_build_light(foggy)
	_build_ground()
	_build_road()
	_build_scenery()

func _build_curve() -> void:
	var pts: Array = ROUTES[region]
	var count := pts.size()
	curve.bake_interval = 1.0
	for i in count + 1:
		var p: Vector2 = pts[i % count]
		var t: Vector2 = (pts[(i + 1) % count] - pts[(i - 1 + count) % count]) / 6.0
		curve.add_point(Vector3(p.x, 0, p.y), Vector3(-t.x, 0, -t.y), Vector3(t.x, 0, t.y))
	length = curve.get_baked_length()

## Transform on the road: -Z looks along the route, lateral is metres to the right.
func road_xform(offset: float, lateral := 0.0) -> Transform3D:
	var o := fposmod(offset, length)
	var pos := curve.sample_baked(o)
	var fwd := curve.sample_baked(fposmod(o + 1.0, length)) - curve.sample_baked(fposmod(o - 1.0, length))
	var basis_ := Basis.looking_at(fwd.normalized(), Vector3.UP)
	return Transform3D(basis_, pos + basis_.x * lateral)

func offset_of(pos: Vector3) -> float:
	return curve.get_closest_offset(Vector3(pos.x, 0, pos.z))

func distance_to_road(pos: Vector3) -> float:
	var p := Vector3(pos.x, 0, pos.z)
	return p.distance_to(curve.get_closest_point(p))

func _build_light(foggy: bool) -> void:
	var alpine := region != "India"
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color(0.2, 0.42, 0.72)
	sky.sky_horizon_color = Color(0.75, 0.83, 0.9) if alpine else Color(0.93, 0.84, 0.7)
	sky.ground_horizon_color = sky.sky_horizon_color
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.78, 0.9)
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_light_color = sky.sky_horizon_color
	env.fog_density = 0.007 if foggy else 0.0012
	env.fog_sky_affect = 0.75 if foggy else 0.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -35, 0)
	sun.light_color = Color(1, 0.96, 0.88)
	sun.light_energy = 0.75 if foggy else 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)

func _build_ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2400, 2, 2400)
	shape.shape = box
	shape.position = Vector3(150, -1, -100)
	body.add_child(shape)
	var plane := PlaneMesh.new()
	plane.size = Vector2(2400, 2400)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 256
	tex.height = 256
	var ramp := Gradient.new()
	var grass := Color(0.35, 0.47, 0.2) if region == "India" else Color(0.32, 0.5, 0.27)
	ramp.set_color(0, grass.darkened(0.18))
	ramp.set_color(1, grass.lightened(0.1))
	tex.color_ramp = ramp
	tex.generate_mipmaps = true
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(60, 60, 1)
	mat.roughness = 1.0
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position = Vector3(150, 0, -100)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	add_child(body)

func _build_road() -> void:
	var kit := MeshKit.new()
	var steps := int(length / 3.0)
	var ds := length / steps
	var frames: Array[Transform3D] = []
	for i in steps + 1:
		frames.append(road_xform(i * ds))
	var strip := func(centre: float, width: float, y: float, color: Color, dashed: bool) -> void:
		for i in steps:
			if dashed and i % 3 != 0:
				continue
			var a := frames[i]
			var b := frames[i + 1]
			var up := Vector3.UP * y
			var l := centre - width * 0.5
			var r := centre + width * 0.5
			kit.quad(a.origin + a.basis.x * l + up, b.origin + b.basis.x * l + up,
				b.origin + b.basis.x * r + up, a.origin + a.basis.x * r + up, color)
	strip.call(0.0, HALF_ROAD * 2 + 4.0, 0.03, Color(0.55, 0.48, 0.38), false)
	strip.call(0.0, HALF_ROAD * 2, 0.07, Color(0.2, 0.21, 0.23), false)
	strip.call(-HALF_ROAD + 0.4, 0.16, 0.11, Color(0.92, 0.92, 0.88), false)
	strip.call(HALF_ROAD - 0.4, 0.16, 0.11, Color(0.92, 0.92, 0.88), false)
	strip.call(0.0, 0.18, 0.11, Color(0.96, 0.8, 0.25), true)
	var mi := kit.instance(0.95)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func add_stop(key: String, offset: float, title: String, accent: Color) -> void:
	stops[key] = offset
	var root := Node3D.new()
	root.transform = road_xform(offset, side * LANE)
	add_child(root)
	var kit := MeshKit.new()
	for z: float in [-8.0, 8.0]:
		kit.box(Vector3(0, 0.12, z), Vector3(4.4, 0.02, 0.3), accent)
	for x: float in [-2.2, 2.2]:
		kit.box(Vector3(x, 0.12, 0), Vector3(0.25, 0.02, 16), accent)
	var sx := side * 6.6
	kit.box(Vector3(sx, 0.1, 0), Vector3(3.6, 0.2, 11), Color(0.62, 0.62, 0.62))
	kit.box(Vector3(sx + side * 0.2, 3.0, 0), Vector3(3.0, 0.18, 8), accent)
	kit.box(Vector3(sx + side * 1.5, 1.6, 0), Vector3(0.1, 2.6, 7.6), Color(0.6, 0.75, 0.8))
	kit.box(Vector3(sx + side * 1.0, 0.6, 0), Vector3(0.6, 0.12, 6), Color(0.45, 0.3, 0.18))
	for z: float in [-3.8, 3.8]:
		kit.box(Vector3(sx - side * 1.1, 1.6, z), Vector3(0.12, 2.8, 0.12), Color(0.3, 0.32, 0.35))
	root.add_child(kit.instance())
	var label := Label3D.new()
	label.text = title
	label.font_size = 96
	label.outline_size = 24
	label.pixel_size = 0.008
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.position = Vector3(sx, 4.2, 0)
	root.add_child(label)
	var people: Array[Node3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(title)
	for i in 10:
		var pk := MeshKit.new()
		var shirt := Color.from_hsv(rng.randf(), 0.65, 0.85)
		pk.cylinder(Vector3(0, 0.45, 0), 0.16, 0.2, 0.9, Color(0.18, 0.2, 0.3), Vector3.ZERO, 7)
		pk.cylinder(Vector3(0, 1.15, 0), 0.25, 0.19, 0.6, shirt, Vector3.ZERO, 7)
		pk.sphere(Vector3(0, 1.62, 0), Vector3(0.16, 0.19, 0.16), Color(0.55, 0.37, 0.25))
		var person := pk.instance()
		person.position = Vector3(sx - side * rng.randf_range(0.0, 1.0), 0.2, -4.6 + i * 1.0)
		person.visible = key == "start"
		root.add_child(person)
		people.append(person)
	waiting[key] = people

## Shows a crowd at a stop, scaled from 0 (nobody) to 1 (everybody).
func set_crowd(key: String, ratio: float) -> void:
	var people: Array = waiting.get(key, [])
	for i in people.size():
		people[i].visible = i < ceili(ratio * people.size())

func _build_scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var alpine := region != "India"
	var tree := MeshKit.new()
	if alpine:
		tree.cylinder(Vector3(0, 0.7, 0), 0.25, 0.2, 1.4, Color(0.3, 0.2, 0.13), Vector3.ZERO, 6)
		for k in 3:
			tree.cylinder(Vector3(0, 2.2 + k * 1.5, 0), 1.9 - k * 0.5, 0.1, 2.4, Color(0.12, 0.32 + k * 0.03, 0.2), Vector3.ZERO, 8)
	else:
		tree.cylinder(Vector3(0, 1.4, 0), 0.28, 0.18, 2.8, Color(0.36, 0.25, 0.15), Vector3.ZERO, 6)
		tree.sphere(Vector3(0, 3.7, 0), Vector3(1.9, 1.5, 1.9), Color(0.2, 0.42, 0.14))
		tree.sphere(Vector3(0.9, 3.2, 0.5), Vector3(1.2, 1.0, 1.2), Color(0.25, 0.48, 0.17))
		tree.sphere(Vector3(-0.8, 3.1, -0.6), Vector3(1.2, 0.9, 1.2), Color(0.17, 0.37, 0.13))
	var trees: Array[Transform3D] = []
	var homes: Array[Transform3D] = []
	var bodies := StaticBody3D.new()
	add_child(bodies)
	# Buildings first, lining the road in clusters; trees fill what is left.
	var o := 12.0
	while o < length - 12.0:
		for s: float in [-1.0, 1.0]:
			if rng.randf() > (0.22 if alpine else 0.6):
				continue
			var size := Vector3(rng.randf_range(7, 11), rng.randf_range(3, 7) if alpine else rng.randf_range(4, 15), rng.randf_range(8, 12))
			var x := road_xform(o, s * (HALF_ROAD + 9.0 + size.x * 0.5 + rng.randf_range(0, 5)))
			if distance_to_road(x.origin) < HALF_ROAD + 7.0 + size.x * 0.5:
				continue
			x.origin.y = size.y * 0.5
			var col := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = size
			col.shape = shape
			col.transform = x
			bodies.add_child(col)
			homes.append(Transform3D(x.basis.scaled_local(size), x.origin))
		o += 16.0
	for i in 900:
		var x := road_xform(rng.randf() * length, (1.0 if rng.randf() < 0.5 else -1.0) * (HALF_ROAD + 5.5 + pow(rng.randf(), 2.0) * 90.0))
		if distance_to_road(x.origin) < HALF_ROAD + 5.0:
			continue
		var blocked := false
		for h in homes:
			if h.origin.distance_squared_to(x.origin + Vector3.UP * h.origin.y) < 90.0:
				blocked = true
				break
		if blocked:
			continue
		var sc := rng.randf_range(0.8, 1.6)
		trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), x.origin))
		if trees.size() >= 320:
			break
	_scatter(tree.commit(), trees, [])
	var colors: Array[Color] = []
	for i in homes.size():
		colors.append(Color.from_hsv(rng.randf_range(0.02, 0.16) if rng.randf() < 0.7 else rng.randf(), rng.randf_range(0.12, 0.45), rng.randf_range(0.8, 0.98)))
	var unit := BoxMesh.new()
	unit.material = _shader(BUILDING_SHADER)
	_scatter(unit, homes, colors)
	var roof := BoxMesh.new()
	if alpine:
		var prism := PrismMesh.new()
		prism.material = _flat(Color(0.42, 0.2, 0.14))
		var pitched: Array[Transform3D] = []
		for h in homes:
			var sz := h.basis.get_scale()
			pitched.append(Transform3D(h.basis.orthonormalized().scaled_local(Vector3(sz.x + 1.4, 3.2, sz.z + 1.2)), h.origin + Vector3.UP * (sz.y * 0.5 + 1.6)))
		_scatter(prism, pitched, [])
	else:
		roof.material = _flat(Color(0.75, 0.7, 0.62))
		var flat: Array[Transform3D] = []
		for h in homes:
			var sz := h.basis.get_scale()
			flat.append(Transform3D(h.basis.orthonormalized().scaled_local(Vector3(sz.x + 0.6, 0.5, sz.z + 0.6)), h.origin + Vector3.UP * (sz.y * 0.5 + 0.2)))
		_scatter(roof, flat, [])
	var centre := Vector3(150, 0, -100)
	var hills: Array[Transform3D] = []
	for i in 26:
		var a := TAU * i / 26.0
		var r := rng.randf_range(560, 720)
		var hgt := rng.randf_range(180, 330) if alpine else rng.randf_range(30, 75)
		var wide := hgt * (1.9 if alpine else 5.0)
		hills.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(wide, hgt, wide)),
			centre + Vector3(cos(a) * r, hgt * (0.45 if alpine else 0.0), sin(a) * r)))
	if alpine:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.02
		cone.bottom_radius = 0.5
		cone.height = 1.0
		cone.radial_segments = 9
		cone.material = _shader(PEAK_SHADER)
		_scatter(cone, hills, [])
	else:
		var dome := SphereMesh.new()
		dome.radius = 0.5
		dome.height = 1.0
		dome.radial_segments = 16
		dome.rings = 8
		dome.material = _flat(Color(0.3, 0.42, 0.24))
		_scatter(dome, hills, [])

func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m

func _shader(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	return m

func _scatter(mesh: Mesh, xforms: Array[Transform3D], colors: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)
