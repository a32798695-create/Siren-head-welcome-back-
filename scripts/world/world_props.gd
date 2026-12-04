class_name WorldProps
extends Node3D
## Roadside dressing for ForestWorld: a line of old utility poles with
## crossarms, glass insulators and sagging wires (some poles leaning, one
## snapped with its wires dragged to the ground), a rusted wreck nosed into the
## ditch, bent road signs, drums, and barricades plus fallen trunks where the
## road leaves the play area.
##
## Static geometry is merged per CHUNK cell into one mesh each
## (structure.gdshader); colliders are on physics layer 1. build() must run
## before the forest is scattered: it marks PROP in the placement mask so trees
## keep clear of poles, the wire corridor, the wreck and the signs.

const CHUNK := 128.0
const POLE_SPACING := 40.0
const POLE_LATERAL := 7.0
const WIRE_RADIUS := 0.032
const CAR_LATERAL := 5.0
const SIGN_LATERAL := 6.9

const MAT_WOOD := 0.05
const MAT_PAINT := 0.2
const MAT_METAL := 0.35
const MAT_FABRIC := 0.65
const MAT_GLOSSY := 0.95

const POLE_WOOD := Color(0.5, 0.44, 0.38)
const STRIPE_WHITE := Color(0.62, 0.6, 0.55)
const STRIPE_RED := Color(0.5, 0.1, 0.05)
const BLOCKED := WorldPlacementMask.HOUSE | WorldPlacementMask.YARD | WorldPlacementMask.CLEARING

## Base positions of every pole (standing, leaning or snapped).
var pole_positions := PackedVector3Array()
## Ground position of the wrecked car (Vector3.ZERO if none fitted).
var wreck_position := Vector3.ZERO

var _rng := RandomNumberGenerator.new()
var _road: WorldRoad
var _hf: WorldHeightfield
var _mask: WorldPlacementMask
var _builders: Dictionary[Vector2i, WorldMeshBuilder] = {}
var _chunks: Array[MeshInstance3D] = []
var _logs: Array[MeshInstance3D] = []
var _body: StaticBody3D


## Places and builds every prop. `bounds` is the play area (x/z).
func build(road: WorldRoad, hf: WorldHeightfield, mask: WorldPlacementMask, seed: int, bounds: Rect2) -> void:
	_road = road
	_hf = hf
	_mask = mask
	_rng.seed = seed
	_body = StaticBody3D.new()
	_body.name = "PropsBody"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	var span := _road_span(bounds.grow(-8.0))
	if span.y - span.x > 1.0:
		_build_poles(span)
		_build_wreck(span)
		_build_signs(span)
		_build_drums(span)
	_build_road_blocks(bounds)
	_commit()


## Draw-distance culling for the merged chunks (graphics preset).
func apply_graphics(config: Dictionary) -> void:
	var reach := float(config.get("tree_draw_distance", 100.0))
	for mi in _chunks:
		mi.visibility_range_end = reach + CHUNK * 0.75
	for log_mi in _logs:
		log_mi.visibility_range_end = reach + 12.0


# --- Road helpers ----------------------------------------------------------------

func _road_span(rect: Rect2) -> Vector2:
	var first := -1
	var last := -1
	for i in _road.points.size():
		var p := _road.points[i]
		if rect.has_point(Vector2(p.x, p.z)):
			if first < 0:
				first = i
			last = i
	if first < 0:
		return Vector2.ZERO
	return Vector2(_road.distances[first], _road.distances[last])


## Horizontal unit vector pointing to the road's positive lateral side.
func _across(s: float) -> Vector3:
	var d := _road.direction_at(s)
	return Vector3(-d.z, 0.0, d.x).normalized()


## Ground point at road distance `s` and signed lateral offset.
func _roadside(s: float, lateral: float) -> Vector3:
	var q := _road.point_at(s) + _across(s) * lateral
	q.y = _hf.get_height(q.x, q.z)
	return q


func _is_free(x: float, z: float, radius: float, flags: int) -> bool:
	if _mask.has(x, z, flags):
		return false
	for i in 8:
		var a := TAU * float(i) / 8.0
		if _mask.has(x + cos(a) * radius, z + sin(a) * radius, flags):
			return false
	return true


