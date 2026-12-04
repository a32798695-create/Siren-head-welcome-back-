class_name WorldUndergrowth
extends Node3D
## Forest-floor detail: ferns, grass, brush, small stones and saplings in
## DETAIL_CELL cells (density and draw distance follow the preset), plus
## boulders, fallen logs and stumps in coarser DEBRIS_CELL cells; the big
## debris collides (physics layer 1).
##
## Instances are generated in random order, so the preset's detail_density is
## applied live by showing the first N instances of each MultiMesh.

const DETAIL_CELL := 32.0
const DEBRIS_CELL := 64.0

enum Kind { FERN, GRASS, BRUSH, STONE, SAPLING, BOULDER, LOG, STUMP }

## Instances per square metre at detail_density 1.0.
const _DENSITY: PackedFloat32Array = [1.0 / 13.0, 1.0 / 11.0, 1.0 / 38.0, 1.0 / 42.0, 1.0 / 85.0, 1.0 / 650.0, 1.0 / 900.0, 1.0 / 700.0]

var _detail_instances: Array[MultiMeshInstance3D] = []
var _detail_counts := PackedInt32Array()
var _debris_instances: Array[MultiMeshInstance3D] = []
var _collision_body: StaticBody3D


## Generates everything inside `region`. Collision is created only for debris
## inside `collision_bounds` (pass an empty Rect2 to skip collision).
func build(hf: WorldHeightfield, mask: WorldPlacementMask, region: Rect2, collision_bounds: Rect2, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	if collision_bounds.has_area():
		_collision_body = StaticBody3D.new()
		_collision_body.name = "DebrisBody"
		_collision_body.collision_layer = 1
		_collision_body.collision_mask = 0
		add_child(_collision_body)
	_build_layer(hf, mask, rng, region, DETAIL_CELL, [Kind.FERN, Kind.GRASS, Kind.BRUSH, Kind.STONE, Kind.SAPLING], collision_bounds)
	_build_layer(hf, mask, rng, region, DEBRIS_CELL, [Kind.BOULDER, Kind.LOG, Kind.STUMP], collision_bounds)


## Applies detail density / draw distances from Settings.get_graphics_config().
func apply_graphics(config: Dictionary) -> void:
	var density := clampf(float(config["detail_density"]), 0.0, 1.0)
	var detail_range := float(config["detail_draw_distance"])
	WorldMaterials.foliage().set_shader_parameter(&"fade_distance", detail_range)
	for i in _detail_instances.size():
		var mmi := _detail_instances[i]
		mmi.multimesh.visible_instance_count = int(ceil(float(_detail_counts[i]) * density))
		mmi.visibility_range_end = detail_range + DETAIL_CELL * 0.71
	var debris_range := minf(float(config["tree_draw_distance"]), 90.0) + DEBRIS_CELL * 0.71
	for mmi in _debris_instances:
		mmi.visibility_range_end = debris_range


# --- Internals -----------------------------------------------------------------

func _build_layer(hf: WorldHeightfield, mask: WorldPlacementMask, rng: RandomNumberGenerator, region: Rect2, cell: float, kinds: Array, collision_bounds: Rect2) -> void:
	var nx := int(ceil(region.size.x / cell))
	var nz := int(ceil(region.size.y / cell))
	for cz in nz:
		for cx in nx:
			var rect := Rect2(region.position + Vector2(cx, cz) * cell, Vector2(cell, cell)).intersection(region)
			if not rect.has_area():
				continue
			for kind: int in kinds:
				var xforms := _place(hf, mask, rng, rect, kind, collision_bounds)
				if not xforms.is_empty():
					_add_cell(xforms, kind, "%s_%d_%d" % [Kind.keys()[kind], cx, cz])


func _place(hf: WorldHeightfield, mask: WorldPlacementMask, rng: RandomNumberGenerator, rect: Rect2, kind: int, collision_bounds: Rect2) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var expected := rect.get_area() * _DENSITY[kind]
	var count := int(expected) + (1 if rng.randf() < expected - floorf(expected) else 0)
	var hw := WorldRoad.HALF_WIDTH
	for attempt in count:
		var x := rect.position.x + rng.randf() * rect.size.x
		var z := rect.position.y + rng.randf() * rect.size.y
		var roll := rng.randf()
		var yaw := rng.randf() * TAU
		var size := rng.randf()
		if mask.has(x, z, WorldPlacementMask.HOUSE | WorldPlacementMask.CORE):
			continue
		var lat := absf(hf.lateral_at(x, z))
		var wet := hf.moisture_at(x, z)
		var big := WorldPlacementMask.YARD | WorldPlacementMask.CLEARING | WorldPlacementMask.PROP
		var scale := 1.0
		match kind:
			Kind.FERN:
				if lat < hw + 0.9 or roll > 0.35 + wet * 0.8:
					continue
				scale = lerpf(0.7, 1.35, size)
			Kind.GRASS:
				if (lat < hw + 0.4 and lat > 0.35) or (lat <= 0.35 and roll > 0.25) or roll > 1.15 - wet * 0.6:
					continue
				scale = lerpf(0.8, 1.4, size)
			Kind.BRUSH:
				if lat < hw + 2.5 or mask.has(x, z, WorldPlacementMask.YARD):
					continue
				scale = lerpf(0.7, 1.5, size)
			Kind.STONE:
				scale = lerpf(0.25, 0.7, size * size)
			Kind.SAPLING:
				if lat < hw + 4.0 or mask.has(x, z, big):
					continue
				scale = lerpf(0.55, 1.35, size)
			Kind.BOULDER:
				if lat < hw + 4.5 or mask.has(x, z, big):
					continue
				scale = lerpf(0.7, 2.1, size * size)
			Kind.LOG:
				var dir := Vector2(cos(yaw), -sin(yaw)) * WorldPlantMeshes.LOG_LENGTH * 0.55
				if lat < hw + 6.0 or absf(hf.lateral_at(x + dir.x, z + dir.y)) < hw + 4.0 or absf(hf.lateral_at(x - dir.x, z - dir.y)) < hw + 4.0:
					continue
				if mask.has(x, z, big) or mask.has(x + dir.x, z + dir.y, big) or mask.has(x - dir.x, z - dir.y, big):
					continue
				scale = lerpf(0.75, 1.25, size)
			Kind.STUMP:
				if lat < hw + 3.0 or mask.has(x, z, WorldPlacementMask.YARD | WorldPlacementMask.PROP):
					continue
				scale = lerpf(0.6, 1.2, size)
		var basis := Basis(Vector3.UP, yaw)
		if kind == Kind.LOG:
			var n := hf.get_normal(x, z)
			basis = Basis(Quaternion(Vector3.UP, n)) * basis
		var xf := Transform3D(basis.scaled_local(Vector3.ONE * scale), Vector3(x, hf.get_height(x, z) - (0.05 if kind != Kind.LOG else 0.12), z))
		out.append(xf)
		if collision_bounds.has_point(Vector2(x, z)) and _collision_body != null:
			_add_collider(kind, xf, scale)
	return out


func _add_cell(xforms: Array[Transform3D], kind: int, cell_name: String) -> void:
	var mesh: Mesh
	var material: Material
	match kind:
		Kind.FERN:
			mesh = WorldPlantMeshes.fern()
		Kind.GRASS:
			mesh = WorldPlantMeshes.grass()
		Kind.BRUSH:
			mesh = WorldPlantMeshes.brush()
		Kind.STONE:
			mesh = WorldPlantMeshes.rock_small()
		Kind.SAPLING:
			mesh = WorldTreeMeshes.sapling_mesh()
		Kind.BOULDER:
			mesh = WorldPlantMeshes.rock_large()
		Kind.LOG:
			mesh = WorldPlantMeshes.fallen_log()
		Kind.STUMP:
			mesh = WorldPlantMeshes.stump()
	match kind:
		Kind.STONE, Kind.BOULDER:
			material = WorldMaterials.rock()
		Kind.SAPLING, Kind.LOG, Kind.STUMP:
			material = WorldMaterials.tree_near()
		_:
			material = WorldMaterials.foliage()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = cell_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.layers = WorldMaterials.OUTDOOR_LAYER
	mmi.visibility_range_end_margin = 4.0
	var is_debris := kind >= Kind.BOULDER
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if is_debris or kind == Kind.SAPLING else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	if is_debris:
		_debris_instances.append(mmi)
	else:
		_detail_instances.append(mmi)
		_detail_counts.append(xforms.size())


func _add_collider(kind: int, xf: Transform3D, scale: float) -> void:
	var cs := CollisionShape3D.new()
	match kind:
		Kind.BOULDER:
			var sphere := SphereShape3D.new()
			sphere.radius = 0.85 * scale
			cs.shape = sphere
			cs.position = xf.origin + Vector3(0.0, 0.15 * scale, 0.0)
		Kind.LOG:
			var capsule := CapsuleShape3D.new()
			capsule.radius = WorldPlantMeshes.LOG_RADIUS * scale
			capsule.height = WorldPlantMeshes.LOG_LENGTH * scale
			cs.shape = capsule
			cs.transform = Transform3D(xf.basis.orthonormalized() * Basis(Vector3.FORWARD, PI * 0.5), xf * Vector3(0.0, WorldPlantMeshes.LOG_RADIUS * 0.85, 0.0))
		Kind.STUMP:
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.42 * scale
			cyl.height = 0.7 * scale
			cs.shape = cyl
			cs.position = xf.origin + Vector3(0.0, 0.3 * scale, 0.0)
		_:
			cs.free()
			return
	_collision_body.add_child(cs)
