class_name ModelHelicopterBuilder
extends RefCounted
## Builds the meshes of the military transport helicopter: lofted fuselage
## with glazing and an open door, padded cabin interior (frames, stringers,
## troop bench, passenger seat, cargo under a net, red lamp, crew panel),
## dark cockpit with glowing instruments, engine cowling, exhausts, tail boom,
## fin, stabiliser, skids, rotors, the emissive navigation lights and the
## swivelling searchlight (yoke, lamp, lens, haze beam cone and glare quad).
##
## Model space: origin on the ground under the cabin (skids at y = 0), nose
## along -Z, the open sliding door on the right (+X).

const FLOOR_Y := 0.75
const DOOR_Z0 := -2.85
const DOOR_Z1 := -0.95
const DOOR_Y0 := 0.86
const DOOR_Y1 := 2.3
const CABIN_Z0 := -3.45
const CABIN_Z1 := 0.6
const MAIN_ROTOR_POS := Vector3(0.0, 3.62, -1.0)
const TAIL_ROTOR_POS := Vector3(-0.36, 3.42, 8.95)
const CABIN_LIGHT_POS := Vector3(0.0, 2.3, -1.55)
## Searchlight mount under the nose (part of the body).
const SEARCHLIGHT_POS := Vector3(0.0, 0.62, -5.15)
## Searchlight gimbal: the pan pivot under the mount (helicopter space), the
## tilt axis below it (pan space) and the lens centre on the lamp's axis
## (tilt space; the lamp shines along -Z).
const SEARCH_PAN_POS := Vector3(0.0, 0.56, -5.15)
const SEARCH_TILT_OFFSET := Vector3(0.0, -0.15, 0.0)
const SEARCH_LENS_OFFSET := Vector3(0.0, 0.0, -0.195)
const ROTOR_RADIUS := 7.0
const TAIL_ROTOR_RADIUS := 1.3
const STROBE_POSITIONS: Array[Vector3] = [Vector3(0.0, 4.2, 9.12), Vector3(0.0, 0.58, -0.4)]

## Fuselage stations: z, centre y, half width, top, bottom, top corner
## fraction, bottom corner fraction.
const _HULL: Array[float] = [
	-6.36, 1.3, 0.02, 0.02, 0.02, 1.0, 1.0,
	-6.22, 1.3, 0.32, 0.27, 0.3, 1.0, 1.0,
	-6.05, 1.32, 0.55, 0.45, 0.48, 1.0, 1.0,
	-5.75, 1.36, 0.78, 0.62, 0.62, 0.95, 0.9,
	-5.3, 1.43, 0.96, 0.8, 0.74, 0.85, 0.7,
	-4.75, 1.52, 1.1, 0.95, 0.86, 0.7, 0.5,
	-4.15, 1.59, 1.18, 1.0, 0.95, 0.6, 0.35,
	-3.55, 1.62, 1.22, 0.98, 1.0, 0.5, 0.25,
	-3.0, 1.62, 1.22, 0.98, 1.0, 0.5, 0.25,
	0.8, 1.62, 1.22, 0.98, 1.0, 0.5, 0.25,
	1.15, 1.62, 1.22, 0.98, 1.0, 0.5, 0.25,
	1.75, 1.78, 1.02, 0.82, 0.78, 0.6, 0.4,
	2.35, 1.98, 0.68, 0.56, 0.5, 0.8, 0.7,
	2.85, 2.08, 0.46, 0.42, 0.36, 1.0, 1.0,
	5.2, 2.2, 0.34, 0.33, 0.3, 1.0, 1.0,
	8.3, 2.33, 0.25, 0.26, 0.22, 1.0, 1.0,
	9.05, 2.38, 0.2, 0.21, 0.17, 1.0, 1.0,
	9.3, 2.4, 0.1, 0.1, 0.08, 1.0, 1.0,
	9.4, 2.4, 0.01, 0.01, 0.01, 1.0, 1.0]
const _HULL_ROWS: Array[float] = [-6.36, -6.32, -6.27, -6.22, -6.14, -6.05, -5.92, -5.75, -5.55, -5.3,
	-5.05, -4.75, -4.45, -4.15, -3.85, -3.55, -3.3, -3.05, -2.85, -2.6, -2.35, -2.1, -1.85, -1.6,
	-1.35, -1.1, -0.95, -0.7, -0.4, -0.1, 0.2, 0.5, 0.8, 1.15, 1.45, 1.75, 2.05, 2.35, 2.6, 2.85,
	3.4, 4.0, 4.6, 5.2, 5.9, 6.6, 7.3, 7.7, 8.0, 8.3, 8.6, 8.85, 9.05, 9.2, 9.3, 9.36, 9.4]
const _COWL: Array[float] = [
	-3.0, 2.64, 0.04, 0.03, 0.03, 1.0, 1.0,
	-2.92, 2.7, 0.42, 0.2, 0.1, 1.0, 1.0,
	-2.6, 2.8, 0.7, 0.38, 0.22, 0.9, 0.5,
	-1.8, 2.83, 0.76, 0.42, 0.24, 0.8, 0.4,
	0.4, 2.83, 0.76, 0.42, 0.24, 0.8, 0.4,
	1.0, 2.8, 0.66, 0.36, 0.22, 0.85, 0.5,
	1.5, 2.72, 0.42, 0.24, 0.14, 1.0, 1.0,
	1.75, 2.66, 0.04, 0.03, 0.03, 1.0, 1.0]
const _COWL_ROWS: Array[float] = [-3.0, -2.96, -2.88, -2.75, -2.55, -2.25, -1.8, -1.2, -0.6, 0.0,
	0.4, 0.75, 1.0, 1.25, 1.45, 1.6, 1.7, 1.75]

## Window z ranges of the left cabin wall.
const _WINDOWS: Array[Vector2] = [Vector2(-2.6, -2.1), Vector2(-1.6, -1.1)]
const _WINDOW_Y := Vector2(1.6, 2.05)

static var _tables: Dictionary = {}


# --- Public builders --------------------------------------------------------------------