func _builder_at(p: Vector3) -> WorldMeshBuilder:
	var key := Vector2i(floori((p.x + 256.0) / CHUNK), floori((p.z + 256.0) / CHUNK))
	if not _builders.has(key):
		_builders[key] = WorldMeshBuilder.new()
	return _builders[key]


func _paint(mb: WorldMeshBuilder, mat: float, paint: Color) -> void:
	mb.color = Color(paint.r, paint.g, paint.b, mat)
	mb.uv2 = Vector2(_rng.randf(), 1.0)


func _box_collider(xf: Transform3D, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.transform = xf
	_body.add_child(cs)


func _cylinder_collider(center: Vector3, basis: Basis, radius: float, height: float) -> void:
	var cs := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	cs.shape = cylinder
	cs.transform = Transform3D(basis.orthonormalized(), center)
	_body.add_child(cs)


## Orthonormal frame with Y along `axis` and X as close to `across` as possible.
static func _frame(axis: Vector3, across: Vector3) -> Basis:
	var y := axis.normalized()
	var x := (across - y * across.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


# --- Utility poles and wires ----------------------------------------------------------

func _build_poles(span: Vector2) -> void:
	var length := span.y - span.x
	var count := int(length / POLE_SPACING)
	if count < 2:
		return
	var broken_index := _rng.randi_range(int(float(count) / 3.0), int(float(count) * 2.0 / 3.0))
	var previous: Dictionary = {}
	for i in count:
		var s := span.x + (float(i) + 0.5) * (length / float(count))
		var base := Vector3.ZERO
		var placed := false
		for shift: float in [0.0, 7.0, -7.0, 13.0, -13.0]:
			base = _roadside(s + shift, POLE_LATERAL)
			if _is_free(base.x, base.z, 2.5, BLOCKED):
				s += shift
				placed = true
				break
		if not placed:
			continue
		var pole := _pole(base, s, i == broken_index, i)
		pole_positions.append(base)
		if not previous.is_empty():
			var prev_base: Vector3 = previous["base"]
			if prev_base.distance_to(base) < POLE_SPACING * 2.4:
				var a_points: PackedVector3Array = previous["attach"]
				var b_points: PackedVector3Array = pole["attach"]
				for k in mini(a_points.size(), b_points.size()):
					_wire(a_points[k], b_points[k], _rng.randf_range(0.85, 1.25))
				_mask.mark_segment(Vector2(prev_base.x, prev_base.z), Vector2(base.x, base.z), 3.0, WorldPlacementMask.PROP)
		previous = pole


## One pole; returns {"base": Vector3, "attach": PackedVector3Array} where the
## attach points are where the four wires meet it (in a fixed order).
func _pole(base: Vector3, s: float, broken: bool, index: int) -> Dictionary:
	var mb := _builder_at(base)
	var across := _across(s)
	var height := _rng.randf_range(8.4, 9.6)
	var lean := _rng.randf_range(0.0, 0.045)
	if _rng.randf() < 0.2:
		lean = _rng.randf_range(0.1, 0.22)
	var lean_dir := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
	var axis := (Vector3.UP + lean_dir * tan(lean)).normalized()
	var frame := _frame(axis, across)
	_mask.mark_circle(Vector2(base.x, base.z), 2.0, WorldPlacementMask.PROP)
	var attach := PackedVector3Array()
	if not broken:
		_paint(mb, MAT_WOOD, POLE_WOOD)
		mb.add_cylinder(Transform3D(frame, base - axis * 0.6), 0.165, 0.12, height + 0.6, 7, true)
		attach = _pole_head(mb, frame, base + axis * height, index % 3 == 1)
		_cylinder_collider(base + axis * (height * 0.5), frame, 0.17, height)
		return {"base": base, "attach": attach}
	# Snapped pole: a splintered stump, the upper part lying in the brush with
	# its crossarm, and the wires dragged down to it.
	var stump_h := _rng.randf_range(2.6, 4.0)
	_paint(mb, MAT_WOOD, POLE_WOOD)
	mb.add_cylinder(Transform3D(frame, base - axis * 0.6), 0.165, 0.15, stump_h + 0.6, 7, false)
	var break_top := base + axis * stump_h
	for k in 5:
		var a := TAU * float(k) / 5.0 + _rng.randf_range(-0.3, 0.3)
		var off := (frame.x * cos(a) + frame.z * sin(a)) * 0.1
		_paint(mb, MAT_WOOD, POLE_WOOD)
		mb.add_beam(break_top - axis * 0.05 + off, break_top + off * 1.3 + axis * _rng.randf_range(0.15, 0.45), 0.04, 0.03, axis)
	var fall := (across * (1.0 if _rng.randf() < 0.7 else -1.0)).rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
	var length := height - stump_h
	var start := break_top - axis * 0.25 + fall * 0.3
	var end := base + fall * (length * 0.97)
	end.y = _hf.get_height(end.x, end.z) + 0.16
	var dir := (end - start).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var fallen := Basis(side, dir, side.cross(dir))
	_paint(mb, MAT_WOOD, POLE_WOOD)
	mb.add_cylinder(Transform3D(fallen, start), 0.15, 0.12, start.distance_to(end), 7, true, true)
	attach = _pole_head(mb, fallen, end, false)
	_cylinder_collider(base + axis * (stump_h * 0.5), frame, 0.17, stump_h)
	_cylinder_collider((start + end) * 0.5, fallen, 0.15, start.distance_to(end))
	_mask.mark_segment(Vector2(start.x, start.z), Vector2(end.x, end.z), 1.6, WorldPlacementMask.PROP)
	return {"base": base, "attach": attach}


## Crossarm, braces, insulators, a cable bracket and (optionally) a
## transformer can. Returns the four wire attach points.
func _pole_head(mb: WorldMeshBuilder, frame: Basis, top: Vector3, transformer: bool) -> PackedVector3Array:
	var up := frame.y
	var arm := top - up * 0.5
	_paint(mb, MAT_WOOD, POLE_WOOD)
	mb.add_box(Transform3D(frame, arm), Vector3(2.3, 0.1, 0.12))
	for side: float in [-1.0, 1.0]:
		_paint(mb, MAT_METAL, Color(0.3, 0.3, 0.3))
		mb.add_beam(top - up * 1.25, arm + frame.x * (0.7 * float(side)) - up * 0.05, 0.04, 0.04, frame.z)
	var points := PackedVector3Array()
	for offset: float in [-0.95, -0.42, 0.95]:
		var p: Vector3 = arm + frame.x * float(offset) + up * 0.05
		_paint(mb, MAT_GLOSSY, Color(0.2, 0.3, 0.27))
		mb.add_cylinder(Transform3D(frame, p), 0.05, 0.035, 0.15, 6, true)
		points.append(p + up * 0.14)
	var bracket := top - up * 2.25 + frame.z * 0.17
	_paint(mb, MAT_METAL, Color(0.25, 0.25, 0.24))
	mb.add_box(Transform3D(frame, bracket), Vector3(0.08, 0.12, 0.2))
	points.append(bracket + frame.z * 0.08)
	if transformer:
		var can := top - up * 2.7 - frame.z * 0.36
		_paint(mb, MAT_METAL, Color(0.34, 0.35, 0.34))
		mb.add_cylinder(Transform3D(frame, can), 0.27, 0.27, 0.85, 10, true, true)
		mb.add_box(Transform3D(frame, can + up * 0.55 + frame.z * 0.2), Vector3(0.1, 0.1, 0.26))
	return points


## A sagging wire (parabolic catenary) that never dips below the ground.
func _wire(a: Vector3, b: Vector3, slack: float) -> void:
	var span := a.distance_to(b)
	var segments := clampi(int(span / 3.2), 5, 16)
	var sag := slack * (0.45 + span * 0.022)
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in segments + 1:
		var t := float(i) / float(segments)
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		p.y = maxf(p.y, _hf.get_height(p.x, p.z) + WIRE_RADIUS + 0.03)
		path.append(p)
		radii.append(WIRE_RADIUS)
	var mb := _builder_at(a)
	_paint(mb, MAT_METAL, Color(0.05, 0.05, 0.05))
	var hint := (b - a).cross(Vector3.UP)
	mb.add_tube(path, radii, 3, false, false, hint.normalized() if hint.length_squared() > 0.0001 else Vector3.FORWARD)


# --- Wrecked car -----------------------------------------------------------------------

func _build_wreck(span: Vector2) -> void:
	for attempt in 40:
		var s := lerpf(span.x, span.y, _rng.randf_range(0.2, 0.8))
		var across := _across(s)
		var center := _roadside(s, -CAR_LATERAL)
		if not _is_free(center.x, center.z, 4.5, BLOCKED | WorldPlacementMask.PROP):
			continue
		var travel := _road.direction_at(s) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var forward := (travel - across * tan(_rng.randf_range(0.28, 0.5))).normalized()
		var yaw_basis := Basis.looking_at(forward, Vector3.UP)
		var missing := _rng.randi_range(0, 3)
		var corners: Array[Vector3] = []
		for k in 4:
			var local := Vector3(-0.78 if k % 2 == 0 else 0.78, 0.0, -1.32 if k < 2 else 1.32)
			var p := center + yaw_basis * local
			p.y = _hf.get_height(p.x, p.z) - (0.24 if k == missing else 0.0)
			corners.append(p)
		var front_mid := (corners[0] + corners[1]) * 0.5
		var rear_mid := (corners[2] + corners[3]) * 0.5
		var right := ((corners[1] + corners[3]) * 0.5 - (corners[0] + corners[2]) * 0.5).normalized()
		var fwd := (front_mid - rear_mid).normalized()
		var up := right.cross(fwd).normalized()
		var z_axis := (-fwd - up * (-fwd).dot(up)).normalized()
		var origin := (front_mid + rear_mid) * 0.5 - up * 0.04
		var xf := Transform3D(Basis(up.cross(z_axis), up, z_axis), origin)
		_builder_at(origin).append(_car_mesh(missing), xf)
		_box_collider(xf * Transform3D(Basis(), Vector3(0.0, 0.8, 0.1)), Vector3(1.8, 1.05, 4.5))
		_mask.mark_rect(Vector2(origin.x, origin.z), Vector2(1.8, 3.0), yaw_basis.get_euler().y, WorldPlacementMask.PROP)
		wreck_position = origin
		# A couple of drums dumped behind it.
		for k in 2:
			var p := center - across * (2.6 + float(k) * 0.9) + travel * _rng.randf_range(-2.5, 2.5)
			_drum(p, k == 1)
		return


## Rusted 70s sedan, local origin on the ground between the axles, -Z forward.
func _car_mesh(missing_wheel: int) -> WorldMeshBuilder:
	var mb := WorldMeshBuilder.new()
	var paint := [Color(0.24, 0.3, 0.36), Color(0.4, 0.17, 0.13), Color(0.5, 0.47, 0.38)][_rng.randi() % 3] as Color
	var w := 1.76
	var l := 4.4
	var roof_y := 1.4
	# Body shell, crumpled hood, trunk lid and roof.
	_paint(mb, MAT_METAL, paint)
	mb.add_box(Transform3D(Basis(), Vector3(0.0, 0.58, 0.0)), Vector3(w, 0.52, l))
	_paint(mb, MAT_METAL, paint)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.05) * Basis(Vector3.FORWARD, 0.04), Vector3(0.0, 0.87, -l * 0.5 + 0.68)), Vector3(w - 0.06, 0.08, 1.3))
	_paint(mb, MAT_METAL, paint)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.03), Vector3(0.0, 0.88, l * 0.5 - 0.5)), Vector3(w - 0.06, 0.08, 0.95))
	_paint(mb, MAT_METAL, paint)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.02), Vector3(0.0, roof_y, 0.2)), Vector3(w - 0.22, 0.07, 1.75))
	for sx: float in [-1.0, 1.0]:
		var x := float(sx) * (w * 0.5 - 0.13)
		_paint(mb, MAT_METAL, paint)
		mb.add_beam(Vector3(x, 0.84, -0.86), Vector3(x, roof_y, -0.62), 0.07, 0.07, Vector3.RIGHT)
		mb.add_beam(Vector3(x, 0.84, 0.2), Vector3(x, roof_y, 0.2), 0.08, 0.07, Vector3.RIGHT)
		mb.add_beam(Vector3(x, 0.84, 1.36), Vector3(x, roof_y, 1.04), 0.1, 0.07, Vector3.RIGHT)
	# Glass: some panes intact (dark gloss), others gone.
	_paint(mb, MAT_GLOSSY, Color(0.02, 0.025, 0.03))
	if _rng.randf() < 0.6:
		mb.add_beam(Vector3(0.0, 0.86, -0.84), Vector3(0.0, 1.38, -0.62), w - 0.3, 0.02, Vector3.FORWARD)
	else:
		mb.add_beam(Vector3(0.0, 0.86, -0.84), Vector3(0.0, 1.0, -0.78), w - 0.3, 0.02, Vector3.FORWARD)
	if _rng.randf() < 0.5:
		mb.add_beam(Vector3(0.0, 0.86, 1.34), Vector3(0.0, 1.38, 1.04), w - 0.3, 0.02, Vector3.FORWARD)
	for sx: float in [-1.0, 1.0]:
		for z: float in [-0.22, 0.62]:
			if _rng.randf() < 0.55:
				mb.add_box(Transform3D(Basis(), Vector3(float(sx) * (w * 0.5 - 0.12), 1.12, float(z))), Vector3(0.02, 0.5, 0.74))
	# Bumpers, grille, lamps.
	_paint(mb, MAT_METAL, Color(0.32, 0.32, 0.3))
	mb.add_box(Transform3D(Basis(Vector3.FORWARD, 0.12), Vector3(0.0, 0.4, -l * 0.5 - 0.05)), Vector3(w + 0.06, 0.15, 0.12))
	mb.add_box(Transform3D(Basis(), Vector3(0.0, 0.42, l * 0.5 + 0.05)), Vector3(w + 0.06, 0.15, 0.12))
	_paint(mb, MAT_METAL, Color(0.06, 0.06, 0.06))
	mb.add_box(Transform3D(Basis(), Vector3(0.0, 0.64, -l * 0.5 - 0.006)), Vector3(w - 0.5, 0.22, 0.02))
	_paint(mb, MAT_GLOSSY, Color(0.3, 0.3, 0.28))
	for sx: float in [-1.0, 1.0]:
		mb.add_disc(Vector3(float(sx) * 0.64, 0.66, -l * 0.5 - 0.012), Vector3.FORWARD, 0.09, 10)
	_paint(mb, MAT_GLOSSY, Color(0.25, 0.03, 0.02))
	for sx: float in [-1.0, 1.0]:
		mb.add_box(Transform3D(Basis(), Vector3(float(sx) * 0.66, 0.66, l * 0.5 + 0.006)), Vector3(0.3, 0.1, 0.02))
	# Wheels (one missing: the brake drum rests in the mud).
	for k in 4:
		var left := k % 2 == 0
		var z := -1.32 if k < 2 else 1.32
		if k == missing_wheel:
			_paint(mb, MAT_METAL, Color(0.2, 0.12, 0.08))
			var drum_x := -w * 0.5 + 0.12 if left else w * 0.5 - 0.12
			mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(drum_x + 0.08, 0.3, z)), 0.14, 0.14, 0.16, 8, true, true)
			continue
		var x0 := -w * 0.5 + 0.06 if left else w * 0.5 + 0.16
		_paint(mb, MAT_FABRIC, Color(0.03, 0.03, 0.03))
		mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(x0, 0.33, z)), 0.33, 0.33, 0.22, 10, true, true)
		_paint(mb, MAT_METAL, Color(0.35, 0.34, 0.32))
		var face := Vector3.LEFT if left else Vector3.RIGHT
		mb.add_disc(Vector3(-w * 0.5 - 0.165 if left else w * 0.5 + 0.165, 0.33, z), face, 0.17, 8)
	# Interior: bench seats and the steering wheel.
	_paint(mb, MAT_FABRIC, Color(0.22, 0.18, 0.14))
	mb.add_box(Transform3D(Basis(), Vector3(0.0, 0.88, -0.1)), Vector3(w - 0.34, 0.14, 0.55))
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(0.0, 1.1, 0.2)), Vector3(w - 0.34, 0.45, 0.12))
	mb.add_box(Transform3D(Basis(), Vector3(0.0, 0.88, 0.85)), Vector3(w - 0.34, 0.14, 0.5))
	_paint(mb, MAT_METAL, Color(0.08, 0.08, 0.08))
	mb.add_disc(Vector3(-0.38, 1.05, -0.5), Vector3(0.0, 0.5, -0.86).normalized(), 0.19, 10)
	return mb


