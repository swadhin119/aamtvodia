class_name People
extends RefCounted
## Skinned figures drawn as MultiMeshes. A texture holds the bone matrices of every pose, so one
## draw call shows any number of people, each in a pose of its own.
## Instance custom data: pose a, pose b, blend (negative: breathe between them), figure.
## Instance colour: dye of the upper garment; alpha picks the lower one.

const KINDS := 8
const WALK := 16             ## Poses 0..15 are one walking cycle of two steps.
const STRIDE := 1.34         ## Metres covered by that cycle.
const STAND := [16, 18, 20]
const SIT := [22, 24]
const DRIVE_BUS := 26
const DRIVE_CAR := 27
const RIDE_BIKE := 28
const DRIVE_AUTO := 29
const DRIVE_TRACTOR := 30
const PILLION := 31
const MEN := [0, 1, 2, 3, 4]
const WOMEN := [5, 6, 7]
## Dyes that suit each figure's upper garment (linear light is made in the shader).
const DYES := [["7f9cc0", "c9c4b4", "8c8f86", "a9b8a0", "d9d6cc"], ["d8d5cc", "a8b7c8", "c7b7a4", "b0a0a4"], ["8b3a34", "3d4f6b", "4d5a46", "c4bfb2", "2f3236", "b3863c"], ["e6e1d3", "d8cba8", "c3cdd4", "e9e7e1"], ["ffffff"], ["8e2f45", "2d5a52", "a5622a", "5a3764", "b0893a", "27466e"], ["2f7a74", "a03a52", "b98a35", "4c5f94", "6e8a4a"], ["b9a04a", "7d3f4c", "e2ddd2", "3f6b74", "33363b"]]
const LOWER := ["3a4a63", "2a2e36", "6b6250", "50545a", "4a3c30"]

const SHADER := "
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bones : filter_nearest, repeat_disable;
uniform vec3 lower[5] : source_color;
varying vec3 dye;
mat4 one(int bone, int row) { vec4 a = texelFetch(bones, ivec2(bone * 3, row), 0), b = texelFetch(bones, ivec2(bone * 3 + 1, row), 0), c = texelFetch(bones, ivec2(bone * 3 + 2, row), 0); return transpose(mat4(a, b, c, vec4(0.0, 0.0, 0.0, 1.0))); }
void vertex() {
	ivec4 b = ivec4(round(CUSTOM0 * 255.0)); vec3 w = CUSTOM1.rgb / max(CUSTOM1.r + CUSTOM1.g + CUSTOM1.b, 0.001);
	int row = int(round(INSTANCE_CUSTOM.w)) * 32; float t = INSTANCE_CUSTOM.z; if (t < 0.0) { t = 0.5 + 0.5 * sin(TIME * 1.5 + t * 40.0); }
	int ra = row + int(round(INSTANCE_CUSTOM.x)), rb = row + int(round(INSTANCE_CUSTOM.y)); mat4 m = mat4(0.0);
	for (int i = 0; i < 3; i++) { if (w[i] > 0.01) { m += (one(b[i], ra) * (1.0 - t) + one(b[i], rb) * t) * w[i]; } }
	VERTEX = (m * vec4(VERTEX, 1.0)).xyz; NORMAL = normalize(mat3(m) * NORMAL);
	vec3 low = lower[int(clamp(COLOR.a, 0.0, 0.999) * 5.0)]; vec3 up = pow(COLOR.rgb, vec3(2.2));
	dye = b.w == 1 ? up : b.w == 2 ? (int(round(INSTANCE_CUSTOM.w)) == 5 ? up : int(round(INSTANCE_CUSTOM.w)) == 3 || int(round(INSTANCE_CUSTOM.w)) == 6 ? vec3(0.62, 0.60, 0.55) : low) : b.w == 3 ? mix(up.brg, vec3(0.7), 0.35) : vec3(1.0);
}
void fragment() {
	vec4 c = texture(atlas, UV); if (c.a < 0.3) { discard; }
	float cloth = smoothstep(0.62, 0.95, c.a);
	ALBEDO = c.rgb * mix(vec3(1.0), mix(vec3(dot(dye, vec3(0.3, 0.55, 0.15))), dye, 0.72) * 1.35, cloth); ROUGHNESS = mix(0.62, 0.9, cloth); SPECULAR = 0.3;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
"
static var _meshes: Array = []

## Both levels of detail: mesh(kind, true) near, mesh(kind, false) far.
static func mesh(kind: int, near: bool) -> ArrayMesh:
	if _meshes.is_empty():
		_load()
	return _meshes[kind * 2 + (0 if near else 1)]

static func _load() -> void:
	var f := FileAccess.open("res://assets/models/people.bin", FileAccess.READ)
	f.get_32()
	var kinds := f.get_32()
	var frames := f.get_32()
	var bones := f.get_32()
	var poses := PackedByteArray()
	var mat := Mats.shader(SHADER)
	for k in kinds:
		poses.append_array(f.get_buffer(frames * bones * 24))
		for lod in 2:
			var n := f.get_32()
			var t := f.get_32()
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = _vec3(f.get_buffer(n * 12))
			a[Mesh.ARRAY_NORMAL] = _vec3(f.get_buffer(n * 12))
			a[Mesh.ARRAY_TEX_UV] = _vec2(f.get_buffer(n * 8))
			a[Mesh.ARRAY_CUSTOM0] = f.get_buffer(n * 4)
			a[Mesh.ARRAY_CUSTOM1] = f.get_buffer(n * 4)
			a[Mesh.ARRAY_INDEX] = f.get_buffer(t * 12).to_int32_array()
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
			m.custom_aabb = AABB(Vector3(-0.9, -0.1, -0.9), Vector3(1.8, 2.1, 1.8))
			m.surface_set_material(0, mat)
			_meshes.append(m)
	mat.set_shader_parameter("atlas", Mats.tex("people"))
	mat.set_shader_parameter("bones", ImageTexture.create_from_image(Image.create_from_data(bones * 3, frames * kinds, false, Image.FORMAT_RGBAH, poses)))
	mat.set_shader_parameter("lower", PackedColorArray(LOWER.map(func(c: String) -> Color: return Color(c))))

static func _vec3(b: PackedByteArray) -> PackedVector3Array:
	return b.to_vector3_array()

static func _vec2(b: PackedByteArray) -> PackedVector2Array:
	return b.to_vector2_array()

static func holder(kind: int, near: bool, parent: Node) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh(kind, near)
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.visible = false
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node

## Colours that stay the same for one person: seed is 0..1.
static func colour(kind: int, seed_: float) -> Color:
	var list: Array = DYES[kind]
	var c := Color(list[int(seed_ * 97.0) % list.size()])
	c.a = fmod(seed_ * 31.0, 1.0)
	return c

static func put(buf: PackedFloat32Array, x: Transform3D, c: Color, a: float, b: float, blend: float, kind: int) -> void:
	var m := x.basis
	var o := x.origin
	buf.append_array([m.x.x, m.y.x, m.z.x, o.x, m.x.y, m.y.y, m.z.y, o.y, m.x.z, m.y.z, m.z.z, o.z, c.r, c.g, c.b, c.a, a, b, blend, float(kind)])

static func fill(node: MultiMeshInstance3D, buf: PackedFloat32Array) -> void:
	var n := buf.size() / 20
	node.visible = n > 0
	if n == 0:
		return
	if node.multimesh.instance_count != n:
		node.multimesh.instance_count = n
	node.multimesh.buffer = buf
