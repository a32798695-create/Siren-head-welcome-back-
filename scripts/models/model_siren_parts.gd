class_name ModelSirenParts
extends RefCounted
## Builds Siren Head's non-flesh parts into skinned surfaces: the crooked pole
## that replaces its neck, the two megaphone sirens (driver housing, flaring
## horn, rolled rim, tooth-lined throat, pole bracket) and the tangled cables.

## Distance from a siren's housing centre to its bell mouth along its axis.
const MOUTH_DEPTH := 1.72
## Bell mouth radius.
const MOUTH_RADIUS := 0.6

var _rig: ModelSirenHeadRig
var _sw := ModelSkinWeights.new()
var _rng := RandomNumberGenerator.new()
var _pole_path: ModelPath


func _init(rig: ModelSirenHeadRig) -> void:
	_rig = rig
	_rng.seed = 4242
	_pole_path = ModelPath.new(PackedVector3Array([_rig.point("pole_base"), _rig.joint("pole_1"),
			Vector3(0.06, 9.1, 0.03), _rig.joint("pole_2"), _rig.joint("siren_mount"),
			Vector3(-0.01, 10.6, 0.07), Vector3(-0.03, 11.3, 0.05), _rig.point("pole_top")]), 8)


## Point on the pole's centre line at height [param y].
func _pole_point(y: float) -> Vector3:
	var pts := _pole_path.points
	for i in range(1, pts.size()):
		if pts[i].y >= y:
			var t := (y - pts[i - 1].y) / maxf(pts[i].y - pts[i - 1].y, 1e-5)
			return pts[i - 1].lerp(pts[i], clampf(t, 0.0, 1.0))
	return pts[pts.size() - 1]


## Model-space transform of a siren's housing centre; -Z points out of the
## bell. [param upper] selects the upper siren (aimed left and forward) or the
## lower one (aimed right and forward).
static func siren_transform(upper: bool) -> Transform3D:
	var dir: Vector3
	var center: Vector3
	var roll: float
	if upper:
		dir = Vector3(-0.819, 0.02, -0.574).normalized()
		center = Vector3(-0.02, 11.2, 0.05) + dir * 0.42
		roll = 0.12
	else:
		dir = Vector3(0.819, -0.07, -0.574).normalized()
		center = Vector3(0.05, 10.0, 0.03) + dir * 0.42
		roll = -0.2
	var z := -dir
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x).normalized()
	var basis := Basis(x, y, z) * Basis(Vector3.BACK, roll)
	return Transform3D(basis, center)


## Model-space transform of a siren's bell mouth (socket), -Z out of the bell.
static func mouth_transform(upper: bool) -> Transform3D:
	var t := siren_transform(upper)
	return Transform3D(t.basis, t.origin - t.basis.z * MOUTH_DEPTH)


# --- Pole -------------------------------------------------------------------------

## Appends the pole (skinned along neck → pole_1 → pole_2 → siren_mount).
func build_pole(surface: ModelSurface) -> void:
	var path := _pole_path
	var total := path.total_length()
	var rows := PackedFloat32Array()
	var s := 0.0
	while s < total - 0.2:
		rows.append(s)
		s += 0.15
	rows.append(total - 0.06)
	rows.append(total - 0.02)
	rows.append(total)
	var cols := 9
	var grid := ModelGrid.new(rows.size(), cols, true)
	var chain := PackedInt32Array([_rig.bone("neck"), _rig.bone("pole_1"), _rig.bone("pole_2"), _rig.bone("siren_mount")])
	var joints := PackedFloat32Array([path.key_lengths[1], path.key_lengths[3], path.key_lengths[4]])
	var blends := PackedFloat32Array([0.25, 0.2, 0.15])
	var noise := FastNoiseLite.new()
	noise.frequency = 2.0
	noise.seed = 9
	for r in rows.size():
		var sr := rows[r]
		var center := path.position_at(sr)
		var frame := ModelPath.ring_frame(path.tangent_at(sr), Vector3.FORWARD)
		var radius := lerpf(0.112, 0.088, sr / total)
		if r == rows.size() - 1:
			radius = 0.0
		elif r == rows.size() - 2:
			radius *= 0.75
		_sw.clear()
		_sw.add_chain(sr, chain, joints, blends)
		_sw.finish(chain[0])
		var ao := lerpf(0.35, 1.0, ModelPath.sstep(0.6, 1.1, sr))
		var wear := ModelPath.sstep(0.3, 0.7, noise.get_noise_1d(sr * 3.0) + 0.3)
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var radial := frame.x * cos(th) + frame.y * sin(th)
			var bumpy := 1.0 + 0.06 * noise.get_noise_2d(th * 3.0, sr * 4.0)
			grid.positions[grid.index(r, c)] = center + radial * radius * bumpy
			grid.colors[grid.index(r, c)] = Color(ao, 0.0, wear, 0.0)
			grid.set_skin(r, c, _sw.ids, _sw.w)
	grid.row_v = rows.duplicate()
	grid.u_length = 1.0
	grid.emit(surface)