## A rusted drum standing or lying on its side at a ground point.
func _drum(p: Vector3, lying: bool) -> void:
	if not _is_free(p.x, p.z, 0.6, BLOCKED):
		return
	var y := _hf.get_height(p.x, p.z)
	var yaw := Basis(Vector3.UP, _rng.randf() * TAU)
	var xf := Transform3D(yaw, Vector3(p.x, y - 0.03, p.z))
	if lying:
		xf = Transform3D(yaw * Basis(Vector3.BACK, PI * 0.5), Vector3(p.x, y + 0.27, p.z) + yaw.x * 0.44)
	var mb := _builder_at(p)
	var result := WorldFurniture.barrel(mb, _rng, xf, 1.0)
	for c: Array in result.get("colliders", []):
		_box_collider(c[0], c[1])


func _build_drums(span: Vector2) -> void:
	for i in 3:
		var s := lerpf(span.x, span.y, _rng.randf_range(0.1, 0.9))
		_drum(_roadside(s, -_rng.randf_range(7.5, 9.5)), _rng.randf() < 0.4)


# --- Road signs ----------------------------------------------------------------------------

func _build_signs(span: Vector2) -> void:
	var count := 4
	for i in count:
		var s := lerpf(span.x, span.y, (float(i) + 0.5) / float(count) + _rng.randf_range(-0.05, 0.05))
		for attempt in 4:
			var base := _roadside(s, -SIGN_LATERAL)
			if _is_free(base.x, base.z, 1.5, BLOCKED | WorldPlacementMask.PROP):
				_sign(base, s, i)
				break
			s += 9.0


