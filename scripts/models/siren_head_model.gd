class_name SirenHeadModel
extends Node3D
## Siren Head: a twelve-metre, emaciated, mummified humanoid whose neck is a
## crooked pole carrying two rusted megaphone sirens.
##
## The model builds its rig and skinned mesh procedurally in [method _ready]
## (the mesh is cached process-wide, so later instances are instant) and
## animates itself procedurally every frame: breathing, twitches, a heavy
## bipedal walk and a spider-like quadruped sprint with world-locked hand/foot
## planting, smooth posture blends, a slow creepy look-at, a scream and a grab.
## It never moves its own root: the owner moves/rotates this node (or a
## parent) and reports the ground speed with [method set_move_speed].
## The model faces -Z; its right hand is +X.

## A foot (or, while crawling, a hand) planted on the ground.
## strength is 1.0 for upright steps and 0.55 for crawl plants.
signal footstep(world_position: Vector3, strength: float)

enum Mode { IDLE, WALK, CRAWL }

## Approximate total height including the sirens, in metres.
const HEIGHT := 12.0

const _BLEND_TIME := 0.8
# A root move per frame beyond _JUMP_DISTANCE + _JUMP_SPEED * dt (faster than
# any gait), or a turn beyond _JUMP_TURN radians, is a jump: both feet re-plant.
const _JUMP_DISTANCE := 2.0
const _JUMP_SPEED := 30.0
const _JUMP_TURN := 1.6
const _SCREAM_ATTACK := 0.25
const _SCREAM_RELEASE := 0.45
const _GRAB_TIME := 1.4
const _GRAB_HOLD := 1.6
const _GRAB_RELEASE := 0.6
const _UPRIGHT_HOME := [Vector3(0.62, 0.0, 0.0), Vector3(-0.62, 0.0, 0.0)]
const _QUAD_FOOT_HOME := [Vector3(0.78, 0.0, 1.35), Vector3(-0.78, 0.0, 1.35)]
const _QUAD_HAND_HOME := [Vector3(2.35, 0.0, -3.25), Vector3(-2.35, 0.0, -3.25)]



## One foot or hand that can be planted on the ground (world space).
class Limb:
	var is_hand := false
	var side := 0
	var lat := 1.0
	var active := false
	var planted := true
	var swinging := false
	var plant := Vector3.ZERO
	var plant_basis := Basis.IDENTITY
	var lift_from := Vector3.ZERO
	var lift_basis := Basis.IDENTITY
	var target := Vector3.ZERO
	var current := Vector3.ZERO
	var swing_s := 0.0


var _rig: ModelSirenHeadRig
var _skeleton: Skeleton3D
var _body: MeshInstance3D
var _pose: ModelPose
var _sockets: Array[Node3D] = []
var _limbs: Array[Limb] = []
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()

var _mode: int = Mode.IDLE
var _speed := 0.0
var _ground_sampler := Callable()
var _idle_sway := 0.0
var _time := 0.0

var _quad := 0.0
var _q := 0.0
var _phase := 0.0
var _freq := 0.0
var _duty := 0.62

var _vel := Vector3.ZERO
var _yaw_rate := 0.0
var _prev_origin := Vector3.ZERO
var _prev_basis := Basis.IDENTITY

var _look_target := Vector3.ZERO
var _look_weight_target := 0.0
var _look_weight := 0.0
var _look_yaw := 0.0
var _look_pitch := 0.0

var _pole_ang := Vector2.ZERO
var _pole_vel := Vector2.ZERO
var _prev_neck := Vector3.ZERO
var _prev_neck_vel := Vector3.ZERO
var _neck_tracked := false

var _twitch_timer := 4.0
var _twitch_t := 10.0
var _twitch_hold := 0.4
var _twitch_rot := Vector3.ZERO

var _scream_t := 1e9
var _scream_dur := 0.0
var _grab_t := 1e9
var _grab_target := Vector3.ZERO
var _grab_side := 0

var _finger_curl := PackedFloat32Array()
var _finger_target := PackedFloat32Array()
var _finger_timer := PackedFloat32Array()

# Bone indices.
var _b := {}
## Per side: thigh, shin, foot, toes, clavicle, upper arm, forearm, hand.
var _side_bones: Array[PackedInt32Array] = []
## Per side: 5 fingers × 3 bones (thumb first).
var _finger_bones: Array[PackedInt32Array] = []
var _b_hips := 0
var _b_spine1 := 0
var _b_spine2 := 0
var _b_chest := 0
var _b_ribs := 0
var _b_belly := 0
var _b_neck := 0
var _b_pole1 := 0
var _b_pole2 := 0
var _b_mount := 0
var _b_siren_up := 0
var _b_siren_lo := 0

# Rest geometry used by the IK.
var _leg_len := PackedFloat32Array()
var _arm_len := PackedFloat32Array()
var _rest_dirs := {}
var _ankle_height := 0.45


func _ready() -> void:
	process_priority = 100
	_rng.seed = hash(get_instance_id())
	_noise.frequency = 1.0
	_noise.seed = _rng.randi()
	_build()
	_reset_limbs()


# --- Public API -----------------------------------------------------------------------

## Switches between [enum Mode] values. Upright and quadruped postures blend
## over about 0.8 s.
func set_mode(mode: int) -> void:
	_mode = clampi(mode, Mode.IDLE, Mode.CRAWL)