# --- Sirens ---------------------------------------------------------------------------

## Appends one siren (metal into [param metal], teeth into [param teeth]),
## bound rigidly to the siren bone, plus its bracket bound to the mount.
func build_siren(metal: ModelSurface, teeth: ModelSurface, upper: bool) -> void:
	var xform := ModelSirenParts.siren_transform(upper)
	var bone := _rig.bone("siren_upper" if upper else "siren_lower")
	var first := metal.vertex_count()
	_build_horn(metal)
	metal.transform_from(first, xform)
	metal.bind_rigid_from(first, bone)
	var first_t := teeth.vertex_count()
	_build_teeth(teeth, 23, -MOUTH_DEPTH + 0.07, 0.13, 0.2, 0.0)
	_build_teeth(teeth, 20, -MOUTH_DEPTH + 0.2, 0.085, 0.13, 0.5)
	teeth.transform_from(first_t, xform)
	teeth.bind_rigid_from(first_t, bone)
	var first_b := metal.vertex_count()
	_build_bracket(metal, xform, upper)
	metal.bind_rigid_from(first_b, bone)


## Outer and inner horn profile as (axial z, radius, interior flag, wear) from
## the back of the driver housing to the deep throat.
func _horn_profile() -> Array[Vector4]:
	var prof: Array[Vector4] = []
	# Domed back cap and cylindrical driver housing with a raised band.
	for p: Vector2 in [Vector2(0.31, 0.0), Vector2(0.305, 0.07), Vector2(0.29, 0.14), Vector2(0.26, 0.195),
			Vector2(0.22, 0.215), Vector2(0.13, 0.22), Vector2(0.115, 0.238), Vector2(0.075, 0.238),
			Vector2(0.06, 0.222), Vector2(-0.07, 0.22), Vector2(-0.14, 0.19), Vector2(-0.19, 0.125)]:
		prof.append(Vector4(p.x, p.y, 0.0, 0.3))
	# Exponential flare to the mouth.
	var z0 := -0.22
	var z1 := -MOUTH_DEPTH + 0.02
	var r0 := 0.1
	var r1 := MOUTH_RADIUS - 0.02
	var k := log(r1 / r0) / (z0 - z1)
	for i in 10:
		var t := float(i) / 9.0
		var z := lerpf(z0, z1, pow(t, 0.85))
		prof.append(Vector4(z, r0 * exp(k * (z0 - z)), 0.0, 0.1 + 0.5 * t * t))
	# Rolled rim bead.
	for p: Vector2 in [Vector2(-MOUTH_DEPTH - 0.005, MOUTH_RADIUS + 0.005), Vector2(-MOUTH_DEPTH - 0.02, MOUTH_RADIUS + 0.035),
			Vector2(-MOUTH_DEPTH - 0.005, MOUTH_RADIUS + 0.06), Vector2(-MOUTH_DEPTH + 0.02, MOUTH_RADIUS + 0.055),
			Vector2(-MOUTH_DEPTH + 0.03, MOUTH_RADIUS + 0.025)]:
		prof.append(Vector4(p.x, p.y, 0.0, 1.0))
	# Inner surface back into the throat (slightly inside the outer shell).
	for i in 9:
		var t := float(i) / 8.0
		var z := lerpf(-MOUTH_DEPTH + 0.025, z0 - 0.05, pow(t, 1.15))
		var r := r0 * exp(k * (z0 - z)) - 0.022
		prof.append(Vector4(z, maxf(r, 0.06), 1.0, 0.2 * (1.0 - t)))
	# Dark driver throat closing the horn.
	prof.append(Vector4(-0.12, 0.05, 1.0, 0.0))
	prof.append(Vector4(-0.1, 0.0, 1.0, 0.0))
	return prof


