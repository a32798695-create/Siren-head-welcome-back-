class_name WorldHouseBuilder
extends RefCounted
## Builds one abandoned, enterable wooden house as a self-contained Node3D.
##
## Local frame: origin on the flattened pad at ground level, the front wall
## (door, porch) faces -Z towards the road, width along X, depth along Z.
## Real geometry everywhere: overlapping clapboards cut around door/window
## openings, plank interior lining, floorboards with holes, rafters and roof
## sheathing under rusty tin or board roofing (some roofs partly collapsed),
## gables, porch with posts/steps/railing, chimney or stove pipe, boarded or
## broken windows, furniture, yard clutter and a picket fence. All static
## geometry is one mesh (structure.gdshader, one draw call). Also creates the
## collision (layer 1), a HouseDoor, the interior WorldHouseInterior trigger,
## optional FlickerLights, and reports loot spawn points.

const FLOOR_Y := 0.5
const WALL_HEIGHT := 2.7
const WALL_T := 0.16
const BOARD_H := 0.2
const LINING_H := 0.24
const DOOR_W := 1.0
const DOOR_H := 2.08
const WIN_W := 0.9
const WIN_H := 1.0
const SILL := 0.9
const OVERHANG := 0.45
const GABLE_OVERHANG := 0.3

const MAT_WOOD := 0.05
const MAT_PAINT := 0.2
const MAT_METAL := 0.35
const MAT_TIN := 0.5
const MAT_BRICK := 0.8
const MAT_GLOSSY := 0.95
const EXPOSED := 1.0
const PORCH := 0.6
const SHELTERED := 0.12

## Built node (child of nothing yet).
var root: Node3D
## {id, center, size, yaw, door_position, door_normal} in world space.
var info: Dictionary = {}
## World-space loot spawn transforms (3–5).
var loot_points: Array[Transform3D] = []
## Every FlickerLight created for this house.
var lights: Array[FlickerLight] = []

var width := 8.0
var depth := 7.0

var _rng := RandomNumberGenerator.new()
var _mb := WorldMeshBuilder.new()
var _body: StaticBody3D
var _xform := Transform3D.IDENTITY
var _door_x := 0.0
var _split_x := INF
var _partition_door_z := 0.0
var _porch_depth := 0.0
var _porch_x0 := 0.0
var _porch_x1 := 0.0
var _pitch := 0.6
var _ridge_y := 0.0
var _eave_y := 0.0
var _hole := Rect2()
var _hole_side := 0.0
var _tin_roof := true
var _roof_paint := Color.WHITE
var _lining_paint := Color.WHITE
var _lining_painted := false
var _fireplace_side := 0.0
var _local_loot: Array[Transform3D] = []


## Builds the house. `xform` places the local origin (pad ground, front -Z) in
## the world; `options`: width, depth, rooms (1/2), light (bool),
## porch_light (bool), yard_depth (free metres in front of the porch).
func build(id: int, xform: Transform3D, seed: int, options: Dictionary) -> Node3D:
	_rng.seed = seed
	_xform = xform
	width = float(options.get("width", 8.0))
	depth = float(options.get("depth", 7.0))
	var two_rooms := int(options.get("rooms", 1)) >= 2
	_pitch = deg_to_rad(_rng.randf_range(30.0, 38.0))
	_eave_y = FLOOR_Y + WALL_HEIGHT
	_ridge_y = _eave_y + depth * 0.5 * tan(_pitch)
	_tin_roof = _rng.randf() < 0.65
	_roof_paint = [Color(0.42, 0.42, 0.4), Color(0.36, 0.14, 0.1), Color(0.2, 0.26, 0.2)][_rng.randi() % 3] as Color
	_lining_painted = _rng.randf() < 0.5
	_lining_paint = [Color(0.45, 0.5, 0.42), Color(0.55, 0.5, 0.4), Color(0.4, 0.42, 0.48)][_rng.randi() % 3] as Color
	if two_rooms:
		_split_x = -width * 0.5 + width * _rng.randf_range(0.52, 0.6)
		_partition_door_z = -depth * 0.5 + _rng.randf_range(1.1, 1.6)
		_door_x = _rng.randf_range(-width * 0.5 + 1.0, _split_x - 1.1)
	else:
		_door_x = _rng.randf_range(-width * 0.5 + 1.3, width * 0.5 - 1.3) * 0.6
	if _rng.randf() < 0.75:
		_porch_depth = _rng.randf_range(1.6, 2.2)
		var full := _rng.randf() < 0.6
		_porch_x0 = -width * 0.5 if full else maxf(-width * 0.5, _door_x - 1.6)
		_porch_x1 = width * 0.5 if full else minf(width * 0.5, _door_x + 1.6)
	if _rng.randf() < 0.45:
		_hole_side = -1.0 if _rng.randf() < 0.5 else 1.0
		var hx := _rng.randf_range(-width * 0.5 + 0.6, width * 0.5 - 3.0)
		_hole = Rect2(hx, _rng.randf_range(0.5, 1.2), _rng.randf_range(1.6, 2.6), _rng.randf_range(1.2, 2.0))
	_fireplace_side = 0.0 if _rng.randf() < 0.5 else -1.0

	root = Node3D.new()
	root.name = "House_%d" % id
	root.transform = xform
	_body = StaticBody3D.new()
	_body.name = "Collision"
	_body.collision_layer = 1
	_body.collision_mask = 0
	root.add_child(_body)

	_build_foundation_and_floor()
	_build_walls()
	_build_roof()
	_build_porch_and_steps()
	_build_interior()
	_build_yard(float(options.get("yard_depth", 0.0)))
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Structure"
	mesh_instance.mesh = _mb.commit()
	mesh_instance.material_override = WorldMaterials.structure_house()
	root.add_child(mesh_instance)

	_build_door()
	_build_interior_area(id)
	if bool(options.get("light", false)):
		# Bare bulb hanging from the ridge beam in the middle of the front room.
		var room_x := (_split_x * 0.5 - width * 0.25) if two_rooms else 0.0
		var bulb_y := FLOOR_Y + 2.3
		_add_light("Light", Vector3(room_x, bulb_y, 0.0), false, _ridge_y - 0.17 - bulb_y)
	if bool(options.get("porch_light", false)):
		_add_light("PorchLight", Vector3(_door_x + 0.85, FLOOR_Y + 2.12, -depth * 0.5 - 0.3), true, 0.14)
	_choose_loot()
	info = {
		"id": id,
		"center": xform * Vector3(0.0, FLOOR_Y, 0.0),
		"size": Vector3(width, WALL_HEIGHT, depth),
		"yaw": xform.basis.get_euler().y,
		"door_position": xform * Vector3(_door_x, FLOOR_Y, -depth * 0.5),
		"door_normal": (-xform.basis.z).normalized(),
	}
	return root


