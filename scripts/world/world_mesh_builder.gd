class_name WorldMeshBuilder
extends RefCounted
## Fast triangle accumulator for procedural world geometry.
##
## Appends straight into packed arrays (much faster than SurfaceTool for the
## tens of thousands of vertices the world needs) and commits them as one
## ArrayMesh surface. Every vertex carries position, normal, tangent (for
## normal mapping), UV, UV2 and color. Triangles use Godot's clockwise
## front-face winding; the quad helpers fix the winding automatically from
## the requested normal, so callers never have to think about it.
##
## Conventions used by the world shaders:
## * UV is in metres along the surface (shaders choose their own tiling).
## * UV2 and COLOR carry per-part data (random seed, exposure, material id).

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var tangents := PackedFloat32Array()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()

## Values applied to vertices added through the primitive helpers.
var color := Color.WHITE
var uv2 := Vector2.ZERO


func is_empty() -> bool:
	return indices.is_empty()


func vertex_count() -> int:
	return vertices.size()


func clear() -> void:
	vertices.clear()
	normals.clear()
	tangents.clear()
	uvs.clear()
	uv2s.clear()
	colors.clear()
	indices.clear()


## Adds one vertex and returns its index. `tangent` is the direction of +U on
## the surface; `binormal_sign` makes cross(normal, tangent) * sign point along +V.
func add_vertex(p: Vector3, n: Vector3, tangent: Vector3, binormal_sign: float, uv: Vector2) -> int:
	vertices.append(p)
	normals.append(n)
	tangents.append(tangent.x)
	tangents.append(tangent.y)
	tangents.append(tangent.z)
	tangents.append(binormal_sign)
	uvs.append(uv)
	uv2s.append(uv2)
	colors.append(color)
	return vertices.size() - 1


func add_triangle(a: int, b: int, c: int) -> void:
	indices.append(a)
	indices.append(b)
	indices.append(c)


## Adds a quad from four vertex indices given in perimeter order. The winding is
## chosen so the face looks towards `facing`.
func add_quad_indices(a: int, b: int, c: int, d: int, facing: Vector3) -> void:
	var pa := vertices[a]
	var g := (pa - vertices[c]).cross(pa - vertices[b])
	if g.dot(facing) >= 0.0:
		add_triangle(a, b, c)
		add_triangle(a, c, d)
	else:
		add_triangle(a, c, b)
		add_triangle(a, d, c)


## Adds a flat quad. Corners are given in perimeter order (p0 -> p1 is +U,
## p0 -> p3 is +V); UVs are the edge lengths in metres times `uv_scale`.
func add_quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, uv_origin := Vector2.ZERO, uv_scale := 1.0) -> void:
	var u_axis := p1 - p0
	var v_axis := p3 - p0
	var u_len := u_axis.length()
	var v_len := v_axis.length()
	var t := u_axis / maxf(u_len, 0.0001)
	var s := _binormal_sign(n, t, v_axis)
	var base := vertices.size()
	add_vertex(p0, n, t, s, uv_origin)
	add_vertex(p1, n, t, s, uv_origin + Vector2(u_len, 0.0) * uv_scale)
	add_vertex(p2, n, t, s, uv_origin + Vector2(u_len, v_len) * uv_scale)
	add_vertex(p3, n, t, s, uv_origin + Vector2(0.0, v_len) * uv_scale)
	add_quad_indices(base, base + 1, base + 2, base + 3, n)


## Adds an oriented box. Its local X axis is the "length" axis: the four long
## faces map U along X so wood grain follows the board.
func add_box(xform: Transform3D, size: Vector3, uv_scale := 1.0) -> void:
	var b := xform.basis
	var o := xform.origin
	var ax := b.x.normalized()
	var ay := b.y.normalized()
	var az := b.z.normalized()
	var hx := ax * (size.x * b.x.length() * 0.5)
	var hy := ay * (size.y * b.y.length() * 0.5)
	var hz := az * (size.z * b.z.length() * 0.5)
	var lx := size.x * b.x.length()
	var ly := size.y * b.y.length()
	var lz := size.z * b.z.length()
	var uo := Vector2(uv2.x * 7.31, uv2.x * 3.17)
	# +Z / -Z faces: U along X, V along Y.
	_box_face(o + hz, ax, ay, hx, hy, az, lx, ly, uo, uv_scale)
	_box_face(o - hz, ax, ay, hx, hy, -az, lx, ly, uo + Vector2(0.37, 0.0), uv_scale)
	# +Y / -Y faces: U along X, V along Z.
	_box_face(o + hy, ax, az, hx, hz, ay, lx, lz, uo + Vector2(0.11, 0.53), uv_scale)
	_box_face(o - hy, ax, az, hx, hz, -ay, lx, lz, uo + Vector2(0.71, 0.29), uv_scale)
	# +X / -X end faces: U along Z, V along Y.
	_box_face(o + hx, az, ay, hz, hy, ax, lz, ly, uo, uv_scale)
	_box_face(o - hx, az, ay, hz, hy, -ax, lz, ly, uo, uv_scale)