func _build_horn(surface: ModelSurface) -> void:
	var prof := _horn_profile()
	var cols := 24
	var grid := ModelGrid.new(prof.size(), cols, true)
	var acc := 0.0
	for r in prof.size():
		var pr := prof[r]
		if r > 0:
			acc += Vector2(pr.x, pr.y).distance_to(Vector2(prof[r - 1].x, prof[r - 1].y))
		grid.row_v[r] = acc
		var interior := pr.z
		# Depth into the bell darkens the throat.
		var depth := clampf((pr.x + MOUTH_DEPTH) / 1.5, 0.0, 1.0)
		var ao := lerpf(0.85, 0.12, depth) if interior > 0.5 else (0.75 if pr.x > -0.25 else 0.92)
		for c in cols:
			var th := TAU * float(c) / float(cols)
			# Small dents make the cheap old metal look hand-beaten.
			var dent := 1.0 + 0.012 * sin(th * 3.0 + pr.x * 5.0) * float(pr.x < -0.3)
			grid.positions[grid.index(r, c)] = Vector3(sin(th) * pr.y * dent, cos(th) * pr.y * dent, pr.x)
			grid.colors[grid.index(r, c)] = Color(ao, interior, pr.w, 0.0)
	grid.u_length = 3.0
	grid.emit(surface)


## Appends a ring of [param count] teeth on the inner bell wall at axial
## position [param z], pointing at the axis and back into the throat.
func _build_teeth(surface: ModelSurface, count: int, z: float, len_min: float, len_max: float, phase: float) -> void:
	var prof := _horn_profile()
	var wall_r := _inner_radius_at(prof, z)
	for i in count:
		var th := TAU * (float(i) + phase + _rng.randf_range(-0.25, 0.25)) / float(count)
		var radial := Vector3(sin(th), cos(th), 0.0)
		var tangent := Vector3(cos(th), -sin(th), 0.0)
		var length := _rng.randf_range(len_min, len_max)
		var width := length * _rng.randf_range(0.3, 0.42)
		var base := Vector3(radial.x * (wall_r + 0.015), radial.y * (wall_r + 0.015), z + _rng.randf_range(-0.02, 0.02))
		var lean := _rng.randf_range(0.35, 0.75)
		var dir := (-radial + Vector3(0.0, 0.0, lean) + tangent * _rng.randf_range(-0.2, 0.2)).normalized()
		var hook := (dir + Vector3(0.0, 0.0, 0.5)).normalized()
		var mid := base + dir * length * 0.55
		var tip := mid + hook * length * 0.45
		_add_tooth(surface, base, mid, tip, dir, tangent, width)


func _add_tooth(surface: ModelSurface, base: Vector3, mid: Vector3, tip: Vector3, dir: Vector3,
		tangent: Vector3, width: float) -> void:
	var side := dir.cross(tangent).normalized()
	var ring_b: Array[int] = []
	var ring_m: Array[int] = []
	for k in 3:
		var a := TAU * float(k) / 3.0
		var off := (tangent * cos(a) + side * sin(a))
		ring_b.append(surface.add_vertex(base + off * width, off, Vector2(float(k) / 3.0, 0.0),
				Color(0.45, 0.0, 0.0, 0.0), dir))
		ring_m.append(surface.add_vertex(mid + off * width * 0.55, (off + dir * 0.3).normalized(),
				Vector2(float(k) / 3.0, 0.5), Color(0.85, 0.55, 0.0, 0.0), dir))
	var t := surface.add_vertex(tip, (tip - mid).normalized(), Vector2(0.5, 1.0), Color(1.0, 1.0, 0.0, 0.0), dir)
	for k in 3:
		var k1 := (k + 1) % 3
		surface.add_quad(ring_b[k], ring_m[k], ring_m[k1], ring_b[k1])
		surface.add_triangle(ring_m[k], t, ring_m[k1])