## Current [enum Mode].
func get_mode() -> int:
	return _mode


## Ground speed of the root in m/s; the gait cadence follows it (0 = still).
func set_move_speed(speed_mps: float) -> void:
	_speed = maxf(speed_mps, 0.0)


## Turns the pole and sirens towards [param world_pos]. [param weight] 0 = neutral.
func set_look_target(world_pos: Vector3, weight: float = 1.0) -> void:
	_look_target = world_pos
	_look_weight_target = clampf(weight, 0.0, 1.0)


## func(x: float, z: float) -> float returning the ground height for planting.
func set_ground_sampler(sampler: Callable) -> void:
	_ground_sampler = sampler
	for limb in _limbs:
		limb.plant.y = _ground(limb.plant.x, limb.plant.z)
		if not limb.swinging:
			limb.current = limb.plant


## Extra eerie sway (0..1), e.g. for the main menu.
func set_idle_sway(amount: float) -> void:
	_idle_sway = clampf(amount, 0.0, 1.0)


## Sirens shake, the pole tilts back, arms spread, the chest heaves.
func play_scream(duration: float = 2.5) -> void:
	_scream_dur = maxf(duration, _SCREAM_ATTACK + _SCREAM_RELEASE)
	_scream_t = 0.0
	_pole_vel += Vector2(-2.5, _rng.randf_range(-1.0, 1.0))


## Rises (if crawling), reaches for [param target_world_pos] with the nearer
## arm and closes the fingers (~1.4 s), then holds and slowly relaxes.
func play_grab(target_world_pos: Vector3) -> void:
	_grab_target = target_world_pos
	_grab_t = 0.0
	var local := global_transform.affine_inverse() * target_world_pos
	_grab_side = 0 if local.x >= 0.0 else 1


## The two siren mouth sockets (upper, lower); -Z points out of each bell.
func get_siren_sockets() -> Array[Node3D]:
	return _sockets


## World point between the two sirens.
func get_head_position() -> Vector3:
	return _bone_world(_b_mount, Vector3(-0.02, 0.75, -0.15))


## World position of the middle of the ribcage.
func get_chest_position() -> Vector3:
	return _bone_world(_b_ribs, Vector3(0.0, 0.0, -0.2))


## World position of the hand used by the current/last grab (addition to the
## contract, useful for kill-sequence cameras).
func get_grab_hand_position() -> Vector3:
	return _bone_world(_b["hand" + ModelSirenHeadRig.SIDES[_grab_side]], Vector3(0.0, -0.45, 0.0))


# --- Building -------------------------------------------------------------------------

func _build() -> void:
	_rig = SirenHeadModel._get_rig()
	_skeleton = _rig.create_skeleton()
	add_child(_skeleton)
	_body = MeshInstance3D.new()
	_body.name = "Body"
	_body.mesh = SirenHeadModel._get_mesh()
	_body.skin = ModelCache.fetch(&"siren_head_skin")
	_skeleton.add_child(_body)
	_body.skeleton = NodePath("..")
	_body.custom_aabb = AABB(Vector3(-7.5, -1.0, -10.0), Vector3(15.0, 14.5, 17.0))
	for i in _rig.bone_count():
		_b[_rig.names[i]] = i
	_b_hips = _rig.bone("hips")
	_b_spine1 = _rig.bone("spine_1")
	_b_spine2 = _rig.bone("spine_2")
	_b_chest = _rig.bone("chest")
	_b_ribs = _rig.bone("ribs")
	_b_belly = _rig.bone("belly")
	_b_neck = _rig.bone("neck")
	_b_pole1 = _rig.bone("pole_1")
	_b_pole2 = _rig.bone("pole_2")
	_b_mount = _rig.bone("siren_mount")
	_b_siren_up = _rig.bone("siren_upper")
	_b_siren_lo = _rig.bone("siren_lower")
	for side in 2:
		var sfx := ModelSirenHeadRig.SIDES[side]
		var sb := PackedInt32Array()
		for bone_name in ["thigh", "shin", "foot", "toes", "clavicle", "upper_arm", "forearm", "hand"]:
			sb.append(_rig.bone(bone_name + sfx))
		_side_bones.append(sb)
		var fb := PackedInt32Array()
		for finger in ModelSirenHeadRig.FINGERS:
			for k in 3:
				fb.append(_rig.bone("%s_%d%s" % [finger, k + 1, sfx]))
		_finger_bones.append(fb)
	var rest_local := PackedVector3Array()
	for i in _rig.bone_count():
		var p := _rig.parents[i]
		rest_local.append(_rig.joints[i] - (_rig.joints[p] if p >= 0 else Vector3.ZERO))
	_pose = ModelPose.new(_rig.parents, rest_local)
	for upper: bool in [true, false]:
		var bone_name := "siren_upper" if upper else "siren_lower"
		var att := BoneAttachment3D.new()
		att.name = "Attach_" + bone_name
		att.bone_name = bone_name
		_skeleton.add_child(att)
		var socket := Node3D.new()
		socket.name = "SirenSocketUpper" if upper else "SirenSocketLower"
		var mouth := ModelSirenParts.mouth_transform(upper)
		socket.transform = Transform3D(mouth.basis, mouth.origin - _rig.joint(bone_name))
		att.add_child(socket)
		_sockets.append(socket)
	_cache_rest_geometry()
	_finger_curl.resize(10)
	_finger_target.resize(10)
	_finger_timer.resize(10)
	for i in 10:
		_finger_curl[i] = 0.1
		_finger_target[i] = 0.1
		_finger_timer[i] = _rng.randf_range(0.2, 2.0)


