class_name MeshKit
extends RefCounted
## Merges many coloured primitives into one mesh, so a detailed model costs one draw call.

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _i := PackedInt32Array()

func add(mesh: PrimitiveMesh, xform: Transform3D, color: Color) -> void:
	var a := mesh.get_mesh_arrays()
	var base := _v.size()
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	for k in verts.size():
		_v.append(xform * verts[k])
		_n.append((xform.basis * norms[k]).normalized())
		_c.append(color)
	for idx: int in a[Mesh.ARRAY_INDEX]:
		_i.append(base + idx)

func box(pos: Vector3, size: Vector3, color: Color, rot := Vector3.ZERO) -> void:
	var m := BoxMesh.new()
	m.size = size
	add(m, Transform3D(Basis.from_euler(rot), pos), color)

func cylinder(pos: Vector3, bottom: float, top: float, height: float, color: Color,
		rot := Vector3.ZERO, sides := 10) -> void:
	var m := CylinderMesh.new()
	m.bottom_radius = bottom
	m.top_radius = top
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	add(m, Transform3D(Basis.from_euler(rot), pos), color)

func sphere(pos: Vector3, scale: Vector3, color: Color) -> void:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.radial_segments = 9
	m.rings = 5
	add(m, Transform3D(Basis.from_scale(scale), pos), color)

## Flat quad on the ground; corners run back-left, front-left, front-right, back-right.
func quad(bl: Vector3, fl: Vector3, fr: Vector3, br: Vector3, color: Color) -> void:
	var base := _v.size()
	for p: Vector3 in [bl, fl, fr, br]:
		_v.append(p)
		_n.append(Vector3.UP)
		_c.append(color)
	_i.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

func commit(roughness := 0.9, metallic := 0.0) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_COLOR] = _c
	a[Mesh.ARRAY_INDEX] = _i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = roughness
	mat.metallic = metallic
	mesh.surface_set_material(0, mat)
	return mesh

func instance(roughness := 0.9, metallic := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = commit(roughness, metallic)
	return mi
