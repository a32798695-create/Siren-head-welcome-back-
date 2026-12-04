class_name AISenses
extends RefCounted
## Perception for Siren Head, sampled about ten times per second from the
## physics step (ray queries need the physics space).
##
## * The player "looks at" Siren Head when its head, chest or hips lies within
##   0.45 × the camera's field of view (per axis) of the view direction, no
##   farther than PLAYER_SIGHT_RANGE, and a ray (mask 1: terrain, trunks,
##   houses) from the player's eye to that point is unobstructed. `seen` is
##   the debounced version used for the edge-triggered event.
## * Siren Head sees the player with a ray from its head to the player's eye,
##   up to SIGHT_RANGE (farther when the flashlight points at it), and never
##   while the player is indoors.
## The player is the untyped "player" group node (docs/ARCHITECTURE.md §9.1).

## Seconds between two perception samples.
const INTERVAL := 0.1
const PLAYER_SIGHT_RANGE := 70.0
const SIGHT_RANGE := 60.0
const FLASHLIGHT_SIGHT_RANGE := 90.0
## cos(35°): the flashlight counts as "pointing at" Siren Head inside this cone.
const FLASHLIGHT_CONE_COS := 0.819
const VIEW_CONE_FACTOR := 0.45
## Beyond this distance the fog hides Siren Head completely.
const FOG_HIDE_RANGE := 120.0
## Staring only counts inside this distance.
const STARE_RANGE := 45.0
## Seconds without a sighting before `seen` drops back to false.
const UNSEEN_GRACE := 0.35
## Collision mask for every line-of-sight ray (layer 1 "world").
const SIGHT_MASK := 1
## Heights of the sampled body points above the root (upright posture).
const HIPS_HEIGHT := 4.6
const CHEST_HEIGHT := 7.6
const HEAD_HEIGHT := 11.3

## Raw sample: the player is looking at Siren Head right now.
var looked_at: bool = false
## Debounced `looked_at` (drives Events.siren_head_seen).
var seen: bool = false
## Siren Head is inside the player's view cone within PLAYER_SIGHT_RANGE
## (occluded or not).
var in_view: bool = false
## Some part of Siren Head is in view and unobstructed within the fog range
## (it could be noticed, even if too far to count as "looked at").
var visible: bool = false
## The ray from the player's eye to the chest is blocked (hidden behind cover).
var chest_occluded: bool = false
## Siren Head has line of sight to the player.
var sees_player: bool = false
## Horizontal distance from Siren Head's root to the player.
var distance: float = INF
var player_position := Vector3.ZERO
var eye := Vector3.ZERO
var look_direction := Vector3.FORWARD
var indoors: bool = false
## Where Siren Head last saw the player.
var last_known_position := Vector3.ZERO
## Seconds since Siren Head last saw the player.
var time_since_contact: float = INF
## Seconds of continuous staring within STARE_RANGE (decays when not stared at).
var stare_time: float = 0.0

var _space: PhysicsDirectSpaceState3D = null
var _query := PhysicsRayQueryParameters3D.new()
var _camera_inverse := Transform3D.IDENTITY
var _tan_h: float = 1.0
var _tan_v: float = 0.6
var _unseen_time: float = 0.0


func _init() -> void:
	_query.collision_mask = SIGHT_MASK
	_query.hit_back_faces = false


## Takes one perception sample. `head`, `chest` and `hips` are world points
## on Siren Head; `root` is its ground position; `dt` the time since the
## previous sample.
func update(space: PhysicsDirectSpaceState3D, player, root: Vector3, head: Vector3, chest: Vector3, hips: Vector3, dt: float) -> void:
	_space = space
	player_position = player.global_position
	eye = player.get_eye_position()
	indoors = bool(player.is_indoors())
	distance = Vector2(root.x - player_position.x, root.z - player_position.z).length()
	_read_camera(player)
	_sample_player_view(head, chest, hips, dt)
	_sample_own_view(player, head, dt)