static func _get_rig() -> ModelSirenHeadRig:
	var rig: ModelSirenHeadRig = ModelCache.fetch(&"siren_head_rig")
	if rig == null:
		rig = ModelSirenHeadRig.new()
		ModelCache.store(&"siren_head_rig", rig)
	return rig


## Builds (once per process) the skinned mesh: flesh, pole, sirens, teeth, cables.
static func _get_mesh() -> ArrayMesh:
	var cached: ArrayMesh = ModelCache.fetch(&"siren_head_mesh")
	if cached != null:
		return cached
	var rig := SirenHeadModel._get_rig()
	var flesh := ModelSurface.new(true)
	ModelSirenHeadBody.new(rig, flesh).build()
	var parts := ModelSirenParts.new(rig)
	var pole := ModelSurface.new(true)
	parts.build_pole(pole)
	var metal := ModelSurface.new(true)
	var teeth := ModelSurface.new(true)
	parts.build_siren(metal, teeth, true)
	parts.build_siren(metal, teeth, false)
	var cables := ModelSurface.new(true)
	parts.build_cables(cables)
	var mesh := ArrayMesh.new()
	flesh.commit(mesh, ModelMaterials.get_material(&"siren_flesh"), "flesh")
	pole.commit(mesh, ModelMaterials.get_material(&"siren_pole"), "pole")
	metal.commit(mesh, ModelMaterials.get_material(&"siren_metal"), "sirens")
	teeth.commit(mesh, ModelMaterials.get_material(&"siren_teeth"), "teeth")
	cables.commit(mesh, ModelMaterials.get_material(&"cable"), "cables")
	ModelCache.store(&"siren_head_mesh", mesh)
	ModelCache.store(&"siren_head_skin", rig.create_skin())
	return mesh


func _cache_rest_geometry() -> void:
	for side in 2:
		var sfx := ModelSirenHeadRig.SIDES[side]
		var hip := _rig.joint("thigh" + sfx)
		var knee := _rig.joint("shin" + sfx)
		var ankle := _rig.joint("foot" + sfx)
		_leg_len.append(hip.distance_to(knee))
		_leg_len.append(knee.distance_to(ankle))
		_rest_dirs["thigh" + sfx] = (knee - hip).normalized()
		_rest_dirs["shin" + sfx] = (ankle - knee).normalized()
		_rest_dirs["knee" + sfx] = ModelPose.bend_direction(hip, knee, ankle, Vector3.FORWARD)
		var sh := _rig.joint("upper_arm" + sfx)
		var el := _rig.joint("forearm" + sfx)
		var wr := _rig.joint("hand" + sfx)
		_arm_len.append(sh.distance_to(el))
		_arm_len.append(el.distance_to(wr))
		_rest_dirs["upper_arm" + sfx] = (el - sh).normalized()
		_rest_dirs["forearm" + sfx] = (wr - el).normalized()
		_rest_dirs["elbow" + sfx] = ModelPose.bend_direction(sh, el, wr, Vector3.BACK)
		_rest_dirs["fingers" + sfx] = (_rig.point("middle_tip" + sfx) - wr).normalized()
	_ankle_height = _rig.joint("foot_r").y


func _reset_limbs() -> void:
	_limbs.clear()
	for k in 4:
		var limb := Limb.new()
		limb.is_hand = k >= 2
		limb.side = k % 2
		limb.lat = 1.0 if limb.side == 0 else -1.0
		limb.active = not limb.is_hand
		var home := _home_world(limb, 0.0)
		limb.plant = home
		limb.current = home
		limb.plant_basis = global_transform.basis
		limb.lift_basis = global_transform.basis
		_limbs.append(limb)
	# A later jump of the root (even before the first frame, e.g. the menu
	# placing it right after it was added) is measured from here.
	_prev_origin = global_transform.origin
	_prev_basis = global_transform.basis
	_neck_tracked = false


# --- Per-frame update --------------------------------------------------------------------

func _process(delta: float) -> void:
	if _pose == null:
		return
	var dt := clampf(delta, 0.0001, 0.1)
	_time += dt
	_update_motion(dt)
	_update_states(dt)
	_advance_gait(dt)
	_compose_pose(dt)
	_pose.apply(_skeleton)


func _update_motion(dt: float) -> void:
	var xf := global_transform
	var moved := xf.origin - _prev_origin
	var f0 := -_prev_basis.z
	var f1 := -xf.basis.z
	var yaw_delta := atan2(f0.cross(f1).y, f0.dot(f1))
	if moved.length() > _JUMP_DISTANCE + _JUMP_SPEED * dt or absf(yaw_delta) > _JUMP_TURN:
		# The root jumped (placed in the menu, at a reveal point, a hidden
		# relocation): stand on both feet at the new place at once instead of
		# stepping over from the old one.
		_reset_limbs()
		_vel = Vector3.ZERO
		_yaw_rate = 0.0
	else:
		var k := 1.0 - exp(-dt * 6.0)
		_vel = _vel.lerp(moved / dt, k)
		_yaw_rate = lerpf(_yaw_rate, yaw_delta / dt, k)
	_prev_origin = xf.origin
	_prev_basis = xf.basis


