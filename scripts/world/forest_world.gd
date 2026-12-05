class_name ForestWorld
extends Node3D
## The playable night forest (docs §8.1).
##
## Generated deterministically from WORLD_SEED, synchronously in _ready():
## a 512 m heightfield with gentle hills and a ridge that hides the map edge,
## a winding dirt road (rendered by the terrain shader), 9 abandoned houses
## beside it (enterable, furnished, some with failing bulbs), utility poles
## with sagging wires, a wreck, signs and barricades, a dense pine forest
## with chunked near/far LOD, undergrowth, the spawn clearing, night sky,
## moon, depth + height fog and animated ground-fog sheets. Graphics presets
## are applied live on Events.graphics_settings_changed.
##
## The intro reveal (docs §9.5) is staged here too: a small glade at
## spawn + right * 32 + forward * 6 (where the AI picks the clearest spot)
## with a lane free of trunks towards the cabin camera, whose line of sight
## runs below the canopy tops, and the moon hung just right of that line of
## sight so the figure stands in front of the brightest mist.
##
## is_generated is true when _ready() returns; generation_finished is emitted
## deferred (end of the same frame) so parents can still connect to it from
## their own _ready().

signal generation_finished

const WORLD_SEED := 61017
const PLAY_HALF := 240.0
const HOUSE_COUNT := 9
const LIGHTED_HOUSES := 6
const CLEARING_RADIUS := 16.0
const PATROL_COUNT := 24
const EDGE_BAND := 234.0
const MOON_ELEVATION := 24.0
## Intro reveal base point relative to the spawn (docs §9.5) and the cabin
## camera's mean position (behind and left of the spawn, ~33 m up) while the
## figure is glimpsed.
const REVEAL_RIGHT := 32.0
const REVEAL_FORWARD := 6.0
const REVEAL_VIEW_BACK := 23.5
const REVEAL_VIEW_LEFT := 10.0
const REVEAL_GLADE_RADIUS := 6.5
const REVEAL_LANE_LENGTH := 26.0
const REVEAL_LANE_HALF_WIDTH := 3.5
## Degrees right of the helicopter-to-reveal direction where the moon hangs.
const MOON_REVEAL_OFFSET := 8.0
## Camera heights above the terrain (m) over which the fog blends from the
## eye-level to the aerial profile (WorldAtmosphere.set_aerial_blend).
const AERIAL_FOG_LOW := 6.0
const AERIAL_FOG_HIGH := 22.0

var is_generated := false
## Wall-clock time of the last generation (ms), for diagnostics.
var generation_time_ms := 0.0

var _road: WorldRoad
var _hf: WorldHeightfield
var _mask: WorldPlacementMask
var _terrain: WorldTerrain
var _forest: WorldForest
var _undergrowth: WorldUndergrowth
var _props: WorldProps
var _atmosphere: WorldAtmosphere
var _fog_layers: WorldFogLayers
var _houses: Array[Dictionary] = []
var _house_frames: Array[Transform3D] = []
var _house_sizes: Array[Vector3] = []
var _loot: Array[Transform3D] = []
var _lights: Array[FlickerLight] = []
var _spawn := Transform3D.IDENTITY
var _patrol := PackedVector3Array()
var _road_line := PackedVector3Array()
var _aerial_blend := 0.0


func _ready() -> void:
	add_to_group(&"world")
	var start := Time.get_ticks_usec()
	_generate()
	_apply_graphics(Settings.get_graphics_config())
	Events.graphics_settings_changed.connect(_on_graphics_settings_changed)
	generation_time_ms = float(Time.get_ticks_usec() - start) / 1000.0
	is_generated = true
	print_verbose("ForestWorld: generated in %.0f ms (%d trees, %d houses)" % [generation_time_ms, _forest.get_tree_count(), _houses.size()])
	generation_finished.emit.call_deferred()


# --- Public API (docs §8.1) -----------------------------------------------------------------

func get_height(x: float, z: float) -> float:
	return _hf.get_height(x, z)


