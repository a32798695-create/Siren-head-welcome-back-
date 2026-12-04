class_name ModelShapes
extends RefCounted
## Primitive generators shared by the Models module's props (helicopter,
## soldier gear, first-person arms, food): lathes, swept tubes, rods and
## rounded boxes.
##
## Grid generators return an unemitted [ModelGrid] so callers can deform it,
## bake masks or assign regions before [method ModelGrid.emit]. Transforms
## passed in must not mirror (positive determinant) so the winding stays
## correct. All texture coordinates are in metres.


## Revolves [param profile] (x = radius, y = height, ordered from the bottom
## pole to the top pole along the outside) around the local Y axis of
## [param xform]. u runs around the part, v along the profile.
static func lathe(profile: PackedVector2Array, cols: int,
		xform: Transform3D = Transform3D.IDENTITY) -> ModelGrid:
	var grid := ModelGrid.new(profile.size(), cols, true)
	var max_r := 0.0
	for r in profile.size():
		var pr := profile[r]
		max_r = maxf(max_r, pr.x)
		for c in cols:
			var th := TAU * float(c) / float(cols)
			grid.positions[grid.index(r, c)] = xform * Vector3(sin(th) * pr.x, pr.y, cos(th) * pr.x)
		grid.row_v[r] = 0.0 if r == 0 else grid.row_v[r - 1] + pr.distance_to(profile[r - 1])
	grid.u_length = maxf(TAU * max_r * xform.basis.get_scale().x, 0.01)
	return grid


## Ellipsoid with radii [param radii] centred on [param xform]'s origin.
static func ellipsoid(radii: Vector3, rows: int, cols: int,
		xform: Transform3D = Transform3D.IDENTITY) -> ModelGrid:
	var prof := PackedVector2Array()
	for k in rows + 1:
		var phi := -PI * 0.5 + PI * float(k) / float(rows)
		prof.append(Vector2(cos(phi) * radii.x, sin(phi) * radii.y))
	var grid := lathe(prof, cols, xform)
	if not is_equal_approx(radii.x, radii.z):
		for i in grid.positions.size():
			var local := xform.affine_inverse() * grid.positions[i]
			local.z *= radii.z / radii.x
			grid.positions[i] = xform * local
	return grid


## Lathe profile of a cylinder of radius [param r] and height [param h] with
## bevelled (rounded) rims of size [param bevel], closed at both ends.
static func cylinder_profile(r: float, h: float, bevel: float, capped: bool = true) -> PackedVector2Array:
	var b := minf(bevel, minf(r, h * 0.5) * 0.9)
	var p := PackedVector2Array()
	if capped:
		p.append(Vector2(0.0, 0.0))
		p.append(Vector2(r - b, 0.0))
	p.append(Vector2(r - b * 0.3, b * 0.3))
	p.append(Vector2(r, b))
	p.append(Vector2(r, h - b))
	p.append(Vector2(r - b * 0.3, h - b * 0.3))
	if capped:
		p.append(Vector2(r - b, h))
		p.append(Vector2(0.0, h))
	return p


## A straight rod from [param a] to [param b].
static func rod(a: Vector3, b: Vector3, radius: float, cols: int, capped: bool = true) -> ModelGrid:
	var axis := b - a
	var length := axis.length()
	var dir := axis / maxf(length, 1e-6)
	var side := ModelSurface.any_perpendicular(dir)
	var basis := Basis(side, dir, side.cross(dir))
	return lathe(cylinder_profile(radius, length, radius * 0.35, capped), cols, Transform3D(basis, a))


## Sweeps rings along [param path] at the arc lengths [param rows].
## [param shape] is func(s: float, th: float) -> Vector2: the ring radius along
## the ring frame's front and side axes. Row v = arc length.
static func sweep(path: ModelPath, rows: PackedFloat32Array, cols: int, front_ref: Vector3,
		shape: Callable) -> ModelGrid:
	var grid := ModelGrid.new(rows.size(), cols, true)
	var max_r := 0.0
	for r in rows.size():
		var s := rows[r]
		var center := path.position_at(s)
		var f := ModelPath.ring_frame(path.tangent_at(s), front_ref)
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var rad: Vector2 = shape.call(s, th)
			max_r = maxf(max_r, maxf(rad.x, rad.y))
			grid.positions[grid.index(r, c)] = center + f.x * (cos(th) * rad.x) + f.y * (sin(th) * rad.y)
	grid.row_v = rows.duplicate()
	grid.u_length = maxf(TAU * max_r, 0.01)
	return grid


