class_name ModelSirenHeadRig
extends RefCounted
## Skeleton layout of Siren Head: bone names, hierarchy and rest joint
## positions in model space (metres, Y up, the creature faces -Z, its right
## hand is +X, origin on the ground between the feet).
##
## Every bone's rest rotation is identity, so a bone's local axes equal the
## model axes in the rest pose. The rest pose is the creature standing with
## its arms hanging slightly away from the body. Right-side bones end in "_r",
## left-side bones (mirrored in X) in "_l".

## Finger names, from the thumb side.
const FINGERS: PackedStringArray = ["thumb", "index", "middle", "ring", "pinky"]
## Side suffixes; index 0 is the creature's right (+X).
const SIDES: PackedStringArray = ["_r", "_l"]

## Bone names in creation order (parents always precede children).
var names := PackedStringArray()
## Parent index of every bone (-1 for the root).
var parents := PackedInt32Array()
## Rest joint position of every bone in model space.
var joints := PackedVector3Array()
## Extra named model-space points that are not bones (finger tips, heels...).
var points := {}

var _index := {}


func _init() -> void:
	_define_center()
	for side in 2:
		_define_arm(side)
	for side in 2:
		_define_leg(side)


## Index of bone [param bone_name] (-1 when it does not exist).
func bone(bone_name: String) -> int:
	return int(_index.get(bone_name, -1))


## Rest position of bone [param bone_name].
func joint(bone_name: String) -> Vector3:
	return joints[bone(bone_name)]


## Named helper point (e.g. "index_tip_r", "heel_l", "pole_top").
func point(point_name: String) -> Vector3:
	return points[point_name]


## Number of bones.
func bone_count() -> int:
	return names.size()


## Creates the [Skeleton3D] with every bone's rest (and pose) set.
func create_skeleton() -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	for i in names.size():
		skel.add_bone(names[i])
	for i in names.size():
		var p := parents[i]
		skel.set_bone_parent(i, p)
		var local := joints[i] - (joints[p] if p >= 0 else Vector3.ZERO)
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, local))
	skel.reset_bone_poses()
	return skel


## Creates the [Skin] binding the rest pose to the skeleton.
func create_skin() -> Skin:
	var skin := Skin.new()
	for i in names.size():
		skin.add_bind(i, Transform3D(Basis.IDENTITY, -joints[i]))
	return skin


func _add(bone_name: String, parent_name: String, pos: Vector3) -> void:
	_index[bone_name] = names.size()
	names.append(bone_name)
	parents.append(bone(parent_name) if parent_name != "" else -1)
	joints.append(pos)


func _define_center() -> void:
	_add("hips", "", Vector3(0.0, 5.05, 0.03))
	_add("spine_1", "hips", Vector3(0.0, 5.62, 0.06))
	_add("belly", "spine_1", Vector3(0.0, 5.95, -0.06))
	_add("spine_2", "spine_1", Vector3(0.0, 6.3, 0.07))
	_add("ribs", "spine_2", Vector3(0.0, 6.9, 0.0))
	_add("chest", "spine_2", Vector3(0.0, 7.05, 0.06))
	_add("neck", "chest", Vector3(0.0, 7.95, 0.07))
	_add("pole_1", "neck", Vector3(0.01, 8.7, 0.06))
	_add("pole_2", "pole_1", Vector3(0.04, 9.35, 0.04))
	_add("siren_mount", "pole_2", Vector3(0.03, 9.85, 0.03))
	_add("siren_lower", "siren_mount", Vector3(0.05, 10.0, 0.03))
	_add("siren_upper", "siren_mount", Vector3(-0.02, 11.2, 0.05))
	points["pole_base"] = Vector3(0.0, 7.55, 0.07)
	points["pole_top"] = Vector3(-0.04, 12.0, 0.06)


func _mirror(v: Vector3, side: int) -> Vector3:
	return Vector3(-v.x, v.y, v.z) if side == 1 else v