func get_normal(x: float, z: float) -> Vector3:
	return _hf.get_normal(x, z)


func get_play_bounds() -> Rect2:
	return Rect2(-PLAY_HALF, -PLAY_HALF, PLAY_HALF * 2.0, PLAY_HALF * 2.0)


func get_spawn_transform() -> Transform3D:
	return _spawn


func get_road_polyline() -> PackedVector3Array:
	return _road_line.duplicate()


func get_trees_in_radius(center: Vector3, radius: float) -> PackedVector4Array:
	return _forest.get_trees_in_radius(center, radius)


func get_houses() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for house in _houses:
		out.append(house.duplicate())
	return out


func get_house_at(p: Vector3) -> int:
	for i in _house_frames.size():
		var local := _house_frames[i].affine_inverse() * p
		var size := _house_sizes[i]
		if absf(local.x) < size.x * 0.5 and absf(local.z) < size.z * 0.5 \
				and local.y > WorldHouseBuilder.FLOOR_Y - 0.6 and local.y < WorldHouseBuilder.FLOOR_Y + size.y + 2.5:
			return int(_houses[i]["id"])
	return -1


func get_loot_spawn_points() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(_loot)
	return out


func get_patrol_points() -> PackedVector3Array:
	return _patrol.duplicate()


func get_random_ground_point(rng: RandomNumberGenerator, min_dist_from_houses: float = 8.0) -> Vector3:
	var limit := PLAY_HALF - 6.0
	var x := 0.0
	var z := 0.0
	for attempt in 64:
		x = rng.randf_range(-limit, limit)
		z = rng.randf_range(-limit, limit)
		if _distance_to_houses(x, z) < min_dist_from_houses:
			continue
		if not _forest.get_trees_in_radius(Vector3(x, 0.0, z), 1.2).is_empty():
			continue
		break
	return Vector3(x, _hf.get_height(x, z), z)


# --- Generation -------------------------------------------------------------------------------

func _generate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = WORLD_SEED
	_road = WorldRoad.new()
	_road.generate(rng, WorldHeightfield.HALF_EXTENT)
	_hf = WorldHeightfield.new()
	_hf.setup(WORLD_SEED, _road)
	_road.set_heights(Callable(_hf, "natural_height"))
	_hf.generate()
	_mask = WorldPlacementMask.new(WorldHeightfield.HALF_EXTENT)

	var plans := _plan_houses(rng)
	var spawn_house := _choose_spawn(plans, rng)
	_mark_reveal()
	_hf.finalize()
	_build_houses(plans, spawn_house, rng)

	var bounds := get_play_bounds()
	_props = WorldProps.new()
	_props.name = "Props"
	add_child(_props)
	_props.build(_road, _hf, _mask, WORLD_SEED + 11, bounds)

	var region := _hf.get_rect()
	_terrain = WorldTerrain.new()
	_terrain.name = "Terrain"
	add_child(_terrain)
	_terrain.build(_hf, region, true)

	_forest = WorldForest.new()
	_forest.name = "Forest"
	add_child(_forest)
	_forest.scatter(_hf, _mask, region, WORLD_SEED + 23, EDGE_BAND)
	_forest.build_visuals(true)
	_forest.build_collision(bounds)

	_undergrowth = WorldUndergrowth.new()
	_undergrowth.name = "Undergrowth"
	add_child(_undergrowth)
	_undergrowth.build(_hf, _mask, region, bounds, WORLD_SEED + 37)

	_atmosphere = WorldAtmosphere.new()
	_atmosphere.name = "Atmosphere"
	add_child(_atmosphere)
	_atmosphere.setup(_moon_azimuth(), MOON_ELEVATION)
	_forest.horizon_distance = _atmosphere.get_opaque_distance()

	_fog_layers = WorldFogLayers.new()
	_fog_layers.name = "GroundFog"
	add_child(_fog_layers)
	_fog_layers.setup(_hf.build_height_texture(), Rect2(-WorldHeightfield.HALF_EXTENT - WorldHeightfield.SPACING * 0.5,
			-WorldHeightfield.HALF_EXTENT - WorldHeightfield.SPACING * 0.5,
			WorldHeightfield.HALF_EXTENT * 2.0 + WorldHeightfield.SPACING, WorldHeightfield.HALF_EXTENT * 2.0 + WorldHeightfield.SPACING),
			_mask.build_fog_texture(), _mask.get_rect())

	_build_boundary()
	_build_patrol_points(rng)
	for p in _road.points:
		if absf(p.x) <= PLAY_HALF and absf(p.z) <= PLAY_HALF:
			_road_line.append(Vector3(p.x, _hf.get_height(p.x, p.z), p.z))


