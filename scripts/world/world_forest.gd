class_name WorldForest
extends Node3D
## The pine forest: deterministic scattering, chunked MultiMesh rendering with
## near/far LOD cells, trunk collision and a spatial index for queries.
##
## Trees are scattered on a jittered grid whose acceptance follows a clustering
## noise (thickets and thinner stands); a denser band closes the map edges.
## Each CELL_SIZE cell holds one near and one far MultiMeshInstance3D per tree
## variant; visibility ranges (measured to the cell centre) switch between
## them at the preset's near distance and tree draw distance. Beyond the draw
## distance one horizon MultiMesh per cell (a very light shared silhouette)
## carries the forest on to `horizon_distance`, where the fog is opaque, so
## the end of the trees is never visible (also from the intro helicopter).
## Near-range shadows come from shadow-only copies of the far cells.

const CELL_SIZE := 512.0 / 12.0
const BUCKET_SIZE := 16.0
const COLLISION_HEIGHT := 14.0
## Near-LOD radius (m) per quality preset (Low, Medium, High, Ultra).
const NEAR_DISTANCE: PackedFloat32Array = [28.0, 38.0, 50.0, 64.0]

## Tree base positions (x, ground y, z) and trunk radii, index-aligned.
var tree_positions := PackedVector3Array()
var tree_radii := PackedFloat32Array()
## Distance (m) up to which the horizon LOD continues past the preset's tree
## draw distance; ForestWorld sets it to the fog's opaque distance. 0 = none.
var horizon_distance := 0.0

var _transforms: Array[Transform3D] = []
var _variants := PackedInt32Array()
var _customs := PackedColorArray()
var _bucket_dim := 0
var _bucket_half := 0.0
var _buckets: Array[PackedInt32Array] = []
var _near_instances: Array[MultiMeshInstance3D] = []
var _far_instances: Array[MultiMeshInstance3D] = []
var _shadow_instances: Array[MultiMeshInstance3D] = []
var _horizon_instances: Array[MultiMeshInstance3D] = []
var _cast_shadows := true
var _far_end := 0.0


