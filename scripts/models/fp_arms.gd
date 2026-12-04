class_name FPArms
extends Node3D
## First-person arm (contract §7.4): a dirty right hand in a jacket sleeve that
## raises food to the mouth, takes three bites and lowers it again.
##
## Parented under the player camera: the origin is the camera and the arm works
## in front of it along -Z. Hidden while idle. The hand is skinned to a small
## skeleton (forearm, hand, three-joint fingers and thumb) posed procedurally:
## a food-specific grip curls the fingers around the item built with
## [FoodModels], the hand blends between "present" and "bite" poses solved so
## the bite point of the item meets the mouth, and the forearm trails towards
## the shoulder below the camera.

## Each bite moment (three per [method play_eat]).
signal bite
## The food has been lowered out of view.
signal eat_finished

## Default length of [method play_eat]; the timeline scales with the duration.
const DEFAULT_DURATION := 2.6
const _RAISE_END := 0.5 / 2.6
const _BITES_END := 2.1 / 2.6
const _BITES := 3

const _FINGER_NAMES: Array[String] = ["index", "middle", "ring", "pinky"]
const _KNUCKLES: Array[Vector3] = [Vector3(-0.029, 0.001, -0.09), Vector3(-0.009, 0.002, -0.094),
	Vector3(0.012, 0.001, -0.09), Vector3(0.031, -0.001, -0.08)]
const _SPLAY: Array[float] = [-0.06, -0.01, 0.04, 0.1]
const _LENGTHS: Array[Vector3] = [Vector3(0.045, 0.026, 0.023), Vector3(0.049, 0.029, 0.024),
	Vector3(0.046, 0.028, 0.023), Vector3(0.036, 0.021, 0.02)]
const _RADII: Array[float] = [0.0093, 0.0095, 0.009, 0.0078]
const _THUMB_BASE := Vector3(-0.02, -0.011, -0.016)
const _THUMB_DIR := Vector3(-0.55, -0.35, -0.76)
const _THUMB_LENGTHS := Vector3(0.046, 0.032, 0.028)
const _ELBOW := Vector3(0.0, 0.004, 0.27)
## Camera-space targets: where the food is shown and where it is bitten.
const _PRESENT_POINT := Vector3(0.035, -0.075, -0.27)
const _MOUTH_POINT := Vector3(0.0, -0.05, -0.085)
const _LOWERED_OFFSET := Vector3(0.2, -0.36, 0.08)
const _SHOULDER_DIR := Vector3(0.35, -0.5, 0.45)

var _rig: ModelRig
var _pose: ModelPose
var _skeleton: Skeleton3D
var _arm: MeshInstance3D
var _food: Node3D
var _food_id: StringName = &""
var _spill: Node3D
var _spill_vel := Vector3.ZERO
var _spill_age := -1.0
var _busy := false
var _time := 0.0
var _duration := DEFAULT_DURATION
var _bites_done := 0
var _yaw := 0.0
var _squeeze := 0.0
var _grip := PackedFloat32Array()
var _finger_axes: Array[Vector3] = []
var _thumb_axis := Vector3.ZERO


func _ready() -> void:
	_rig = FPArms._make_rig()
	_pose = _rig.make_pose()
	_skeleton = _rig.create_skeleton()
	add_child(_skeleton)
	_arm = MeshInstance3D.new()
	_arm.name = "Arm"
	_arm.mesh = FPArms._get_mesh()
	_arm.skin = _rig.create_skin()
	_arm.skeleton = NodePath("../Skeleton3D")
	_arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arm.custom_aabb = AABB(Vector3(-1.0, -1.0, -1.0), Vector3(2.0, 2.0, 2.0))
	add_child(_arm)
	for f in 4:
		_finger_axes.append(FPArms._finger_dir(f).cross(Vector3.DOWN).normalized())
	_thumb_axis = _THUMB_DIR.normalized().cross(Vector3.DOWN).normalized()
	_grip = FPArms._grip_for(&"")
	visible = false
	set_process(false)


