class_name WorldTerrain
extends Node3D
## Renders a WorldHeightfield as square mesh chunks and (optionally) gives it
## a native Jolt height-field collider on physics layer 1.

const CHUNK_QUADS := 32

static var _chunk_indices := PackedInt32Array()


## Builds the chunks overlapping `region` (x, z rectangle) and, when asked,
## the collision shape covering the whole grid.
func build(hf: WorldHeightfield, region: Rect2, with_collision: bool) -> void:
	var chunks := (WorldHeightfield.RESOLUTION - 1) / CHUNK_QUADS
	var chunk_size := float(CHUNK_QUADS) * WorldHeightfield.SPACING
	var material := WorldMaterials.terrain()
	for cz in chunks:
		for cx in chunks:
			var rect := Rect2(-WorldHeightfield.HALF_EXTENT + float(cx) * chunk_size,
					-WorldHeightfield.HALF_EXTENT + float(cz) * chunk_size, chunk_size, chunk_size)
			if not rect.intersects(region):
				continue
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			mi.mesh = _build_chunk(hf, cx * CHUNK_QUADS, cz * CHUNK_QUADS)
			mi.material_override = material
			mi.layers = WorldMaterials.OUTDOOR_LAYER
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	if with_collision:
		_build_collision(hf)


static func _build_chunk(hf: WorldHeightfield, ix0: int, iz0: int) -> ArrayMesh:
	var side := CHUNK_QUADS + 1
	var count := side * side
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	verts.resize(count)
	normals.resize(count)
	uvs.resize(count)
	uv2s.resize(count)
	colors.resize(count)
	var res := WorldHeightfield.RESOLUTION
	var i := 0
	for lz in side:
		var iz := iz0 + lz
		var z := hf.sample_z(iz)
		for lx in side:
			var ix := ix0 + lx
			var idx := iz * res + ix
			var x := hf.sample_x(ix)
			verts[i] = Vector3(x, hf.heights[idx], z)
			normals[i] = hf.sample_normal(ix, iz)
			uvs[i] = Vector2(x, z)
			uv2s[i] = Vector2(hf.road_lateral[idx], hf.road_along[idx])
			var axis := hf.road_axis[idx]
			colors[i] = Color(hf.moisture[idx], hf.disturbance[idx], axis.x * 0.5 + 0.5, axis.y * 0.5 + 0.5)
			i += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = _indices()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Shared index buffer of one chunk: each quad split along its (0,0)-(1,1)
## diagonal, the same split Jolt's height field and get_height() use.
static func _indices() -> PackedInt32Array:
	if _chunk_indices.is_empty():
		var side := CHUNK_QUADS + 1
		for z in CHUNK_QUADS:
			for x in CHUNK_QUADS:
				var i00 := z * side + x
				var i10 := i00 + 1
				var i01 := i00 + side
				var i11 := i01 + 1
				_chunk_indices.append_array(PackedInt32Array([i00, i10, i11, i00, i11, i01]))
	return _chunk_indices


func _build_collision(hf: WorldHeightfield) -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := HeightMapShape3D.new()
	shape.map_width = WorldHeightfield.RESOLUTION
	shape.map_depth = WorldHeightfield.RESOLUTION
	shape.map_data = hf.heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(WorldHeightfield.SPACING, 1.0, WorldHeightfield.SPACING)
	body.add_child(cs)
	add_child(body)