## True if a local-space point is inside the walls (between floor and roof).
func contains_local(p: Vector3) -> bool:
	return absf(p.x) < width * 0.5 - WALL_T * 0.5 and absf(p.z) < depth * 0.5 - WALL_T * 0.5 \
			and p.y > FLOOR_Y - 0.4 and p.y < _ridge_y


# --- Materials -------------------------------------------------------------------

func _part(mat: float, exposure: float, paint := Color.WHITE) -> void:
	_mb.color = Color(paint.r, paint.g, paint.b, mat)
	_mb.uv2 = Vector2(_rng.randf(), exposure)


func _collider(xf: Transform3D, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.transform = xf
	_body.add_child(cs)


# --- Foundation and floor -----------------------------------------------------------

func _build_foundation_and_floor() -> void:
	var stone := Color(0.42, 0.4, 0.37)
	_part(MAT_BRICK, EXPOSED, stone)
	var top := FLOOR_Y - 0.28
	for side: float in [-1.0, 1.0]:
		_mb.add_box(Transform3D(Basis(), Vector3(0.0, (top - 0.3) * 0.5, side * (depth * 0.5 + WALL_T * 0.5 - 0.11))), Vector3(width + WALL_T + 0.02, top + 0.3, 0.22))
		_mb.add_box(Transform3D(Basis(), Vector3(side * (width * 0.5 + WALL_T * 0.5 - 0.11), (top - 0.3) * 0.5, 0.0)), Vector3(0.22, top + 0.3, depth + WALL_T))
	# Dark void under the floor (seen through holes) and joists.
	_part(MAT_WOOD, 0.0)
	_mb.add_box(Transform3D(Basis(), Vector3(0.0, FLOOR_Y - 0.36, 0.0)), Vector3(width, 0.04, depth))
	for i in int(width / 0.6):
		_part(MAT_WOOD, 0.0)
		_mb.add_box(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-width * 0.5 + 0.3 + float(i) * 0.6, FLOOR_Y - 0.13, 0.0)), Vector3(depth - 0.1, 0.18, 0.05))
	# Floorboards along X with a couple of rotten gaps in the back half.
	var holes: Array[Rect2] = []
	for h in _rng.randi_range(0, 2):
		holes.append(Rect2(_rng.randf_range(-width * 0.5 + 0.8, width * 0.5 - 1.8), _rng.randf_range(0.2, depth * 0.5 - 1.2), _rng.randf_range(0.5, 1.1), _rng.randf_range(0.3, 0.6)))
	var z := -depth * 0.5 + WALL_T * 0.5
	var x0 := -width * 0.5 + WALL_T * 0.5
	var x1 := width * 0.5 - WALL_T * 0.5
	while z < depth * 0.5 - WALL_T * 0.5 - 0.02:
		var bw := minf(0.14, depth * 0.5 - WALL_T * 0.5 - z)
		var zc := z + bw * 0.5
		var segments: Array[Vector2] = [Vector2(x0, x1)]
		for hole in holes:
			if zc > hole.position.y and zc < hole.end.y:
				segments = _subtract(segments, hole.position.x, hole.end.x)
		for seg in segments:
			_part(MAT_WOOD, SHELTERED)
			_mb.add_box(Transform3D(Basis(), Vector3((seg.x + seg.y) * 0.5, FLOOR_Y - 0.016, zc)), Vector3(seg.y - seg.x, 0.03, bw - 0.008))
		z += bw
	_collider(Transform3D(Basis(), Vector3(0.0, FLOOR_Y * 0.5 - 0.05, 0.0)), Vector3(width + WALL_T, FLOOR_Y + 0.1, depth + WALL_T))


# --- Walls ---------------------------------------------------------------------------

func _build_walls() -> void:
	var hw := width * 0.5
	var hd := depth * 0.5
	var front: Array[Vector4] = [Vector4(_door_x + hw - DOOR_W * 0.5, _door_x + hw + DOOR_W * 0.5, -1.0, DOOR_H)]
	var back: Array[Vector4] = []
	var left: Array[Vector4] = []
	var right: Array[Vector4] = []
	# Front windows beside the door, back window(s), one per side wall.
	var wx := _door_x + 1.75 if _door_x < 0.0 else _door_x - 1.75
	if absf(wx) < hw - 0.8:
		front.append(_window_span(wx + hw))
	if _rng.randf() < 0.6:
		var wx2 := hw - 1.2 if _door_x < 0.0 else -hw + 1.2
		if absf(wx2 - _door_x) > 1.6 and absf(wx2 - wx) > 1.4:
			front.append(_window_span(wx2 + hw))
	back.append(_window_span(width * _rng.randf_range(0.25, 0.4)))
	if width > 8.0:
		back.append(_window_span(width * _rng.randf_range(0.65, 0.78)))
	left.append(_window_span(depth * 0.5 + depth * 0.22))
	right.append(_window_span(depth * 0.5 - depth * 0.22))
	_wall(Vector3(-hw, 0.0, -hd), Vector3.RIGHT, Vector3.FORWARD, width, front)
	_wall(Vector3(hw, 0.0, hd), Vector3.LEFT, Vector3.BACK, width, back)
	_wall(Vector3(-hw, 0.0, hd), Vector3.FORWARD, Vector3.LEFT, depth, left)
	_wall(Vector3(hw, 0.0, -hd), Vector3.BACK, Vector3.RIGHT, depth, right)
	_gable(-1.0)
	_gable(1.0)
	if _split_x < INF:
		_partition()
	# Corner trim boards.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_part(MAT_WOOD, EXPOSED)
			_mb.add_box(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(sx * (hw + WALL_T * 0.5), (FLOOR_Y - 0.3 + _eave_y) * 0.5, sz * (hd + WALL_T * 0.5))),
					Vector3(_eave_y - FLOOR_Y + 0.3, 0.12, 0.12))
	# Collision: full walls except the doorway.
	var door_l := _door_x - DOOR_W * 0.5
	var door_r := _door_x + DOOR_W * 0.5
	var wall_h := WALL_HEIGHT + 0.1
	var cy := FLOOR_Y + wall_h * 0.5
	_collider(Transform3D(Basis(), Vector3((-hw + door_l) * 0.5 - WALL_T * 0.25, cy, -hd)), Vector3(door_l + hw + WALL_T * 0.5, wall_h, WALL_T))
	_collider(Transform3D(Basis(), Vector3((hw + door_r) * 0.5 + WALL_T * 0.25, cy, -hd)), Vector3(hw - door_r + WALL_T * 0.5, wall_h, WALL_T))
	_collider(Transform3D(Basis(), Vector3(_door_x, FLOOR_Y + DOOR_H + (wall_h - DOOR_H) * 0.5, -hd)), Vector3(DOOR_W, wall_h - DOOR_H, WALL_T))
	_collider(Transform3D(Basis(), Vector3(0.0, cy, hd)), Vector3(width + WALL_T, wall_h, WALL_T))
	_collider(Transform3D(Basis(), Vector3(-hw, cy, 0.0)), Vector3(WALL_T, wall_h, depth))
	_collider(Transform3D(Basis(), Vector3(hw, cy, 0.0)), Vector3(WALL_T, wall_h, depth))