## Raises [param food_id] (built with [method FoodModels.build]) to the mouth,
## takes three bites ([signal bite] each, the item visibly shrinking), lowers
## it and emits [signal eat_finished]. Ignored while already eating.
func play_eat(food_id: StringName, duration: float = DEFAULT_DURATION) -> void:
	if _busy:
		return
	_food_id = food_id
	_duration = maxf(duration, 0.6)
	_time = 0.0
	_bites_done = 0
	_squeeze = 0.0
	_yaw = _bite_yaw(0)
	_grip = FPArms._grip_for(food_id)
	_food = FoodModels.build(food_id)
	FPArms._disable_shadows(_food)
	add_child(_food)
	if food_id == FoodModels.CANNED_BEANS:
		_spill = FoodModels.build_spill()
		FPArms._disable_shadows(_spill)
		_spill.visible = false
		add_child(_spill)
	_spill_age = -1.0
	_busy = true
	visible = true
	set_process(true)
	_update(0.0)


## True while an eating animation is playing.
func is_busy() -> bool:
	return _busy


func _process(delta: float) -> void:
	_time += delta
	if _time >= _duration:
		_finish()
		return
	_update(delta)


func _update(delta: float) -> void:
	var u := _time / _duration
	var cycle := (_BITES_END - _RAISE_END) / float(_BITES)
	_squeeze = maxf(_squeeze - delta * 3.0, 0.0)
	# Bite moments that have passed (robust against long frames).
	if u >= _RAISE_END:
		var passed := clampi(int(floor((u - _RAISE_END) / cycle - 0.5)) + 1, 0, _BITES)
		while _bites_done < passed:
			_do_bite()
	var present := _present_xform()
	var hand := present
	if u < _RAISE_END:
		hand = FPArms._blend(_lowered(present), present, FPArms._ease(u / _RAISE_END))
	elif u < _BITES_END:
		var k := mini(int((u - _RAISE_END) / cycle), _BITES - 1)
		var v := (u - _RAISE_END) / cycle - float(k)
		if v < 0.45:
			_yaw = _bite_yaw(k)
			hand = FPArms._blend(present, _bite_xform(k), FPArms._ease(v / 0.45))
		elif v < 0.55:
			hand = _bite_xform(k)
			hand.origin += hand.basis * Vector3(0.0, 0.0, 0.0) + Vector3(0.0, 0.0, 0.012) * sin((v - 0.45) / 0.1 * PI)
		else:
			var w := FPArms._ease((v - 0.55) / 0.45)
			if k + 1 < _BITES:
				_yaw = lerp_angle(_bite_yaw(k), _bite_yaw(k + 1), w)
			hand = FPArms._blend(_bite_xform(k), present, w)
			hand.origin.y += 0.007 * sin(w * TAU)
	else:
		hand = FPArms._blend(present, _lowered(present), FPArms._ease((u - _BITES_END) / (1.0 - _BITES_END)))
	_apply(hand)
	_update_spill(delta)


func _do_bite() -> void:
	_bites_done += 1
	_squeeze = 1.0
	if _food != null:
		FoodModels.set_bites(_food, _bites_done)
		if _spill != null:
			_spill.position = _food.transform * Vector3(0.0, 0.112, 0.0)
			_spill.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0)
			_spill_vel = Vector3(randf_range(-0.05, 0.05), 0.2, 0.75)
			_spill_age = 0.0
			_spill.visible = true
	bite.emit()


func _update_spill(delta: float) -> void:
	if _spill == null or _spill_age < 0.0:
		return
	_spill_age += delta
	_spill_vel.y -= 3.2 * delta
	_spill.position += _spill_vel * delta
	_spill.rotate_x(delta * 9.0)
	if _spill_age > 0.4 or _spill.position.z > -0.04:
		_spill.visible = false
		_spill_age = -1.0


func _finish() -> void:
	_busy = false
	set_process(false)
	visible = false
	if _food != null:
		_food.queue_free()
		_food = null
	if _spill != null:
		_spill.queue_free()
		_spill = null
	eat_finished.emit()


# --- Poses ----------------------------------------------------------------------------

## Hand transform (camera space) that puts [param point] of the held item at
## [param target] with the hand oriented by [param basis].
func _solve_hand(point: Vector3, target: Vector3, basis: Basis) -> Transform3D:
	var held := _hold() * point
	return Transform3D(basis, target - basis * held)


