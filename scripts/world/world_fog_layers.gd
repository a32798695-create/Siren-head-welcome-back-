class_name WorldFogLayers
extends Node3D
## Animated ground fog: up to MAX_LAYERS horizontal sheets stacked from ankle
## to above head height. Each sheet is a flat grid that follows the active
## camera in SNAP steps (so the noise never swims) and is draped over the
## terrain by ground_fog.gdshader using the world height texture. The preset
## decides how many sheets are visible (`fog_layers`) and the shader detail
## tier (`fog_detail`); the total opacity stays similar on every preset.

const MAX_LAYERS := 8
const GRID_SIZE := 128.0
const GRID_DIVISIONS := 40
const SNAP := 8.0
const LOWEST := 0.3
const HIGHEST := 3.7
## Summed opacity of all visible sheets (spread over however many are shown).
const TOTAL_ALPHA := 0.95

var _sheets: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _fixed_center := Vector2.INF


## `height_texture`/`height_rect` come from WorldHeightfield, `mask_texture`/
## `mask_rect` from WorldPlacementMask (fog-free house interiors).
func setup(height_texture: Texture2D, height_rect: Rect2, mask_texture: Texture2D, mask_rect: Rect2, fog_color := Color(0.6, 0.66, 0.75)) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(GRID_SIZE, GRID_SIZE)
	plane.subdivide_width = GRID_DIVISIONS - 1
	plane.subdivide_depth = GRID_DIVISIONS - 1
	# The vertex shader moves vertices to the terrain: keep culling generous.
	plane.custom_aabb = AABB(Vector3(-GRID_SIZE * 0.5, -60.0, -GRID_SIZE * 0.5), Vector3(GRID_SIZE, 120.0, GRID_SIZE))
	for i in MAX_LAYERS:
		var mat := WorldMaterials.new_ground_fog()
		mat.set_shader_parameter(&"height_map", height_texture)
		mat.set_shader_parameter(&"height_rect", Vector4(height_rect.position.x, height_rect.position.y, height_rect.size.x, height_rect.size.y))
		mat.set_shader_parameter(&"house_mask", mask_texture)
		mat.set_shader_parameter(&"mask_rect", Vector4(mask_rect.position.x, mask_rect.position.y, mask_rect.size.x, mask_rect.size.y))
		mat.set_shader_parameter(&"fog_albedo", Vector3(fog_color.r, fog_color.g, fog_color.b))
		mat.set_shader_parameter(&"edge_radius", GRID_SIZE * 0.5 - 4.0)
		mat.set_shader_parameter(&"seed_offset", float(i) * 0.137)
		mat.set_shader_parameter(&"noise_scale", 0.03 - float(i) * 0.0016)
		mat.set_shader_parameter(&"wind", Vector2(0.5 + float(i) * 0.07, 0.2 - float(i) * 0.05))
		mat.render_priority = i
		var sheet := MeshInstance3D.new()
		sheet.name = "FogSheet%d" % i
		sheet.mesh = plane
		sheet.material_override = mat
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sheet.layers = WorldMaterials.OUTDOOR_LAYER
		sheet.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(sheet)
		_sheets.append(sheet)
		_materials.append(mat)


## Keeps the sheets centred on a fixed point instead of following the camera.
func set_fixed_center(center: Vector2) -> void:
	_fixed_center = center
	_place(center)


func apply_graphics(config: Dictionary) -> void:
	var count := clampi(int(config.get("fog_layers", 4)), 0, MAX_LAYERS)
	var detail := int(config.get("fog_detail", 1))
	for i in MAX_LAYERS:
		var visible_sheet := i < count
		_sheets[i].visible = visible_sheet
		if not visible_sheet:
			continue
		var t := (float(i) + 0.5) / float(count)
		var offset := lerpf(LOWEST, HIGHEST, pow(t, 1.35))
		# Lower sheets are denser; the sum stays near TOTAL_ALPHA.
		var weight := 1.35 - t * 0.8
		var alpha := TOTAL_ALPHA * weight / float(count)
		_materials[i].set_shader_parameter(&"layer_offset", offset)
		_materials[i].set_shader_parameter(&"layer_alpha", alpha)
		_materials[i].set_shader_parameter(&"detail", detail)


func _process(_delta: float) -> void:
	if _fixed_center != Vector2.INF:
		return
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var p := camera.global_position
		_place(Vector2(p.x, p.z))


func _place(center: Vector2) -> void:
	var snapped_center := Vector3(snappedf(center.x, SNAP), 0.0, snappedf(center.y, SNAP))
	if is_inside_tree():
		global_position = snapped_center
	else:
		position = snapped_center