## Road distance range whose centreline lies inside `rect`.
func _road_span(rect: Rect2) -> Vector2:
	var first := -1
	var last := -1
	for i in _road.points.size():
		var p := _road.points[i]
		if rect.has_point(Vector2(p.x, p.z)):
			if first < 0:
				first = i
			last = i
	if first < 0:
		return Vector2.ZERO
	return Vector2(_road.distances[first], _road.distances[last])


func _across(s: float) -> Vector3:
	var d := _road.direction_at(s)
	return Vector3(-d.z, 0.0, d.x).normalized()


# --- Houses ------------------------------------------------------------------------------------

## Chooses house sites along the road (alternating sides), flattens their pads
## and marks them in the placement mask. Returns one plan per house.
func _plan_houses(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var plans: Array[Dictionary] = []
	var span := _road_span(get_play_bounds().grow(-34.0))
	var spacing := (span.y - span.x) / float(HOUSE_COUNT)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	for i in HOUSE_COUNT:
		if i > 0 and rng.randf() < 0.78:
			side = -side
		var s := span.x + (float(i) + 0.5) * spacing + rng.randf_range(-0.2, 0.2) * spacing
		var width := rng.randf_range(7.0, 9.8)
		var depth := rng.randf_range(6.0, 7.6)
		var front := rng.randf_range(11.0, 14.5)
		var yard_depth := clampf(front - 11.3, 0.0, 3.5)
		var across := _across(s)
		var lateral := front + WorldHouseBuilder.WALL_T * 0.5 + depth * 0.5
		var center := _road.point_at(s) + across * (side * lateral)
		var basis := Basis.looking_at(-across * side, Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.1, 0.1))
		var yaw := basis.get_euler().y
		# Pad: house, porch, steps, yard fence and woodpile.
		var hw := width * 0.5
		var hd := depth * 0.5
		var z_min := -(hd + WorldHouseBuilder.WALL_T * 0.5 + 2.2 + yard_depth + 0.9)
		var z_max := hd + 1.3
		var pad_center := center + basis * Vector3(0.0, 0.0, (z_min + z_max) * 0.5)
		var pad_half := Vector2(hw + 1.7, (z_max - z_min) * 0.5)
		var floor_h := 0.0
		for sx: float in [-1.0, 0.0, 1.0]:
			for sz: float in [-1.0, 0.0, 1.0]:
				var q := center + basis * Vector3(float(sx) * hw, 0.0, float(sz) * hd)
				floor_h += _hf.get_height(q.x, q.z)
		floor_h /= 9.0
		_hf.flatten_rect(Vector2(pad_center.x, pad_center.z), pad_half, yaw, floor_h, 3.5, 0.7)
		# Mask: yard (no trees, with room for crowns at the back and sides),
		# house body (no plants at all, no fog inside).
		var yard_center := center + basis * Vector3(0.0, 0.0, (z_min - 1.0 + z_max + 4.5) * 0.5)
		_mask.mark_rect(Vector2(yard_center.x, yard_center.z), Vector2(hw + 6.2, (z_max + 4.5 - z_min + 1.0) * 0.5), yaw, WorldPlacementMask.YARD)
		var body_front := -(hd + WorldHouseBuilder.WALL_T * 0.5 + 2.2)
		var body_center := center + basis * Vector3(-0.15, 0.0, (body_front + hd + 0.3) * 0.5)
		_mask.mark_rect(Vector2(body_center.x, body_center.z), Vector2(hw + 0.8, (hd + 0.3 - body_front) * 0.5), yaw, WorldPlacementMask.HOUSE)
		plans.append({
			"s": s,
			"side": side,
			"width": width,
			"depth": depth,
			"rooms": 2 if width >= 8.5 else 1,
			"yard_depth": yard_depth,
			"xform": Transform3D(basis, Vector3(center.x, floor_h, center.z)),
			"seed": WORLD_SEED * 31 + i * 977,
		})
	return plans