func _window_span(u: float) -> Vector4:
	return Vector4(u - WIN_W * 0.5, u + WIN_W * 0.5, SILL, SILL + WIN_H)


## One straight wall: exterior clapboards, interior lining, opening reveals,
## trim and window treatments. Openings are (u0, u1, v0, v1) from `start`
## along `along`, v measured from the floor.
func _wall(start: Vector3, along: Vector3, outward: Vector3, length: float, openings: Array[Vector4]) -> void:
	var up := Vector3.UP
	var basis := Basis(along, up, along.cross(up))
	var outer := outward * (WALL_T * 0.5 - 0.012)
	var inner := -outward * (WALL_T * 0.5 - 0.011)
	# Exterior clapboards (from just above the foundation to the eave).
	var v := -0.34
	while v < WALL_HEIGHT:
		var segments := _segments_for_row(-WALL_T * 0.5, length + WALL_T * 0.5, v, v + BOARD_H, openings)
		for seg in segments:
			_part(MAT_WOOD, EXPOSED)
			var tilt := Basis(along, 0.06)
			var c := start + along * ((seg.x + seg.y) * 0.5) + up * (FLOOR_Y + v + BOARD_H * 0.5) + outer
			_mb.add_box(Transform3D(tilt * basis, c), Vector3(seg.y - seg.x, BOARD_H + 0.025, 0.022))
		v += BOARD_H
	# Interior lining boards.
	v = 0.0
	while v < WALL_HEIGHT - 0.01:
		var segments := _segments_for_row(WALL_T * 0.5, length - WALL_T * 0.5, v, v + LINING_H, openings)
		for seg in segments:
			_part(MAT_PAINT if _lining_painted else MAT_WOOD, SHELTERED, _lining_paint)
			var c := start + along * ((seg.x + seg.y) * 0.5) + up * (FLOOR_Y + v + LINING_H * 0.5) + inner
			_mb.add_box(Transform3D(basis, c), Vector3(seg.y - seg.x, LINING_H - 0.006, 0.02))
		v += LINING_H
	# Openings: reveals through the wall, exterior trim, window treatment.
	for o in openings:
		var is_door := o.z < 0.0
		var v0 := 0.0 if is_door else o.z
		var mid_u := (o.x + o.y) * 0.5
		var h := o.w - v0
		_part(MAT_WOOD, SHELTERED)
		for u: float in [o.x + 0.015, o.y - 0.015]:
			_mb.add_box(Transform3D(basis, start + along * u + up * (FLOOR_Y + v0 + h * 0.5)), Vector3(0.03, h, WALL_T))
		_mb.add_box(Transform3D(basis, start + along * mid_u + up * (FLOOR_Y + o.w - 0.015)), Vector3(o.y - o.x, 0.03, WALL_T))
		if not is_door:
			_mb.add_box(Transform3D(basis, start + along * mid_u + up * (FLOOR_Y + v0 + 0.015)), Vector3(o.y - o.x, 0.03, WALL_T))
		var trim := outward * (WALL_T * 0.5 + 0.02)
		_part(MAT_PAINT, EXPOSED, Color(0.5, 0.5, 0.46))
		for u: float in [o.x - 0.045, o.y + 0.045]:
			_mb.add_box(Transform3D(Basis(along, PI * 0.5) * basis, start + along * u + up * (FLOOR_Y + v0 + h * 0.5) + trim), Vector3(0.09, 0.025, h + 0.09))
		_mb.add_box(Transform3D(basis, start + along * mid_u + up * (FLOOR_Y + o.w + 0.06) + trim), Vector3(o.y - o.x + 0.24, 0.12, 0.03))
		if not is_door:
			_mb.add_box(Transform3D(basis, start + along * mid_u + up * (FLOOR_Y + v0 - 0.02) + outward * (WALL_T * 0.5 + 0.04)), Vector3(o.y - o.x + 0.2, 0.04, 0.09))
			_window_treatment(start + along * mid_u + up * (FLOOR_Y + v0 + h * 0.5), along, outward, basis)


## Boards nailed over the window, or a broken sash with glass shards.
func _window_treatment(center: Vector3, along: Vector3, outward: Vector3, basis: Basis) -> void:
	var roll := _rng.randf()
	if roll < 0.5:
		var count := _rng.randi_range(2, 4)
		for i in count:
			_part(MAT_WOOD, EXPOSED)
			var y := lerpf(-WIN_H * 0.38, WIN_H * 0.38, float(i) / maxf(float(count - 1), 1.0)) + _rng.randf_range(-0.06, 0.06)
			var rot := Basis(outward, _rng.randf_range(-0.14, 0.14))
			_mb.add_box(Transform3D(rot * basis, center + Vector3.UP * y + outward * (WALL_T * 0.5 + 0.05)), Vector3(WIN_W + 0.3, _rng.randf_range(0.14, 0.2), 0.025))
	elif roll < 0.85:
		_part(MAT_WOOD, PORCH)
		_mb.add_box(Transform3D(basis, center), Vector3(0.035, WIN_H, 0.035))
		_mb.add_box(Transform3D(basis, center), Vector3(WIN_W, 0.035, 0.035))
		_part(MAT_GLOSSY, PORCH, Color(0.03, 0.035, 0.04))
		for corner in 3:
			var sx := -1.0 if corner % 2 == 0 else 1.0
			var sy := -1.0 if corner < 2 else 1.0
			var p := center + along * sx * (WIN_W * 0.5 - 0.12) + Vector3.UP * sy * (WIN_H * 0.5 - 0.12)
			_mb.add_box(Transform3D(Basis(outward, _rng.randf_range(0.5, 1.1)) * basis, p), Vector3(_rng.randf_range(0.12, 0.3), _rng.randf_range(0.06, 0.16), 0.006))