## Scatters trees over `region`. `blocked` flags in `mask` and the road
## corridor stay free; `edge_band` (distance from the region centre, Chebyshev)
## starts the dense boundary wall (INF disables it).
func scatter(hf: WorldHeightfield, mask: WorldPlacementMask, region: Rect2, seed: int, edge_band := INF, density := 1.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var cluster := FastNoiseLite.new()
	cluster.seed = seed + 5
	cluster.frequency = 1.0 / 55.0
	cluster.fractal_octaves = 2
	var blocked := WorldPlacementMask.HOUSE | WorldPlacementMask.YARD | WorldPlacementMask.CLEARING | WorldPlacementMask.PROP
	var road_clear := WorldRoad.HALF_WIDTH + 4.4
	_add_grid(hf, mask, rng, cluster, region, 5.4, blocked, road_clear, edge_band, density, false)
	if edge_band < INF:
		_add_grid(hf, mask, rng, cluster, region, 3.6, blocked, road_clear, edge_band, density, true)
	_build_buckets()


## Creates the MultiMesh cells. Call once after scatter().
func build_visuals(cast_shadows := true) -> void:
	_cast_shadows = cast_shadows
	# cell -> one Array of tree indices per variant (Arrays are shared references).
	var cells: Dictionary[Vector2i, Array] = {}
	for i in _transforms.size():
		var key := Vector2i(floori((_transforms[i].origin.x + 256.0) / CELL_SIZE), floori((_transforms[i].origin.z + 256.0) / CELL_SIZE))
		if not cells.has(key):
			var lists: Array = []
			for v in WorldTreeMeshes.VARIANT_COUNT:
				lists.append([])
			cells[key] = lists
		var bucket: Array = cells[key][_variants[i]]
		bucket.append(i)
	for key: Vector2i in cells:
		for v in WorldTreeMeshes.VARIANT_COUNT:
			var ids := PackedInt32Array(cells[key][v])
			if ids.is_empty():
				continue
			var near := _make_cell(ids, WorldTreeMeshes.near_mesh(v), WorldMaterials.tree_near(), "Near_%d_%d_%d" % [key.x, key.y, v])
			var far := _make_cell(ids, WorldTreeMeshes.far_mesh(v), WorldMaterials.tree_far(), "Far_%d_%d_%d" % [key.x, key.y, v])
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_near_instances.append(near)
			_far_instances.append(far)
			if _cast_shadows:
				# Shadows inside the near range come from the light far mesh
				# (a quarter of the triangles; it shares the far MultiMesh).
				var proxy := MultiMeshInstance3D.new()
				proxy.name = "Shadow_%d_%d_%d" % [key.x, key.y, v]
				proxy.multimesh = far.multimesh
				proxy.material_override = WorldMaterials.tree_far()
				proxy.layers = WorldMaterials.OUTDOOR_LAYER
				proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				proxy.visibility_range_end_margin = 3.0
				add_child(proxy)
				_shadow_instances.append(proxy)
		# Horizon LOD: every living tree of the cell in one MultiMesh (snags are
		# too thin to matter at that range).
		var living := PackedInt32Array()
		for v in WorldTreeMeshes.VARIANT_COUNT:
			if v != WorldTreeMeshes.Variant.SNAG:
				living.append_array(PackedInt32Array(cells[key][v]))
		if not living.is_empty():
			var horizon := _make_cell(living, WorldTreeMeshes.horizon_mesh(), WorldMaterials.tree_far(), "Horizon_%d_%d" % [key.x, key.y])
			horizon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_horizon_instances.append(horizon)


## Adds trunk colliders (physics layer 1) for trees inside `bounds`.
func build_collision(bounds: Rect2) -> void:
	var shapes: Dictionary[int, CylinderShape3D] = {}
	var bodies: Dictionary[Vector2i, StaticBody3D] = {}
	for i in _transforms.size():
		var xf := _transforms[i]
		if not bounds.has_point(Vector2(xf.origin.x, xf.origin.z)):
			continue
		var key := Vector2i(floori((xf.origin.x + 256.0) / CELL_SIZE), floori((xf.origin.z + 256.0) / CELL_SIZE))
		if not bodies.has(key):
			var body := StaticBody3D.new()
			body.name = "Trunks_%d_%d" % [key.x, key.y]
			body.collision_layer = 1
			body.collision_mask = 0
			bodies[key] = body
		var radius_key := int(round(tree_radii[i] * 20.0))
		if not shapes.has(radius_key):
			var cyl := CylinderShape3D.new()
			cyl.radius = maxf(float(radius_key) / 20.0, 0.1)
			cyl.height = COLLISION_HEIGHT
			shapes[radius_key] = cyl
		var cs := CollisionShape3D.new()
		cs.shape = shapes[radius_key]
		var upright := Basis(xf.basis.get_rotation_quaternion())
		cs.transform = Transform3D(upright, xf.origin + upright.y * (COLLISION_HEIGHT * 0.5))
		bodies[key].add_child(cs)
	for key: Vector2i in bodies:
		add_child(bodies[key])


## Applies tree LOD/draw distances from Settings.get_graphics_config().
func apply_graphics(config: Dictionary) -> void:
	var half_diag := CELL_SIZE * 0.7072
	var near_end := NEAR_DISTANCE[clampi(int(config["quality"]), 0, 3)] + half_diag
	var far_end := float(config["tree_draw_distance"]) + half_diag
	for mmi in _near_instances:
		mmi.visibility_range_end = near_end
	for mmi in _shadow_instances:
		mmi.visibility_range_end = near_end
	for mmi in _far_instances:
		mmi.visibility_range_begin = near_end
		mmi.visibility_range_end = far_end
	_far_end = far_end
	_apply_horizon()


## Moves the end of the horizon LOD (cheap: called while the fog changes).
func set_horizon_distance(distance: float) -> void:
	horizon_distance = distance
	_apply_horizon()


func _apply_horizon() -> void:
	var horizon_end := horizon_distance + CELL_SIZE * 0.7072
	for mmi in _horizon_instances:
		mmi.visible = horizon_distance > 0.0 and horizon_end > _far_end
		mmi.visibility_range_begin = _far_end
		mmi.visibility_range_end = horizon_end


## Trees whose base lies within `radius` (horizontal) of `center`:
## Vector4(x, ground_y, z, trunk_radius).
func get_trees_in_radius(center: Vector3, radius: float) -> PackedVector4Array:
	var out := PackedVector4Array()
	var r2 := radius * radius
	var b0 := _bucket_of(center.x - radius, center.z - radius)
	var b1 := _bucket_of(center.x + radius, center.z + radius)
	for bz in range(b0.y, b1.y + 1):
		for bx in range(b0.x, b1.x + 1):
			for i in _buckets[bz * _bucket_dim + bx]:
				var p := tree_positions[i]
				var dx := p.x - center.x
				var dz := p.z - center.z
				if dx * dx + dz * dz <= r2:
					out.append(Vector4(p.x, p.y, p.z, tree_radii[i]))
	return out


## Number of scattered trees.
func get_tree_count() -> int:
	return tree_positions.size()


# --- Internals -----------------------------------------------------------------

func _add_grid(hf: WorldHeightfield, mask: WorldPlacementMask, rng: RandomNumberGenerator, cluster: FastNoiseLite,
		region: Rect2, step: float, blocked: int, road_clear: float, edge_band: float, density: float, band_only: bool) -> void:
	var nx := int(region.size.x / step)
	var nz := int(region.size.y / step)
	var center := region.get_center()
	var jitter := step * 0.5 - 0.7
	for gz in nz:
		for gx in nx:
			var x := region.position.x + (float(gx) + 0.5) * step + rng.randf_range(-jitter, jitter)
			var z := region.position.y + (float(gz) + 0.5) * step + rng.randf_range(-jitter, jitter)
			var roll := rng.randf()
			var variant_roll := rng.randf()
			var edge := maxf(absf(x - center.x), absf(z - center.y))
			var in_band := edge >= edge_band
			if band_only != in_band:
				continue
			var chance := 0.92 if in_band else clampf(0.42 + cluster.get_noise_2d(x, z) * 0.75, 0.12, 0.95)
			if roll > chance * density:
				continue
			if absf(hf.lateral_at(x, z)) < road_clear or mask.has(x, z, blocked):
				continue
			_add_tree(hf, rng, x, z, variant_roll)


func _add_tree(hf: WorldHeightfield, rng: RandomNumberGenerator, x: float, z: float, variant_roll: float) -> void:
	var variant := WorldTreeMeshes.Variant.SPRUCE
	if variant_roll < 0.09:
		variant = WorldTreeMeshes.Variant.SNAG
	elif variant_roll < 0.3:
		variant = WorldTreeMeshes.Variant.SCRAGGLY
	elif variant_roll < 0.6:
		variant = WorldTreeMeshes.Variant.TALL_PINE
	var height := rng.randf_range(18.0, 30.0)
	if variant == WorldTreeMeshes.Variant.SNAG:
		height *= 0.85
	var sy := height / WorldTreeMeshes.REFERENCE_HEIGHT
	var sxz := rng.randf_range(0.85, 1.15) * sqrt(sy)
	var basis := Basis(Vector3.UP, rng.randf() * TAU)
	if rng.randf() < 0.045:
		var axis := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()
		basis = Basis(axis, deg_to_rad(rng.randf_range(4.0, 11.0))) * basis
	basis = basis.scaled_local(Vector3(sxz, sy, sxz))
	var ground := hf.get_height(x, z)
	var xf := Transform3D(basis, Vector3(x, ground - 0.12, z))
	_transforms.append(xf)
	_variants.append(variant)
	_customs.append(Color(rng.randf(), rng.randf(), 0.0, 0.0))
	tree_positions.append(Vector3(x, ground, z))
	tree_radii.append(WorldTreeMeshes.trunk_radius(variant) * sxz)


func _make_cell(ids: PackedInt32Array, mesh: Mesh, material: Material, cell_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = ids.size()
	for j in ids.size():
		mm.set_instance_transform(j, _transforms[ids[j]])
		mm.set_instance_custom_data(j, _customs[ids[j]])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = cell_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.layers = WorldMaterials.OUTDOOR_LAYER
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_begin_margin = 3.0
	mmi.visibility_range_end_margin = 3.0
	add_child(mmi)
	return mmi


func _bucket_of(x: float, z: float) -> Vector2i:
	return Vector2i(clampi(int((x + _bucket_half) / BUCKET_SIZE), 0, _bucket_dim - 1),
			clampi(int((z + _bucket_half) / BUCKET_SIZE), 0, _bucket_dim - 1))


func _build_buckets() -> void:
	_bucket_half = WorldHeightfield.HALF_EXTENT
	_bucket_dim = int(ceil(_bucket_half * 2.0 / BUCKET_SIZE))
	var lists: Array[Array] = []
	lists.resize(_bucket_dim * _bucket_dim)
	for i in lists.size():
		lists[i] = []
	for i in tree_positions.size():
		var b := _bucket_of(tree_positions[i].x, tree_positions[i].z)
		lists[b.y * _bucket_dim + b.x].append(i)
	_buckets.clear()
	for list in lists:
		_buckets.append(PackedInt32Array(list))