## The static body as two meshes, [exterior, cabin]. The exterior holds the
## fuselage skin, glazing, cowling, tail, skids, door and navigation lights;
## the cabin holds everything inside (padded lining, floor, frames, troop
## bench, passenger seat, cargo, cockpit interior, cabin lamp and panel
## lights), so the red cabin lamp can be limited to it.
static func build_body() -> Array[ArrayMesh]:
	var s := {}
	for id: StringName in [&"heli_hull", &"heli_dark", &"heli_glass"]:
		s[id] = ModelSurface.new()
	var c := {}
	for id: StringName in [&"heli_dark", &"heli_interior", &"heli_floor", &"heli_frame", &"canvas_red",
			&"webbing_red", &"cargo_net", &"canvas_seat"]:
		c[id] = ModelSurface.new()
	var lamp := ModelSurface.new()
	var red := ModelSurface.new()
	var green := ModelSurface.new()
	var white := ModelSurface.new()
	var glow := ModelSurface.new()
	var amber := ModelSurface.new()
	_fuselage(s, c)
	_cabin(c, lamp, glow, amber)
	_cockpit(c, glow, amber)
	_exterior(s)
	# Navigation lights: red left, green right, white tail.
	for p: Vector3 in [Vector3(-1.58, 2.3, 7.7), Vector3(-0.98, 2.53, -3.35)]:
		ModelShapes.ellipsoid(Vector3(0.05, 0.04, 0.05), 4, 8, Transform3D(Basis.IDENTITY, p)).emit(red)
	for p: Vector3 in [Vector3(1.58, 2.3, 7.7), Vector3(0.98, 2.53, -3.35)]:
		ModelShapes.ellipsoid(Vector3(0.05, 0.04, 0.05), 4, 8, Transform3D(Basis.IDENTITY, p)).emit(green)
	ModelShapes.ellipsoid(Vector3(0.05, 0.05, 0.05), 4, 8, Transform3D(Basis.IDENTITY, Vector3(0.0, 2.42, 9.42))).emit(white)
	var exterior := ArrayMesh.new()
	_commit_all(exterior, s)
	red.commit(exterior, ModelMaterials.emissive(Color(1.0, 0.08, 0.05), 4.0), "lamp_red")
	green.commit(exterior, ModelMaterials.emissive(Color(0.1, 1.0, 0.3), 3.0), "lamp_green")
	white.commit(exterior, ModelMaterials.emissive(Color(1.0, 0.95, 0.85), 3.0), "lamp_white")
	var cabin := ArrayMesh.new()
	_commit_all(cabin, c)
	lamp.commit(cabin, ModelMaterials.emissive(Color(1.0, 0.08, 0.05), 4.0), "cabin_lamp")
	glow.commit(cabin, ModelMaterials.emissive(Color(0.25, 0.9, 0.45), 1.3), "instruments")
	amber.commit(cabin, ModelMaterials.emissive(Color(1.0, 0.55, 0.1), 2.0), "indicators")
	var meshes: Array[ArrayMesh] = [exterior, cabin]
	return meshes


## Main rotor (hub at the origin, blades in the XZ plane).
static func build_main_rotor() -> ArrayMesh:
	var s := ModelSurface.new()
	ModelShapes.lathe(PackedVector2Array([Vector2(0.0, -0.16), Vector2(0.16, -0.15), Vector2(0.2, -0.05),
		Vector2(0.22, 0.04), Vector2(0.16, 0.12), Vector2(0.06, 0.2), Vector2(0.0, 0.22)]), 12).emit(s)
	for k in 4:
		var yaw := Basis(Vector3.UP, TAU * float(k) / 4.0)
		var grip := yaw * Basis(Vector3.RIGHT, deg_to_rad(5.0))
		ModelShapes.rounded_box(s, Transform3D(grip, yaw * Vector3(0.0, 0.0, -0.38)), Vector3(0.09, 0.07, 0.24), 0.03,
				Color.WHITE, true)
		# Blade: an airfoil (leading edge towards +X, the direction of travel)
		# from inside the grip to a closed tip, drooping slightly and pitched.
		var blade := yaw * Basis(Vector3.RIGHT, deg_to_rad(-1.2)) * Basis(Vector3.BACK, deg_to_rad(4.0))
		var spans := PackedFloat32Array([0.45, ROTOR_RADIUS - 0.35, ROTOR_RADIUS - 0.02, ROTOR_RADIUS])
		var foil := ModelGrid.new(spans.size(), 8, true)
		for r in spans.size():
			var tip := r == spans.size() - 1
			for c in 8:
				var th := -TAU * float(c) / 8.0
				var x := 0.26 * cos(th) * (0.96 if r == 2 else 1.0)
				var y := 0.03 * sin(th) * (0.55 + 0.45 * cos(th))
				if tip:
					x *= 0.9
					y = 0.0
				foil.positions[foil.index(r, c)] = blade * Vector3(x, y, -spans[r])
			foil.row_v[r] = spans[r]
		foil.u_length = 1.06
		foil.emit(s)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"heli_dark"), "rotor")
	return mesh


## Tail rotor (hub at the origin, spinning about X).
static func build_tail_rotor() -> ArrayMesh:
	var s := ModelSurface.new()
	var axis := ModelShapes.basis_y(Vector3.LEFT, Vector3.UP)
	ModelShapes.lathe(PackedVector2Array([Vector2(0.0, -0.06), Vector2(0.1, -0.05), Vector2(0.11, 0.06),
		Vector2(0.06, 0.14), Vector2(0.0, 0.16)]), 10, Transform3D(axis, Vector3.ZERO)).emit(s)
	for k in 4:
		var roll := Basis(Vector3.RIGHT, TAU * float(k) / 4.0)
		var mid := (0.12 + TAIL_ROTOR_RADIUS) * 0.5
		ModelShapes.rounded_box(s, Transform3D(roll * Basis(Vector3.UP, deg_to_rad(8.0)), roll * Vector3(-0.05, mid, 0.0)),
				Vector3(0.018, (TAIL_ROTOR_RADIUS - 0.12) * 0.5, 0.1), 0.012)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"heli_dark"), "tail_rotor")
	return mesh


## Flat quad covering the rotor disc (UV 0..1) for the motion-blur shader.
static func build_blur_disc() -> ArrayMesh:
	var s := ModelSurface.new()
	var r := ROTOR_RADIUS + 0.1
	var a := s.add_vertex(Vector3(-r, 0.0, -r), Vector3.UP, Vector2(0.0, 0.0))
	var b := s.add_vertex(Vector3(r, 0.0, -r), Vector3.UP, Vector2(1.0, 0.0))
	var c := s.add_vertex(Vector3(r, 0.0, r), Vector3.UP, Vector2(1.0, 1.0))
	var d := s.add_vertex(Vector3(-r, 0.0, r), Vector3.UP, Vector2(0.0, 1.0))
	_quad_facing(s, a, b, c, d, Vector3.UP)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"rotor_blur"), "blur")
	return mesh


## The two red anti-collision strobes (fin top and belly).
static func build_strobes() -> ArrayMesh:
	var s := ModelSurface.new()
	for p in STROBE_POSITIONS:
		ModelShapes.ellipsoid(Vector3(0.06, 0.05, 0.06), 4, 8, Transform3D(Basis.IDENTITY, p)).emit(s)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.emissive(Color(1.0, 0.05, 0.03), 8.0), "strobe")
	return mesh