## Adds a box spanning from `a` to `b` (its length axis), with the given cross
## section. `up_hint` orients the cross section.
func add_beam(a: Vector3, b: Vector3, width: float, height: float, up_hint := Vector3.UP, uv_scale := 1.0) -> void:
	var dir := b - a
	var length := dir.length()
	if length < 0.0001:
		return
	var x := dir / length
	var hint := up_hint if absf(x.dot(up_hint)) < 0.95 else Vector3.FORWARD
	var z := x.cross(hint).normalized()
	var y := z.cross(x).normalized()
	add_box(Transform3D(Basis(x, y, z), (a + b) * 0.5), Vector3(length, height, width), uv_scale)


## Adds a (possibly tapered) cylinder along local +Y of `xform`, from y = 0 to
## `height`. U wraps around in metres of circumference, V runs up in metres.
func add_cylinder(xform: Transform3D, radius_bottom: float, radius_top: float, height: float, sides: int, cap_top := true, cap_bottom := false) -> void:
	var path := PackedVector3Array([xform.origin, xform * Vector3(0.0, height, 0.0)])
	var radii := PackedFloat32Array([radius_bottom, radius_top])
	add_tube(path, radii, sides, cap_top, cap_bottom, xform.basis.z.normalized())


## Adds a tube along a polyline with per-point radii (parallel-transported
## frames, so bends do not twist). Used for trunks, branches, pipes and wires.
func add_tube(path: PackedVector3Array, radii: PackedFloat32Array, sides: int, cap_end := false, cap_start := false, side_hint := Vector3.FORWARD, v_scale := 1.0) -> void:
	var count := path.size()
	if count < 2:
		return
	var dir := (path[1] - path[0]).normalized()
	var side := side_hint - dir * side_hint.dot(dir)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT - dir * dir.x
	side = side.normalized()
	var ring_start := PackedInt32Array()
	var v := 0.0
	var circumference := TAU * maxf(radii[0], 0.005)
	for i in count:
		if i > 0:
			v += path[i].distance_to(path[i - 1]) * v_scale
			var next_dir := (path[i] - path[i - 1]).normalized()
			if i < count - 1:
				next_dir = (path[i + 1] - path[i - 1]).normalized()
			side = (side - next_dir * side.dot(next_dir)).normalized()
			dir = next_dir
		elif count > 1:
			dir = (path[1] - path[0]).normalized()
		var fwd := dir.cross(side).normalized()
		ring_start.append(vertices.size())
		var r := radii[i]
		for s in sides + 1:
			var a := TAU * float(s) / float(sides)
			var n := (side * cos(a) + fwd * sin(a)).normalized()
			var t := (-side * sin(a) + fwd * cos(a)).normalized()
			add_vertex(path[i] + n * r, n, t, 1.0, Vector2(circumference * float(s) / float(sides), v))
		# Fix the binormal sign so +V runs along the tube.
		var sign := _binormal_sign(normals[ring_start[i]], Vector3(tangents[ring_start[i] * 4], tangents[ring_start[i] * 4 + 1], tangents[ring_start[i] * 4 + 2]), dir)
		for s in sides + 1:
			tangents[(ring_start[i] + s) * 4 + 3] = sign
	for i in count - 1:
		var r0 := ring_start[i]
		var r1 := ring_start[i + 1]
		for s in sides:
			var mid := (vertices[r0 + s] + vertices[r1 + s + 1]) * 0.5
			var axis_mid := (path[i] + path[i + 1]) * 0.5
			add_quad_indices(r0 + s, r0 + s + 1, r1 + s + 1, r1 + s, mid - axis_mid)
	if cap_end:
		_tube_cap(path[count - 1], (path[count - 1] - path[count - 2]).normalized(), ring_start[count - 1], sides)
	if cap_start:
		_tube_cap(path[0], (path[0] - path[1]).normalized(), ring_start[0], sides)


