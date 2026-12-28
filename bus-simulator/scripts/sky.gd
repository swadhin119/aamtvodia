class_name SkyRig
extends Node3D
## Sun, sky, fog, rain and the graphics quality levels.

const LOOKS := {
	"day": {"sky": "day", "gain": 2.5, "sun": Color(1.0, 0.94, 0.85), "power": 2.1, "elev": 47.0, "amb": 1.75, "tone": Color(0.62, 0.69, 0.78), "fog": Color(0.66, 0.71, 0.75), "haze": 2600.0, "night": 0.0, "wet": 0.0, "exposure": 1.0},
	"sunset": {"sky": "sunset", "gain": 2.0, "sun": Color(1.0, 0.66, 0.40), "power": 2.2, "elev": 9.0, "amb": 1.9, "tone": Color(0.58, 0.54, 0.62), "fog": Color(0.74, 0.55, 0.43), "haze": 2200.0, "night": 0.35, "wet": 0.0, "exposure": 1.1},
	"rain": {"sky": "rain", "gain": 2.2, "sun": Color(0.78, 0.82, 0.88), "power": 0.45, "elev": 55.0, "amb": 2.1, "tone": Color(0.62, 0.66, 0.71), "fog": Color(0.50, 0.53, 0.56), "haze": 900.0, "night": 0.25, "wet": 1.0, "exposure": 1.05},
	"night": {"sky": "night", "gain": 1.0, "sun": Color(0.60, 0.68, 0.92), "power": 0.28, "elev": 42.0, "amb": 3.6, "tone": Color(0.24, 0.29, 0.42), "fog": Color(0.030, 0.036, 0.052), "haze": 2200.0, "night": 1.0, "wet": 0.0, "exposure": 1.3},
	"night_rain": {"sky": "night", "gain": 1.0, "sun": Color(0.55, 0.65, 0.95), "power": 0.18, "elev": 42.0, "amb": 3.6, "tone": Color(0.24, 0.29, 0.41), "fog": Color(0.028, 0.033, 0.045), "haze": 900.0, "night": 1.0, "wet": 1.0, "exposure": 1.3},
}
## Hour of the day -> look, for the moving clock in Free Drive.
const HOURS := [[0.0, "night"], [5.0, "night"], [6.3, "sunset"], [8.0, "day"], [16.2, "day"], [18.0, "sunset"], [19.3, "night"], [24.0, "night"]]
const DAY_SECONDS := 720.0
const SKY := "shader_type sky; uniform sampler2D a : source_color, filter_linear, repeat_enable; uniform sampler2D b : source_color, filter_linear, repeat_enable;
uniform float t = 0.0; uniform vec2 gain = vec2(1.0); uniform vec3 ground = vec3(0.2); uniform float shine = 1.5;
void sky() {
	vec2 c = SKY_COORDS; COLOR = mix(textureLod(a, c, 0.0).rgb * gain.x, textureLod(b, c, 0.0).rgb * gain.y, t);
	// Reflections see lit ground below the horizon; the photographs only have a dark mirror image there.
	if (AT_CUBEMAP_PASS) { COLOR = mix(ground * mix(1.0, 0.62, smoothstep(0.0, -0.7, EYEDIR.y)), min(COLOR, vec3(9.0)) * shine, smoothstep(-0.03, 0.015, EYEDIR.y)); }
}"
const QUALITY := [
	{"scale": 0.65, "radius": 230.0, "density": 0.3, "shadow": 0, "msaa": 0, "glow": false, "probe": false, "cars": 0.5},
	{"scale": 0.8, "radius": 330.0, "density": 0.6, "shadow": 1, "msaa": 0, "glow": true, "probe": false, "cars": 0.75},
	{"scale": 1.0, "radius": 430.0, "density": 1.0, "shadow": 2, "msaa": 1, "glow": true, "probe": true, "cars": 1.0},
	{"scale": 1.0, "radius": 620.0, "density": 1.0, "shadow": 3, "msaa": 2, "glow": true, "probe": true, "cars": 1.2},
]

var look := "day"
var quality := 1
var env := Environment.new()
var sun := DirectionalLight3D.new()
var clock := -1.0            ## Hour of the day, or -1 while the time stands still.
var night := 0.0
var _sky := ShaderMaterial.new()
var _step := 0.0
var _rain := MeshInstance3D.new()

func _ready() -> void:
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	_sky.shader = Shader.new()
	_sky.shader.code = SKY
	env.sky.sky_material = _sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_agx_contrast = 1.35
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.glow_intensity = 0.45
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	add_child(sun)
	var tube := CylinderMesh.new()
	tube.top_radius = 6.0
	tube.bottom_radius = 6.0
	tube.height = 16.0
	tube.cap_top = false
	tube.cap_bottom = false
	tube.material = Mats.shader(Mats.RAIN, {"amount": 1.0})
	_rain.mesh = tube
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_rain)