## Searchlight yoke (pan space, origin at the pan pivot): the turning collar
## under the mount, the cross bar and the two fork arms down to the tilt axis.
static func build_search_yoke() -> ArrayMesh:
	var s := ModelSurface.new()
	ModelShapes.lathe(PackedVector2Array([Vector2(0.0, -0.035), Vector2(0.055, -0.035), Vector2(0.066, -0.02),
		Vector2(0.066, 0.0), Vector2(0.0, 0.0)]), 10).emit(s)
	ModelShapes.rounded_box(s, Transform3D(Basis.IDENTITY, Vector3(0.0, -0.045, 0.0)), Vector3(0.172, 0.014, 0.042),
			0.01, Color.WHITE, true)
	for sx: float in [1.0, -1.0]:
		ModelShapes.rounded_box(s, Transform3D(Basis.IDENTITY, Vector3(0.159 * sx, -0.1, 0.0)),
				Vector3(0.013, 0.068, 0.042), 0.01, Color.WHITE, true)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"heli_dark"), "search_yoke")
	return mesh


## Searchlight lamp (tilt space, origin on the tilt axis, shining along -Z):
## housing with a front bezel and trunnions, the chrome reflector inside and
## the cover glass.
static func build_search_head() -> ArrayMesh:
	var axis := Transform3D(ModelShapes.basis_y(Vector3.FORWARD, Vector3.UP), Vector3.ZERO)
	var housing := ModelSurface.new()
	ModelShapes.lathe(PackedVector2Array([Vector2(0.0, -0.13), Vector2(0.06, -0.128), Vector2(0.1, -0.11),
		Vector2(0.121, -0.07), Vector2(0.121, 0.13), Vector2(0.137, 0.15), Vector2(0.137, 0.185),
		Vector2(0.119, 0.19), Vector2(0.111, 0.178)]), 10, axis).emit(housing)
	for sx: float in [1.0, -1.0]:
		var side := Transform3D(ModelShapes.basis_y(Vector3(sx, 0.0, 0.0), Vector3.UP), Vector3(0.112 * sx, 0.0, 0.0))
		ModelShapes.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.03, 0.0), Vector2(0.03, 0.036),
			Vector2(0.0, 0.036)]), 6, side).emit(housing)
	var chrome := ModelSurface.new()
	ModelShapes.lathe(PackedVector2Array([Vector2(0.111, 0.178), Vector2(0.1, 0.165), Vector2(0.07, 0.118),
		Vector2(0.035, 0.093), Vector2(0.0, 0.088)]), 10, axis).emit(chrome)
	var glass := ModelSurface.new()
	ModelShapes.lathe(PackedVector2Array([Vector2(0.112, 0.179), Vector2(0.0, 0.184)]), 10, axis).emit(glass)
	var mesh := ArrayMesh.new()
	housing.commit(mesh, ModelMaterials.get_material(&"heli_dark"), "search_housing")
	chrome.commit(mesh, ModelMaterials.get_material(&"reflector"), "search_reflector")
	glass.commit(mesh, ModelMaterials.get_material(&"heli_glass"), "search_glass")
	return mesh


## The glowing searchlight lens (tilt space; shown while the light is on).
static func build_search_lens() -> ArrayMesh:
	var s := ModelSurface.new()
	var xform := Transform3D(ModelShapes.basis_y(Vector3.FORWARD, Vector3.UP), Vector3.ZERO)
	ModelShapes.lathe(PackedVector2Array([Vector2(0.113, 0.184), Vector2(0.0, 0.188)]), 10, xform).emit(s)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.emissive(Color(1.0, 0.97, 0.9), 8.0), "search_lens")
	return mesh


## Unit cone for the searchlight's haze beam: apex at the origin, opening
## along -Z to radius 1 at z = -1 (a polygon circumscribing that circle),
## closed by a cap there, faces outwards. The shader derives the real cone
## from the node's scale and draws each view ray once, on the wall it enters
## by (or leaves by, from inside the beam).
static func build_beam_cone() -> ArrayMesh:
	var s := ModelSurface.new()
	var cols := 16
	var grid := ModelGrid.new(3, cols, true)
	var rr := 1.0 / cos(PI / float(cols))
	for c in cols:
		var th := TAU * float(c) / float(cols)
		grid.positions[grid.index(0, c)] = Vector3.ZERO
		grid.positions[grid.index(1, c)] = Vector3(sin(th) * rr, cos(th) * rr, -1.0)
		grid.positions[grid.index(2, c)] = Vector3(0.0, 0.0, -1.0)
	grid.row_v[0] = 0.0
	grid.row_v[1] = 0.5
	grid.row_v[2] = 1.0
	grid.emit(s)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"search_beam"), "beam")
	return mesh


## Unit quad (-0.5..0.5) that the lens-glare shader turns towards the camera.
static func build_flare_quad() -> ArrayMesh:
	var s := ModelSurface.new()
	var a := s.add_vertex(Vector3(-0.5, -0.5, 0.0), Vector3.BACK, Vector2(0.0, 1.0))
	var b := s.add_vertex(Vector3(0.5, -0.5, 0.0), Vector3.BACK, Vector2(1.0, 1.0))
	var c := s.add_vertex(Vector3(0.5, 0.5, 0.0), Vector3.BACK, Vector2(1.0, 0.0))
	var d := s.add_vertex(Vector3(-0.5, 0.5, 0.0), Vector3.BACK, Vector2(0.0, 0.0))
	_quad_facing(s, a, b, c, d, Vector3.BACK)
	var mesh := ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"search_flare"), "flare")
	return mesh


# --- Sections -----------------------------------------------------------------------------

## Station table split into columns (z, yc, a, ht, hb, rtf, rbf), cached.
static func _table(key: StringName, flat: Array[float]) -> Array[PackedFloat32Array]:
	if _tables.has(key):
		return _tables[key]
	var out: Array[PackedFloat32Array] = []
	for k in 7:
		var column := PackedFloat32Array()
		for i in range(0, flat.size(), 7):
			column.append(flat[i + k])
		out.append(column)
	_tables[key] = out
	return out


## Section at [param z]: yc, half width, top, bottom, top corner radius,
## bottom corner radius; [param inset] shrinks it (width, top, bottom).
static func _section(table: Array[PackedFloat32Array], z: float, inset: Vector3 = Vector3.ZERO) -> PackedFloat32Array:
	var zs := table[0]
	var yc := ModelPath.profile(zs, table[1], z)
	var a := maxf(ModelPath.profile(zs, table[2], z) - inset.x, 0.001)
	var ht := maxf(ModelPath.profile(zs, table[3], z) - inset.y, 0.001)
	var hb := maxf(ModelPath.profile(zs, table[4], z) - inset.z, 0.001)
	var rt := clampf(ModelPath.profile(zs, table[5], z), 0.0, 1.0) * minf(a, ht)
	var rb := clampf(ModelPath.profile(zs, table[6], z), 0.0, 1.0) * minf(a, hb)
	return PackedFloat32Array([yc, a, ht, hb, rt, rb])