## Adds a flat disc (triangle fan) facing `n`.
func add_disc(center: Vector3, n: Vector3, radius: float, sides: int) -> void:
	var t := n.cross(Vector3.FORWARD if absf(n.y) > 0.9 else Vector3.UP).normalized()
	var b := n.cross(t).normalized()
	var c := add_vertex(center, n, t, 1.0, Vector2.ZERO)
	var first := vertices.size()
	for s in sides:
		var a := TAU * float(s) / float(sides)
		var off := (t * cos(a) + b * sin(a)) * radius
		add_vertex(center + off, n, t, 1.0, Vector2(off.dot(t), off.dot(b)))
	for s in sides:
		var i0 := first + s
		var i1 := first + (s + 1) % sides
		var g := (vertices[c] - vertices[i1]).cross(vertices[c] - vertices[i0])
		if g.dot(n) >= 0.0:
			add_triangle(c, i0, i1)
		else:
			add_triangle(c, i1, i0)


## Appends another builder's geometry transformed by `xform`.
func append(other: WorldMeshBuilder, xform := Transform3D.IDENTITY) -> void:
	var base := vertices.size()
	var nb := xform.basis.inverse().transposed()
	var n_count := other.vertices.size()
	for i in n_count:
		vertices.append(xform * other.vertices[i])
		normals.append((nb * other.normals[i]).normalized())
		var t := (xform.basis * Vector3(other.tangents[i * 4], other.tangents[i * 4 + 1], other.tangents[i * 4 + 2])).normalized()
		tangents.append(t.x)
		tangents.append(t.y)
		tangents.append(t.z)
		tangents.append(other.tangents[i * 4 + 3])
	uvs.append_array(other.uvs)
	uv2s.append_array(other.uv2s)
	colors.append_array(other.colors)
	for idx in other.indices:
		indices.append(idx + base)


## Builds the arrays for ArrayMesh.add_surface_from_arrays().
func to_arrays() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Commits the accumulated triangles as a new surface of `mesh` (created when
## null) and returns the mesh. Empty builders add nothing.
func commit(material: Material = null, mesh: ArrayMesh = null) -> ArrayMesh:
	var target := mesh if mesh != null else ArrayMesh.new()
	if indices.is_empty():
		return target
	target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, to_arrays())
	if material != null:
		target.surface_set_material(target.get_surface_count() - 1, material)
	return target


# --- Internals -----------------------------------------------------------------

func _box_face(center: Vector3, u: Vector3, v: Vector3, hu: Vector3, hv: Vector3, n: Vector3, lu: float, lv: float, uv_origin: Vector2, uv_scale: float) -> void:
	var s := _binormal_sign(n, u, v)
	var base := vertices.size()
	add_vertex(center - hu - hv, n, u, s, uv_origin)
	add_vertex(center + hu - hv, n, u, s, uv_origin + Vector2(lu, 0.0) * uv_scale)
	add_vertex(center + hu + hv, n, u, s, uv_origin + Vector2(lu, lv) * uv_scale)
	add_vertex(center - hu + hv, n, u, s, uv_origin + Vector2(0.0, lv) * uv_scale)
	add_quad_indices(base, base + 1, base + 2, base + 3, n)


func _tube_cap(center: Vector3, n: Vector3, ring: int, sides: int) -> void:
	var t := Vector3(tangents[ring * 4], tangents[ring * 4 + 1], tangents[ring * 4 + 2])
	var c := add_vertex(center, n, t, 1.0, Vector2.ZERO)
	var first := vertices.size()
	for s in sides:
		var p := vertices[ring + s]
		add_vertex(p, n, t, 1.0, Vector2((p - center).dot(t), (p - center).dot(n.cross(t))))
	for s in sides:
		var i0 := first + s
		var i1 := first + (s + 1) % sides
		var g := (vertices[c] - vertices[i1]).cross(vertices[c] - vertices[i0])
		if g.dot(n) >= 0.0:
			add_triangle(c, i0, i1)
		else:
			add_triangle(c, i1, i0)


static func _binormal_sign(n: Vector3, t: Vector3, v_dir: Vector3) -> float:
	return 1.0 if n.cross(t).dot(v_dir) >= 0.0 else -1.0