func _update_states(dt: float) -> void:
	var target := 1.0 if _mode == Mode.CRAWL and _grab_envelope() <= 0.0 else 0.0
	_quad = move_toward(_quad, target, dt / _BLEND_TIME)
	_q = _quad * _quad * (3.0 - 2.0 * _quad)
	_scream_t += dt
	_grab_t += dt
	# Look-at: slow, creepy, rate-limited head turn.
	_look_weight = move_toward(_look_weight, _look_weight_target, dt * 0.8)
	# Twitches every 3-8 s (more often with idle sway).
	_twitch_timer -= dt * (1.0 + _idle_sway * 0.6)
	_twitch_t += dt
	if _twitch_timer <= 0.0:
		_twitch_timer = _rng.randf_range(3.0, 8.0)
		_twitch_t = 0.0
		_twitch_hold = _rng.randf_range(0.15, 0.6)
		_twitch_rot = Vector3(_rng.randf_range(-0.25, 0.2), _rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.45, 0.45))
		_pole_vel += Vector2(_rng.randf_range(-2.0, 2.0), _rng.randf_range(-2.5, 2.5))
		for i in 10:
			_finger_target[i] = _rng.randf_range(-0.1, 0.7)
	# Finger twitch targets.
	for i in 10:
		_finger_timer[i] -= dt
		if _finger_timer[i] <= 0.0:
			_finger_timer[i] = _rng.randf_range(0.3, 2.2)
			_finger_target[i] = _rng.randf_range(0.0, 0.35) + 0.15 * ModelPath.sstep(0.5, 3.0, _speed)
		var rate := 14.0 if absf(_finger_target[i] - _finger_curl[i]) > 0.2 else 4.0
		_finger_curl[i] = lerpf(_finger_curl[i], _finger_target[i], 1.0 - exp(-dt * rate))


func _scream_envelope() -> float:
	if _scream_t >= _scream_dur:
		return 0.0
	var a := ModelPath.sstep(0.0, _SCREAM_ATTACK, _scream_t)
	var r := 1.0 - ModelPath.sstep(_scream_dur - _SCREAM_RELEASE, _scream_dur, _scream_t)
	return a * r


func _grab_envelope() -> float:
	var end := _GRAB_TIME + _GRAB_HOLD + _GRAB_RELEASE
	if _grab_t >= end:
		return 0.0
	return ModelPath.sstep(0.0, 0.55, _grab_t) * (1.0 - ModelPath.sstep(_GRAB_TIME + _GRAB_HOLD, end, _grab_t))


# --- Gait ---------------------------------------------------------------------------------

func _advance_gait(dt: float) -> void:
	var v := _speed
	var q := _q
	var cycle_up := 2.0 * clampf(2.6 + 0.47 * v, 3.0, 4.2)
	var cycle_q := clampf(2.6 + 0.3 * v, 2.8, 5.0)
	var cycle := lerpf(cycle_up, cycle_q, q)
	var moving := v > 0.05
	_freq = v / cycle
	for limb in _limbs:
		var was_active := limb.active
		limb.active = (not limb.is_hand) or (q > 0.5 and not (_grab_envelope() > 0.0 and limb.side == _grab_side))
		if limb.active and not was_active:
			limb.planted = true
			limb.swinging = false
			limb.plant = _home_world(limb, 0.0)
			limb.plant_basis = global_transform.basis
	if not moving:
		_freq = lerpf(0.33, 0.9, q) if _needs_settle() else 0.0
	_duty = lerpf(0.62, lerpf(0.6, 0.38, ModelPath.sstep(2.0, 7.0, v)), q)
	_phase = fposmod(_phase + _freq * dt, 1.0)
	var settle_freq := maxf(_freq, 0.05)
	var strength := 0.55 if q > 0.5 else 1.0
	for limb in _limbs:
		if not limb.active:
			continue
		var p := fposmod(_phase - _limb_offset(limb, v, q), 1.0)
		var in_swing := p >= _duty and _freq > 0.0
		if in_swing:
			if limb.planted and not limb.swinging:
				var far := limb.plant.distance_to(_home_world(limb, 0.0)) > lerpf(0.45, 0.8, q)
				if moving or far:
					limb.swinging = true
					limb.planted = false
					limb.lift_from = limb.plant
					limb.lift_basis = limb.plant_basis
			if limb.swinging:
				var s := clampf((p - _duty) / (1.0 - _duty), 0.0, 1.0)
				var remaining := (1.0 - s) * (1.0 - _duty) / settle_freq
				var stance := _duty / settle_freq
				limb.target = _home_world(limb, remaining + stance * 0.5)
				limb.swing_s = s
				limb.current = _swing_point(limb, s)
				continue
		if limb.swinging:
			limb.swinging = false
			limb.planted = true
			limb.plant = limb.target
			limb.plant_basis = global_transform.basis
			footstep.emit(limb.plant, strength)
		limb.current = limb.plant


func _needs_settle() -> bool:
	for limb in _limbs:
		if not limb.active:
			continue
		if limb.swinging:
			return true
		if limb.plant.distance_to(_home_world(limb, 0.0)) > lerpf(0.45, 0.8, _q):
			return true
	return false