func _present_xform() -> Transform3D:
	var b: Basis
	var ref := Vector3(0.0, 0.04, 0.0)
	match _food_id:
		FoodModels.CANNED_BEANS:
			b = FPArms._can_basis(Vector3(0.15, -0.95, -0.25), Vector3(-0.9, 0.1, 0.4))
			ref = Vector3(0.0, 0.055, 0.0)
		FoodModels.RATION:
			b = FPArms._hand_basis(Vector3(-0.3, -0.25, 0.92), Vector3(-0.35, 0.85, -0.35))
			ref = Vector3(0.02, 0.015, 0.0)
		_:
			b = FPArms._hand_basis(Vector3(-0.3, 0.45, 0.85), Vector3(-0.6, 0.7, -0.3))
	return _solve_hand(ref, _PRESENT_POINT, b)


func _bite_xform(k: int) -> Transform3D:
	var b: Basis
	match _food_id:
		FoodModels.CANNED_BEANS:
			b = FPArms._can_basis(Vector3(0.0, 0.45, -0.89), Vector3(-1.0, 0.0, 0.0))
		FoodModels.RATION:
			b = FPArms._hand_basis(Vector3(0.0, -0.42, 0.9), Vector3(-0.1, 0.9, 0.42))
		_:
			b = FPArms._hand_basis(Vector3(0.1, -0.1, 1.0), Vector3(-0.6, 0.8, 0.0))
	return _solve_hand(FoodModels.get_bite_point(_food_id, k), _MOUTH_POINT, b)


func _lowered(present: Transform3D) -> Transform3D:
	return Transform3D(present.basis * Basis(Vector3.RIGHT, 0.5), present.origin + _LOWERED_OFFSET)


## Item transform in hand space (the grip). The apple turns between bites so
## each new bite faces the mouth.
func _hold() -> Transform3D:
	match _food_id:
		FoodModels.CANNED_BEANS:
			return Transform3D(Basis(Vector3(0.0, 1.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0)),
					Vector3(0.053, -0.054, -0.07))
		FoodModels.RATION:
			return Transform3D(Basis(Vector3(0.0, 0.0, -1.0), Vector3(0.0, -1.0, 0.0), Vector3(-1.0, 0.0, 0.0)),
					Vector3(0.0, -0.017, -0.14))
		_:
			var b := Basis(Vector3(0.0, 0.0, 1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, -1.0, 0.0))
			return Transform3D(b * Basis(Vector3.UP, -_yaw), Vector3(0.032, -0.057, -0.08))


func _bite_yaw(k: int) -> float:
	if _food_id != FoodModels.APPLE:
		return 0.0
	var p := FoodModels.get_bite_point(_food_id, k)
	return atan2(p.x, p.z)


## Poses the skeleton for hand transform [param hand] (camera space).
func _apply(hand: Transform3D) -> void:
	var hb := hand.basis.orthonormalized()
	var fingers_dir := -hb.z
	var elbow_dir := (-fingers_dir * 0.6 + _SHOULDER_DIR.normalized() * 0.8).normalized()
	var bf := ModelPose.align(-_ELBOW.normalized(), Vector3.UP, -elbow_dir, hb.y)
	_pose.pos[0] = hand.origin + bf * _ELBOW
	_pose.rot[0] = bf.get_rotation_quaternion()
	_pose.rot[1] = (bf.inverse() * hb).get_rotation_quaternion()
	var sq := _squeeze * _squeeze
	for f in 4:
		for j in 3:
			_pose.rot[5 + f * 3 + j] = Quaternion(_finger_axes[f], deg_to_rad(_grip[f * 3 + j] + sq * 5.0))
	_pose.rot[2] = Quaternion(Vector3.UP, -deg_to_rad(_grip[13])) \
			* Quaternion(_thumb_axis, deg_to_rad(_grip[12] + sq * 4.0))
	_pose.rot[3] = Quaternion(_thumb_axis, deg_to_rad(_grip[14]))
	_pose.rot[4] = Quaternion(_thumb_axis, deg_to_rad(_grip[15]))
	_pose.apply(_skeleton)
	if _food != null:
		_food.transform = Transform3D(hb, hand.origin) * _hold()