## Builds the house nodes; `spawn_house` gets a porch light as a beacon.
func _build_houses(plans: Array[Dictionary], spawn_house: int, rng: RandomNumberGenerator) -> void:
	var order: Array[int] = []
	for i in plans.size():
		if i != spawn_house:
			order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[j]
		order[j] = tmp
	var lighted: Array[int] = [spawn_house]
	for i in mini(LIGHTED_HOUSES - 1, order.size()):
		lighted.append(order[i])
	var root := Node3D.new()
	root.name = "Houses"
	add_child(root)
	for i in plans.size():
		var plan := plans[i]
		var builder := WorldHouseBuilder.new()
		var options := {
			"width": plan["width"],
			"depth": plan["depth"],
			"rooms": plan["rooms"],
			"yard_depth": plan["yard_depth"],
			"light": lighted.has(i),
			"porch_light": i == spawn_house,
		}
		var xform: Transform3D = plan["xform"]
		var node := builder.build(i, xform, int(plan["seed"]), options)
		root.add_child(node)
		_houses.append(builder.info)
		_house_frames.append(xform)
		_house_sizes.append(builder.info["size"])
		_loot.append_array(builder.loot_points)
		_lights.append_array(builder.lights)
		# Keep the doorway and the path to the road free of plants.
		var door: Vector3 = builder.info["door_position"]
		var out: Vector3 = builder.info["door_normal"]
		var path_end := door + out * (float(plan["yard_depth"]) + 3.4)
		_mask.mark_segment(Vector2(door.x, door.z), Vector2(path_end.x, path_end.z), 0.9, WorldPlacementMask.CORE)


func _distance_to_houses(x: float, z: float) -> float:
	var best := INF
	for i in _house_frames.size():
		var local := _house_frames[i].affine_inverse() * Vector3(x, _house_frames[i].origin.y, z)
		var size := _house_sizes[i]
		var dx := maxf(absf(local.x) - size.x * 0.5, 0.0)
		var dz := maxf(absf(local.z) - size.z * 0.5, 0.0)
		best = minf(best, sqrt(dx * dx + dz * dz))
	return best


# --- Spawn ----------------------------------------------------------------------------------------