## Clapboard/lining row segments between `u_min` and `u_max` minus openings.
func _segments_for_row(u_min: float, u_max: float, v0: float, v1: float, openings: Array[Vector4]) -> Array[Vector2]:
	var segments: Array[Vector2] = [Vector2(u_min, u_max)]
	for o in openings:
		var ov0 := -1.0 if o.z < 0.0 else o.z
		if v1 > ov0 + 0.02 and v0 < o.w - 0.02:
			segments = _subtract(segments, o.x, o.y)
	return segments


static func _subtract(segments: Array[Vector2], a: float, b: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for s in segments:
		if b <= s.x or a >= s.y:
			out.append(s)
			continue
		if a - s.x > 0.04:
			out.append(Vector2(s.x, a))
		if s.y - b > 0.04:
			out.append(Vector2(b, s.y))
	return out


## Triangular gable on a side wall (side = -1 left, +1 right).
func _gable(side: float) -> void:
	var x_out := side * (width * 0.5 + WALL_T * 0.5 - 0.012)
	var x_in := side * (width * 0.5 - WALL_T * 0.5 + 0.011)
	var tan_p := tan(_pitch)
	var y := _eave_y
	while y < _ridge_y - 0.05:
		var yc := y + BOARD_H * 0.5
		var half := maxf((_ridge_y - yc) / tan_p, 0.05)
		_part(MAT_WOOD, EXPOSED)
		_mb.add_box(Transform3D(Basis(Vector3.BACK, side * 0.06) * Basis(Vector3.UP, PI * 0.5), Vector3(x_out, yc, 0.0)), Vector3(half * 2.0, BOARD_H + 0.025, 0.022))
		_part(MAT_WOOD, SHELTERED)
		_mb.add_box(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x_in, yc, 0.0)), Vector3(maxf(half * 2.0 - 0.3, 0.05), BOARD_H - 0.005, 0.02))
		y += BOARD_H


## Interior partition wall along Z with a doorway.
func _partition() -> void:
	var hd := depth * 0.5 - WALL_T * 0.5
	var gap0 := _partition_door_z - 0.45
	var gap1 := _partition_door_z + 0.45
	var v := 0.0
	while v < WALL_HEIGHT - 0.01:
		var segs: Array[Vector2] = [Vector2(-hd, hd)]
		if v < 2.0:
			segs = _subtract(segs, gap0, gap1)
		for seg in segs:
			for face: float in [-1.0, 1.0]:
				_part(MAT_PAINT if _lining_painted else MAT_WOOD, SHELTERED, _lining_paint)
				_mb.add_box(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(_split_x + face * 0.05, FLOOR_Y + v + LINING_H * 0.5, (seg.x + seg.y) * 0.5)),
						Vector3(seg.y - seg.x, LINING_H - 0.006, 0.02))
		v += LINING_H
	_part(MAT_WOOD, SHELTERED)
	_mb.add_box(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(_split_x, FLOOR_Y + 2.015, _partition_door_z)), Vector3(0.9, 0.03, 0.12))
	var cy := FLOOR_Y + WALL_HEIGHT * 0.5
	_collider(Transform3D(Basis(), Vector3(_split_x, cy, (-hd + gap0) * 0.5)), Vector3(0.12, WALL_HEIGHT, gap0 + hd))
	_collider(Transform3D(Basis(), Vector3(_split_x, cy, (hd + gap1) * 0.5)), Vector3(0.12, WALL_HEIGHT, hd - gap1))
	_collider(Transform3D(Basis(), Vector3(_split_x, FLOOR_Y + 2.0 + (WALL_HEIGHT - 2.0) * 0.5, _partition_door_z)), Vector3(0.12, WALL_HEIGHT - 2.0, 0.9))


# --- Roof ----------------------------------------------------------------------------