## Finger curls (index…pinky, three joints each, degrees) followed by the thumb
## (flexion, adduction, two curls) for the grip on [param food_id].
static func _grip_for(food_id: StringName) -> PackedFloat32Array:
	match food_id:
		FoodModels.APPLE:
			return PackedFloat32Array([36, 40, 22, 40, 44, 24, 44, 46, 24, 50, 46, 22, 38, 12, 14, 20])
		FoodModels.CANNED_BEANS:
			return PackedFloat32Array([48, 62, 36, 52, 64, 38, 55, 64, 36, 60, 60, 32, 48, 8, 10, 22])
		FoodModels.RATION:
			return PackedFloat32Array([10, 14, 8, 10, 12, 8, 14, 14, 8, 20, 18, 10, 70, -12, 8, 6])
	return PackedFloat32Array([18, 26, 14, 22, 30, 16, 26, 32, 16, 30, 34, 18, 12, 0, 10, 12])


## Hand basis from the palm normal and the finger direction (camera space).
static func _hand_basis(palm: Vector3, fingers: Vector3) -> Basis:
	var p := palm.normalized()
	var f := (fingers - p * p.dot(fingers)).normalized()
	var y := -p
	var z := -f
	return Basis(y.cross(z), y, z)


## Hand basis for the can grip from the can's bottom direction (the hand's +X)
## and the palm normal.
static func _can_basis(bottom: Vector3, palm: Vector3) -> Basis:
	var x := bottom.normalized()
	var p := (palm - x * x.dot(palm)).normalized()
	return _hand_basis(p, x.cross(p))


static func _blend(a: Transform3D, b: Transform3D, t: float) -> Transform3D:
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), t)
	return Transform3D(Basis(q), a.origin.lerp(b.origin, t))