static func _half_lengths(sec: PackedFloat32Array) -> PackedFloat32Array:
	var a := sec[1]
	var yt := sec[0] + sec[2]
	var yb := sec[0] - sec[3]
	var rt := sec[4]
	var rb := sec[5]
	return PackedFloat32Array([maxf(a - rt, 0.0), PI * 0.5 * rt, maxf((yt - rt) - (yb + rb), 0.0),
		PI * 0.5 * rb, maxf(a - rb, 0.0)])


## Point on the right half of the section: t = 0 top centre … 1 bottom centre
## (arc-length parametrised rounded rectangle).
static func _half_point(sec: PackedFloat32Array, t: float) -> Vector2:
	var a := sec[1]
	var yt := sec[0] + sec[2]
	var yb := sec[0] - sec[3]
	var rt := sec[4]
	var rb := sec[5]
	var l := _half_lengths(sec)
	var s := clampf(t, 0.0, 1.0) * (l[0] + l[1] + l[2] + l[3] + l[4])
	if s <= l[0]:
		return Vector2(s, yt)
	s -= l[0]
	if s <= l[1]:
		var ang := s / maxf(rt, 1e-6)
		return Vector2(a - rt + sin(ang) * rt, yt - rt + cos(ang) * rt)
	s -= l[1]
	if s <= l[2]:
		return Vector2(a, yt - rt - s)
	s -= l[2]
	if s <= l[3]:
		var ang := s / maxf(rb, 1e-6)
		return Vector2(a - rb + cos(ang) * rb, yb + rb - sin(ang) * rb)
	s -= l[3]
	return Vector2(maxf(a - rb - s, 0.0), yb)


## Ring point for u in [0, 1): 0 top centre, 0.25 left side, 0.5 bottom
## centre, 0.75 right side (the winding ModelGrid expects for rows along +Z).
static func _ring(sec: PackedFloat32Array, u: float) -> Vector2:
	if u <= 0.5:
		var p := _half_point(sec, u * 2.0)
		return Vector2(-p.x, p.y)
	return _half_point(sec, (1.0 - u) * 2.0)


## u of the point at height [param y] on the given side of the section.
static func _u_at(sec: PackedFloat32Array, y: float, right: bool) -> float:
	var yt := sec[0] + sec[2]
	var yb := sec[0] - sec[3]
	var rt := sec[4]
	var rb := sec[5]
	var l := _half_lengths(sec)
	var s: float
	if y >= yt - rt:
		s = l[0] + acos(clampf((y - (yt - rt)) / maxf(rt, 1e-6), -1.0, 1.0)) * rt
	elif y >= yb + rb:
		s = l[0] + l[1] + (yt - rt - y)
	else:
		s = l[0] + l[1] + l[2] + asin(clampf((yb + rb - y) / maxf(rb, 1e-6), 0.0, 1.0)) * rb
	var t := s / (l[0] + l[1] + l[2] + l[3] + l[4])
	return 1.0 - t * 0.5 if right else t * 0.5


