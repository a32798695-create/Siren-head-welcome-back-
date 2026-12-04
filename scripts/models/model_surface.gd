class_name ModelSurface
extends RefCounted
## Accumulates the vertex arrays of one mesh surface and commits them to an
## [ArrayMesh].
##
## Every procedural model of the Models module is assembled from these:
## generators append vertices (directly or through [ModelGrid]) and the surface
## becomes one draw call with one material. Surfaces can be skinned (4 bone
## influences per vertex) or static.

## Vertex positions.
var positions := PackedVector3Array()
## Unit normals, one per vertex.
var normals := PackedVector3Array()
## Tangents, 4 floats per vertex (xyz + binormal sign).
var tangents := PackedFloat32Array()
## Texture coordinates (the Models module uses metres for tiling materials).
var uvs := PackedVector2Array()
## Per-vertex colour, used as baked masks (cavity, wear, zones) by the shaders.
var colors := PackedColorArray()
## Bone indices, 4 per vertex (skinned surfaces only).
var bones := PackedInt32Array()
## Bone weights, 4 per vertex (skinned surfaces only).
var weights := PackedFloat32Array()
## Triangle indices.
var indices := PackedInt32Array()
## True when the surface carries skinning data.
var skinned := false

## Rigid skin binding used by [method add_vertex] on skinned surfaces.
var rigid_bone := 0


func _init(is_skinned: bool = false) -> void:
	skinned = is_skinned


## Number of vertices appended so far.
func vertex_count() -> int:
	return positions.size()


## Number of triangles appended so far.
func triangle_count() -> int:
	return indices.size() / 3


## Appends one vertex. On skinned surfaces it is bound rigidly to
## [member rigid_bone]. Returns the new vertex index.
func add_vertex(p: Vector3, n: Vector3, uv: Vector2, color: Color = Color.WHITE,
		tangent: Vector3 = Vector3.ZERO) -> int:
	positions.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(color)
	var t := tangent
	if t.length_squared() < 1e-10:
		t = ModelSurface.any_perpendicular(n)
	t = (t - n * n.dot(t)).normalized()
	tangents.append_array(PackedFloat32Array([t.x, t.y, t.z, 1.0]))
	if skinned:
		bones.append_array(PackedInt32Array([rigid_bone, 0, 0, 0]))
		weights.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
	return positions.size() - 1


## Appends a vertex with an explicit skin binding (ids/weights of 4 bones).
func add_skinned_vertex(p: Vector3, n: Vector3, uv: Vector2, color: Color,
		tangent: Vector3, ids: Vector4i, w: Vector4) -> int:
	positions.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(color)
	var t := (tangent - n * n.dot(tangent))
	if t.length_squared() < 1e-10:
		t = ModelSurface.any_perpendicular(n)
	t = t.normalized()
	tangents.append_array(PackedFloat32Array([t.x, t.y, t.z, 1.0]))
	bones.append_array(PackedInt32Array([ids.x, ids.y, ids.z, ids.w]))
	weights.append_array(PackedFloat32Array([w.x, w.y, w.z, w.w]))
	return positions.size() - 1


## Appends a triangle. Godot treats clockwise triangles as front faces.
func add_triangle(a: int, b: int, c: int) -> void:
	indices.append(a)
	indices.append(b)
	indices.append(c)


## Appends a quad (a, b, c, d in clockwise order seen from the front).
func add_quad(a: int, b: int, c: int, d: int) -> void:
	add_triangle(a, b, c)
	add_triangle(a, c, d)


## Transforms the vertices appended since [param first_vertex].
func transform_from(first_vertex: int, xform: Transform3D) -> void:
	var nb := xform.basis.inverse().transposed()
	for i in range(first_vertex, positions.size()):
		positions[i] = xform * positions[i]
		normals[i] = (nb * normals[i]).normalized()
		var k := i * 4
		var t := (xform.basis * Vector3(tangents[k], tangents[k + 1], tangents[k + 2])).normalized()
		tangents[k] = t.x
		tangents[k + 1] = t.y
		tangents[k + 2] = t.z


## Binds every vertex appended since [param first_vertex] rigidly to [param bone].
func bind_rigid_from(first_vertex: int, bone: int) -> void:
	if not skinned:
		return
	for i in range(first_vertex, positions.size()):
		var k := i * 4
		bones[k] = bone
		bones[k + 1] = 0
		bones[k + 2] = 0
		bones[k + 3] = 0
		weights[k] = 1.0
		weights[k + 1] = 0.0
		weights[k + 2] = 0.0
		weights[k + 3] = 0.0


## Multiplies the colour of the vertices appended since [param first_vertex].
func tint_from(first_vertex: int, factor: Color) -> void:
	for i in range(first_vertex, positions.size()):
		colors[i] = colors[i] * factor


## Builds the Mesh.ARRAY_* array for [method ArrayMesh.add_surface_from_arrays].
func to_arrays() -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	if skinned:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Adds this surface to [param mesh] with [param material]. Empty surfaces are
## skipped. Returns the surface index or -1.
func commit(mesh: ArrayMesh, material: Material, surface_name: String = "") -> int:
	if indices.is_empty():
		return -1
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, to_arrays())
	var idx := mesh.get_surface_count() - 1
	mesh.surface_set_material(idx, material)
	if surface_name != "":
		mesh.surface_set_name(idx, surface_name)
	return idx


## Returns a unit vector perpendicular to [param n].
static func any_perpendicular(n: Vector3) -> Vector3:
	var helper := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	return n.cross(helper).normalized()
