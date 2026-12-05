class_name SoldierModel
extends Node3D
## Helmeted soldier in woodland fatigues and a plate carrier (contract §7.3),
## procedurally animated.
##
## The origin is on the floor in front of the seat (feet on the ground when
## standing), facing -Z. [method play_seated_idle] sits him on a bench whose
## seat is 0.42 m above the origin and 0.2 m behind it, hands on his thighs,
## breathing and looking around. [method play_push] makes him stand up
## (crouched, the cabin is low), lunge along -Z and shove with both arms;
## [signal push_contact] fires at 55 % of the duration when the hands reach
## about 1 m in front of the origin. The lunge itself always takes about a
## third of a second, so a long duration means a slow rise and a fast shove.

## The instant the hands hit the player during [method play_push].
signal push_contact

const _CONTACT := 0.55
const _MAX_LUNGE := 0.36

enum _Mode { SEATED, PUSH }


## One body pose: root, spine angles (degrees, YXZ Euler) and IK targets.
class _Key:
	var hips := Vector3.ZERO
	var hips_rot := Vector3.ZERO
	var spine := Vector3.ZERO
	var chest := Vector3.ZERO
	var neck := Vector3.ZERO
	var head := Vector3.ZERO
	var hand_r := Vector3.ZERO
	var hand_l := Vector3.ZERO
	var foot_r := Vector3.ZERO
	var foot_l := Vector3.ZERO
	## Hand orientation: 0 resting on the thighs … 1 palms forward.
	var push := 0.0
	## Finger curl in degrees.
	var curl := 0.0


var _rig: ModelRig
var _pose: ModelPose
var _skeleton: Skeleton3D
var _mode := _Mode.SEATED
var _time := 0.0
var _clock := 0.0
var _push_duration := 0.9
var _contact_sent := false
var _seated: _Key
var _stand: _Key
var _contact: _Key
var _follow: _Key
var _recover: _Key
var _b_hips := 0
var _b_spine := 0
var _b_chest := 0
var _b_neck := 0
var _b_head := 0
## Per side: thigh, shin, foot, toes.
var _legs: Array[PackedInt32Array] = []
## Per side: upper arm, forearm, hand, fingers, thumb.
var _arms: Array[PackedInt32Array] = []
var _leg_len := Vector2.ZERO
var _arm_len := Vector2.ZERO
var _leg_rest: Array[Vector3] = []
var _arm_rest: Array[Vector3] = []
var _hand_rest: Array[Basis] = []
var _curl_axis: Array[Vector3] = []


func _ready() -> void:
	_rig = ModelSoldierBuilder.make_rig()
	_pose = _rig.make_pose()
	_skeleton = _rig.create_skeleton()
	add_child(_skeleton)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = SoldierModel._get_mesh(_rig)
	body.skin = _rig.create_skin()
	body.skeleton = NodePath("../Skeleton3D")
	body.custom_aabb = AABB(Vector3(-0.9, -0.1, -1.7), Vector3(1.8, 2.1, 2.4))
	# Also on the helicopter's cabin-light layer so the red cabin lamp lights him.
	body.layers = 1 | HelicopterModel.CABIN_LIGHT_LAYER
	add_child(body)
	_b_hips = _rig.bone("hips")
	_b_spine = _rig.bone("spine")
	_b_chest = _rig.bone("chest")
	_b_neck = _rig.bone("neck")
	_b_head = _rig.bone("head")
	for side in 2:
		var sfx := ModelSoldierBuilder.SIDES[side]
		var sx := 1.0 if side == 0 else -1.0
		_legs.append(PackedInt32Array([_rig.bone("thigh" + sfx), _rig.bone("shin" + sfx),
			_rig.bone("foot" + sfx), _rig.bone("toes" + sfx)]))
		_arms.append(PackedInt32Array([_rig.bone("upper_arm" + sfx), _rig.bone("forearm" + sfx),
			_rig.bone("hand" + sfx), _rig.bone("fingers" + sfx), _rig.bone("thumb" + sfx)]))
		var hip := _rig.joint("thigh" + sfx)
		var knee := _rig.joint("shin" + sfx)
		var ankle := _rig.joint("foot" + sfx)
		_leg_len = Vector2(hip.distance_to(knee), knee.distance_to(ankle))
		_leg_rest.append_array([(knee - hip).normalized(), (ankle - knee).normalized(),
			ModelPose.bend_direction(hip, knee, ankle, Vector3.FORWARD)])
		var sh := _rig.joint("upper_arm" + sfx)
		var el := _rig.joint("forearm" + sfx)
		var wr := _rig.joint("hand" + sfx)
		_arm_len = Vector2(sh.distance_to(el), el.distance_to(wr))
		_arm_rest.append_array([(el - sh).normalized(), (wr - el).normalized(),
			ModelPose.bend_direction(sh, el, wr, Vector3.BACK)])
		var fingers_dir := (_rig.joint("fingers" + sfx) - wr).normalized()
		var palm := Vector3(-sx, 0.0, 0.0)
		_hand_rest.append_array([Basis(fingers_dir, palm, fingers_dir.cross(palm))])
		_curl_axis.append(fingers_dir.cross(palm).normalized())
	_build_keys()
	_apply_key(_idle_key())