## Column u values: [param base] uniform columns plus exact [param extra] ones.
static func _columns(base: int, extra: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in base:
		var u := float(k) / float(base)
		var keep := true
		for e in extra:
			if absf(u - e) < 0.45 / float(base):
				keep = false
		if keep:
			out.append(u)
	out.append_array(extra)
	out.sort()
	return out


## Lofts sections of [param table] at rows [param zs] and columns [param us].
static func _loft(table: Array[PackedFloat32Array], zs: PackedFloat32Array, us: PackedFloat32Array,
		inset: Vector3 = Vector3.ZERO) -> ModelGrid:
	var grid := ModelGrid.new(zs.size(), us.size(), true)
	var perim := 0.0
	for r in zs.size():
		var sec := _section(table, zs[r], inset)
		var l := _half_lengths(sec)
		perim = maxf(perim, 2.0 * (l[0] + l[1] + l[2] + l[3] + l[4]))
		for c in us.size():
			var p := _ring(sec, us[c])
			grid.positions[grid.index(r, c)] = Vector3(p.x, p.y, zs[r])
		grid.row_v[r] = zs[r]
	grid.col_u.resize(us.size() + 1)
	for c in us.size():
		grid.col_u[c] = us[c] * perim
	grid.col_u[us.size()] = perim
	return grid


# --- Fuselage ---------------------------------------------------------------------------

static func _cabin_section(inset: Vector3 = Vector3.ZERO) -> PackedFloat32Array:
	return _section(_table(&"hull", _HULL), -1.9, inset)


## Region of a fuselage quad: 0 skin, 1 glass, 2 open (door).
static func _region(zm: float, um: float, door: Vector2, window: Vector2) -> int:
	if zm > DOOR_Z0 and zm < DOOR_Z1 and um > door.x and um < door.y:
		return 2
	for w in _WINDOWS:
		if zm > w.x and zm < w.y and um > window.x and um < window.y:
			return 1
	if zm > -5.75 and zm < -4.15 and ((um > 0.022 and um < 0.15) or (um > 0.85 and um < 0.978)):
		return 1
	if zm > -4.15 and zm < -3.55 and ((um > 0.11 and um < 0.24) or (um > 0.76 and um < 0.89)):
		return 1
	if zm > -5.92 and zm < -5.05 and ((um > 0.31 and um < 0.4) or (um > 0.6 and um < 0.69)):
		return 1
	return 0


static func _shell(table: Array[PackedFloat32Array], zs: PackedFloat32Array, inset: Vector3) -> ModelGrid:
	var sec := _cabin_section(inset)
	var door := Vector2(_u_at(sec, DOOR_Y0, true), _u_at(sec, DOOR_Y1, true))
	var window := Vector2(_u_at(sec, _WINDOW_Y.y, false), _u_at(sec, _WINDOW_Y.x, false))
	var us := _columns(36, PackedFloat32Array([door.x, door.y, window.x, window.y]))
	var grid := _loft(table, zs, us, inset)
	for r in zs.size() - 1:
		var zm := (zs[r] + zs[r + 1]) * 0.5
		for c in us.size():
			var u1 := us[c + 1] if c + 1 < us.size() else 1.0
			grid.set_region(r, c, _region(zm, (us[c] + u1) * 0.5, door, window))
	return grid


static func _commit_all(mesh: ArrayMesh, surfaces: Dictionary) -> void:
	for id: StringName in surfaces:
		var surf: ModelSurface = surfaces[id]
		if surf.vertex_count() > 0:
			surf.commit(mesh, ModelMaterials.get_material(id), String(id))


## Outer skin, cowling, intakes and exhausts into [param s]; the padded cabin
## lining and the cockpit tub into [param cabin].
static func _fuselage(s: Dictionary, cabin: Dictionary) -> void:
	var table := _table(&"hull", _HULL)
	var zs := PackedFloat32Array(_HULL_ROWS)
	var hull := _shell(table, zs, Vector3.ZERO)
	for r in hull.rows:
		var z := zs[r]
		var sec := _section(table, z)
		for c in hull.cols:
			var i := hull.index(r, c)
			var p := hull.positions[i]
			var up := (p.y - sec[0]) / maxf(sec[2], 0.01)
			var soot := ModelPath.sstep(1.0, 1.6, z) * (1.0 - ModelPath.sstep(2.5, 5.5, z)) * ModelPath.sstep(0.4, 0.9, up)
			var belly := ModelPath.sstep(-0.3, -0.9, (p.y - sec[0]) / maxf(sec[3], 0.01))
			hull.colors[i] = Color(1.0 - 0.3 * belly, soot * 0.8, 0.0)
	hull.emit(s[&"heli_hull"])
	hull.emit(s[&"heli_glass"], false, 1)
	# Padded cabin lining and the dark cockpit tub (inner shells, facing in).
	var cabin_rows := PackedFloat32Array([CABIN_Z0, -3.2, DOOR_Z0, -2.6, -2.35, -2.1, -1.85, -1.6, -1.35,
		-1.1, DOOR_Z1, -0.6, -0.25, 0.1, 0.35, CABIN_Z1])
	var lining := _shell(table, cabin_rows, Vector3(0.1, 0.15, 0.05))
	lining.colors.fill(Color(0.9, 0.0, 0.0))
	lining.bake_concavity(0.5, 3.0)
	lining.emit(cabin[&"heli_interior"], true)
	var cockpit_rows := PackedFloat32Array([-6.0, -5.92, -5.75, -5.55, -5.3, -5.05, -4.75, -4.45, -4.15,
		-3.85, -3.55, CABIN_Z0])
	var tub := _shell(table, cockpit_rows, Vector3(0.07, 0.08, 0.06))
	tub.colors.fill(Color(0.6, 0.0, 0.0))
	tub.emit(cabin[&"heli_dark"], true)
	# Engine cowling on the roof, with intakes and exhausts.
	var cowl := _loft(_table(&"cowl", _COWL), PackedFloat32Array(_COWL_ROWS), _columns(24, PackedFloat32Array()))
	cowl.emit(s[&"heli_hull"])
	var dark: ModelSurface = s[&"heli_dark"]
	for sx: float in [1.0, -1.0]:
		ModelShapes.rounded_box(dark, Transform3D(Basis(Vector3.UP, 0.25 * sx), Vector3(0.5 * sx, 2.98, -2.6)),
				Vector3(0.17, 0.11, 0.08), 0.03, Color(0.5, 0.0, 0.0), true)
		var a := Vector3(0.52 * sx, 2.92, 1.1)
		var b := Vector3(0.9 * sx, 3.0, 1.72)
		var pipe := ModelShapes.rod(a, b, 0.13, 12, false)
		pipe.emit(dark)
		var inner := ModelShapes.rod(a, b, 0.115, 12, false)
		inner.colors.fill(Color(0.15, 0.0, 0.0))
		inner.emit(dark, true)


# --- Cabin interior -----------------------------------------------------------------------

static func _cabin(s: Dictionary, lamp: ModelSurface, glow: ModelSurface, amber: ModelSurface) -> void:
	var table := _table(&"hull", _HULL)
	var frame: ModelSurface = s[&"heli_frame"]
	var lining: ModelSurface = s[&"heli_interior"]
	var inset := Vector3(0.1, 0.15, 0.05)
	var sec := _cabin_section(inset)
	# Floor plate.
	ModelShapes.rounded_box(s[&"heli_floor"], Transform3D(Basis.IDENTITY, Vector3(0.0, FLOOR_Y - 0.03, (CABIN_Z0 + CABIN_Z1) * 0.5)),
			Vector3(1.14, 0.03, (CABIN_Z1 - CABIN_Z0) * 0.5), 0.01)
	# Bulkheads: the front one with a passage to the cockpit.
	var hole := PackedFloat32Array([1.4, 0.36, 0.68, 0.7, 0.12, 0.0])
	_bulkhead(lining, sec, hole, CABIN_Z0)
	_bulkhead(lining, sec, PackedFloat32Array([1.5, 0.002, 0.002, 0.002, 0.0, 0.0]), CABIN_Z1)
	# Frames (the ones crossing the door stop at its top) and stringers.
	var u_floor_l := _u_at(sec, FLOOR_Y, false)
	var u_floor_r := _u_at(sec, FLOOR_Y, true)
	var u_door_top := _u_at(sec, DOOR_Y1 + 0.04, true)
	for z: float in [-3.2, -2.55, -1.9, -1.25, -0.6, 0.05]:
		var u1 := u_door_top if z > DOOR_Z0 and z < DOOR_Z1 else u_floor_r
		_rib(frame, sec, z, u_floor_l, u1 - 1.0)
	for y: float in [1.98, 2.22]:
		ModelShapes.rounded_box(frame, Transform3D(Basis.IDENTITY, Vector3(-1.09, y, (CABIN_Z0 + CABIN_Z1) * 0.5)),
				Vector3(0.025, 0.02, (CABIN_Z1 - CABIN_Z0) * 0.5), 0.008, Color.WHITE, true)
	for x: float in [-0.45, 0.45]:
		ModelShapes.rounded_box(frame, Transform3D(Basis.IDENTITY, Vector3(x, 2.43, (CABIN_Z0 + CABIN_Z1) * 0.5)),
				Vector3(0.03, 0.02, (CABIN_Z1 - CABIN_Z0) * 0.5), 0.008, Color.WHITE, true)
	# Door jambs bridging hull and lining.
	var mid_z := (DOOR_Z0 + DOOR_Z1) * 0.5
	var half_z := (DOOR_Z1 - DOOR_Z0) * 0.5
	ModelShapes.rounded_box(frame, Transform3D(Basis.IDENTITY, Vector3(1.1, DOOR_Y1 + 0.035, mid_z)),
			Vector3(0.1, 0.04, half_z + 0.06), 0.015)
	ModelShapes.rounded_box(frame, Transform3D(Basis.IDENTITY, Vector3(1.16, DOOR_Y0 - 0.03, mid_z)),
			Vector3(0.08, 0.04, half_z + 0.06), 0.015)
	for z: float in [DOOR_Z0 - 0.035, DOOR_Z1 + 0.035]:
		ModelShapes.rounded_box(frame, Transform3D(Basis.IDENTITY, Vector3(1.165, (DOOR_Y0 + DOOR_Y1) * 0.5, z)),
				Vector3(0.075, (DOOR_Y1 - DOOR_Y0) * 0.5 + 0.06, 0.04), 0.015)
	# Troop bench along the left wall: red canvas seat, tube frame, webbing back.
	var z0 := -3.17
	var z1 := 0.0
	ModelShapes.rounded_box(s[&"canvas_red"], Transform3D(Basis.IDENTITY, Vector3(-0.9, 1.17, (z0 + z1) * 0.5)),
			Vector3(0.2, 0.022, (z1 - z0) * 0.5), 0.012)
	_rod(frame, Vector3(-0.7, 1.15, z0), Vector3(-0.7, 1.15, z1), 0.018)
	_rod(frame, Vector3(-1.07, 1.96, z0), Vector3(-1.07, 1.96, z1), 0.016)
	for z: float in [-3.0, -2.05, -1.1, -0.15]:
		_rod(frame, Vector3(-0.73, FLOOR_Y, z), Vector3(-0.7, 1.15, z), 0.016)
		_rod(frame, Vector3(-1.05, 1.13, z), Vector3(-0.7, 1.15, z), 0.014)
	_net_quad(s[&"webbing_red"], Vector3(-1.075, 1.2, z0), Vector3(-1.075, 1.95, z1), Vector3.RIGHT)
	# Passenger seat at the door, facing out (+X).
	var pz := -1.9
	ModelShapes.rounded_box(s[&"canvas_red"], Transform3D(Basis.IDENTITY, Vector3(0.43, 1.17, pz)),
			Vector3(0.21, 0.022, 0.24), 0.012)
	for dz: float in [-0.23, 0.23]:
		_rod(frame, Vector3(0.62, FLOOR_Y, pz + dz), Vector3(0.62, 1.15, pz + dz), 0.016)
		_rod(frame, Vector3(0.22, FLOOR_Y, pz + dz), Vector3(0.22, 1.63, pz + dz), 0.016)
		_rod(frame, Vector3(0.22, 1.15, pz + dz), Vector3(0.64, 1.15, pz + dz), 0.014)
	_rod(frame, Vector3(0.22, 1.63, pz - 0.24), Vector3(0.22, 1.63, pz + 0.24), 0.016)
	_net_quad(s[&"webbing_red"], Vector3(0.215, 1.2, pz - 0.23), Vector3(0.215, 1.62, pz + 0.23), Vector3.RIGHT)
	# Cargo strapped against the rear bulkhead under a net.
	var dark: ModelSurface = s[&"heli_dark"]
	ModelShapes.rounded_box(dark, Transform3D(Basis(Vector3.UP, 0.04), Vector3(-0.55, 0.99, 0.33)),
			Vector3(0.4, 0.24, 0.24), 0.03, Color(0.8, 0.0, 0.0))
	ModelShapes.rounded_box(dark, Transform3D(Basis(Vector3.UP, -0.05), Vector3(0.38, 0.95, 0.32)),
			Vector3(0.32, 0.2, 0.24), 0.03, Color(0.8, 0.0, 0.0))
	ModelShapes.rounded_box(dark, Transform3D(Basis(Vector3.UP, 0.1), Vector3(0.3, 1.32, 0.36)),
			Vector3(0.24, 0.17, 0.2), 0.03, Color(0.8, 0.0, 0.0))
	var bags: ModelSurface = s[&"canvas_seat"]
	ModelShapes.ellipsoid(Vector3(0.34, 0.16, 0.19), 6, 12, Transform3D(Basis(Vector3.UP, 0.2), Vector3(-0.5, 1.38, 0.36))).emit(bags)
	ModelShapes.ellipsoid(Vector3(0.2, 0.19, 0.24), 6, 12, Transform3D(Basis.IDENTITY, Vector3(0.82, 0.96, 0.3))).emit(bags)
	_net_quad(s[&"cargo_net"], Vector3(-1.02, 0.8, 0.07), Vector3(1.0, 2.25, 0.07), Vector3.FORWARD)
	# Hanging grab straps.
	for z: float in [-2.9, -2.3, -1.4, -0.8]:
		ModelShapes.rounded_box(bags, Transform3D(Basis(Vector3.BACK, 0.05), Vector3(-0.35, 2.28, z)),
				Vector3(0.012, 0.15, 0.022), 0.006, Color.WHITE, true)
	# Red tactical lamp and the crew panel on the front bulkhead.
	ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, CABIN_LIGHT_POS + Vector3(0.0, 0.1, 0.0)),
			Vector3(0.09, 0.035, 0.14), 0.015)
	ModelShapes.rounded_box(lamp, Transform3D(Basis.IDENTITY, CABIN_LIGHT_POS + Vector3(0.0, 0.06, 0.0)),
			Vector3(0.06, 0.015, 0.1), 0.01)
	ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, Vector3(-0.72, 1.72, CABIN_Z0 + 0.045)),
			Vector3(0.16, 0.12, 0.035), 0.01)
	for k in 6:
		var p := Vector3(-0.82 + 0.04 * float(k), 1.78, CABIN_Z0 + 0.082)
		ModelShapes.rounded_box(amber if k % 2 == 0 else glow, Transform3D(Basis.IDENTITY, p),
				Vector3(0.011, 0.008, 0.004), 0.003, Color.WHITE, true)
	ModelShapes.rounded_box(glow, Transform3D(Basis.IDENTITY, Vector3(-0.66, 1.68, CABIN_Z0 + 0.082)),
			Vector3(0.06, 0.04, 0.004), 0.003, Color.WHITE, true)