func _inner_radius_at(prof: Array[Vector4], z: float) -> float:
	var best := 0.3
	for i in range(1, prof.size()):
		var a := prof[i - 1]
		var b := prof[i]
		if a.z > 0.5 and b.z > 0.5 and ((a.x <= z and z <= b.x) or (b.x <= z and z <= a.x)):
			var t := (z - a.x) / maxf(b.x - a.x, 1e-5) if absf(b.x - a.x) > 1e-5 else 0.0
			best = lerpf(a.y, b.y, clampf(t, 0.0, 1.0))
	return best


## Pole clamp band plus a stout arm to the siren housing.
func _build_bracket(surface: ModelSurface, siren: Transform3D, upper: bool) -> void:
	var pole_center := _pole_point(11.2 if upper else 10.0)
	# Clamp band around the pole.
	var band := ModelGrid.new(4, 12, true)
	var heights := PackedFloat32Array([-0.07, -0.06, 0.06, 0.07])
	var radii := PackedFloat32Array([0.1, 0.125, 0.125, 0.1])
	for r in 4:
		for c in 12:
			var th := TAU * float(c) / 12.0
			band.positions[band.index(r, c)] = pole_center + Vector3(sin(th) * radii[r], heights[r], cos(th) * radii[r])
			band.colors[band.index(r, c)] = Color(0.8, 0.0, 0.6, 0.0)
	band.u_length = 0.8
	band.emit(surface)
	# Arm from the band to the housing (box-like tube, 6 sides).
	var housing_back := siren.origin + siren.basis.z * 0.1
	var path := ModelPath.new(PackedVector3Array([pole_center, housing_back]), 2)
	var rows := PackedFloat32Array([0.0, path.total_length()])
	var arm := ModelGrid.new(2, 6, true)
	var frame := ModelPath.ring_frame(path.tangent_at(0.1), Vector3.UP)
	for r in 2:
		var center := path.position_at(rows[r])
		for c in 6:
			var th := TAU * float(c) / 6.0
			arm.positions[arm.index(r, c)] = center + frame.x * cos(th) * 0.06 + frame.y * sin(th) * 0.045
			arm.colors[arm.index(r, c)] = Color(0.7, 0.0, 0.5, 0.0)
	arm.row_v = rows
	arm.emit(surface)


# --- Cables ------------------------------------------------------------------------------

## Appends the tangled black cables that leave the backs of the sirens, wrap
## the pole and droop to the shoulders and upper back.
func build_cables(surface: ModelSurface) -> void:
	var up_t := ModelSirenParts.siren_transform(true)
	var lo_t := ModelSirenParts.siren_transform(false)
	var up_back := up_t.origin + up_t.basis.z * 0.3
	var lo_back := lo_t.origin + lo_t.basis.z * 0.3
	var su := _rig.bone("siren_upper")
	var sl := _rig.bone("siren_lower")
	var top := _pole_point(10.9)
	var mid := _pole_point(9.85)
	var cable_a := PackedVector3Array([up_back, up_back + Vector3(0.05, -0.2, 0.15)])
	cable_a.append_array(_helix(top, 0.15, 10.9, 10.25, 0.4, 1.3))
	cable_a.append_array(PackedVector3Array([Vector3(-0.25, 9.7, 0.22), Vector3(-0.6, 9.0, 0.3),
			Vector3(-0.85, 8.4, 0.25), Vector3(-0.95, 7.98, 0.12)]))
	_cable(surface, cable_a, su, -1, 0.032)
	var cable_b := PackedVector3Array([up_back, up_back + Vector3(0.1, -0.35, 0.2), Vector3(0.12, 10.5, 0.2),
			Vector3(0.1, 9.6, 0.17), Vector3(0.14, 8.8, 0.22), Vector3(0.22, 8.3, 0.32), Vector3(0.25, 7.96, 0.33)])
	_cable(surface, cable_b, su, -1, 0.026)
	var cable_c := PackedVector3Array([lo_back, lo_back + Vector3(-0.05, -0.15, 0.12)])
	cable_c.append_array(_helix(mid, 0.14, 9.85, 9.35, 2.6, 0.9))
	cable_c.append_array(PackedVector3Array([Vector3(0.3, 9.1, 0.12), Vector3(0.65, 8.6, 0.1),
			Vector3(0.95, 8.15, 0.08), Vector3(1.05, 7.93, 0.04)]))
	_cable(surface, cable_c, sl, -1, 0.034)
	var cable_d := PackedVector3Array([lo_back, lo_back + Vector3(0.1, -0.5, 0.05), Vector3(0.45, 8.95, -0.05),
			Vector3(0.3, 8.75, -0.12), Vector3(0.12, 9.25, -0.1), Vector3(0.0, 8.8, -0.12),
			Vector3(0.1, 8.3, -0.15), Vector3(0.3, 7.97, -0.2)])
	_cable(surface, cable_d, sl, -1, 0.024)
	var cable_e := PackedVector3Array([up_t.origin + Vector3(0.0, -0.2, 0.0), Vector3(-0.15, 10.55, -0.1),
			Vector3(0.05, 10.3, -0.12), lo_t.origin + Vector3(0.0, 0.2, 0.0)])
	_cable(surface, cable_e, su, sl, 0.022)