func _build_roof() -> void:
	var tan_p := tan(_pitch)
	var cos_p := cos(_pitch)
	var hd := depth * 0.5
	var run := hd + OVERHANG
	var slope_len := run / cos_p
	var x0 := -width * 0.5 - GABLE_OVERHANG
	var x1 := width * 0.5 + GABLE_OVERHANG
	var ridge := Vector3(0.0, _ridge_y, 0.0)
	# Ridge beam and ceiling joists.
	_part(MAT_WOOD, SHELTERED)
	_mb.add_box(Transform3D(Basis(), ridge + Vector3(0.0, -0.06, 0.0)), Vector3(x1 - x0, 0.16, 0.06))
	var jx := -width * 0.5 + 0.9
	while jx < width * 0.5 - 0.4:
		_part(MAT_WOOD, SHELTERED)
		_mb.add_box(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(jx, _eave_y - 0.06, 0.0)), Vector3(depth, 0.12, 0.06))
		jx += 1.2
	for side: float in [-1.0, 1.0]:
		var down := Vector3(0.0, -sin(_pitch), side * cos_p)
		var normal := Vector3(0.0, cos_p, side * sin(_pitch))
		var eave_pt := ridge + down * slope_len
		var plane := Basis(Vector3.RIGHT, normal, Vector3.RIGHT.cross(normal))
		var holed := side == _hole_side
		# Rafters (broken ones stop at the hole and dangle).
		var x := x0 + 0.05
		while x <= x1:
			var in_hole := holed and x > _hole.position.x and x < _hole.end.x
			_part(MAT_WOOD, SHELTERED)
			var a := Vector3(x, ridge.y - 0.08, 0.0)
			if in_hole:
				var stop := a + down * _hole.position.y
				_mb.add_beam(a, stop, 0.06, 0.14, normal)
				var dangle := stop + Vector3(_rng.randf_range(-0.3, 0.3), -1.3, side * 0.5)
				_mb.add_beam(stop + down * 0.05, dangle, 0.06, 0.14, Vector3.RIGHT)
				_mb.add_beam(a + down * _hole.end.y, Vector3(x, eave_pt.y - 0.08, eave_pt.z), 0.06, 0.14, normal)
			else:
				_mb.add_beam(a, Vector3(x, eave_pt.y - 0.08, eave_pt.z), 0.06, 0.14, normal)
			x += 0.6
		# Sheathing boards (the ceiling seen from inside).
		var t := 0.02
		while t < slope_len:
			var segs: Array[Vector2] = [Vector2(x0, x1)]
			if holed and t + 0.14 > _hole.position.y and t + 0.14 < _hole.end.y:
				segs = _subtract(segs, _hole.position.x, _hole.end.x)
			for seg in segs:
				_part(MAT_WOOD, SHELTERED)
				_mb.add_box(Transform3D(plane, Vector3((seg.x + seg.y) * 0.5, 0.0, 0.0) + ridge + down * (t + 0.14) + normal * 0.0), Vector3(seg.y - seg.x, 0.02, 0.27))
			t += 0.3
		# Outer roofing.
		if _tin_roof:
			var sx := x0
			while sx < x1 - 0.1:
				var sheet_w := minf(0.86, x1 - sx)
				var cx := sx + sheet_w * 0.5
				var spans: Array[Vector2] = [Vector2(0.0, slope_len + 0.08)]
				if holed and cx > _hole.position.x and cx < _hole.end.x:
					spans = _subtract(spans, _hole.position.y, _hole.end.y)
				for span in spans:
					_part(MAT_TIN, EXPOSED, _roof_paint)
					var lift := Basis(Vector3.RIGHT, _rng.randf_range(-0.015, 0.015))
					_mb.add_box(Transform3D(lift * plane, ridge + Vector3(cx, 0.0, 0.0) + down * ((span.x + span.y) * 0.5) + normal * 0.03), Vector3(sheet_w + 0.05, 0.012, span.y - span.x))
				sx += 0.82
		else:
			var rt := 0.0
			while rt < slope_len + 0.05:
				var segs: Array[Vector2] = [Vector2(x0, x1)]
				if holed and rt + 0.15 > _hole.position.y and rt + 0.15 < _hole.end.y:
					segs = _subtract(segs, _hole.position.x, _hole.end.x)
				for seg in segs:
					_part(MAT_WOOD, EXPOSED, Color(0.6, 0.6, 0.6))
					_mb.add_box(Transform3D(Basis(Vector3.RIGHT, side * 0.05) * plane, ridge + Vector3((seg.x + seg.y) * 0.5, 0.0, 0.0) + down * (rt + 0.15) + normal * 0.035), Vector3(seg.y - seg.x, 0.025, 0.32))
				rt += 0.27
		# Fascia along the eave (the porch roof continues the front eave).
		var fascia: Array[Vector2] = [Vector2(x0 - 0.02, x1 + 0.02)]
		if side < 0.0 and _porch_depth > 0.0:
			fascia = _subtract(fascia, _porch_x0 - 0.15, _porch_x1 + 0.15)
		for seg in fascia:
			_part(MAT_WOOD, EXPOSED)
			_mb.add_box(Transform3D(Basis(), Vector3((seg.x + seg.y) * 0.5, eave_pt.y - 0.06, eave_pt.z + side * 0.02)), Vector3(seg.y - seg.x, 0.18, 0.03))
		# Rake boards along both gable edges.
		for gx: float in [x0, x1]:
			_mb.add_beam(ridge + Vector3(gx, 0.0, 0.0) + normal * 0.03, eave_pt + Vector3(gx, 0.0, 0.0) + normal * 0.03, 0.035, 0.18, normal)
		_collider(Transform3D(plane, ridge + down * (slope_len * 0.5) + normal * 0.05), Vector3(x1 - x0, 0.12, slope_len))
	# Ridge cap.
	_part(MAT_TIN if _tin_roof else MAT_WOOD, EXPOSED, _roof_paint)
	for side: float in [-1.0, 1.0]:
		var cap_down := Vector3(0.0, -sin(_pitch), side * cos(_pitch))
		var cap_normal := Vector3(0.0, cos(_pitch), side * sin(_pitch))
		_mb.add_box(Transform3D(Basis(Vector3.RIGHT, side * _pitch), ridge + cap_down * 0.1 + cap_normal * 0.055), Vector3(x1 - x0 + 0.02, 0.012, 0.22))
	# Collapse debris inside under the hole.
	if _hole.has_area():
		var hole_mid := _hole.position.y + _hole.size.y * 0.5
		var floor_z := _hole_side * clampf(hole_mid * cos_p, 0.6, hd - 0.6)
		WorldFurniture.debris(_mb, _rng, Transform3D(Basis(), Vector3(_hole.get_center().x, FLOOR_Y, floor_z)), 0.7, 7, SHELTERED)
		if _tin_roof:
			_part(MAT_TIN, SHELTERED, _roof_paint)
			_mb.add_box(Transform3D(Basis(Vector3.FORWARD, 0.4) * Basis(Vector3.RIGHT, 0.3), Vector3(_hole.get_center().x, FLOOR_Y + 0.35, floor_z)), Vector3(0.85, 0.012, 1.4))
	# Chimney outside one side wall when the house has a fireplace.
	if _fireplace_side != 0.0:
		var cx := _fireplace_side * (width * 0.5 + WALL_T * 0.5 + 0.3)
		var top := _ridge_y + 0.7
		_part(MAT_BRICK, EXPOSED, Color(0.36, 0.2, 0.15))
		_mb.add_box(Transform3D(Basis(), Vector3(cx, (top - 0.3) * 0.5, 0.4)), Vector3(0.6, top + 0.3, 0.8))
		_mb.add_box(Transform3D(Basis(), Vector3(cx, top + 0.05, 0.4)), Vector3(0.7, 0.1, 0.9))
		_collider(Transform3D(Basis(), Vector3(cx, top * 0.5, 0.4)), Vector3(0.6, top, 0.8))


# --- Porch, stoop and steps ------------------------------------------------------------