## A frame following the lining from [param u0] to [param u1] at [param z].
static func _rib(s: ModelSurface, sec: PackedFloat32Array, z: float, u0: float, u1: float) -> void:
	var rows := 18
	var grid := ModelGrid.new(rows, 4, true)
	var depth := 0.055
	var width := 0.03
	var pts := PackedVector3Array()
	for r in rows:
		var u := lerpf(u0, u1, float(r) / float(rows - 1))
		var p := _ring(sec, fposmod(u, 1.0))
		pts.append(Vector3(p.x, p.y, z))
	for r in rows:
		var prev := pts[maxi(r - 1, 0)]
		var next := pts[mini(r + 1, rows - 1)]
		var t := (next - prev).normalized()
		var n_in := Vector3(-t.y, t.x, 0.0)
		if n_in.dot(Vector3(0.0, sec[0], z) - pts[r]) < 0.0:
			n_in = -n_in
		var side := t.cross(n_in).normalized()
		var centre := pts[r] + n_in * (depth * 0.5)
		for c in 4:
			var th := PI * 0.25 + PI * 0.5 * float(c)
			grid.positions[grid.index(r, c)] = centre + n_in * (depth * 0.7 * cos(th)) + side * (width * 0.7 * sin(th))
		grid.row_v[r] = float(r) * 0.2
	grid.u_length = 0.2
	grid.emit(s)


