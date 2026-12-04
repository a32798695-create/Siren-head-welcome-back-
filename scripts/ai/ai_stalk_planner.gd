class_name AIStalkPlanner
extends RefCounted
## Chooses where Siren Head stands while stalking, and where it reappears
## after vanishing.
##
## Stalk spots sit on a ring 25–50 m around the player, directly behind a
## tall trunk as seen from the player (trunk centre on the line between the
## player and the spot), so the tree hides the body's centre line while the
## arms and sirens peek out. Spots outside the player's view, close to Siren
## Head's current position and on thick trunks score higher; the best few are
## confirmed with a sight ray from the player's eye.

const RING_MIN := 25.0
const RING_MAX := 50.0
## Gap between the trunk surface and Siren Head's root (its body clearance).
const SPOT_GAP := 1.15
const TRUNK_MIN_RADIUS := 0.2
## A held spot stays valid while the tree is still roughly between the player
## and Siren Head: cos(22°).
const ALIGN_COS := 0.927
## Sight-ray confirmations tried per pick.
const MAX_CONFIRMATIONS := 6

## The chosen spot (valid while `has_spot`).
var spot := Vector3.ZERO
## The covering tree (x, ground_y, z, trunk_radius).
var tree := Vector4.ZERO
var has_spot: bool = false
## The chosen spot was confirmed hidden from the player's eye.
var spot_hidden: bool = false


## Picks a spot around `center` (the player) near `ring` metres away.
## `from` is Siren Head's position; spots within 3 m of `avoid` (the spot it
## is leaving) are discouraged. Returns true when a spot was found.
func pick(world, senses: AISenses, motor: AILocomotion, center: Vector3, ring: float, from: Vector3, avoid: Vector3, rng: RandomNumberGenerator) -> bool:
	var trees: PackedVector4Array = world.get_trees_in_radius(center, RING_MAX + 1.0)
	var candidates: Array = []
	for t: Vector4 in trees:
		if t.w < TRUNK_MIN_RADIUS:
			continue
		var rel := Vector2(t.x - center.x, t.z - center.z)
		var trunk_distance: float = rel.length()
		if trunk_distance < 1.0:
			continue
		var spot_distance: float = trunk_distance + t.w + SPOT_GAP
		if spot_distance < RING_MIN or spot_distance > RING_MAX:
			continue
		var dir: Vector2 = rel / trunk_distance
		var p := Vector3(t.x + dir.x * (t.w + SPOT_GAP), 0.0, t.z + dir.y * (t.w + SPOT_GAP))
		if not motor.in_bounds(p) or motor.blocked_by_house(p):
			continue
		p = motor.snap(p)
		var score: float = -absf(spot_distance - ring) * 0.12
		if not senses.point_in_view(p + Vector3(0.0, AISenses.CHEST_HEIGHT, 0.0)):
			score += 1.5
		score -= p.distance_to(from) / 80.0
		score += clampf(t.w, 0.2, 0.8)
		if p.distance_to(avoid) < 3.0:
			score -= 2.0
		score += rng.randf() * 0.3
		candidates.append([score, p, t])
	if candidates.is_empty():
		return false
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	var chosen: Array = candidates[0]
	var hidden: bool = false
	for k in mini(MAX_CONFIRMATIONS, candidates.size()):
		var candidate: Array = candidates[k]
		var chest: Vector3 = (candidate[1] as Vector3) + Vector3(0.0, AISenses.CHEST_HEIGHT, 0.0)
		if not senses.ray_clear(senses.eye, chest):
			chosen = candidate
			hidden = true
			break
	spot = chosen[1]
	tree = chosen[2]
	has_spot = true
	spot_hidden = hidden
	return true


## True while the held spot still has its tree between it and `center` and
## stays inside the ring (with a little tolerance).
func is_spot_valid(center: Vector3) -> bool:
	if not has_spot:
		return false
	var to_tree := Vector2(tree.x - center.x, tree.z - center.z)
	var to_spot := Vector2(spot.x - tree.x, spot.z - tree.z)
	var distance: float = Vector2(spot.x - center.x, spot.z - center.z).length()
	if distance < RING_MIN - 4.0 or distance > RING_MAX + 4.0:
		return false
	if to_tree.length() < 0.5 or to_spot.length() < 0.1:
		return false
	return to_tree.normalized().dot(to_spot.normalized()) >= ALIGN_COS


## Drops the held spot.
func clear() -> void:
	has_spot = false
	spot_hidden = false


## A ground point at least `min_distance` from `center` that the player cannot
## see, for vanishing/reappearing. Prefers points just beyond `min_distance`.
## Falls back to the farthest candidate when every one is visible.
func pick_hidden_point(world, senses: AISenses, motor: AILocomotion, center: Vector3, min_distance: float, rng: RandomNumberGenerator) -> Vector3:
	var candidates: Array[Vector3] = []
	var patrol: PackedVector3Array = world.get_patrol_points()
	for p: Vector3 in patrol:
		candidates.append(p)
	for k in 10:
		var random_point: Vector3 = world.get_random_ground_point(rng, 8.0)
		candidates.append(random_point)
	var best := Vector3.ZERO
	var best_score: float = -INF
	var farthest := Vector3.ZERO
	var farthest_distance: float = -1.0
	for p: Vector3 in candidates:
		if not motor.in_bounds(p) or motor.blocked_by_house(p):
			continue
		var distance: float = Vector2(p.x - center.x, p.z - center.z).length()
		if distance > farthest_distance:
			farthest_distance = distance
			farthest = p
		if distance < min_distance:
			continue
		if senses.body_visible_at(motor.snap(p)):
			continue
		var score: float = -absf(distance - (min_distance + 20.0)) / 30.0 + rng.randf() * 0.5
		if score > best_score:
			best_score = score
			best = p
	if best_score > -INF:
		return motor.snap(best)
	return motor.snap(farthest)