static func _ease(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func _disable_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_disable_shadows(c)


# --- Rig and mesh ---------------------------------------------------------------------

static func _finger_dir(f: int) -> Vector3:
	return Vector3(_SPLAY[f], -0.02, -1.0).normalized()


static func _make_rig() -> ModelRig:
	var rig := ModelRig.new()
	rig.add("forearm", "", _ELBOW)
	rig.add("hand", "forearm", Vector3.ZERO)
	var td := _THUMB_DIR.normalized()
	rig.add("thumb_1", "hand", _THUMB_BASE)
	rig.add("thumb_2", "thumb_1", _THUMB_BASE + td * _THUMB_LENGTHS.x)
	rig.add("thumb_3", "thumb_2", _THUMB_BASE + td * (_THUMB_LENGTHS.x + _THUMB_LENGTHS.y))
	for f in 4:
		var d := _finger_dir(f)
		var l := _LENGTHS[f]
		var n := _FINGER_NAMES[f]
		rig.add(n + "_1", "hand", _KNUCKLES[f])
		rig.add(n + "_2", n + "_1", _KNUCKLES[f] + d * l.x)
		rig.add(n + "_3", n + "_2", _KNUCKLES[f] + d * (l.x + l.y))
	return rig


static func _get_mesh() -> ArrayMesh:
	var mesh: ArrayMesh = ModelCache.fetch(&"fp_arm_mesh")
	if mesh != null:
		return mesh
	var skin := ModelSurface.new(true)
	var sw := ModelSkinWeights.new()
	_build_hand_body(skin, sw)
	for f in 4:
		_build_digit(skin, sw, f)
	_build_digit(skin, sw, 4)
	var sleeve := ModelSurface.new(true)
	_build_sleeve(sleeve)
	mesh = ArrayMesh.new()
	skin.commit(mesh, ModelMaterials.get_material(&"hand_skin"), "skin")
	sleeve.commit(mesh, ModelMaterials.get_material(&"sleeve"), "sleeve")
	ModelCache.store(&"fp_arm_mesh", mesh)
	return mesh


## Forearm, wrist and palm as one loft along -Z ending under the knuckles.
static func _build_hand_body(s: ModelSurface, sw: ModelSkinWeights) -> void:
	var zs := PackedFloat32Array([0.13, 0.1, 0.07, 0.045, 0.025, 0.01, -0.004, -0.018, -0.032,
		-0.046, -0.06, -0.072, -0.082, -0.09, -0.097, -0.102])
	var cols := 20
	var grid := ModelGrid.new(zs.size(), cols, true)
	for r in zs.size():
		var z := zs[r]
		var arm_t := ModelPath.sstep(0.02, 0.13, z)
		var palm := ModelPath.sstep(0.015, -0.03, z)
		var hw := lerpf(lerpf(0.0285, 0.033, arm_t), 0.042, ModelPath.sstep(0.0, -0.08, z))
		var top := lerpf(lerpf(0.019, 0.024, arm_t), 0.0115, palm)
		var bot := lerpf(lerpf(0.02, 0.026, arm_t), 0.0135, palm) + 0.0045 * ModelPath.bump(z, -0.045, 0.02) * palm
		var close := ModelPath.sstep(-0.086, -0.102, z)
		hw *= 1.0 - 0.22 * close
		top *= 1.0 - 0.88 * close
		bot *= 1.0 - 0.9 * close
		var ex := lerpf(1.0, 0.7, palm)
		var ey := lerpf(1.0, 0.85, palm)
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var sn := sin(th)
			var cs := cos(th)
			var x := hw * signf(sn) * pow(absf(sn), ex)
			var y := (top if cs >= 0.0 else bot) * signf(cs) * pow(absf(cs), ey)
			if cs > 0.0:
				var kn := 0.0
				var tendon := 0.0
				for f in 4:
					kn += ModelPath.bump(x, _KNUCKLES[f].x, 0.0055)
					var tx := lerpf(_KNUCKLES[f].x * 0.3, _KNUCKLES[f].x, ModelPath.sstep(0.0, -0.085, z))
					tendon += ModelPath.bump(x, tx, 0.0025)
				y += cs * (0.0032 * kn * ModelPath.bump(z, -0.086, 0.008) + 0.0007 * tendon * palm * (1.0 - close))
			# Wrist bones and the soft heel of the palm.
			y += 0.0015 * ModelPath.bump(z, 0.004, 0.008) * cs
			var p := Vector3(x, y, z)
			var i := grid.index(r, c)
			grid.positions[i] = p
			sw.clear()
			var arm := ModelPath.sstep(-0.006, 0.03, z)
			sw.add(0, arm)
			var hand := 1.0 - arm
			var fing := ModelPath.sstep(-0.07, -0.098, z) * 0.6
			var prox := PackedFloat32Array()
			var tot := 0.0
			for f in 4:
				var pr := ModelPath.bump(x, _KNUCKLES[f].x, 0.011)
				prox.append(pr)
				tot += pr
			sw.add(1, hand * (1.0 - fing))
			if tot > 1e-4:
				for f in 4:
					sw.add(5 + f * 3, hand * fing * prox[f] / tot)
			else:
				sw.add(1, hand * fing)
			sw.finish(1)
			grid.set_skin(r, c, sw.ids, sw.w)
			grid.colors[i] = _skin_color(p, cs, 0.0)
		grid.row_v[r] = -z
	grid.u_length = 0.17
	grid.bake_concavity(0.35, 150.0)
	grid.emit(s)


## Finger [param f] (0..3 index…pinky) or the thumb ([param f] = 4).
static func _build_digit(s: ModelSurface, sw: ModelSkinWeights, f: int) -> void:
	var thumb := f == 4
	var d := _THUMB_DIR.normalized() if thumb else _finger_dir(f)
	var l := _THUMB_LENGTHS if thumb else _LENGTHS[f]
	var base := 0.012 if thumb else 0.014
	var start := (_THUMB_BASE if thumb else _KNUCKLES[f]) - d * base
	var j1 := base
	var j2 := base + l.x
	var j3 := j2 + l.y
	var total := j3 + l.z
	var rad := 0.0102 if thumb else _RADII[f]
	var cap := rad * 0.8
	var path := ModelPath.new(PackedVector3Array([start, start + d * total]), 1)
	var rows := PackedFloat32Array()
	var n := ceili((total - cap) / 0.0055)
	for k in n + 1:
		rows.append((total - cap) * float(k) / float(n))
	rows.append_array(PackedFloat32Array([total - cap * 0.55, total - cap * 0.2, total]))
	var front := Vector3(-0.7, 0.7, 0.0) if thumb else Vector3.UP
	var cols := 10
	var grid := ModelShapes.sweep(path, rows, cols, front, func(sv: float, th: float) -> Vector2:
		var r := rad * lerpf(1.0, 0.82, sv / total)
		if thumb:
			r = lerpf(0.0165, rad, ModelPath.sstep(0.0, j2, sv)) * lerpf(1.0, 0.86, ModelPath.sstep(j2, total, sv))
		r *= 1.0 + 0.05 * ModelPath.bump(sv, j2, 0.004) + 0.045 * ModelPath.bump(sv, j3, 0.0035)
		r *= ModelShapes.cap_factor(sv, total, cap)
		var rx := r * (0.86 if cos(th) >= 0.0 else 0.98)
		return Vector2(rx, r))
	var chain := PackedInt32Array([1, 2, 3, 4]) if thumb else PackedInt32Array([1, 5 + f * 3, 6 + f * 3, 7 + f * 3])
	var joints := PackedFloat32Array([j1 + 0.01, j2, j3]) if thumb else PackedFloat32Array([j1, j2, j3])
	var blends := PackedFloat32Array([0.012, 0.006, 0.005]) if thumb else PackedFloat32Array([0.006, 0.0045, 0.004])
	for r in rows.size():
		var sv := rows[r]
		sw.clear()
		sw.add_chain(sv, chain, joints, blends)
		sw.finish(chain[1])
		var nail := ModelPath.sstep(total - 0.015, total - 0.012, sv) * (1.0 - ModelPath.sstep(total - 0.0035, total - 0.0012, sv))
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var i := grid.index(r, c)
			grid.set_skin(r, c, sw.ids, sw.w)
			var dorsal := cos(th)
			var col := _skin_color(grid.positions[i], dorsal, ModelPath.sstep(total - 0.02, total, sv))
			col.a = nail * ModelPath.sstep(0.35, 0.65, dorsal)
			grid.colors[i] = col
	grid.bake_concavity(0.3, 220.0)
	grid.emit(s)


## Jacket sleeve with a cuff and a folded inner lip, rigid to the forearm.
static func _build_sleeve(s: ModelSurface) -> void:
	var prof := PackedVector2Array([Vector2(0.06, 0.0), Vector2(0.058, 0.08), Vector2(0.055, 0.17),
		Vector2(0.052, 0.25), Vector2(0.05, 0.33), Vector2(0.048, 0.4), Vector2(0.0475, 0.428),
		Vector2(0.0497, 0.436), Vector2(0.0502, 0.468), Vector2(0.0496, 0.479), Vector2(0.0475, 0.4838),
		Vector2(0.0447, 0.4812), Vector2(0.0432, 0.47), Vector2(0.0422, 0.44)])
	var xform := Transform3D(ModelShapes.basis_y(Vector3.FORWARD, Vector3.UP), Vector3(0.0, 0.006, 0.52))
	var cols := 18
	var grid := ModelShapes.lathe(prof, cols, xform)
	var inv := xform.affine_inverse()
	for r in prof.size():
		var y := prof[r].y
		var body := 1.0 - ModelPath.sstep(0.4, 0.428, y)
		var inner := r >= 11
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var i := grid.index(r, c)
			var local := inv * grid.positions[i]
			var radial := Vector2(local.x, local.z)
			var rr := radial.length()
			# Folds and a slight sag of the fabric.
			var fold := 0.0028 * sin(3.0 * th + y * 22.0) + 0.0016 * sin(7.0 * th - y * 41.0) \
					+ 0.002 * sin(5.0 * th + y * 63.0) * ModelPath.bump(y, 0.3, 0.08)
			rr += fold * body
			radial = radial.normalized() * rr
			local.x = radial.x
			local.z = radial.y - 0.003 * body * maxf(-cos(th), 0.0)
			grid.positions[i] = xform * local
			var ao := 0.3 if inner else 1.0 - 0.25 * ModelPath.bump(fold * body, -0.004, 0.002)
			var dirt := 0.35 + 0.4 * ModelPath.bump(y, 0.46, 0.03) + 0.2 * sin(th * 2.0 + y * 9.0)
			grid.colors[i] = Color(ao, clampf(dirt, 0.0, 1.0), 0.0)
	grid.bake_concavity(0.4, 60.0)
	grid.emit(s)


## Skin colour masks: r cavity, g tone, b dirt, a nail.
static func _skin_color(p: Vector3, dorsal: float, tip: float) -> Color:
	var tone := 0.45 + 0.12 * sin(p.x * 190.0 + p.z * 70.0) + 0.1 * dorsal
	var dirt := 0.42 + 0.18 * sin(p.x * 260.0 - p.z * 150.0 + p.y * 300.0) + 0.25 * tip + 0.12 * maxf(dorsal, 0.0)
	return Color(1.0, clampf(tone, 0.0, 1.0), clampf(dirt, 0.0, 1.0), 0.0)