func _limb_offset(limb: Limb, v: float, q: float) -> float:
	var g := ModelPath.sstep(3.0, 7.0, v)
	var up_off := 0.0
	var quad_off := 0.0
	if limb.is_hand:
		up_off = 0.25 if limb.side == 1 else 0.75
		quad_off = lerpf(up_off, 0.5 if limb.side == 1 else 0.62, g)
	else:
		up_off = 0.0 if limb.side == 1 else 0.5
		quad_off = lerpf(up_off, 0.0 if limb.side == 1 else 0.12, g)
	return lerpf(up_off, quad_off, q)


## Where [param limb] should be planted [param ahead] seconds from now (world).
func _home_world(limb: Limb, ahead: float) -> Vector3:
	var local: Vector3
	if limb.is_hand:
		local = _QUAD_HAND_HOME[limb.side]
	else:
		local = (_UPRIGHT_HOME[limb.side] as Vector3).lerp(_QUAD_FOOT_HOME[limb.side], _q)
	var xf := global_transform
	var offset := Basis(Vector3.UP, _yaw_rate * ahead) * (xf.basis * local)
	var p := xf.origin + _vel * ahead + offset
	p.y = _ground(p.x, p.z)
	return p


func _ground(x: float, z: float) -> float:
	if _ground_sampler.is_valid():
		return float(_ground_sampler.call(x, z))
	return global_position.y


func _swing_point(limb: Limb, s: float) -> Vector3:
	var q := _q
	var lift := lerpf(lerpf(0.35, 0.8, ModelPath.sstep(0.3, 2.0, _speed)), 0.95 if limb.is_hand else 0.7, q)
	var h := lerpf(s * s * (3.0 - 2.0 * s), 1.0 - pow(1.0 - s, 2.2), q)
	var p := limb.lift_from.lerp(limb.target, h)
	p.y += lift * lerpf(sin(PI * s), sin(PI * pow(s, 0.7)), q)
	return p


# --- Pose composition ----------------------------------------------------------------------

func _compose_pose(dt: float) -> void:
	var q := _q
	var v := _speed
	var m := ModelPath.sstep(0.2, 2.0, v) * (1.0 - q)
	var mq := ModelPath.sstep(0.5, 6.0, v) * q
	var ph := TAU * _phase
	var scream := _scream_envelope()
	var grab := _grab_envelope()
	var sway := _idle_sway
	var breath := sin(_time * TAU * lerpf(0.22, 1.4, scream))
	var t := _time
	_pose.reset()

	# Pelvis: bob, sway, hunch; drops and tips forward for the crawl.
	var up_pos := Vector3(-0.13 * m * sin(ph) + 0.1 * sway * sin(t * 0.37),
			-0.14 * m * (0.5 + 0.5 * cos(2.0 * ph)) - 0.05 * sway * (0.5 + 0.5 * sin(t * 0.29)), 0.0)
	var quad_pos := Vector3(0.0, 4.05 - 5.05 + 0.12 * mq * sin(2.0 * ph), 1.15)
	var hips_rest := _pose.rest[_b_hips]
	_pose.pos[_b_hips] = hips_rest + up_pos.lerp(quad_pos, q)
	var up_rot := Quaternion(Vector3.UP, 0.07 * m * sin(ph)) * Quaternion(Vector3.FORWARD, 0.04 * m * sin(ph) + 0.03 * sway * sin(t * 0.23)) \
			* Quaternion(Vector3.RIGHT, -0.05 - 0.05 * m)
	var quad_rot := Quaternion(Vector3.RIGHT, -1.45 + 0.06 * mq * sin(ph)) * Quaternion(Vector3.FORWARD, 0.05 * mq * sin(ph + 1.0))
	_pose.rot[_b_hips] = up_rot.slerp(quad_rot, q)

	# Spine: forward hunch, counter-rotation, gallop flexion, scream arch, jitter.
	var jitter := mq * 0.03
	var jx := _noise.get_noise_2d(t * 9.0, 1.0) * jitter
	var jy := _noise.get_noise_2d(t * 9.0, 7.0) * jitter
	_pose.rot[_b_spine1] = Quaternion(Vector3.RIGHT, lerpf(-0.04 - 0.03 * m, -0.08 + 0.08 * mq * sin(ph - 0.6), q) + 0.06 * scream + jx) \
			* Quaternion(Vector3.UP, -0.04 * m * sin(ph))
	_pose.rot[_b_spine2] = Quaternion(Vector3.RIGHT, lerpf(-0.05 - 0.04 * m, -0.05, q) + 0.08 * scream + 0.02 * breath) \
			* Quaternion(Vector3.FORWARD, 0.03 * sway * sin(t * 0.31) + jy)
	_pose.rot[_b_chest] = Quaternion(Vector3.RIGHT, lerpf(-0.06, 0.08, q) + 0.08 * scream + 0.015 * breath) \
			* Quaternion(Vector3.UP, -0.05 * m * sin(ph))
	# Lean towards a grab target.
	if grab > 0.0:
		var gl := (_skeleton_inverse() * _grab_target)
		var to := gl - Vector3(0.0, 7.0, 0.0)
		var lean := clampf((to.length() - 5.0) / 3.0, 0.0, 1.0) * 0.35 * grab
		var yaw := atan2(-to.x, -to.z) * 0.25 * grab
		_pose.rot[_b_spine2] = _pose.rot[_b_spine2] * Quaternion(Vector3.RIGHT, -lean) * Quaternion(Vector3.UP, yaw)
	# Breathing: ribcage swells, belly sucks in.
	var heave := 0.03 * breath + 0.05 * scream * breath
	_pose.scl[_b_ribs] = Vector3(1.0 + heave, 1.0 + heave * 0.4, 1.0 + heave * 1.3)
	_pose.scl[_b_belly] = Vector3(1.0 - heave * 0.4, 1.0, 1.0 - heave * 1.4)
	_pose.update_globals()

	_compose_pole(dt, q, scream, sway, t)
	_pose.update_globals()
	_compose_legs(q)
	_compose_arms(q, m, ph, scream, grab, sway, breath)


