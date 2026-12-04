class_name AILocomotion
extends RefCounted
## Kinematic ground movement for Siren Head (no physics body, no navmesh).
##
## Walks forward along its own facing with a turn-rate-limited yaw, so the
## gait always reads as walking/galloping and never as sliding. Each step it
## scores a fan of candidate headings around the wanted direction against
## swept-circle probes through the nearby tree trunks and house boxes
## (simple context steering), eases its speed, then resolves any remaining
## overlap, snaps to the world height field and clamps to the play area.
## The world is the untyped "world" group node (docs/ARCHITECTURE.md §8.1).

## Clearance kept from a trunk's surface (the body and swinging arms).
const BODY_RADIUS := 1.4
## Clearance kept from house walls.
const HOUSE_CLEARANCE := 3.0
## Margin kept from the edges of the play area.
const BOUNDS_MARGIN := 3.0
## How often (s) and how wide (m) the tree cache is refreshed.
const TREE_REFRESH := 0.3
const TREE_QUERY_RADIUS := 18.0
## Heading offsets (radians) tried around the wanted direction.
const FAN := [0.0, 0.26, -0.26, 0.52, -0.52, 0.79, -0.79, 1.05, -1.05, 1.4, -1.4, 1.85, -1.85]

## World position of the root (feet on the ground).
var position := Vector3.ZERO
## Facing yaw; the model looks along -Z, so facing = (-sin(yaw), 0, -cos(yaw)).
var yaw: float = 0.0
## Commanded forward speed (m/s).
var speed: float = 0.0
## Measured horizontal ground speed (m/s), smoothed; feeds the model's gait.
var ground_speed: float = 0.0

var _world = null
var _bounds := Rect2(-240.0, -240.0, 480.0, 480.0)
## Per house: centre, half extents (x, z), cos/sin of yaw, bounding radius.
var _houses: Array[Dictionary] = []
var _trees := PackedVector4Array()
var _tree_origin := Vector3(INF, 0.0, INF)
var _tree_timer: float = 0.0


## Binds the world (may be null; movement then happens on a flat plane).
func setup(world) -> void:
	_world = world
	_houses.clear()
	_trees = PackedVector4Array()
	_tree_origin = Vector3(INF, 0.0, INF)
	if world == null:
		return
	_bounds = world.get_play_bounds()
	var houses: Array = world.get_houses()
	for info: Dictionary in houses:
		var size: Vector3 = info["size"]
		var house_yaw: float = info["yaw"]
		_houses.append({
			"id": int(info["id"]),
			"center": info["center"] as Vector3,
			"half": Vector2(size.x * 0.5, size.z * 0.5),
			"cos": cos(house_yaw),
			"sin": sin(house_yaw),
			"radius": Vector2(size.x, size.z).length() * 0.5,
		})


## Ground height under (x, z).
func ground_height(x: float, z: float) -> float:
	if _world == null:
		return 0.0
	return float(_world.get_height(x, z))


## `p` moved onto the ground.
func snap(p: Vector3) -> Vector3:
	return Vector3(p.x, ground_height(p.x, p.z), p.z)


## Unit horizontal facing vector.
func facing() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## Yaw that faces along the horizontal direction `dir`.
static func yaw_towards(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


## The node's transform for the current position and yaw.
func get_transform() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), position)


## Instantly moves to `p` (ground-snapped, kept legal) facing `look_point`.
func teleport(p: Vector3, look_point: Vector3) -> void:
	position = snap(clamp_to_bounds(p))
	_tree_timer = 0.0
	_refresh_trees(0.0)
	position = snap(_resolve_overlaps(position))
	var to_look := look_point - position
	to_look.y = 0.0
	if to_look.length_squared() > 0.01:
		yaw = yaw_towards(to_look)
	speed = 0.0
	ground_speed = 0.0


## Walks towards `target`. Returns the remaining horizontal distance.
## `arrive` is the radius inside which the walker slows down and stops.
func move_towards(target: Vector3, max_speed: float, delta: float, turn_rate: float, accel: float, arrive: float = 2.0) -> float:
	_refresh_trees(delta)
	var to_target := target - position
	to_target.y = 0.0
	var dist: float = to_target.length()
	var wanted_speed: float = max_speed
	if dist <= arrive:
		wanted_speed = 0.0
	elif dist < arrive + max_speed * 1.6:
		wanted_speed = max_speed * clampf((dist - arrive) / (max_speed * 1.6), 0.25, 1.0)
	if dist > 0.05:
		var heading: Vector3 = _choose_heading(to_target / dist, maxf(speed, max_speed * 0.5))
		var yaw_error: float = _turn(yaw_towards(heading), turn_rate, delta)
		# Slow down for sharp turns so big bodies arc instead of skating.
		wanted_speed *= clampf(cos(yaw_error) * 1.2, 0.2, 1.0)
	speed = move_toward(speed, wanted_speed, accel * delta)
	_advance(delta)
	return dist