## Flat bulkhead filling [param sec] at [param z] around the opening
## [param hole] (same section format), visible from both sides.
static func _bulkhead(s: ModelSurface, sec: PackedFloat32Array, hole: PackedFloat32Array, z: float) -> void:
	var n := 40
	var outer := PackedVector3Array()
	var inner := PackedVector3Array()
	for k in n:
		var u := float(k) / float(n)
		var o := _ring(sec, u)
		var h := _ring(hole, u)
		outer.append(Vector3(o.x, o.y, z))
		inner.append(Vector3(h.x, h.y, z))
	for facing: Vector3 in [Vector3.BACK, Vector3.FORWARD]:
		var off := facing * 0.012
		for k in n:
			var k1 := (k + 1) % n
			var a := s.add_vertex(outer[k] + off, facing, Vector2(outer[k].x, outer[k].y), Color(0.85, 0.0, 0.0))
			var b := s.add_vertex(outer[k1] + off, facing, Vector2(outer[k1].x, outer[k1].y), Color(0.85, 0.0, 0.0))
			var c := s.add_vertex(inner[k1] + off, facing, Vector2(inner[k1].x, inner[k1].y), Color(0.95, 0.0, 0.0))
			var d := s.add_vertex(inner[k] + off, facing, Vector2(inner[k].x, inner[k].y), Color(0.95, 0.0, 0.0))
			_quad_facing(s, a, b, c, d, facing)


## Emits quad a-b-c-d (in order around) with its front towards [param normal].
static func _quad_facing(s: ModelSurface, a: int, b: int, c: int, d: int, normal: Vector3) -> void:
	var pa := s.positions[a]
	var n := (s.positions[c] - pa).cross(s.positions[b] - pa)
	if n.dot(normal) >= 0.0:
		s.add_triangle(a, b, c)
		s.add_triangle(a, c, d)
	else:
		s.add_triangle(a, c, b)
		s.add_triangle(a, d, c)


## Axis-aligned rectangle spanning [param p0]..[param p1] (one axis constant)
## for the net shaders (double sided).
static func _net_quad(s: ModelSurface, p0: Vector3, p1: Vector3, normal: Vector3) -> void:
	var a: Vector3
	var b: Vector3
	var c: Vector3
	var d: Vector3
	if absf(normal.x) > 0.5:
		a = Vector3(p0.x, p0.y, p0.z)
		b = Vector3(p0.x, p0.y, p1.z)
		c = Vector3(p0.x, p1.y, p1.z)
		d = Vector3(p0.x, p1.y, p0.z)
	else:
		a = Vector3(p0.x, p0.y, p0.z)
		b = Vector3(p1.x, p0.y, p0.z)
		c = Vector3(p1.x, p1.y, p0.z)
		d = Vector3(p0.x, p1.y, p0.z)
	var uv := func(p: Vector3) -> Vector2:
		return Vector2(p.z if absf(normal.x) > 0.5 else p.x, p.y)
	var ia := s.add_vertex(a, normal, uv.call(a))
	var ib := s.add_vertex(b, normal, uv.call(b))
	var ic := s.add_vertex(c, normal, uv.call(c))
	var id := s.add_vertex(d, normal, uv.call(d))
	_quad_facing(s, ia, ib, ic, id, normal)


static func _rod(s: ModelSurface, a: Vector3, b: Vector3, radius: float) -> void:
	ModelShapes.rod(a, b, radius, 8, true).emit(s)


# --- Cockpit ------------------------------------------------------------------------------

static func _cockpit(s: Dictionary, glow: ModelSurface, amber: ModelSurface) -> void:
	var dark: ModelSurface = s[&"heli_dark"]
	ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, Vector3(0.0, FLOOR_Y - 0.02, -4.7)),
			Vector3(0.95, 0.02, 1.25), 0.01, Color(0.6, 0.0, 0.0), true)
	for sx: float in [1.0, -1.0]:
		ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, Vector3(0.5 * sx, 1.08, -3.92)),
				Vector3(0.24, 0.05, 0.24), 0.03, Color.WHITE, true)
		ModelShapes.rounded_box(dark, Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(0.5 * sx, 1.45, -3.66)),
				Vector3(0.24, 0.32, 0.05), 0.03, Color.WHITE, true)
		ModelShapes.rounded_box(s[&"canvas_seat"], Transform3D(Basis.IDENTITY, Vector3(0.5 * sx, 1.15, -3.94)),
				Vector3(0.21, 0.03, 0.21), 0.02, Color.WHITE, true)
		_rod(dark, Vector3(0.5 * sx, FLOOR_Y, -4.35), Vector3(0.5 * sx, 1.25, -4.25), 0.02)
	# Instrument panel with glowing displays, glare shield and centre console.
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-18.0))
	ModelShapes.rounded_box(dark, Transform3D(tilt, Vector3(0.0, 1.62, -4.85)), Vector3(0.85, 0.22, 0.05), 0.02)
	ModelShapes.rounded_box(dark, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-70.0)), Vector3(0.0, 1.86, -4.92)),
			Vector3(0.8, 0.12, 0.02), 0.01, Color.WHITE, true)
	ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, -4.45)), Vector3(0.14, 0.26, 0.38), 0.03)
	for k in 4:
		var x := -0.6 + 0.4 * float(k)
		ModelShapes.rounded_box(glow, Transform3D(tilt, Vector3(x, 1.63, -4.795)), Vector3(0.13, 0.1, 0.005),
				0.004, Color.WHITE, true)
	for k in 8:
		ModelShapes.rounded_box(amber, Transform3D(tilt, Vector3(-0.7 + 0.2 * float(k), 1.48, -4.8)),
				Vector3(0.012, 0.008, 0.005), 0.003, Color.WHITE, true)
	ModelShapes.rounded_box(glow, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60.0)), Vector3(0.0, 1.24, -4.42)),
			Vector3(0.09, 0.07, 0.005), 0.003, Color.WHITE, true)


# --- Exterior -----------------------------------------------------------------------------