func _sign(base: Vector3, s: float, index: int) -> void:
	var local := WorldMeshBuilder.new()
	var diamond := index % 3 != 2
	_paint(local, MAT_METAL, Color(0.45, 0.45, 0.43))
	local.add_box(Transform3D(Basis(), Vector3(0.0, 0.9, 0.0)), Vector3(0.07, 2.6, 0.07))
	var plate_y := 2.15
	if diamond:
		var rot := Basis(Vector3.BACK, PI * 0.25)
		_paint(local, MAT_PAINT, Color(0.6, 0.47, 0.1))
		local.add_box(Transform3D(rot, Vector3(0.0, plate_y, -0.06)), Vector3(0.6, 0.6, 0.02))
		_paint(local, MAT_PAINT, Color(0.03, 0.03, 0.03))
		local.add_box(Transform3D(rot, Vector3(0.0, plate_y, -0.048)), Vector3(0.66, 0.66, 0.012))
		_paint(local, MAT_METAL, Color(0.4, 0.4, 0.38))
		local.add_box(Transform3D(rot, Vector3(0.0, plate_y, -0.038)), Vector3(0.64, 0.64, 0.008))
		# Curve arrow.
		_paint(local, MAT_PAINT, Color(0.03, 0.03, 0.03))
		local.add_box(Transform3D(Basis(), Vector3(-0.05, plate_y - 0.09, -0.072)), Vector3(0.06, 0.26, 0.005))
		local.add_box(Transform3D(Basis(Vector3.BACK, -0.75), Vector3(0.03, plate_y + 0.09, -0.072)), Vector3(0.06, 0.22, 0.005))
		local.add_box(Transform3D(Basis(Vector3.BACK, 0.6), Vector3(0.09, plate_y + 0.17, -0.073)), Vector3(0.05, 0.13, 0.005))
		local.add_box(Transform3D(Basis(Vector3.BACK, -2.0), Vector3(0.13, plate_y + 0.12, -0.073)), Vector3(0.05, 0.13, 0.005))
	else:
		_paint(local, MAT_PAINT, Color(0.6, 0.6, 0.56))
		local.add_box(Transform3D(Basis(), Vector3(0.0, plate_y, -0.06)), Vector3(0.55, 0.7, 0.02))
		_paint(local, MAT_PAINT, Color(0.03, 0.03, 0.03))
		local.add_box(Transform3D(Basis(), Vector3(0.0, plate_y, -0.048)), Vector3(0.6, 0.75, 0.012))
		for row in 3:
			local.add_box(Transform3D(Basis(), Vector3(0.0, plate_y + 0.2 - float(row) * 0.19, -0.072)), Vector3(0.36 if row != 1 else 0.24, 0.07 if row != 1 else 0.13, 0.005))
	# Face oncoming traffic on this side, then bend it (hit, pushed, shot at).
	var front := _road.direction_at(s)
	var facing := Basis.looking_at(front, Vector3.UP) * Basis(Vector3.UP, _rng.randf_range(-0.35, 0.35))
	var tilt_axis := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
	var tilt := _rng.randf_range(0.05, 0.4) if index != 1 else 1.35
	var basis := Basis(tilt_axis, tilt) * facing
	var origin := base
	if index == 1:
		origin += Vector3.UP * 0.12
	var xf := Transform3D(basis, origin)
	_builder_at(base).append(local, xf)
	_box_collider(xf * Transform3D(Basis(), Vector3(0.0, 1.0, 0.0)), Vector3(0.1, 2.2, 0.1))
	_mask.mark_circle(Vector2(base.x, base.z), 1.2, WorldPlacementMask.PROP)


