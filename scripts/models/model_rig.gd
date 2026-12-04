class_name ModelRig
extends RefCounted
## Generic bone list for the smaller procedural characters (soldier,
## first-person arm). Every bone has an identity rest rotation; joints are
## stored in model space.

## Bone names in creation order (parents before children).
var names := PackedStringArray()
## Parent index of every bone (-1 for the root).
var parents := PackedInt32Array()
## Joint position of every bone (model space, rest pose).
var joints := PackedVector3Array()
var _index: Dictionary = {}


## Adds bone [param bone_name] at [param pos] under [param parent_name]
## ("" for the root). Returns its index.
func add(bone_name: String, parent_name: String, pos: Vector3) -> int:
	var i := names.size()
	_index[bone_name] = i
	names.append(bone_name)
	parents.append(-1 if parent_name.is_empty() else bone(parent_name))
	joints.append(pos)
	return i


## Index of bone [param bone_name].
func bone(bone_name: String) -> int:
	return _index.get(bone_name, -1)


## Rest joint of bone [param bone_name].
func joint(bone_name: String) -> Vector3:
	return joints[bone(bone_name)]


## Rest translations relative to the parents.
func local_rest() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in names.size():
		var p := parents[i]
		out.append(joints[i] - (joints[p] if p >= 0 else Vector3.ZERO))
	return out


## A pose buffer for this rig.
func make_pose() -> ModelPose:
	return ModelPose.new(parents, local_rest())


## Creates the [Skeleton3D] in its rest pose.
func create_skeleton() -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	var rest := local_rest()
	for i in names.size():
		skel.add_bone(names[i])
	for i in names.size():
		skel.set_bone_parent(i, parents[i])
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, rest[i]))
	skel.reset_bone_poses()
	return skel


## Creates the [Skin] binding the rest pose to the skeleton.
func create_skin() -> Skin:
	var skin := Skin.new()
	for i in names.size():
		skin.add_bind(i, Transform3D(Basis.IDENTITY, -joints[i]))
	return skin