func _compose_pole(dt: float, q: float, scream: float, sway: float, t: float) -> void:
	# Spring/damper secondary motion driven by the neck base acceleration.
	var neck_w := global_transform * _pose.glob[_b_neck].origin
	var vel := Vector3.ZERO
	var acc := Vector3.ZERO
	if _neck_tracked:
		vel = (neck_w - _prev_neck) / dt
		acc = ((vel - _prev_neck_vel) / dt).limit_length(40.0)
	_neck_tracked = true
	_prev_neck = neck_w
	_prev_neck_vel = vel
	var a_local := global_transform.basis.inverse() * acc
	# The pole tip lags behind: forward acceleration tilts it back, sideways
	# acceleration tilts it the other way.
	var drive := Vector2(-a_local.z, -a_local.x) * 0.02
	var steps := int(ceil(dt / 0.008))
	var h := dt / float(steps)
	for i in steps:
		var force := (drive - _pole_ang) * 25.0 - _pole_vel * 2.5
		_pole_vel += force * h
		_pole_ang += _pole_vel * h
	_pole_ang = _pole_ang.clamp(Vector2(-0.4, -0.4), Vector2(0.4, 0.4))
	# Twitch envelope.
	var tw := ModelPath.sstep(0.0, 0.06, _twitch_t) * (1.0 - ModelPath.sstep(_twitch_hold, _twitch_hold + 0.8, _twitch_t))
	var twr := _twitch_rot * tw
	var sway_p := 0.1 * sway * sin(t * 0.41) + 0.03 * sin(t * 0.7)
	var sway_r := 0.12 * sway * sin(t * 0.33 + 1.3)
	var tilt := 0.22 * sway * sin(t * 0.19 + 0.4)
	var pa := _pole_ang
	# Base posture: upright pole leans slightly forward; crawling it rises
	# from the horizontal chest so the sirens lead.
	_pose.rot[_b_neck] = Quaternion(Vector3.RIGHT, lerpf(-0.05, 0.35, q) + 0.18 * scream + pa.x * 0.3 + sway_p * 0.4) \
			* Quaternion(Vector3.FORWARD, pa.y * 0.3 + sway_r * 0.4)
	_pose.rot[_b_pole1] = Quaternion(Vector3.RIGHT, lerpf(0.0, 0.2, q) + 0.15 * scream + pa.x * 0.35 + sway_p * 0.3) \
			* Quaternion(Vector3.FORWARD, pa.y * 0.35 + sway_r * 0.3)
	_pose.rot[_b_pole2] = Quaternion(Vector3.RIGHT, lerpf(0.02, 0.1, q) + pa.x * 0.35 + sway_p * 0.3) \
			* Quaternion(Vector3.FORWARD, pa.y * 0.35 + sway_r * 0.3)
	_pose.rot[_b_mount] = Quaternion(Vector3.UP, twr.y) * Quaternion(Vector3.RIGHT, lerpf(0.0, 0.25, q) + 0.25 * scream + twr.x) \
			* Quaternion(Vector3.FORWARD, twr.z + tilt)
	# Scream: high-frequency siren vibration.
	if scream > 0.0:
		var f := scream * 0.06
		_pose.rot[_b_siren_up] = Quaternion(Vector3.RIGHT, f * sin(t * TAU * 23.0)) * Quaternion(Vector3.UP, f * sin(t * TAU * 31.0 + 1.0))
		_pose.rot[_b_siren_lo] = Quaternion(Vector3.RIGHT, f * sin(t * TAU * 27.0 + 2.0)) * Quaternion(Vector3.FORWARD, f * sin(t * TAU * 19.0))
	_pose.update_globals()
	_apply_look(dt)


