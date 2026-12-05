class_name ModelGrid
extends RefCounted
## A rows × columns vertex grid (tube, lathe or sheet) that is turned into
## triangles with smooth finite-difference normals and tangents.
##
## Rows run along the length of the part, columns around it. Closed grids wrap
## around in the column direction; the seam column is duplicated on emit so the
## texture coordinates stay continuous while normals stay seamless.
## Generators must order columns so that d(column) × d(row) points outwards
## (for tubes: ring point = centre + front·cos θ + side·sin θ with
## side = tangent × front).

var rows: int
var cols: int
var closed: bool
## rows × cols positions (row-major).
var positions := PackedVector3Array()
## rows × cols colours (baked masks).
var colors := PackedColorArray()
## rows × cols × 4 bone ids (skinned grids).
var bone_ids := PackedInt32Array()
## rows × cols × 4 bone weights (skinned grids).
var bone_weights := PackedFloat32Array()
## Texture v coordinate of every row (metres along the part).
var row_v := PackedFloat32Array()
## Texture u coordinate at the seam (metres around the part).
var u_length := 1.0
## Starting texture u coordinate.
var u_offset := 0.0
## Optional texture u of every emitted column (cols + 1 entries for closed
## grids, cols for open ones); overrides [member u_length] / [member u_offset].
var col_u := PackedFloat32Array()
## Optional region id of every quad ((rows - 1) × cols, row-major; empty = all
## region 0). [method emit] only emits the quads of one region, so one grid
## can be split into several surfaces (hull and glass) or get holes (a region
## that is never emitted).
var regions := PackedByteArray()


func _init(row_count: int, col_count: int, is_closed: bool = true) -> void:
	rows = row_count
	cols = col_count
	closed = is_closed
	positions.resize(rows * cols)
	colors.resize(rows * cols)
	colors.fill(Color.WHITE)
	bone_ids.resize(rows * cols * 4)
	bone_weights.resize(rows * cols * 4)
	for i in rows * cols:
		bone_weights[i * 4] = 1.0
	row_v.resize(rows)
	for r in rows:
		row_v[r] = float(r)


## Index of the vertex at row [param r], column [param c].
func index(r: int, c: int) -> int:
	return r * cols + c


## Stores the skin binding of vertex ([param r], [param c]).
func set_skin(r: int, c: int, ids: Vector4i, w: Vector4) -> void:
	var k := (r * cols + c) * 4
	bone_ids[k] = ids.x
	bone_ids[k + 1] = ids.y
	bone_ids[k + 2] = ids.z
	bone_ids[k + 3] = ids.w
	bone_weights[k] = w.x
	bone_weights[k + 1] = w.y
	bone_weights[k + 2] = w.z
	bone_weights[k + 3] = w.w


## Assigns the quad between rows [param r], [param r] + 1 and columns
## [param c], [param c] + 1 to [param region].
func set_region(r: int, c: int, region: int) -> void:
	if regions.is_empty():
		regions.resize((rows - 1) * cols)
		regions.fill(0)
	regions[r * cols + c] = region


## Binds the whole grid rigidly to [param bone].
func set_rigid_bone(bone: int) -> void:
	for i in rows * cols:
		var k := i * 4
		bone_ids[k] = bone
		bone_ids[k + 1] = 0
		bone_ids[k + 2] = 0
		bone_ids[k + 3] = 0
		bone_weights[k] = 1.0
		bone_weights[k + 1] = 0.0
		bone_weights[k + 2] = 0.0
		bone_weights[k + 3] = 0.0


## Sets the v coordinate of every row to its accumulated length along the
## grid's first column centre line (metres), scaled by [param scale].
func use_arc_length_v(centers: PackedVector3Array, scale: float = 1.0) -> void:
	var acc := 0.0
	row_v[0] = 0.0
	for r in range(1, rows):
		acc += centers[r].distance_to(centers[r - 1])
		row_v[r] = acc * scale


## Darkens the red colour channel (cavity mask) where the surface is concave,
## measured from the grid neighbours. [param strength] scales the effect,
## [param reference] is the curvature (1/m) that darkens fully.
func bake_concavity(strength: float, reference: float) -> void:
	var cav := PackedFloat32Array()
	cav.resize(rows * cols)
	for r in rows:
		var r0 := maxi(r - 1, 0)
		var r1 := mini(r + 1, rows - 1)
		for c in cols:
			var c0 := c - 1
			var c1 := c + 1
			if closed:
				c0 = (c0 + cols) % cols
				c1 = c1 % cols
			else:
				c0 = maxi(c0, 0)
				c1 = mini(c1, cols - 1)
			var p := positions[r * cols + c]
			var pl := positions[r * cols + c0]
			var pr := positions[r * cols + c1]
			var pd := positions[r0 * cols + c]
			var pu := positions[r1 * cols + c]
			var n := (pr - pl).cross(pu - pd)
			if n.length_squared() < 1e-12:
				cav[r * cols + c] = 0.0
				continue
			n = n.normalized()
			var lap := (pl + pr + pd + pu) * 0.25 - p
			var edge := maxf((pr - pl).length() + (pu - pd).length(), 1e-4) * 0.25
			# Positive when neighbours rise above the vertex along its normal (a groove).
			cav[r * cols + c] = lap.dot(n) / (edge * edge)
	for i in rows * cols:
		var k := clampf(cav[i] / reference, 0.0, 1.0) * strength
		var col := colors[i]
		col.r = col.r * (1.0 - k)
		colors[i] = col


