class_name ModelSkinWeights
extends RefCounted
## Accumulates bone influences for one vertex and reduces them to the four
## strongest, normalised ([member ids] / [member w]).
##
## Reused for every vertex of a generator to avoid per-vertex allocations:
## [method clear], several [method add], then [method finish].

## Bone indices of the 4 strongest influences (after [method finish]).
var ids := Vector4i.ZERO
## Matching normalised weights (after [method finish]).
var w := Vector4(1.0, 0.0, 0.0, 0.0)

var _bones := PackedInt32Array()
var _weights := PackedFloat32Array()


## Removes all influences.
func clear() -> void:
	_bones.resize(0)
	_weights.resize(0)


## Adds [param weight] to [param bone] (merging repeated bones).
func add(bone: int, weight: float) -> void:
	if weight <= 0.0001 or bone < 0:
		return
	for k in _bones.size():
		if _bones[k] == bone:
			_weights[k] += weight
			return
	_bones.append(bone)
	_weights.append(weight)


## Convenience: a smooth blend between two bones, [param t] = 0 → [param a].
func blend(a: int, b: int, t: float) -> void:
	add(a, 1.0 - t)
	add(b, t)


## Multiplies every accumulated weight by [param factor] (to make room for
## extra influences added afterwards).
func scale_all(factor: float) -> void:
	for k in _weights.size():
		_weights[k] *= factor


## Adds the weights of a bone chain at arc length [param s]: [param chain]
## lists the bones in order, [param joints] the arc length where bone k hands
## over to bone k + 1 and [param blends] the half-width of each hand-over.
## The weights of the chain sum to [param scale].
func add_chain(s: float, chain: PackedInt32Array, joints: PackedFloat32Array,
		blends: PackedFloat32Array, scale: float = 1.0) -> void:
	var carry := scale
	for k in joints.size():
		var u := ModelPath.sstep(joints[k] - blends[k], joints[k] + blends[k], s)
		add(chain[k], carry * (1.0 - u))
		carry *= u
		if carry <= 0.0:
			return
	add(chain[chain.size() - 1], carry)


## Keeps the 4 strongest influences, normalises them and stores the result in
## [member ids] / [member w]. [param fallback_bone] is used when nothing was added.
func finish(fallback_bone: int = 0) -> void:
	var n := _bones.size()
	if n == 0:
		ids = Vector4i(fallback_bone, 0, 0, 0)
		w = Vector4(1.0, 0.0, 0.0, 0.0)
		return
	var top_b := PackedInt32Array([0, 0, 0, 0])
	var top_w := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for k in n:
		var wk := _weights[k]
		var bk := _bones[k]
		# Insertion into the sorted top-4 list.
		for slot in 4:
			if wk > top_w[slot]:
				for m in range(3, slot, -1):
					top_w[m] = top_w[m - 1]
					top_b[m] = top_b[m - 1]
				top_w[slot] = wk
				top_b[slot] = bk
				break
	var total := top_w[0] + top_w[1] + top_w[2] + top_w[3]
	if total <= 0.0:
		ids = Vector4i(fallback_bone, 0, 0, 0)
		w = Vector4(1.0, 0.0, 0.0, 0.0)
		return
	ids = Vector4i(top_b[0], top_b[1], top_b[2], top_b[3])
	w = Vector4(top_w[0], top_w[1], top_w[2], top_w[3]) / total