## Picks the landing clearing: 22-28 m from the road on the side opposite a
## house that is 55-90 m away, looking across the road at it. Marks the
## clearing and a short trail towards the road. Returns the house index.
func _choose_spawn(plans: Array[Dictionary], rng: RandomNumberGenerator) -> int:
	var best_score := INF
	var best_pos := Vector3.ZERO
	var best_forward := Vector3.FORWARD
	var best_house := 0
	var limit := PLAY_HALF - 40.0
	for hi in plans.size():
		var plan := plans[hi]
		var house_xf: Transform3D = plan["xform"]
		var house_pos := house_xf.origin
		var hs := float(plan["s"])
		var side := float(plan["side"])
		for ds: float in [-64.0, -56.0, -48.0, -40.0, 40.0, 48.0, 56.0, 64.0]:
			for lat: float in [22.0, 25.0, 28.0]:
				var s := hs + float(ds)
				if s < 0.0 or s > _road.get_length():
					continue
				var p := _road.point_at(s) - _across(s) * (side * float(lat))
				if absf(p.x) > limit or absf(p.z) > limit:
					continue
				var to_house := Vector3(house_pos.x - p.x, 0.0, house_pos.z - p.z)
				var dist := to_house.length()
				if dist < 55.0 or dist > 90.0:
					continue
				var forward := to_house / dist
				# The intro reveals Siren Head there: keep it inside the bounds.
				var reveal := p + forward.cross(Vector3.UP) * REVEAL_RIGHT + forward * REVEAL_FORWARD
				if absf(reveal.x) > PLAY_HALF - 15.0 or absf(reveal.z) > PLAY_HALF - 15.0:
					continue
				if not _clearing_is_free(p):
					continue
				var h0 := _hf.get_height(p.x, p.z)
				var relief := 0.0
				for k in 8:
					var a := TAU * float(k) / 8.0
					relief = maxf(relief, absf(_hf.get_height(p.x + cos(a) * 11.0, p.z + sin(a) * 11.0) - h0))
				if relief > 2.6:
					continue
				var score := absf(dist - 68.0) + relief * 4.0 + rng.randf() * 2.0
				if score < best_score:
					best_score = score
					best_pos = p
					best_forward = forward
					best_house = hi
	if best_score == INF:
		# No site met every rule: fall back to a clearing across from house 0.
		var plan := plans[0]
		var s := float(plan["s"]) + 48.0
		best_pos = _road.point_at(s) - _across(s) * (float(plan["side"]) * 25.0)
		var house_pos: Vector3 = (plan["xform"] as Transform3D).origin
		best_forward = Vector3(house_pos.x - best_pos.x, 0.0, house_pos.z - best_pos.z).normalized()
		best_house = 0
	best_pos.y = _hf.get_height(best_pos.x, best_pos.z)
	_spawn = Transform3D(Basis.looking_at(best_forward, Vector3.UP), best_pos)
	var c := Vector2(best_pos.x, best_pos.z)
	_mask.mark_circle(c, CLEARING_RADIUS, WorldPlacementMask.CLEARING)
	_mask.mark_circle(c, 3.0, WorldPlacementMask.CORE)
	_hf.disturb_circle(c, 6.0, 0.45)
	# A faint trail out of the clearing towards the road frames the view.
	var trail_end := best_pos + best_forward * 30.0
	_mask.mark_segment(c, Vector2(trail_end.x, trail_end.z), 3.6, WorldPlacementMask.CLEARING)
	for k in 7:
		var q := best_pos + best_forward * (CLEARING_RADIUS + float(k) * 2.2)
		_hf.disturb_circle(Vector2(q.x, q.z), 1.8, 0.35)
	return best_house


## Glade around the intro reveal point plus a lane without trunks from it
## towards the cabin camera (the last stretch, where the line of sight runs
## below the canopy tops).
func _mark_reveal() -> void:
	var forward := -_spawn.basis.z
	var right := _spawn.basis.x
	var reveal := _spawn.origin + right * REVEAL_RIGHT + forward * REVEAL_FORWARD
	var viewer := _spawn.origin - forward * REVEAL_VIEW_BACK - right * REVEAL_VIEW_LEFT
	var r := Vector2(reveal.x, reveal.z)
	var toward := (Vector2(viewer.x, viewer.z) - r).normalized()
	_mask.mark_circle(r, REVEAL_GLADE_RADIUS, WorldPlacementMask.CLEARING)
	_mask.mark_segment(r, r + toward * REVEAL_LANE_LENGTH, REVEAL_LANE_HALF_WIDTH, WorldPlacementMask.CLEARING)


## Compass azimuth (degrees from -Z towards +X) of the moon: a little right
## of the line from the helicopter to the reveal point.
func _moon_azimuth() -> float:
	var forward := -_spawn.basis.z
	var to_reveal := _spawn.basis.x * (REVEAL_RIGHT + REVEAL_VIEW_LEFT) + forward * (REVEAL_FORWARD + REVEAL_VIEW_BACK)
	return rad_to_deg(atan2(to_reveal.x, -to_reveal.z)) + MOON_REVEAL_OFFSET