## Appends the grid to [param surface] as triangles. When [param flip] is true
## the faces point the other way (for inner shells). Only quads of
## [param region] are emitted (see [member regions]).
func emit(surface: ModelSurface, flip: bool = false, region: int = 0) -> void:
	var normals := PackedVector3Array()
	var tangents := PackedVector3Array()
	normals.resize(rows * cols)
	tangents.resize(rows * cols)
	var sgn := -1.0 if flip else 1.0
	for r in rows:
		var r0 := maxi(r - 1, 0)
		var r1 := mini(r + 1, rows - 1)
		for c in cols:
			var c0 := c - 1
			var c1 := c + 1
			if closed:
				c0 = (c0 + cols) % cols
				c1 = c1 % cols
			else:
				c0 = maxi(c0, 0)
				c1 = mini(c1, cols - 1)
			var du := positions[r * cols + c1] - positions[r * cols + c0]
			var dv := positions[r1 * cols + c] - positions[r0 * cols + c]
			var n := du.cross(dv)
			if n.length_squared() < 1e-14:
				n = _pole_normal(r, c)
			n = n.normalized() * sgn
			normals[r * cols + c] = n
			var t := du
			if t.length_squared() < 1e-14:
				t = ModelSurface.any_perpendicular(n)
			tangents[r * cols + c] = t
	var out_cols := cols + 1 if closed else cols
	var base := surface.vertex_count()
	var skinned := surface.skinned
	for r in rows:
		for oc in out_cols:
			var c := oc % cols
			var i := r * cols + c
			var u := col_u[oc] if not col_u.is_empty() \
					else u_offset + u_length * float(oc) / float(cols if closed else maxi(cols - 1, 1))
			var uv := Vector2(u, row_v[r])
			if skinned:
				var k := i * 4
				surface.add_skinned_vertex(positions[i], normals[i], uv, colors[i], tangents[i],
						Vector4i(bone_ids[k], bone_ids[k + 1], bone_ids[k + 2], bone_ids[k + 3]),
						Vector4(bone_weights[k], bone_weights[k + 1], bone_weights[k + 2], bone_weights[k + 3]))
			else:
				surface.add_vertex(positions[i], normals[i], uv, colors[i], tangents[i])
	var quad_cols := cols if closed else cols - 1
	var use_regions := not regions.is_empty()
	for r in rows - 1:
		for c in quad_cols:
			if use_regions and regions[r * cols + c] != region:
				continue
			if not use_regions and region != 0:
				continue
			var a := base + r * out_cols + c
			var b := a + 1
			var d := a + out_cols
			var e := d + 1
			if flip:
				surface.add_triangle(a, b, e)
				surface.add_triangle(a, e, d)
			else:
				surface.add_triangle(a, e, b)
				surface.add_triangle(a, d, e)


## Normal for a collapsed (pole) row: the area-weighted normal of the triangle
## fan to the neighbouring row (oriented like d(col) × d(row)), which is right
## for lathe tips, dimples and flat discs alike; for a degenerate fan, the
## direction away from the neighbouring row.
func _pole_normal(r: int, c: int) -> Vector3:
	var p := positions[r * cols + c]
	if rows > 1 and (r == 0 or r == rows - 1):
		var ring := 1 if r == 0 else rows - 2
		var fan := Vector3.ZERO
		for k in (cols if closed else cols - 1):
			var a := positions[ring * cols + k] - p
			var b := positions[ring * cols + (k + 1) % cols] - p
			fan += b.cross(a) if r == 0 else a.cross(b)
		if fan.length_squared() > 1e-24:
			return fan
		return p - _row_centre(ring)
	var up := positions[mini(r + 1, rows - 1) * cols + c] - positions[maxi(r - 1, 0) * cols + c]
	return up if up.length_squared() > 1e-14 else Vector3.UP


func _row_centre(r: int) -> Vector3:
	var acc := Vector3.ZERO
	for c in cols:
		acc += positions[r * cols + c]
	return acc / float(cols)
