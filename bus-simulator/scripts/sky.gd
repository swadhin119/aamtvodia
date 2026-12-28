class_name SkyRig
extends Node3D
## Sun, sky, fog, rain and the graphics quality levels.

const LOOKS := {
	"day": {"sun": Color(1.0, 0.95, 0.86), "power": 1.45, "elev": 42.0, "amb": 1.45, "tone": Color(0.62, 0.72, 0.88), "fog": Color(0.62, 0.73, 0.83), "night": 0.0, "wet": 0.0, "exposure": 1.0},
	"sunset": {"sun": Color(1.0, 0.62, 0.33), "power": 2.0, "elev": 11.0, "amb": 2.1, "tone": Color(0.62, 0.52, 0.60), "fog": Color(0.80, 0.50, 0.33), "night": 0.35, "wet": 0.0, "exposure": 1.05},
	"rain": {"sun": Color(0.75, 0.8, 0.88), "power": 0.4, "elev": 55.0, "amb": 1.9, "tone": Color(0.60, 0.66, 0.74), "fog": Color(0.46, 0.50, 0.54), "night": 0.25, "wet": 1.0, "exposure": 1.0},
	"night": {"sun": Color(0.55, 0.65, 0.95), "power": 0.3, "elev": 42.0, "amb": 3.4, "tone": Color(0.26, 0.32, 0.52), "fog": Color(0.035, 0.042, 0.065), "night": 1.0, "wet": 0.0, "exposure": 1.25},
	"night_rain": {"sun": Color(0.55, 0.65, 0.95), "power": 0.2, "elev": 42.0, "amb": 3.4, "tone": Color(0.26, 0.32, 0.50), "fog": Color(0.03, 0.036, 0.05), "night": 1.0, "wet": 1.0, "exposure": 1.25},
}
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
var _sky := PanoramaSkyMaterial.new()
var _rain := MeshInstance3D.new()
var _rain_sound := AudioStreamPlayer.new()

func _ready() -> void:
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = _sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 5.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.glow_intensity = 0.7
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.08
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
	_rain_sound.stream = Tones.noise()
	_rain_sound.volume_db = -22.0
	add_child(_rain_sound)

func set_look(n: String, foggy := false, azimuth := 35.0) -> void:
	look = n
	var l: Dictionary = LOOKS[n]
	_sky.panorama = Mats.tex("sky_" + ("night" if n.begins_with("night") else n))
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
	env.fog_depth_begin = 5.0 if foggy else 60.0
	env.fog_depth_end = 420.0 if foggy else (1500.0 if l["wet"] > 0.0 else 4200.0)
	env.fog_depth_curve = 0.8
	env.fog_density = 1.0
	env.tonemap_exposure = l["exposure"]
	RenderingServer.global_shader_parameter_set("wetness", l["wet"])
	RenderingServer.global_shader_parameter_set("night", l["night"])
	for lamp: Array in [["lamp_street", 0.1, 5.0], ["lamp_white", 0.3, 4.0], ["lamp_red", 0.3, 2.2], ["cabin_light", 0.2, 1.6]]:
		(Mats.get_mat(lamp[0]) as StandardMaterial3D).emission_energy_multiplier = lerpf(lamp[1], lamp[2], l["night"])
	_rain.visible = l["wet"] > 0.0
	if _rain.visible and not _rain_sound.playing:
		_rain_sound.play()
	elif not _rain.visible:
		_rain_sound.stop()

func is_dark() -> bool:
	return LOOKS[look]["night"] > 0.2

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
	world.radius = s["radius"]
	world.density = s["density"]

func follow(cam: Camera3D, inside: bool) -> void:
	if _rain.visible:
		_rain.global_position = cam.global_position + (-cam.global_basis.z * 8.5 if inside else Vector3.ZERO)
