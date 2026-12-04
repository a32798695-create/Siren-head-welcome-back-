class_name ModelPose
extends RefCounted
## Pose buffer for rigs whose bones all have identity rest rotations.
##
## Holds every bone's local translation, rotation and scale plus cached global
## transforms (skeleton space) for inverse kinematics, and pushes the whole
## pose to a [Skeleton3D] in one pass. Also provides the analytic two-bone IK
## solver used by the procedural animators.

var parents := PackedInt32Array()
var rest := PackedVector3Array()
var pos := PackedVector3Array()
var rot: Array[Quaternion] = []
var scl := PackedVector3Array()
var glob: Array[Transform3D] = []


func _init(bone_parents: PackedInt32Array, rest_local: PackedVector3Array) -> void:
	parents = bone_parents
	rest = rest_local
	var n := parents.size()
	pos = rest.duplicate()
	scl.resize(n)
	rot.resize(n)
	glob.resize(n)
	reset()


## Puts every bone back to its rest pose (no allocations).
func reset() -> void:
	for i in parents.size():
		pos[i] = rest[i]
		rot[i] = Quaternion.IDENTITY
		scl[i] = Vector3.ONE
	update_globals()


## Recomputes all global transforms from the local pose (parents first).
func update_globals() -> void:
	for i in parents.size():
		refresh(i)


## Recomputes the global transform of bone [param i] from its parent's.
func refresh(i: int) -> void:
	var local := Transform3D(Basis(rot[i]), pos[i])
	var p := parents[i]
	glob[i] = local if p < 0 else glob[p] * local


## Sets bone [param i]'s local rotation so that its global basis becomes
## [param basis]. The parent's global transform must be current.
func set_global_basis(i: int, basis: Basis) -> void:
	var p := parents[i]
	if p < 0:
		rot[i] = basis.get_rotation_quaternion()
	else:
		rot[i] = (glob[p].basis.inverse() * basis).get_rotation_quaternion().normalized()
	refresh(i)


## Pushes the pose to [param skeleton].
func apply(skeleton: Skeleton3D) -> void:
	for i in parents.size():
		skeleton.set_bone_pose(i, Transform3D(Basis(rot[i]) * Basis.from_scale(scl[i]), pos[i]))


## Basis rotating the frame (from_dir, from_side) onto (to_dir, to_side).
static func align(from_dir: Vector3, from_side: Vector3, to_dir: Vector3, to_side: Vector3) -> Basis:
	var fd := from_dir.normalized()
	var fs := from_side - fd * fd.dot(from_side)
	fs = (ModelSurface.any_perpendicular(fd) if fs.length_squared() < 1e-10 else fs).normalized()
	var td := to_dir.normalized()
	var ts := to_side - td * td.dot(to_side)
	ts = (ModelSurface.any_perpendicular(td) if ts.length_squared() < 1e-10 else ts).normalized()
	var rest_frame := Basis(fd, fs, fd.cross(fs))
	var target_frame := Basis(td, ts, td.cross(ts))
	return target_frame * rest_frame.transposed()


## Analytic two-bone IK. Returns the global bases of the upper and lower
## segments (relative to their rest orientation) that reach from [param root]
## towards [param target], bending the middle joint towards [param pole].
## [param rest_dir1]/[param rest_dir2] are the rest directions of the two
## segments and [param rest_bend] the rest direction the middle joint bends to.
static func solve_two_bone(root: Vector3, target: Vector3, pole: Vector3, l1: float, l2: float,
		rest_dir1: Vector3, rest_dir2: Vector3, rest_bend: Vector3) -> Array[Basis]:
	var to := target - root
	var n := to.normalized() if to.length_squared() > 1e-8 else rest_dir1.normalized()
	var d := clampf(to.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.9995)
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pp := pole - n * n.dot(pole)
	pp = (ModelSurface.any_perpendicular(n) if pp.length_squared() < 1e-8 else pp).normalized()
	var mid := root + n * a + pp * h
	var end := root + n * d
	var u1 := (mid - root).normalized()
	var u2 := (end - mid).normalized()
	return [ModelPose.align(rest_dir1, rest_bend, u1, pp), ModelPose.align(rest_dir2, rest_bend, u2, pp)]


## Direction in which the middle joint of a rest chain bends away from the
## straight line between its ends.
static func bend_direction(a: Vector3, b: Vector3, c: Vector3, fallback: Vector3) -> Vector3:
	var line := (c - a).normalized()
	var off := (b - a) - line * line.dot(b - a)
	return off.normalized() if off.length_squared() > 1e-8 else fallback