# --- Barricades and fallen trunks at the road exits --------------------------------------------

func _build_road_blocks(bounds: Rect2) -> void:
	for side: float in [-1.0, 1.0]:
		var exit_x := float(side) * (bounds.size.x * 0.5 - 6.0) + bounds.get_center().x
		var s := _road.distance_at_x(exit_x)
		var p := _road.point_at(s)
		var across := _across(s)
		for k in 2:
			var c := p + across * ((float(k) - 0.5) * 2.7 + _rng.randf_range(-0.2, 0.2))
			c.y = _hf.get_height(c.x, c.z)
			_barricade(c, across.rotated(Vector3.UP, _rng.randf_range(-0.12, 0.12)), k == 1 and _rng.randf() < 0.7)
		# Trunks across the road just outside the play area.
		for j in 2:
			var s2 := s + float(side) * (9.0 + float(j) * 6.0)
			var q := _road.point_at(s2)
			q.y = _hf.get_height(q.x, q.z)
			_fallen_trunk(q, _across(s2).rotated(Vector3.UP, _rng.randf_range(-0.4, 0.4)))


func _barricade(pos: Vector3, across: Vector3, knocked: bool) -> void:
	var local := WorldMeshBuilder.new()
	for i in 8:
		_paint(local, MAT_PAINT, STRIPE_WHITE if i % 2 == 0 else STRIPE_RED)
		local.add_box(Transform3D(Basis(), Vector3(-1.05 + float(i) * 0.3, 0.98, 0.0)), Vector3(0.3, 0.22, 0.03))
	_paint(local, MAT_PAINT, STRIPE_WHITE * 0.9)
	local.add_box(Transform3D(Basis(), Vector3(0.0, 0.55, 0.0)), Vector3(2.4, 0.14, 0.03))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_paint(local, MAT_WOOD, Color.WHITE)
			local.add_beam(Vector3(float(sx) * 1.0, 1.08, 0.0), Vector3(float(sx) * 1.0, 0.0, float(sz) * 0.42), 0.06, 0.06, Vector3.RIGHT)
	var basis := Basis(across, Vector3.UP, across.cross(Vector3.UP))
	var xf := Transform3D(basis, pos)
	if knocked:
		xf = Transform3D(basis * Basis(Vector3.RIGHT, -1.42), pos + Vector3.UP * 0.43)
	_builder_at(pos).append(local, xf)
	_box_collider(xf * Transform3D(Basis(), Vector3(0.0, 0.55, 0.0)), Vector3(2.4, 1.1, 0.85))


func _fallen_trunk(pos: Vector3, along: Vector3) -> void:
	var scale := 1.55
	var yaw := atan2(-along.z, along.x)
	var n := _hf.get_normal(pos.x, pos.z)
	var basis := Basis(Quaternion(Vector3.UP, n)) * Basis(Vector3.UP, yaw)
	var mi := MeshInstance3D.new()
	mi.name = "FallenTrunk"
	mi.mesh = WorldPlantMeshes.fallen_log()
	mi.material_override = WorldMaterials.tree_near()
	mi.layers = WorldMaterials.OUTDOOR_LAYER
	mi.transform = Transform3D(basis.scaled_local(Vector3.ONE * scale), pos - Vector3.UP * 0.15)
	add_child(mi)
	_logs.append(mi)


func _commit() -> void:
	for key: Vector2i in _builders:
		var mb: WorldMeshBuilder = _builders[key]
		if mb.is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Props_%d_%d" % [key.x, key.y]
		mi.mesh = mb.commit()
		mi.material_override = WorldMaterials.structure_props()
		mi.layers = WorldMaterials.OUTDOOR_LAYER
		add_child(mi)
		_chunks.append(mi)
	_builders.clear()