## True when the view cone contains `point` (ignores occlusion and range).
func point_in_view(point: Vector3) -> bool:
	var local: Vector3 = _camera_inverse * point
	if local.z > -0.2:
		return false
	var depth: float = -local.z
	return absf(local.x) <= depth * _tan_h and absf(local.y) <= depth * _tan_v


## True if the player could see a Siren Head standing with its root at `root`
## (any of hips/chest/head in view, in range and unobstructed).
func body_visible_at(root: Vector3) -> bool:
	if _space == null:
		return false
	if root.distance_to(eye) > FOG_HIDE_RANGE:
		return false
	for height: float in [HEAD_HEIGHT, CHEST_HEIGHT, HIPS_HEIGHT]:
		var point: Vector3 = root + Vector3(0.0, height, 0.0)
		if point_in_view(point) and ray_clear(eye, point):
			return true
	return false


## True if the line from `from` to `to` crosses no world geometry.
func ray_clear(from: Vector3, to: Vector3) -> bool:
	if _space == null:
		return true
	_query.from = from
	_query.to = to
	return _space.intersect_ray(_query).is_empty()


## Forgets every sighting (used when Siren Head is deactivated or teleported).
func reset_contact() -> void:
	looked_at = false
	seen = false
	in_view = false
	visible = false
	stare_time = 0.0
	_unseen_time = UNSEEN_GRACE


# --- Internals ---------------------------------------------------------------------------

func _read_camera(player) -> void:
	var camera = player.get_camera()
	var vfov: float = deg_to_rad(75.0)
	var aspect: float = 16.0 / 9.0
	var xform := Transform3D.IDENTITY
	if camera != null and is_instance_valid(camera):
		xform = camera.global_transform
		var size: Vector2 = camera.get_viewport().get_visible_rect().size
		if size.y > 0.0:
			aspect = size.x / size.y
		var fov: float = deg_to_rad(float(camera.fov))
		if int(camera.keep_aspect) == Camera3D.KEEP_WIDTH:
			vfov = 2.0 * atan(tan(fov * 0.5) / aspect)
		else:
			vfov = fov
		look_direction = -xform.basis.z
	else:
		look_direction = player.get_look_direction()
		xform = Transform3D(Basis.looking_at(look_direction, Vector3.UP), eye)
	var hfov: float = 2.0 * atan(tan(vfov * 0.5) * aspect)
	_tan_h = tan(minf(VIEW_CONE_FACTOR * hfov, 1.5))
	_tan_v = tan(minf(VIEW_CONE_FACTOR * vfov, 1.5))
	_camera_inverse = xform.affine_inverse()


func _sample_player_view(head: Vector3, chest: Vector3, hips: Vector3, dt: float) -> void:
	looked_at = false
	in_view = false
	visible = false
	chest_occluded = false
	if eye.distance_to(chest) <= FOG_HIDE_RANGE:
		chest_occluded = not ray_clear(eye, chest)
		for point: Vector3 in [head, chest, hips]:
			if not point_in_view(point):
				continue
			var near: bool = eye.distance_to(point) <= PLAYER_SIGHT_RANGE
			if near:
				in_view = true
			var clear: bool = (not chest_occluded) if point == chest else ray_clear(eye, point)
			if clear:
				visible = true
				looked_at = near
				break
	if looked_at:
		_unseen_time = 0.0
		seen = true
	else:
		_unseen_time += dt
		if _unseen_time >= UNSEEN_GRACE:
			seen = false
	if looked_at and distance <= STARE_RANGE:
		stare_time += dt
	else:
		stare_time = maxf(0.0, stare_time - dt * 1.5)


func _sample_own_view(player, head: Vector3, dt: float) -> void:
	sees_player = false
	if not indoors:
		var sight: float = SIGHT_RANGE
		if bool(player.is_flashlight_on()):
			var to_head: Vector3 = (head - eye).normalized()
			if look_direction.dot(to_head) >= FLASHLIGHT_CONE_COS:
				sight = FLASHLIGHT_SIGHT_RANGE
		if head.distance_to(eye) <= sight and ray_clear(head, eye):
			sees_player = true
	if sees_player:
		last_known_position = player_position
		time_since_contact = 0.0
	else:
		time_since_contact += dt