## Rotates the pole chain so the head turns towards the look target.
func _apply_look(dt: float) -> void:
	var w := _look_weight
	var yaw_t := 0.0
	var pitch_t := 0.0
	if w > 0.001:
		var head := _pose.glob[_b_mount] * Vector3(0.0, 0.75, 0.0)
		var to := _skeleton_inverse() * _look_target - head
		if to.length_squared() > 0.01:
			yaw_t = clampf(atan2(-to.x, -to.z), -1.2, 1.2) * w
			pitch_t = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.5, 0.9) * w
	var max_step := 0.9 * dt
	_look_yaw += clampf((yaw_t - _look_yaw) * (1.0 - exp(-dt * 2.5)), -max_step, max_step)
	_look_pitch += clampf((pitch_t - _look_pitch) * (1.0 - exp(-dt * 2.5)), -max_step, max_step)
	if absf(_look_yaw) < 0.0005 and absf(_look_pitch) < 0.0005:
		return
	# Each chain bone receives a growing share of the turn, applied to its
	# un-turned global orientation, so the pole bends smoothly.
	var chain := PackedInt32Array([_b_neck, _b_pole1, _b_pole2, _b_mount])
	var fractions := PackedFloat32Array([0.2, 0.45, 0.7, 1.0])
	var base: Array[Basis] = []
	for bone in chain:
		base.append(_pose.glob[bone].basis)
	for k in chain.size():
		var f := fractions[k]
		var yaw_q := Quaternion(Vector3.UP, _look_yaw * f)
		var right := yaw_q * Vector3.RIGHT
		var delta := Basis(Quaternion(right, _look_pitch * f) * yaw_q)
		_pose.set_global_basis(chain[k], delta * base[k])
	_pose.update_globals()


func _compose_legs(q: float) -> void:
	var inv := _skeleton_inverse()
	# Lower the pelvis when a leg cannot reach its planted foot.
	var drop := 0.0
	for side in 2:
		var limb := _limbs[side]
		var hip := _pose.glob[_side_bones[side][0]].origin
		var target := inv * limb.current + Vector3(0.0, _ankle_height, 0.0)
		var reach := (_leg_len[side * 2] + _leg_len[side * 2 + 1]) * 0.985
		var dist := hip.distance_to(target)
		if dist > reach:
			var horiz := Vector2(hip.x - target.x, hip.z - target.z).length()
			var need_y := sqrt(maxf(reach * reach - horiz * horiz, 0.0))
			drop = maxf(drop, (hip.y - target.y) - need_y)
	if drop > 0.0:
		_pose.pos[_b_hips].y -= minf(drop, 1.5)
		_pose.update_globals()
	for side in 2:
		var limb := _limbs[side]
		var sfx := ModelSirenHeadRig.SIDES[side]
		var thigh := _side_bones[side][0]
		var shin := _side_bones[side][1]
		var foot := _side_bones[side][2]
		var toes := _side_bones[side][3]
		var target := inv * limb.current + Vector3(0.0, _ankle_height, 0.0)
		var pole := Vector3(limb.lat * lerpf(0.12, 0.5, q), lerpf(0.0, -0.15, q), -1.0)
		var sol := ModelPose.solve_two_bone(_pose.glob[thigh].origin, target, pole,
				_leg_len[side * 2], _leg_len[side * 2 + 1], _rest_dirs["thigh" + sfx],
				_rest_dirs["shin" + sfx], _rest_dirs["knee" + sfx])
		_pose.set_global_basis(thigh, sol[0])
		_pose.set_global_basis(shin, sol[1])
		# Foot: locked to the ground orientation while planted, toes point
		# down during the swing.
		var world_basis := limb.plant_basis
		var pitch := 0.0
		if limb.swinging:
			world_basis = limb.lift_basis.slerp(global_transform.basis, limb.swing_s)
			pitch = -0.55 * sin(PI * limb.swing_s) * (1.0 - limb.swing_s * 0.6)
		var foot_basis := (global_transform.basis.inverse() * world_basis).orthonormalized()
		_pose.set_global_basis(foot, foot_basis * Basis(Vector3.RIGHT, pitch))
		_pose.rot[toes] = Quaternion(Vector3.RIGHT, -0.12 - 0.2 * float(limb.swinging))
		_pose.refresh(toes)