func set_look(n: String, foggy := false, azimuth := 35.0) -> void:
	look = n
	clock = -1.0
	_blend(n, n, 0.0, foggy, azimuth)

func start_clock(hour: float) -> void:
	clock = hour
	_step = 0.0
	_advance(0.0)

func _process(delta: float) -> void:
	if clock >= 0.0:
		_advance(delta)

func _advance(delta: float) -> void:
	clock = fmod(clock + delta * 24.0 / DAY_SECONDS, 24.0)
	_step -= delta
	if _step > 0.0:
		return
	_step = 1.5   # Re-lighting the reflections costs time, so the sky moves in small steps.
	for i in range(1, HOURS.size()):
		if clock <= HOURS[i][0]:
			var t := smoothstep(HOURS[i - 1][0], HOURS[i][0], clock)
			look = HOURS[i - 1][1] if t < 0.5 else HOURS[i][1]
			_blend(HOURS[i - 1][1], HOURS[i][1], t, false, 35.0)
			return

func _blend(from: String, to: String, t: float, foggy: bool, azimuth: float) -> void:
	var a: Dictionary = LOOKS[from]
	var b: Dictionary = LOOKS[to]
	var l := {}
	for k: String in a:
		l[k] = a[k] if k in ["sky", "gain"] else lerp(a[k], b[k], t)
	_sky.set_shader_parameter("a", Mats.tex("sky_" + a["sky"]))
	_sky.set_shader_parameter("b", Mats.tex("sky_" + b["sky"]))
	_sky.set_shader_parameter("t", t)
	# The photographed skies are stored at a quarter of their brightness, to keep the sun above white.
	_sky.set_shader_parameter("gain", Vector2(a["gain"], b["gain"]))
	var earth: Color = (l["tone"] as Color).lerp(l["fog"], 0.5).srgb_to_linear() * Color(0.62, 0.58, 0.50) * (0.7 + 1.1 * l["power"])
	_sky.set_shader_parameter("ground", Vector3(earth.r, earth.g, earth.b))
	var az := deg_to_rad(azimuth)
	env.sky_rotation.y = PI - deg_to_rad(azimuth - 35.0)
	var el := deg_to_rad(l["elev"])
	var dir := Vector3(cos(el) * sin(az), sin(el), -cos(el) * cos(az))
	sun.look_at_from_position(dir * 10.0, Vector3.ZERO)
	sun.light_color = l["sun"]
	sun.light_energy = l["power"] * (0.45 if foggy else 1.0)
	env.ambient_light_color = l["tone"]
	env.ambient_light_energy = l["amb"]
	env.fog_light_color = l["fog"]
	env.fog_sky_affect = 0.7 if foggy else 0.0
	env.fog_depth_begin = 5.0 if foggy else 40.0
	env.fog_depth_end = 420.0 if foggy else l["haze"]
	env.fog_depth_curve = 0.8
	env.fog_density = 1.0
	env.tonemap_exposure = l["exposure"]
	night = l["night"]
	RenderingServer.global_shader_parameter_set("wetness", l["wet"])
	RenderingServer.global_shader_parameter_set("night", night)
	for lamp: Array in [["lamp_street", 0.1, 5.0], ["lamp_white", 0.3, 4.0], ["lamp_red", 0.3, 2.2], ["cabin_light", 0.2, 1.6]]:
		(Mats.get_mat(lamp[0]) as StandardMaterial3D).emission_energy_multiplier = lerpf(lamp[1], lamp[2], night)
	_rain.visible = l["wet"] > 0.5

func is_dark() -> bool:
	return night > 0.2

func set_quality(q: int, world: BusWorld) -> void:
	quality = q
	var s: Dictionary = QUALITY[q]
	var vp := get_viewport()
	vp.scaling_3d_scale = s["scale"]
	vp.msaa_3d = s["msaa"] as Viewport.MSAA
	env.glow_enabled = s["glow"]
	sun.shadow_enabled = s["shadow"] > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if s["shadow"] > 1 else DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = [40.0, 45.0, 110.0, 170.0][s["shadow"]]
	sun.shadow_blur = 1.3
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 2048, 4096][s["shadow"]], true)
	Mats.set_rich(q > 0)
	world.radius = s["radius"]
	world.density = s["density"]

func follow(cam: Camera3D, inside: bool) -> void:
	if _rain.visible:
		_rain.global_position = cam.global_position + (-cam.global_basis.z * 8.5 if inside else Vector3.ZERO)