func _build_porch_and_steps() -> void:
	var hd := depth * 0.5
	var front_z := -hd - WALL_T * 0.5
	var deck_front := front_z - _porch_depth
	if _porch_depth > 0.0:
		var z := front_z
		while z > deck_front + 0.01:
			var bw := minf(0.14, z - deck_front)
			if _rng.randf() > 0.06:
				_part(MAT_WOOD, PORCH)
				_mb.add_box(Transform3D(Basis(), Vector3((_porch_x0 + _porch_x1) * 0.5, FLOOR_Y - 0.016, z - bw * 0.5)), Vector3(_porch_x1 - _porch_x0, 0.03, bw - 0.008))
			z -= bw
		_part(MAT_WOOD, PORCH)
		_mb.add_box(Transform3D(Basis(), Vector3((_porch_x0 + _porch_x1) * 0.5, FLOOR_Y * 0.5 - 0.02, deck_front + 0.02)), Vector3(_porch_x1 - _porch_x0, FLOOR_Y + 0.06, 0.04))
		for x: float in [_porch_x0 + 0.02, _porch_x1 - 0.02]:
			_mb.add_box(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x, FLOOR_Y * 0.5 - 0.02, (front_z + deck_front) * 0.5)), Vector3(_porch_depth, FLOOR_Y + 0.06, 0.04))
		_collider(Transform3D(Basis(), Vector3((_porch_x0 + _porch_x1) * 0.5, FLOOR_Y * 0.5 - 0.05, (front_z + deck_front) * 0.5)), Vector3(_porch_x1 - _porch_x0, FLOOR_Y + 0.1, _porch_depth))
		_porch_roof(deck_front)
		_porch_railing(deck_front)
	# Steps up to the deck (or to the door when there is no porch).
	var step_z := deck_front if _porch_depth > 0.0 else front_z
	for i in 2:
		_part(MAT_WOOD, PORCH)
		var h := FLOOR_Y * float(2 - i) / 3.0
		_mb.add_box(Transform3D(Basis(), Vector3(_door_x, h - 0.02, step_z - 0.17 - float(i) * 0.3)), Vector3(1.3, 0.04, 0.32))
		_mb.add_box(Transform3D(Basis(), Vector3(_door_x, h * 0.5 - 0.02, step_z - 0.17 - float(i) * 0.3 + 0.14)), Vector3(1.26, h, 0.03))
	for sx: float in [-1.0, 1.0]:
		_part(MAT_WOOD, PORCH)
		_mb.add_beam(Vector3(_door_x + sx * 0.62, FLOOR_Y - 0.03, step_z), Vector3(_door_x + sx * 0.62, -0.05, step_z - 0.85), 0.05, 0.2, Vector3.UP)
	# Ramp collider so the player walks up without a step-climber.
	var ramp_len := 0.95
	var angle := atan2(FLOOR_Y, ramp_len)
	var ramp_basis := Basis(Vector3.RIGHT, -angle)
	_collider(Transform3D(ramp_basis, Vector3(_door_x, FLOOR_Y * 0.5 - 0.06, step_z - ramp_len * 0.5)), Vector3(1.3, 0.1, ramp_len / cos(angle) + 0.1))


func _porch_roof(deck_front: float) -> void:
	# A low-pitch shed roof continuing the front eave of the main roof.
	var eave := Vector3(0.0, _eave_y - OVERHANG * tan(_pitch), -depth * 0.5 - OVERHANG)
	var high := Vector3(0.0, eave.y - 0.03, eave.z + 0.08)
	var low := Vector3(0.0, FLOOR_Y + 2.26, deck_front - 0.25)
	var dir := (low - high).normalized()
	var length := high.distance_to(low)
	var normal := Vector3.RIGHT.cross(dir).normalized()
	if normal.y < 0.0:
		normal = -normal
	var plane := Basis(Vector3.RIGHT, normal, Vector3.RIGHT.cross(normal))
	var cx := (_porch_x0 + _porch_x1) * 0.5
	var span := _porch_x1 - _porch_x0 + 0.3
	var t := 0.0
	while t < length:
		_part(MAT_WOOD, PORCH)
		_mb.add_box(Transform3D(plane, high + Vector3(cx, 0.0, 0.0) + dir * (t + 0.14) - normal * 0.01), Vector3(span, 0.02, 0.27))
		t += 0.3
	var sx := _porch_x0 - 0.15
	while sx < _porch_x1 + 0.1:
		if _tin_roof or _rng.randf() < 0.85:
			_part(MAT_TIN, EXPOSED, _roof_paint)
			var jitter := Basis(Vector3.RIGHT, _rng.randf_range(-0.02, 0.02))
			_mb.add_box(Transform3D(jitter * plane, high + Vector3(sx + 0.43, 0.0, 0.0) + dir * (length * 0.5) + normal * 0.02), Vector3(0.9, 0.012, length + 0.1))
		sx += 0.82
	# Header beam just under the roof and posts (one may lean).
	var header_z := deck_front + 0.08
	var roof_y := lerpf(high.y, low.y, clampf((high.z - header_z) / (high.z - low.z), 0.0, 1.0))
	_part(MAT_WOOD, PORCH)
	_mb.add_box(Transform3D(Basis(), Vector3(cx, roof_y - 0.11, header_z)), Vector3(_porch_x1 - _porch_x0 + 0.1, 0.18, 0.1))
	var post_top := roof_y - 0.2
	var posts: Array[float] = [_porch_x0 + 0.08, _porch_x1 - 0.08]
	if _porch_x1 - _porch_x0 > 5.0:
		posts.append(cx + (1.2 if _door_x < cx else -1.2))
	for px in posts:
		var lean := _rng.randf_range(-0.05, 0.05) if _rng.randf() < 0.3 else 0.0
		_part(MAT_WOOD, PORCH)
		var foot := Vector3(px, FLOOR_Y, header_z)
		_mb.add_beam(foot, Vector3(px + lean, post_top, header_z), 0.11, 0.11, Vector3.BACK)
		_collider(Transform3D(Basis(), Vector3(px, (FLOOR_Y + post_top) * 0.5, header_z)), Vector3(0.12, post_top - FLOOR_Y, 0.12))