## Arc-length rows for a tube of [param length] with rounded end caps of size
## [param cap] (dense rows there) and roughly [param step] spacing between.
static func cap_rows(length: float, step: float, cap: float) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0, cap * 0.12, cap * 0.45, cap])
	var inner := length - 2.0 * cap
	var n := maxi(1, ceili(inner / step))
	for k in range(1, n):
		out.append(cap + inner * float(k) / float(n))
	out.append_array(PackedFloat32Array([length - cap, length - cap * 0.45, length - cap * 0.12, length]))
	return out


## Radius factor (0..1) rounding the ends of a tube built on [method cap_rows].
static func cap_factor(s: float, length: float, cap: float) -> float:
	var d := minf(s, length - s)
	if d >= cap:
		return 1.0
	var x := 1.0 - maxf(d, 0.0) / cap
	return sqrt(maxf(1.0 - x * x, 0.0))


## Appends a box with rounded edges of [param radius] and half extents
## [param half], centred on [param xform]'s origin (rigid transforms only).
## UVs are planar per face in metres. With [param soft] the box keeps only its
## corners (12 triangles) and the rounding lives in the smooth normals only:
## a cheap padded look for pouches and small parts.
static func rounded_box(surface: ModelSurface, xform: Transform3D, half: Vector3, radius: float,
		color: Color = Color.WHITE, soft: bool = false) -> void:
	var r := clampf(radius, 0.0005, minf(half.x, minf(half.y, half.z)) * 0.95)
	var inner := half - Vector3(r, r, r)
	var n_pts := 2 if soft else 4
	for axis in 3:
		var ua := (axis + 1) % 3
		var va := (axis + 2) % 3
		var us := PackedFloat32Array([-half[ua], half[ua]]) if soft \
				else PackedFloat32Array([-half[ua], -inner[ua], inner[ua], half[ua]])
		var vs := PackedFloat32Array([-half[va], half[va]]) if soft \
				else PackedFloat32Array([-half[va], -inner[va], inner[va], half[va]])
		for sgn: float in [-1.0, 1.0]:
			var first := surface.vertex_count()
			var tangent := Vector3.ZERO
			tangent[ua] = 1.0
			tangent = xform.basis * tangent
			for j in n_pts:
				for i in n_pts:
					var q := Vector3.ZERO
					q[axis] = sgn * half[axis]
					q[ua] = us[i]
					q[va] = vs[j]
					var cq := q.clamp(-inner, inner)
					var d := q - cq
					var n := Vector3.ZERO
					n[axis] = sgn
					if d.length_squared() > 1e-12:
						n = d.normalized()
					var p := cq + n * r
					if soft:
						p = q
						n = (n * 0.55 + q / half * 0.45).normalized()
					surface.add_vertex(xform * p, (xform.basis * n).normalized(),
							Vector2(q[ua], q[va]), color, tangent)
			for j in n_pts - 1:
				for i in n_pts - 1:
					var a := first + j * n_pts + i
					var b := a + 1
					var dd := a + n_pts
					var e := dd + 1
					if sgn > 0.0:
						surface.add_triangle(a, e, b)
						surface.add_triangle(a, dd, e)
					else:
						surface.add_triangle(a, b, e)
						surface.add_triangle(a, e, dd)


## Basis whose Y axis points along [param dir] (Z kept close to
## [param z_hint]); handy for orienting lathes and rods.
static func basis_y(dir: Vector3, z_hint: Vector3 = Vector3.BACK) -> Basis:
	var y := dir.normalized()
	var z := z_hint - y * y.dot(z_hint)
	if z.length_squared() < 1e-8:
		z = ModelSurface.any_perpendicular(y)
	z = z.normalized()
	return Basis(y.cross(z), y, z)