## Turns in place towards `point` while easing to a stop.
func face_point(point: Vector3, delta: float, turn_rate: float, decel: float = 4.0) -> void:
	var to_point := point - position
	to_point.y = 0.0
	if to_point.length_squared() > 0.04:
		_turn(yaw_towards(to_point), turn_rate, delta)
	speed = move_toward(speed, 0.0, decel * delta)
	_advance(delta)


## Eases to a stop without turning.
func brake(delta: float, decel: float = 4.0) -> void:
	speed = move_toward(speed, 0.0, decel * delta)
	_advance(delta)


## `p` made into a legal standing point: inside the play area, outside houses
## (and nearby trunks), on the ground.
func legalize(p: Vector3) -> Vector3:
	return snap(_resolve_overlaps(clamp_to_bounds(p)))


## `p` clamped into the play area (minus a margin).
func clamp_to_bounds(p: Vector3) -> Vector3:
	var x: float = clampf(p.x, _bounds.position.x + BOUNDS_MARGIN, _bounds.end.x - BOUNDS_MARGIN)
	var z: float = clampf(p.z, _bounds.position.y + BOUNDS_MARGIN, _bounds.end.y - BOUNDS_MARGIN)
	return Vector3(x, p.y, z)


## True if `p` lies inside the play area (minus the margin).
func in_bounds(p: Vector3) -> bool:
	return p.x >= _bounds.position.x + BOUNDS_MARGIN and p.x <= _bounds.end.x - BOUNDS_MARGIN \
			and p.z >= _bounds.position.y + BOUNDS_MARGIN and p.z <= _bounds.end.y - BOUNDS_MARGIN


## True if a body standing at `p` would overlap a house (with clearance).
func blocked_by_house(p: Vector3, clearance: float = HOUSE_CLEARANCE) -> bool:
	for house: Dictionary in _houses:
		var local: Vector2 = _house_local(house, p)
		var half: Vector2 = house["half"]
		if absf(local.x) < half.x + clearance and absf(local.y) < half.y + clearance:
			return true
	return false


## Houses as {id, center, half, cos, sin, radius} (read-only).
func get_houses() -> Array[Dictionary]:
	return _houses


## The house dictionary with `id`, or an empty one.
func house_by_id(id: int) -> Dictionary:
	for house: Dictionary in _houses:
		if int(house["id"]) == id:
			return house
	return {}


# --- Internals ---------------------------------------------------------------------------

func _advance(delta: float) -> void:
	var before := position
	var next: Vector3 = position + facing() * speed * delta
	next = clamp_to_bounds(next)
	next = _resolve_overlaps(next)
	position = snap(next)
	var moved := Vector2(position.x - before.x, position.z - before.z).length()
	var measured: float = moved / maxf(delta, 0.0001)
	ground_speed = lerpf(ground_speed, measured, 1.0 - exp(-10.0 * delta))


## Rotates the yaw towards `target_yaw`; returns the remaining error.
func _turn(target_yaw: float, turn_rate: float, delta: float) -> float:
	var error: float = wrapf(target_yaw - yaw, -PI, PI)
	var step: float = clampf(error, -turn_rate * delta, turn_rate * delta)
	yaw = wrapf(yaw + step, -PI, PI)
	return error - step


## Best free heading near `wanted` (unit, horizontal).
func _choose_heading(wanted: Vector3, probe_speed: float) -> Vector3:
	var reach: float = clampf(probe_speed * 1.6 + 4.0, 5.0, 16.0)
	var current := facing()
	var best := wanted
	var best_score := -INF
	for offset: float in FAN:
		var dir: Vector3 = wanted.rotated(Vector3.UP, offset)
		var hit: float = _probe(dir, reach)
		var clearance_score: float = 0.0 if hit >= reach else -2.5 * pow(1.0 - hit / reach, 2.0)
		var score: float = cos(offset) + clearance_score + 0.15 * dir.dot(current)
		if score > best_score:
			best_score = score
			best = dir
	return best