func _define_arm(side: int) -> void:
	var sfx := SIDES[side]
	_add("clavicle" + sfx, "chest", _mirror(Vector3(0.16, 7.8, -0.04), side))
	_add("upper_arm" + sfx, "clavicle" + sfx, _mirror(Vector3(1.28, 7.72, 0.03), side))
	_add("forearm" + sfx, "upper_arm" + sfx, _mirror(Vector3(1.48, 5.34, 0.13), side))
	_add("hand" + sfx, "forearm" + sfx, _mirror(Vector3(1.62, 2.95, -0.03), side))
	var wrist := Vector3(1.62, 2.95, -0.03)
	# Hand frame (right hand): fingers hang down, palm faces the thigh (-X),
	# thumb side is the front (-Z).
	var down := Vector3(0.03, -1.0, -0.02).normalized()
	var palm := Vector3(-1.0, 0.0, 0.0)
	var front := (Vector3.FORWARD - down * down.dot(Vector3.FORWARD)).normalized()
	# Thumb: three bones starting low on the palm's front edge.
	var thumb_base := wrist + down * 0.13 + front * 0.12 + palm * 0.03
	var thumb_dir := (down * 0.62 + front * 0.55 + palm * 0.45).normalized()
	_add_finger(side, "thumb", "hand" + sfx, thumb_base, thumb_dir, palm,
			PackedFloat32Array([0.26, 0.21, 0.17]), PackedFloat32Array([0.1, 0.22, 0.2]), 0.09)
	# Long fingers fan out slightly from a gently arched knuckle line.
	var knuckle_offsets := PackedFloat32Array([-0.155, -0.05, 0.055, 0.155])
	var knuckle_drop := PackedFloat32Array([0.0, 0.03, 0.01, -0.035])
	var spreads := PackedFloat32Array([0.1, 0.03, -0.04, -0.12])
	var lengths := [
		PackedFloat32Array([0.31, 0.25, 0.2]),
		PackedFloat32Array([0.35, 0.28, 0.22]),
		PackedFloat32Array([0.33, 0.26, 0.21]),
		PackedFloat32Array([0.26, 0.21, 0.17]),
	]
	for f in 4:
		var base := wrist + down * (0.5 + knuckle_drop[f]) + front * knuckle_offsets[f]
		var dir := (down + front * spreads[f]).normalized()
		_add_finger(side, FINGERS[f + 1], "hand" + sfx, base, dir, palm, lengths[f],
				PackedFloat32Array([0.14, 0.2, 0.18]), 0.12)


## Adds a three-bone finger. Each segment curls towards [param palm] by the
## given angles (radians); the claw tip continues the last direction.
func _add_finger(side: int, finger: String, parent_name: String, base: Vector3, dir: Vector3,
		palm: Vector3, lengths: PackedFloat32Array, curls: PackedFloat32Array, claw: float) -> void:
	var sfx := SIDES[side]
	var p := base
	var d := dir
	var n := (palm - dir * palm.dot(dir)).normalized()
	var parent := parent_name
	for k in 3:
		var bone_name := "%s_%d%s" % [finger, k + 1, sfx]
		_add(bone_name, parent, _mirror(p, side))
		parent = bone_name
		# Curl this segment towards the palm.
		var a := curls[k]
		var nd := (d * cos(a) + n * sin(a)).normalized()
		n = (n * cos(a) - d * sin(a)).normalized()
		d = nd
		p += d * lengths[k]
	points["%s_tip%s" % [finger, sfx]] = _mirror(p, side)
	var a2 := 0.35
	var claw_dir := (d * cos(a2) + n * sin(a2)).normalized()
	points["%s_claw%s" % [finger, sfx]] = _mirror(p + claw_dir * claw, side)
	points["%s_palm%s" % [finger, sfx]] = _mirror(n, side)


func _define_leg(side: int) -> void:
	var sfx := SIDES[side]
	_add("thigh" + sfx, "hips", _mirror(Vector3(0.48, 4.95, 0.02), side))
	_add("shin" + sfx, "thigh" + sfx, _mirror(Vector3(0.55, 2.7, -0.07), side))
	_add("foot" + sfx, "shin" + sfx, _mirror(Vector3(0.6, 0.45, 0.06), side))
	_add("toes" + sfx, "foot" + sfx, _mirror(Vector3(0.62, 0.1, -0.74), side))
	points["heel" + sfx] = _mirror(Vector3(0.6, 0.15, 0.36), side)
	points["toe_tip" + sfx] = _mirror(Vector3(0.63, 0.03, -1.1), side)