func _porch_railing(deck_front: float) -> void:
	if _rng.randf() < 0.45:
		return
	var rail_y := FLOOR_Y + 0.88
	var z := deck_front + 0.08
	var runs: Array[Vector2] = [Vector2(_porch_x0 + 0.1, _porch_x1 - 0.1)]
	runs = _subtract(runs, _door_x - 0.7, _door_x + 0.7)
	for run in runs:
		_part(MAT_WOOD, PORCH)
		_mb.add_box(Transform3D(Basis(), Vector3((run.x + run.y) * 0.5, rail_y, z)), Vector3(run.y - run.x, 0.06, 0.08))
		var bx := run.x + 0.07
		while bx < run.y - 0.05:
			if _rng.randf() > 0.12:
				_part(MAT_WOOD, PORCH)
				var tilt := Basis(Vector3.BACK, _rng.randf_range(-0.04, 0.04))
				_mb.add_box(Transform3D(tilt * Basis(Vector3.BACK, PI * 0.5), Vector3(bx, (FLOOR_Y + rail_y) * 0.5, z)), Vector3(rail_y - FLOOR_Y, 0.04, 0.04))
			bx += 0.16
		_collider(Transform3D(Basis(), Vector3((run.x + run.y) * 0.5, (FLOOR_Y + rail_y) * 0.5 + 0.05, z)), Vector3(run.y - run.x, rail_y - FLOOR_Y + 0.1, 0.1))


# --- Interior -------------------------------------------------------------------------

func _build_interior() -> void:
	var floor_xf := Transform3D(Basis(), Vector3(0.0, FLOOR_Y, 0.0))
	var hw := width * 0.5 - WALL_T * 0.5
	var hd := depth * 0.5 - WALL_T * 0.5
	var room_a := Rect2(-hw, -hd, (_split_x + hw) if _split_x < INF else hw * 2.0, hd * 2.0)
	var a_cx := room_a.get_center().x
	# Kitchen counter along the back wall of the front room.
	var counter_len := clampf(room_a.size.x - 1.6, 1.2, 2.4)
	_furnish(WorldFurniture.counter(_mb, _rng, floor_xf * Transform3D(Basis(), Vector3(a_cx + 0.2, 0.0, hd - 0.31)), counter_len, SHELTERED))
	# Fireplace or stove against the outer side wall of the front room.
	if _fireplace_side < 0.0:
		_furnish(WorldFurniture.fireplace(_mb, _rng, floor_xf * Transform3D(_facing(Vector3.RIGHT), Vector3(-hw + 0.3, 0.0, 0.4)), SHELTERED))
	else:
		var sz := 0.3
		var pipe_top := _ridge_y - absf(sz) * tan(_pitch) + 0.9 - FLOOR_Y
		_furnish(WorldFurniture.stove(_mb, _rng, floor_xf * Transform3D(_facing(Vector3.RIGHT), Vector3(-hw + 0.5, 0.0, sz)), pipe_top, SHELTERED))
	# Table with chairs, slightly askew, away from the door swing.
	var table_pos := Vector3(a_cx + _rng.randf_range(-0.3, 0.3), 0.0, _rng.randf_range(-0.1, 0.5))
	var table_xf := floor_xf * Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.3, 0.3)), table_pos)
	if _rng.randf() < 0.5:
		WorldFurniture.rug(_mb, _rng, floor_xf * Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.2, 0.2)), table_pos), SHELTERED)
	_furnish(WorldFurniture.table(_mb, _rng, table_xf, SHELTERED))
	for i in _rng.randi_range(2, 3):
		var a := TAU * float(i) / 3.0 + _rng.randf_range(-0.4, 0.4)
		var offset := Vector3(cos(a) * 0.95, 0.0, sin(a) * 0.75)
		var chair_xf := table_xf * Transform3D(_facing(-offset), offset)
		_furnish(WorldFurniture.chair(_mb, _rng, chair_xf, SHELTERED, _rng.randf() < 0.3))
	if _split_x < INF:
		# Bedroom: bed in the back corner, shelf, crates.
		var room_b := Rect2(_split_x + 0.06, -hd, hw - _split_x - 0.06, hd * 2.0)
		_furnish(WorldFurniture.bed(_mb, _rng, floor_xf * Transform3D(Basis(), Vector3(room_b.end.x - 0.6, 0.0, hd - 1.06)), SHELTERED))
		_furnish(WorldFurniture.shelf(_mb, _rng, floor_xf * Transform3D(_facing(Vector3.LEFT), Vector3(room_b.end.x - 0.2, 0.0, -hd + 1.4)), SHELTERED))
		_furnish(WorldFurniture.crate(_mb, _rng, floor_xf * Transform3D(Basis(Vector3.UP, _rng.randf() * 0.5), Vector3(room_b.position.x + 0.45, 0.0, hd - 0.45)), 0.55, SHELTERED))
		WorldFurniture.debris(_mb, _rng, floor_xf * Transform3D(Basis(), Vector3(room_b.get_center().x, 0.0, -hd + 0.9)), 0.5, 3, SHELTERED)
		_add_floor_loot(Vector3(room_b.get_center().x - 0.2, 0.0, room_b.get_center().y - 0.3))
	else:
		# One-room cabin: bed in the back corner, shelf and crate at the front.
		_furnish(WorldFurniture.bed(_mb, _rng, floor_xf * Transform3D(Basis(), Vector3(hw - 0.6, 0.0, hd - 1.06)), SHELTERED))
		_furnish(WorldFurniture.shelf(_mb, _rng, floor_xf * Transform3D(_facing(Vector3.LEFT), Vector3(hw - 0.2, 0.0, -hd + 1.2)), SHELTERED))
		_furnish(WorldFurniture.crate(_mb, _rng, floor_xf * Transform3D(Basis(Vector3.UP, _rng.randf()), Vector3(hw - 1.6, 0.0, -hd + 0.45)), 0.5, SHELTERED))
		_add_floor_loot(Vector3(hw - 0.6, 0.0, -0.4))
	# A floor spot in the front corner the door does not sweep.
	var corner_x := -hw + 0.5
	if _door_x - DOOR_W * 0.5 - 0.95 < corner_x + 0.3:
		corner_x = _door_x + DOOR_W * 0.5 + 0.55
	_add_floor_loot(Vector3(corner_x, 0.0, -hd + 0.5))


## Basis whose -Z looks along `dir` (horizontal).
static func _facing(dir: Vector3) -> Basis:
	return Basis(Vector3.UP, atan2(-dir.x, -dir.z))


func _furnish(result: Dictionary) -> void:
	for xf: Transform3D in result.get("loot", []):
		_local_loot.append(xf)
	for c: Array in result.get("colliders", []):
		_collider(c[0], c[1])


func _add_floor_loot(p: Vector3) -> void:
	_local_loot.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(p.x, FLOOR_Y, p.z)))