## Distance along `dir` to the first obstacle (or `reach` when clear).
func _probe(dir: Vector3, reach: float) -> float:
	var nearest: float = reach
	var p := Vector2(position.x, position.z)
	var d := Vector2(dir.x, dir.z)
	for tree: Vector4 in _trees:
		var c := Vector2(tree.x, tree.z)
		var radius: float = tree.w + BODY_RADIUS
		var rel: Vector2 = c - p
		var along: float = rel.dot(d)
		if along < -radius or along - radius > nearest:
			continue
		var perp_sq: float = rel.length_squared() - along * along
		var r_sq: float = radius * radius
		if perp_sq > r_sq:
			continue
		var t: float = along - sqrt(r_sq - perp_sq)
		if t < 0.0:
			# Already touching: only headings into the trunk are blocked.
			if along > 0.0:
				nearest = 0.0
			continue
		nearest = minf(nearest, t)
	for house: Dictionary in _houses:
		var center: Vector3 = house["center"]
		var rel3 := Vector2(center.x, center.z) - p
		var house_radius: float = float(house["radius"]) + HOUSE_CLEARANCE
		if rel3.length() - house_radius > nearest:
			continue
		nearest = minf(nearest, _probe_house(house, dir, nearest))
	return nearest


## Ray (from the current position along `dir`) against an expanded house box.
func _probe_house(house: Dictionary, dir: Vector3, reach: float) -> float:
	var o: Vector2 = _house_local(house, position)
	var c: float = house["cos"]
	var s: float = house["sin"]
	# Rotate the direction into the house frame (inverse of the house yaw).
	var d := Vector2(c * dir.x - s * dir.z, s * dir.x + c * dir.z)
	var half: Vector2 = house["half"] + Vector2(HOUSE_CLEARANCE, HOUSE_CLEARANCE)
	var t_min: float = 0.0
	var t_max: float = reach
	for axis in 2:
		var origin: float = o[axis]
		var direction: float = d[axis]
		var extent: float = half[axis]
		if absf(direction) < 0.00001:
			if absf(origin) > extent:
				return reach
			continue
		var t1: float = (-extent - origin) / direction
		var t2: float = (extent - origin) / direction
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		t_min = maxf(t_min, t1)
		t_max = minf(t_max, t2)
		if t_min > t_max:
			return reach
	if absf(o.x) < half.x and absf(o.y) < half.y:
		# Inside the clearance zone: allow headings that leave it.
		return 0.0 if o.dot(d) < 0.0 else reach
	return t_min


## `p` in a house's local x/z frame.
func _house_local(house: Dictionary, p: Vector3) -> Vector2:
	var center: Vector3 = house["center"]
	var dx: float = p.x - center.x
	var dz: float = p.z - center.z
	var c: float = house["cos"]
	var s: float = house["sin"]
	return Vector2(c * dx - s * dz, s * dx + c * dz)


## Pushes `p` out of trunks and house boxes.
func _resolve_overlaps(p: Vector3) -> Vector3:
	var out := p
	for tree: Vector4 in _trees:
		var rel := Vector2(out.x - tree.x, out.z - tree.z)
		var radius: float = tree.w + BODY_RADIUS * 0.75
		var dist_sq: float = rel.length_squared()
		if dist_sq < radius * radius:
			var dist: float = sqrt(dist_sq)
			var normal: Vector2 = rel / dist if dist > 0.001 else Vector2(1.0, 0.0)
			out.x = tree.x + normal.x * radius
			out.z = tree.z + normal.y * radius
	for house: Dictionary in _houses:
		var local: Vector2 = _house_local(house, out)
		var half: Vector2 = house["half"] + Vector2(HOUSE_CLEARANCE * 0.8, HOUSE_CLEARANCE * 0.8)
		if absf(local.x) >= half.x or absf(local.y) >= half.y:
			continue
		# Leave through the nearest face.
		var push_x: float = half.x - absf(local.x)
		var push_z: float = half.y - absf(local.y)
		if push_x < push_z:
			local.x = signf(local.x if local.x != 0.0 else 1.0) * half.x
		else:
			local.y = signf(local.y if local.y != 0.0 else 1.0) * half.y
		var c: float = house["cos"]
		var s: float = house["sin"]
		var center: Vector3 = house["center"]
		out.x = center.x + c * local.x + s * local.y
		out.z = center.z - s * local.x + c * local.y
	return out


func _refresh_trees(delta: float) -> void:
	if _world == null:
		return
	_tree_timer -= delta
	var drift: float = Vector2(position.x - _tree_origin.x, position.z - _tree_origin.z).length()
	if _tree_timer > 0.0 and drift < 4.0:
		return
	_tree_timer = TREE_REFRESH
	_tree_origin = position
	_trees = _world.get_trees_in_radius(position, TREE_QUERY_RADIUS)