func _clearing_is_free(p: Vector3) -> bool:
	var blocked := WorldPlacementMask.HOUSE | WorldPlacementMask.YARD
	if _mask.has(p.x, p.z, blocked):
		return false
	for ring: float in [8.0, CLEARING_RADIUS + 2.0]:
		for k in 12:
			var a := TAU * float(k) / 12.0
			if _mask.has(p.x + cos(a) * float(ring), p.z + sin(a) * float(ring), blocked):
				return false
	return absf(_hf.lateral_at(p.x, p.z)) > CLEARING_RADIUS + 4.0


# --- Bounds and AI waypoints ------------------------------------------------------------------------

## Invisible walls just outside the play bounds (behind them the edge ridge and
## the dense tree band close the view).
func _build_boundary() -> void:
	var body := StaticBody3D.new()
	body.name = "BoundaryWalls"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for i in 4:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var along_x := i < 2
		var sgn := -1.0 if i % 2 == 0 else 1.0
		box.size = Vector3(PLAY_HALF * 2.0 + 4.0, 140.0, 2.0) if along_x else Vector3(2.0, 140.0, PLAY_HALF * 2.0 + 4.0)
		cs.shape = box
		cs.position = Vector3(0.0, 20.0, sgn * (PLAY_HALF + 1.0)) if along_x else Vector3(sgn * (PLAY_HALF + 1.0), 20.0, 0.0)
		body.add_child(cs)


## ~24 waypoints: a third along the road, the rest spread through the forest
## (at least 36 m apart, clear of houses, trunks and the landing clearing).
func _build_patrol_points(rng: RandomNumberGenerator) -> void:
	var span := _road_span(get_play_bounds().grow(-24.0))
	var road_count := 8
	for i in road_count:
		var s := lerpf(span.x, span.y, (float(i) + 0.5) / float(road_count))
		var p := _road.point_at(s)
		_patrol.append(Vector3(p.x, _hf.get_height(p.x, p.z), p.z))
	var limit := PLAY_HALF - 22.0
	var spawn_2d := Vector2(_spawn.origin.x, _spawn.origin.z)
	var min_gap := 36.0
	var attempts := 0
	while _patrol.size() < PATROL_COUNT and attempts < 4000:
		attempts += 1
		if attempts % 1000 == 0:
			min_gap *= 0.85
		var x := rng.randf_range(-limit, limit)
		var z := rng.randf_range(-limit, limit)
		if Vector2(x, z).distance_to(spawn_2d) < 30.0 or _distance_to_houses(x, z) < 12.0:
			continue
		var too_close := false
		for q in _patrol:
			if Vector2(q.x, q.z).distance_to(Vector2(x, z)) < min_gap:
				too_close = true
				break
		if too_close or not _forest.get_trees_in_radius(Vector3(x, 0.0, z), 2.5).is_empty():
			continue
		_patrol.append(Vector3(x, _hf.get_height(x, z), z))


# --- Graphics ---------------------------------------------------------------------------------------

func _on_graphics_settings_changed(config: Dictionary) -> void:
	_apply_graphics(config)


## Blends the fog towards the aerial profile while the active camera is high
## above the terrain (the intro helicopter and the fall from it).
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var p := camera.global_position
	var blend := smoothstep(AERIAL_FOG_LOW, AERIAL_FOG_HIGH, p.y - _hf.get_height(p.x, p.z))
	if blend == _aerial_blend or (absf(blend - _aerial_blend) < 0.004 and blend > 0.0 and blend < 1.0):
		return
	_aerial_blend = blend
	_atmosphere.set_aerial_blend(blend)
	_forest.set_horizon_distance(_atmosphere.get_opaque_distance())


func _apply_graphics(config: Dictionary) -> void:
	_atmosphere.apply_graphics(config)
	_fog_layers.apply_graphics(config)
	_forest.apply_graphics(config)
	_undergrowth.apply_graphics(config)
	_props.apply_graphics(config)
	var house_shadows := bool(config.get("house_light_shadows", false))
	for light in _lights:
		light.set_shadows_enabled(house_shadows)