func _compose_arms(q: float, m: float, ph: float, scream: float, grab: float, sway: float, breath: float) -> void:
	var inv := _skeleton_inverse()
	var up_w := 1.0 - q
	for side in 2:
		var sfx := ModelSirenHeadRig.SIDES[side]
		var lat := 1.0 if side == 0 else -1.0
		var clav := _side_bones[side][4]
		var upper := _side_bones[side][5]
		var fore := _side_bones[side][6]
		var hand := _side_bones[side][7]
		# Clavicle: breathing shrug, scream lift (rotation about +Z raises the
		# right shoulder, about -Z the left one).
		_pose.rot[clav] = Quaternion(Vector3.BACK, lat * (0.02 * breath + 0.1 * scream * up_w))
		_pose.refresh(clav)
		# Upright FK: loose pendulum swing opposite to the legs, lagging behind.
		var swing := 0.3 * m * cos(ph - 0.6) * lat
		swing += 0.05 * sway * sin(_time * 0.27 + float(side) * 2.0)
		var abduct := 0.05 + 0.04 * sway * sin(_time * 0.21 + float(side)) + 0.62 * scream * up_w
		var fk_upper := Quaternion(Vector3.RIGHT, swing + 0.25 * scream * up_w) * Quaternion(Vector3.BACK, lat * abduct)
		var fk_fore := Quaternion(Vector3.RIGHT, 0.1 + 0.18 * maxf(swing, 0.0) + 0.4 * scream * up_w)
		var fk_hand := Quaternion(Vector3.RIGHT, 0.06 + 0.1 * maxf(swing, 0.0)) * Quaternion(Vector3.BACK, lat * 0.04)
		_pose.rot[upper] = fk_upper
		_pose.refresh(upper)
		_pose.rot[fore] = fk_fore
		_pose.refresh(fore)
		_pose.rot[hand] = fk_hand
		_pose.refresh(hand)
		var fk_wrist := _pose.glob[hand].origin
		# IK weight: crawling forelegs or the grabbing arm.
		var limb := _limbs[2 + side]
		var crawl_w := ModelPath.sstep(0.35, 0.95, q) if limb.active or q > 0.35 else 0.0
		var grab_w := grab if side == _grab_side else 0.0
		crawl_w *= 1.0 - grab_w
		var ik_w := maxf(crawl_w, grab_w)
		var curl_extra := 0.0
		var splay := 0.25 * scream * up_w
		if ik_w > 0.001:
			var target := Vector3.ZERO
			var pole := Vector3.ZERO
			var hand_basis := Basis.IDENTITY
			if grab_w >= crawl_w:
				var res := _grab_pose(side, lat, fk_wrist)
				target = res[0]
				pole = res[1]
				hand_basis = res[2]
				curl_extra = res[3]
			else:
				var contact := inv * (limb.current if limb.active else _home_world(limb, 0.0))
				var fwd := (Vector3(lat * 0.45, 0.0, -0.9)).normalized()
				target = contact + Vector3(0.0, 0.55, 0.0) - fwd * 0.95
				target = fk_wrist.lerp(target, crawl_w)
				pole = Vector3(lat * 1.0, 0.9, 0.45)
				var finger_dir := (fwd * 0.9 + Vector3.DOWN * 0.45).normalized()
				hand_basis = ModelPose.align(_rest_dirs["fingers" + sfx], Vector3(-lat, 0.0, 0.0), finger_dir, Vector3.DOWN)
				curl_extra = 0.3 * crawl_w
			var sol := ModelPose.solve_two_bone(_pose.glob[upper].origin, target, pole, _arm_len[side * 2],
					_arm_len[side * 2 + 1], _rest_dirs["upper_arm" + sfx], _rest_dirs["forearm" + sfx], _rest_dirs["elbow" + sfx])
			_pose.set_global_basis(upper, sol[0])
			_pose.rot[upper] = fk_upper.slerp(_pose.rot[upper], ik_w)
			_pose.refresh(upper)
			_pose.set_global_basis(fore, sol[1])
			_pose.rot[fore] = fk_fore.slerp(_pose.rot[fore], ik_w)
			_pose.refresh(fore)
			_pose.set_global_basis(hand, hand_basis)
			_pose.rot[hand] = fk_hand.slerp(_pose.rot[hand], ik_w)
			_pose.refresh(hand)
		_compose_fingers(side, lat, curl_extra, splay)


## Returns [wrist target, elbow pole, hand basis, finger curl] for the grab.
func _grab_pose(side: int, lat: float, fk_wrist: Vector3) -> Array:
	var gt := _grab_t
	var target := _skeleton_inverse() * _grab_target
	var shoulder := _pose.glob[_side_bones[side][5]].origin
	var to := target - shoulder
	var reach := _arm_len[side * 2] + _arm_len[side * 2 + 1] + 0.9
	if to.length() > reach:
		target = shoulder + to.normalized() * reach
	var wrist := target + Vector3(0.0, 0.75, 0.0) + Vector3(target.x - shoulder.x, 0.0, target.z - shoulder.z).normalized() * -0.25
	var pull := shoulder + Vector3(-lat * 0.4, -1.2, -2.4)
	var reach_t := ModelPath.sstep(0.0, 0.55, gt)
	var pull_t := ModelPath.sstep(0.85, _GRAB_TIME, gt)
	var goal := fk_wrist.lerp(wrist, reach_t).lerp(pull, pull_t)
	var close := ModelPath.sstep(0.55, 0.85, gt)
	var curl := lerpf(-0.25 * reach_t, 0.85, close)
	var finger_dir := (target - goal).normalized().lerp(Vector3(0.0, 0.3, -1.0).normalized(), pull_t).normalized()
	var hand_basis := ModelPose.align(_rest_dirs["fingers" + ModelSirenHeadRig.SIDES[side]], Vector3(-lat, 0.0, 0.0),
			finger_dir, Vector3(-lat, -0.3, 0.0))
	return [goal, Vector3(lat * 0.8, -0.1, 0.9), hand_basis, curl]


func _compose_fingers(side: int, lat: float, curl_extra: float, splay: float) -> void:
	var bones := _finger_bones[side]
	for f in 5:
		var c := _finger_curl[side * 5 + f] + curl_extra
		var spread := splay * (float(f) - 2.0) * 0.5
		for k in 3:
			var bone := bones[f * 3 + k]
			# Rotating about -Z (right hand) or +Z (left hand) curls towards the palm.
			var r := Quaternion(Vector3.FORWARD, lat * c * (0.8 + 0.2 * float(k)))
			if k == 0:
				r = Quaternion(Vector3.RIGHT, -spread) * r
			_pose.rot[bone] = r
			_pose.refresh(bone)


# --- Helpers -----------------------------------------------------------------------------------

func _skeleton_inverse() -> Transform3D:
	return global_transform.affine_inverse()


func _bone_world(bone: int, offset: Vector3) -> Vector3:
	if _skeleton == null or not is_inside_tree():
		return global_position
	return _skeleton.global_transform * (_skeleton.get_bone_global_pose(bone) * offset)