func _choose_loot() -> void:
	var picks := _local_loot.duplicate()
	for i in range(picks.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Transform3D = picks[i]
		picks[i] = picks[j]
		picks[j] = tmp
	var count := clampi(_rng.randi_range(3, 5), 0, picks.size())
	loot_points.clear()
	for i in count:
		loot_points.append(_xform * (picks[i] as Transform3D))


# --- Yard -------------------------------------------------------------------------------

func _build_yard(yard_depth: float) -> void:
	var hw := width * 0.5
	var hd := depth * 0.5
	var side := 1.0 if _fireplace_side == 0.0 else -_fireplace_side
	if _fireplace_side == 0.0 and _rng.randf() < 0.5:
		side = -1.0
	# Barrels and a crate beside the house, inside the fence line.
	for i in _rng.randi_range(1, 2):
		var p := Vector3(side * (hw + 0.55), 0.0, hd - 0.5 - float(i) * 0.75)
		_furnish(WorldFurniture.barrel(_mb, _rng, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), p), EXPOSED))
	_furnish(WorldFurniture.crate(_mb, _rng, Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.3, 0.3)), Vector3(side * (hw + 0.6), 0.0, hd - 2.6)), 0.6, EXPOSED))
	# Woodpile against the back wall.
	for row in 3:
		for i in 6 - row:
			_part(MAT_WOOD, EXPOSED, Color(0.7, 0.6, 0.5))
			var p := Vector3(-1.2 + float(i) * 0.26 + float(row) * 0.13, 0.12 + float(row) * 0.22, hd + WALL_T * 0.5 + 0.45)
			_mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), p + Vector3(0.0, 0.0, -0.35)), 0.11, 0.11, 0.7, 6, true, true)
	_collider(Transform3D(Basis(), Vector3(-0.55, 0.35, hd + WALL_T * 0.5 + 0.45)), Vector3(1.7, 0.7, 0.75))
	# Picket fence: side runs from the back corners towards the road, plus the
	# front run when the yard is deep enough, with a gap at the path.
	var fence_z := fence_front_z(yard_depth)
	for sx: float in [-1.0, 1.0]:
		_fence(Vector3(sx * (hw + 1.2), 0.0, hd - 1.0), Vector3(sx * (hw + 1.2), 0.0, fence_z))
	if yard_depth > 1.5:
		_fence(Vector3(-hw - 1.2, 0.0, fence_z), Vector3(_door_x - 0.8, 0.0, fence_z))
		_fence(Vector3(_door_x + 0.8, 0.0, fence_z), Vector3(hw + 1.2, 0.0, fence_z))


## Local z of the front fence line for the given free yard depth.
func fence_front_z(yard_depth: float) -> float:
	return -depth * 0.5 - WALL_T * 0.5 - _porch_depth - clampf(yard_depth, 0.0, 4.0)


func _fence(a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < 0.5:
		return
	var dir := (b - a) / length
	var basis := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
	var broken := Vector2(_rng.randf_range(0.2, 0.8) * length, _rng.randf_range(0.8, 2.0)) if _rng.randf() < 0.6 else Vector2(-10.0, 0.0)
	var whole: Array[Vector2] = [Vector2(0.0, length)]
	var runs := _subtract(whole, broken.x, broken.x + broken.y)
	for rail_y: float in [0.3, 0.8]:
		for seg in runs:
			_part(MAT_WOOD, EXPOSED)
			_mb.add_box(Transform3D(basis, a + dir * ((seg.x + seg.y) * 0.5) + Vector3(0.0, rail_y, 0.0)), Vector3(seg.y - seg.x, 0.07, 0.03))
	# Pickets: box X stands up, Y runs along the fence, Z is the thickness.
	var upright := basis * Basis(Vector3.BACK, PI * 0.5)
	var u := 0.05
	while u < length:
		var missing := u > broken.x and u < broken.x + broken.y
		if not missing and _rng.randf() > 0.08:
			_part(MAT_PAINT if _rng.randf() < 0.6 else MAT_WOOD, EXPOSED, Color(0.55, 0.55, 0.5))
			var h := _rng.randf_range(0.95, 1.1)
			var lean := Basis(dir, _rng.randf_range(-0.08, 0.08))
			_mb.add_box(Transform3D(lean * upright, a + dir * u + Vector3(0.0, h * 0.5, 0.0) + basis.z * 0.03), Vector3(h, 0.08, 0.02))
		u += 0.14
	var post_u := 0.0
	while post_u <= length:
		_part(MAT_WOOD, EXPOSED)
		var lean := Basis(dir, _rng.randf_range(-0.1, 0.1)) if _rng.randf() < 0.3 else Basis()
		_mb.add_box(Transform3D(lean * upright, a + dir * post_u + Vector3(0.0, 0.6, 0.0)), Vector3(1.3, 0.09, 0.09))
		post_u += 2.2
	for seg in runs:
		_collider(Transform3D(basis, a + dir * ((seg.x + seg.y) * 0.5) + Vector3(0.0, 0.55, 0.0)), Vector3(seg.y - seg.x, 1.1, 0.12))


# --- Door, trigger, lights ----------------------------------------------------------------

func _build_door() -> void:
	var door := HouseDoor.new()
	door.name = "Door"
	door.position = Vector3(_door_x - HouseDoor.WIDTH * 0.5, FLOOR_Y, -depth * 0.5)
	door.open_angle = -1.75
	var roll := _rng.randf()
	door.start_open_amount = 0.0 if roll < 0.65 else (_rng.randf_range(0.15, 0.4) if roll < 0.9 else 1.0)
	root.add_child(door)


func _build_interior_area(id: int) -> void:
	var area := WorldHouseInterior.new()
	area.name = "Interior"
	area.house_id = id
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width - WALL_T * 2.0, WALL_HEIGHT, depth - WALL_T * 2.0)
	cs.shape = box
	cs.position = Vector3(0.0, FLOOR_Y + WALL_HEIGHT * 0.5, 0.0)
	area.add_child(cs)
	root.add_child(area)


func _add_light(light_name: String, local_pos: Vector3, outdoors: bool, cord: float) -> void:
	var light := FlickerLight.new()
	light.name = light_name
	light.position = local_pos
	light.cord_length = cord
	light.lights_outdoors = outdoors
	light.flicker_seed = _rng.randi()
	light.light_range = 7.5 if outdoors else 6.0
	light.energy = 2.2 if outdoors else 1.7
	root.add_child(light)
	lights.append(light)