## Sits on the bench: breathing, small head turns, cabin vibration.
func play_seated_idle() -> void:
	_mode = _Mode.SEATED
	_time = 0.0


## Stands up, lunges along -Z and shoves with both arms;
## [signal push_contact] fires at 55 % of [param duration].
func play_push(duration: float = 0.9) -> void:
	_mode = _Mode.PUSH
	_time = 0.0
	_push_duration = maxf(duration, 0.3)
	_contact_sent = false


func _process(delta: float) -> void:
	_time += delta
	_clock += delta
	if _mode == _Mode.PUSH:
		_apply_key(_push_key())
		if not _contact_sent and _time >= _push_duration * _CONTACT:
			_contact_sent = true
			push_contact.emit()
	else:
		_apply_key(_idle_key())


func _idle_key() -> _Key:
	var k := SoldierModel._mix(_seated, _seated, 0.0)
	var breath := sin(_clock * TAU * 0.24)
	k.chest.x += 1.6 * breath
	k.neck.x -= 0.8 * breath
	k.head.y += 13.0 * sin(_clock * 0.37) + 5.0 * sin(_clock * 0.93 + 1.0)
	k.head.x += 4.0 * sin(_clock * 0.29 + 2.0)
	k.hips += Vector3(0.0015 * sin(_clock * 23.0), 0.002 * sin(_clock * 31.0 + 1.0), 0.0)
	k.hand_r.y += 0.004 * breath
	k.hand_l.y += 0.004 * breath
	k.curl += 6.0 * sin(_clock * 0.5)
	return k


func _push_key() -> _Key:
	var d := _push_duration
	var tc := d * _CONTACT
	var lunge := minf(_MAX_LUNGE, tc * 0.6)
	var tr := tc - lunge
	var t := _time
	if t < tr:
		return SoldierModel._mix(_seated, _stand, SoldierModel._ease(t / tr))
	if t < tc:
		var u := (t - tr) / lunge
		var k := SoldierModel._mix(_stand, _contact, u * u * (2.0 - u))
		k.foot_r.y += 0.085 * sin(minf(u * 1.3, 1.0) * PI)
		return k
	if t < d:
		return SoldierModel._mix(_contact, _follow, SoldierModel._ease(minf((t - tc) / (d - tc) * 1.6, 1.0)))
	return SoldierModel._mix(_follow, _recover, SoldierModel._ease((t - d) / 1.2))


func _build_keys() -> void:
	_seated = SoldierModel._key(Vector3(0.0, 0.58, 0.2), Vector3(8, 0, 0), Vector3(-6, 0, 0), Vector3(-6, 0, 0),
		Vector3(3, 0, 0), Vector3(-4, 0, 0), Vector3(0.17, 0.62, -0.1), Vector2(0.095, 0.27), 0.0, 28.0)
	_stand = SoldierModel._key(Vector3(0.0, 0.86, -0.08), Vector3(-18, 0, 0), Vector3(-10, 0, 0), Vector3(-6, 0, 0),
		Vector3(10, 0, 0), Vector3(16, 0, 0), Vector3(0.2, 1.08, -0.42), Vector2(0.095, 0.27), 0.75, 14.0)
	_contact = SoldierModel._key(Vector3(0.0, 0.8, -0.36), Vector3(-22, 0, 0), Vector3(-12, 0, 0), Vector3(-10, 0, 0),
		Vector3(12, 0, 0), Vector3(18, 0, 0), Vector3(0.18, 1.08, -1.06), Vector2(0.095, 0.27), 1.0, 4.0)
	_contact.foot_r = Vector3(0.17, 0.095, -0.72)
	_follow = SoldierModel._key(Vector3(0.0, 0.79, -0.44), Vector3(-24, 0, 0), Vector3(-12, 0, 0), Vector3(-10, 0, 0),
		Vector3(12, 0, 0), Vector3(20, 0, 0), Vector3(0.17, 1.06, -1.24), Vector2(0.095, 0.27), 1.0, 2.0)
	_follow.foot_r = _contact.foot_r
	_recover = SoldierModel._key(Vector3(0.0, 0.84, -0.36), Vector3(-14, 0, 0), Vector3(-8, 0, 0), Vector3(-6, 0, 0),
		Vector3(8, 0, 0), Vector3(12, 0, 0), Vector3(0.24, 0.94, -0.66), Vector2(0.095, 0.27), 0.3, 20.0)
	_recover.foot_r = _contact.foot_r