static func _exterior(s: Dictionary) -> void:
	var hull: ModelSurface = s[&"heli_hull"]
	var dark: ModelSurface = s[&"heli_dark"]
	var glass: ModelSurface = s[&"heli_glass"]
	# Rotor mast, swashplate and the tail rotor gearbox.
	_rod(dark, Vector3(0.0, 3.05, MAIN_ROTOR_POS.z), MAIN_ROTOR_POS + Vector3(0.0, 0.05, 0.0), 0.11)
	ModelShapes.lathe(ModelShapes.cylinder_profile(0.3, 0.07, 0.02), 16,
			Transform3D(Basis.IDENTITY, Vector3(0.0, 3.3, MAIN_ROTOR_POS.z))).emit(dark)
	ModelShapes.rounded_box(hull, Transform3D(Basis.IDENTITY, TAIL_ROTOR_POS + Vector3(0.18, 0.0, 0.0)),
			Vector3(0.12, 0.14, 0.18), 0.05)
	# Vertical fin (swept, tapered airfoil) and horizontal stabiliser.
	var fin_y := PackedFloat32Array([2.2, 2.5, 2.9, 3.3, 3.7, 4.0, 4.14, 4.2])
	var fin := ModelGrid.new(fin_y.size(), 14, true)
	for r in fin_y.size():
		var y := fin_y[r]
		var t := clampf((y - 2.2) / 1.95, 0.0, 1.0)
		var chord := lerpf(1.35, 0.6, t)
		var le := lerpf(8.3, 9.05, t)
		var cap := 1.0 - ModelPath.sstep(4.0, 4.2, y)
		var thick := 0.075 * lerpf(1.0, 0.7, t) * maxf(cap, 0.05)
		chord *= lerpf(0.6, 1.0, maxf(cap, 0.0))
		for c in 14:
			var th := TAU * float(c) / 14.0
			var cs := cos(th)
			var taper := 1.0 if cs > 0.0 else 0.35 + 0.65 * (1.0 + cs)
			var x := -sin(th) * thick * taper
			var z := le + chord * 0.5 - cs * chord * 0.5
			fin.positions[fin.index(r, c)] = Vector3(x, y, z)
		fin.row_v[r] = y
	fin.u_length = 2.6
	fin.emit(hull)
	ModelShapes.rounded_box(hull, Transform3D(Basis.IDENTITY, Vector3(0.0, 2.3, 7.7)), Vector3(1.55, 0.04, 0.32), 0.03)
	_rod(dark, Vector3(0.0, 2.15, 8.95), Vector3(0.0, 1.62, 9.25), 0.03)
	# Skids with cross tubes and a boarding step under the door.
	for sx: float in [1.0, -1.0]:
		var skid := ModelPath.new(PackedVector3Array([Vector3(1.28 * sx, 0.3, -3.62), Vector3(1.28 * sx, 0.1, -3.3),
			Vector3(1.28 * sx, 0.055, -2.85), Vector3(1.28 * sx, 0.055, 1.6), Vector3(1.28 * sx, 0.09, 2.0)]), 6)
		var skid_len := skid.total_length()
		ModelShapes.sweep(skid, ModelShapes.cap_rows(skid_len, 0.35, 0.05), 10, Vector3.UP,
				func(sv: float, _th: float) -> Vector2:
					var rr := 0.055 * ModelShapes.cap_factor(sv, skid_len, 0.05)
					return Vector2(rr, rr)).emit(dark)
		for z: float in [-2.4, 0.9]:
			var cross := ModelPath.new(PackedVector3Array([Vector3(1.28 * sx, 0.04, z), Vector3(1.25 * sx, 0.42, z),
				Vector3(1.02 * sx, 0.62, z), Vector3(0.7 * sx, 0.68, z)]), 6)
			var cl := cross.total_length()
			ModelShapes.sweep(cross, ModelShapes.cap_rows(cl, 0.12, 0.03), 10, Vector3.BACK,
					func(sv: float, _th: float) -> Vector2:
						var rr := 0.062 * ModelShapes.cap_factor(sv, cl, 0.03)
						return Vector2(rr, rr)).emit(dark)
	ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, Vector3(1.33, 0.34, -1.9)), Vector3(0.09, 0.015, 0.28), 0.008)
	for z: float in [-2.12, -1.68]:
		_rod(dark, Vector3(1.3, 0.06, z), Vector3(1.33, 0.33, z), 0.015)
	# Sliding door, slid back along its rails (curved like the cabin wall).
	var sec := _cabin_section()
	var u0 := _u_at(sec, DOOR_Y0 - 0.05, true)
	var u1 := _u_at(sec, DOOR_Y1 + 0.06, true)
	var door := ModelGrid.new(6, 9, false)
	var dz0 := DOOR_Z1 + 0.08
	var dz1 := dz0 + (DOOR_Z1 - DOOR_Z0) + 0.1
	for r in 6:
		var z := lerpf(dz0, dz1, float(r) / 5.0)
		for c in 9:
			var u := lerpf(u0, u1, float(c) / 8.0)
			var p := _ring(sec, u)
			var outward := Vector2(p.x, p.y - sec[0]).normalized()
			p += outward * 0.05
			door.positions[door.index(r, c)] = Vector3(p.x, p.y, z)
			if r > 0 and r < 5 and c < 8:
				var region := 1 if (r == 1 or r == 2) and c >= 5 and c <= 6 else 0
				door.set_region(r, c, region)
		door.row_v[r] = z
	door.u_length = 1.6
	door.emit(hull)
	door.emit(glass, false, 1)
	ModelShapes.rounded_box(dark, Transform3D(Basis.IDENTITY, Vector3(1.3, 1.6, dz0 + 0.12)), Vector3(0.025, 0.1, 0.02), 0.008)
	_rod(dark, Vector3(1.22, DOOR_Y1 + 0.09, DOOR_Z0 - 0.1), Vector3(1.2, DOOR_Y1 + 0.09, dz1 + 0.05), 0.022)
	_rod(dark, Vector3(1.27, DOOR_Y0 - 0.06, DOOR_Z0 - 0.1), Vector3(1.27, DOOR_Y0 - 0.06, dz1 + 0.05), 0.02)
	# Searchlight mount under the nose (the lamp on its gimbal is a separate,
	# moving part: build_search_yoke / build_search_head), antennas and pitots.
	ModelShapes.lathe(PackedVector2Array([Vector2(0.0, -0.06), Vector2(0.034, -0.06), Vector2(0.04, -0.03),
		Vector2(0.12, 0.0), Vector2(0.145, 0.05), Vector2(0.0, 0.09)]), 12,
		Transform3D(Basis.IDENTITY, SEARCHLIGHT_POS)).emit(dark)
	_rod(dark, Vector3(0.0, 2.5, 4.2), Vector3(0.0, 3.05, 4.5), 0.012)
	_rod(dark, Vector3(0.0, 0.62, -3.0), Vector3(0.0, 0.3, -2.8), 0.01)
	for sx: float in [1.0, -1.0]:
		_rod(dark, Vector3(0.28 * sx, 1.42, -5.95), Vector3(0.28 * sx, 1.42, -6.55), 0.012)