## Points of a descending helix around a vertical axis through [param center].
func _helix(center: Vector3, radius: float, y0: float, y1: float, angle0: float, turns: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var n := int(ceil(turns * 6.0))
	for i in n + 1:
		var t := float(i) / float(n)
		var a := angle0 + t * turns * TAU
		pts.append(Vector3(center.x + sin(a) * radius, lerpf(y0, y1, t), center.z + cos(a) * radius))
	return pts


## Bone a cable point should follow, chosen by where it lies on the body.
func _bone_near(p: Vector3) -> int:
	if p.y > 9.85:
		return _rig.bone("siren_mount")
	if p.y > 9.3:
		return _rig.bone("pole_2")
	if p.y > 8.65:
		return _rig.bone("pole_1")
	if p.y > 8.1:
		return _rig.bone("neck")
	if absf(p.x) > 0.6:
		return _rig.bone("clavicle_r" if p.x > 0.0 else "clavicle_l")
	return _rig.bone("chest")


## Sweeps one cable through [param keys]. The first two keys follow
## [param start_bone], the last follows [param end_bone] when >= 0, the rest
## the body part they lie on.
func _cable(surface: ModelSurface, keys: PackedVector3Array, start_bone: int, end_bone: int, radius: float) -> void:
	var bones := PackedInt32Array()
	for i in keys.size():
		if i < 2:
			bones.append(start_bone)
		elif i == keys.size() - 1 and end_bone >= 0:
			bones.append(end_bone)
		else:
			bones.append(_bone_near(keys[i]))
	var path := ModelPath.new(keys, 6)
	var total := path.total_length()
	var rows := PackedFloat32Array()
	var s := 0.0
	while s < total - 0.06:
		rows.append(s)
		s += 0.15
	rows.append(total)
	var cols := 5
	var grid := ModelGrid.new(rows.size(), cols, true)
	for r in rows.size():
		var sr := rows[r]
		var center := path.position_at(sr)
		var frame := ModelPath.ring_frame(path.tangent_at(sr), Vector3.UP)
		# Interpolate the skin between the bones of the neighbouring key points.
		var k := 0
		while k < keys.size() - 2 and path.key_lengths[k + 1] < sr:
			k += 1
		var seg := maxf(path.key_lengths[k + 1] - path.key_lengths[k], 1e-4)
		var t := clampf((sr - path.key_lengths[k]) / seg, 0.0, 1.0)
		_sw.clear()
		_sw.blend(bones[k], bones[k + 1], t * t * (3.0 - 2.0 * t))
		_sw.finish(bones[0])
		var rr := radius * (0.6 if r == 0 or r == rows.size() - 1 else 1.0)
		for c in cols:
			var th := TAU * float(c) / float(cols)
			grid.positions[grid.index(r, c)] = center + (frame.x * cos(th) + frame.y * sin(th)) * rr
			grid.colors[grid.index(r, c)] = Color(0.85, 0.0, 0.0, 0.0)
			grid.set_skin(r, c, _sw.ids, _sw.w)
	grid.row_v = rows
	grid.u_length = 0.25
	grid.emit(surface)