## Builds a symmetric key; [param feet] = (ankle height, distance in front).
static func _key(hips: Vector3, hips_rot: Vector3, spine: Vector3, chest: Vector3, neck: Vector3,
		head: Vector3, hand_r: Vector3, feet: Vector2, push: float, curl: float) -> _Key:
	var k := _Key.new()
	k.hips = hips
	k.hips_rot = hips_rot
	k.spine = spine
	k.chest = chest
	k.neck = neck
	k.head = head
	k.hand_r = hand_r
	k.hand_l = Vector3(-hand_r.x, hand_r.y, hand_r.z)
	k.foot_r = Vector3(0.15, feet.x, -feet.y)
	k.foot_l = Vector3(-0.15, feet.x, -feet.y)
	k.push = push
	k.curl = curl
	return k


static func _mix(a: _Key, b: _Key, t: float) -> _Key:
	var k := _Key.new()
	k.hips = a.hips.lerp(b.hips, t)
	k.hips_rot = a.hips_rot.lerp(b.hips_rot, t)
	k.spine = a.spine.lerp(b.spine, t)
	k.chest = a.chest.lerp(b.chest, t)
	k.neck = a.neck.lerp(b.neck, t)
	k.head = a.head.lerp(b.head, t)
	k.hand_r = a.hand_r.lerp(b.hand_r, t)
	k.hand_l = a.hand_l.lerp(b.hand_l, t)
	k.foot_r = a.foot_r.lerp(b.foot_r, t)
	k.foot_l = a.foot_l.lerp(b.foot_l, t)
	k.push = lerpf(a.push, b.push, t)
	k.curl = lerpf(a.curl, b.curl, t)
	return k


static func _ease(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func _euler(deg: Vector3) -> Quaternion:
	return Quaternion.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z)))


func _apply_key(k: _Key) -> void:
	_pose.reset()
	_pose.pos[_b_hips] = k.hips
	_pose.rot[_b_hips] = SoldierModel._euler(k.hips_rot)
	_pose.rot[_b_spine] = SoldierModel._euler(k.spine)
	_pose.rot[_b_chest] = SoldierModel._euler(k.chest)
	_pose.rot[_b_neck] = SoldierModel._euler(k.neck)
	_pose.rot[_b_head] = SoldierModel._euler(k.head)
	_pose.update_globals()
	for side in 2:
		_solve_leg(side, k.foot_r if side == 0 else k.foot_l)
		_solve_arm(side, k.hand_r if side == 0 else k.hand_l, k.push, k.curl)
	_pose.apply(_skeleton)


func _solve_leg(side: int, ankle: Vector3) -> void:
	var b := _legs[side]
	var sx := 1.0 if side == 0 else -1.0
	var root := _pose.glob[b[0]].origin
	var pole := _pose.glob[_b_hips].basis * Vector3(0.15 * sx, 0.0, -1.0)
	var bases := ModelPose.solve_two_bone(root, ankle, pole, _leg_len.x, _leg_len.y,
			_leg_rest[side * 3], _leg_rest[side * 3 + 1], _leg_rest[side * 3 + 2])
	_pose.set_global_basis(b[0], bases[0])
	_pose.set_global_basis(b[1], bases[1])
	_pose.set_global_basis(b[2], Basis(Vector3.UP, -0.1 * sx))
	_pose.refresh(b[3])


func _solve_arm(side: int, wrist: Vector3, push: float, curl: float) -> void:
	var b := _arms[side]
	var sx := 1.0 if side == 0 else -1.0
	var chest := _pose.glob[_b_chest].basis
	var root := _pose.glob[b[0]].origin
	var pole := chest * Vector3(0.55 * sx, -0.3, 1.0).lerp(Vector3(0.8 * sx, -0.7, 0.25), push)
	var bases := ModelPose.solve_two_bone(root, wrist, pole, _arm_len.x, _arm_len.y,
			_arm_rest[side * 3], _arm_rest[side * 3 + 1], _arm_rest[side * 3 + 2])
	_pose.set_global_basis(b[0], bases[0])
	_pose.set_global_basis(b[1], bases[1])
	var rest := _hand_rest[side]
	var resting := ModelPose.align(rest.x, rest.y, Vector3(0.05 * sx, -0.45, -0.9), Vector3(0.0, -0.9, 0.45))
	var shove := ModelPose.align(rest.x, rest.y, Vector3(-0.18 * sx, 0.95, -0.25), Vector3(0.0, -0.25, -0.97))
	var q := resting.get_rotation_quaternion().slerp(shove.get_rotation_quaternion(), clampf(push, 0.0, 1.0))
	_pose.set_global_basis(b[2], Basis(q))
	_pose.rot[b[3]] = Quaternion(_curl_axis[side], deg_to_rad(curl))
	_pose.rot[b[4]] = Quaternion(_curl_axis[side], deg_to_rad(curl * 0.4))
	_pose.refresh(b[3])
	_pose.refresh(b[4])


static func _get_mesh(rig: ModelRig) -> ArrayMesh:
	var mesh: ArrayMesh = ModelCache.fetch(&"soldier_mesh")
	if mesh == null:
		mesh = ModelSoldierBuilder.build_mesh(rig)
		ModelCache.store(&"soldier_mesh", mesh)
	return mesh
