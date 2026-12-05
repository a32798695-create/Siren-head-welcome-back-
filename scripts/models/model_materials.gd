class_name ModelMaterials
extends RefCounted
## Process-wide cache of the Models module's materials.
##
## Every material is a [ShaderMaterial] using one of the module's shaders with
## the shared [ModelTextures]; instances of the same model share materials, so
## building a second Siren Head or helicopter costs no material setup.
## Materials whose parameters are animated per instance (rotor blur, lights)
## are duplicated by their owners.

const _FLESH := preload("res://shaders/models/flesh.gdshader")
const _METAL := preload("res://shaders/models/painted_metal.gdshader")
const _TEETH := preload("res://shaders/models/teeth.gdshader")
const _RUBBER := preload("res://shaders/models/rubber.gdshader")
const _HULL := preload("res://shaders/models/hull.gdshader")
const _GLASS := preload("res://shaders/models/glass.gdshader")
const _ROTOR_BLUR := preload("res://shaders/models/rotor_blur.gdshader")
const _FABRIC := preload("res://shaders/models/fabric.gdshader")
const _NET := preload("res://shaders/models/net.gdshader")
const _FOOD := preload("res://shaders/models/food.gdshader")
const _BEAM := preload("res://shaders/models/searchlight_beam.gdshader")
const _FLARE := preload("res://shaders/models/light_flare.gdshader")

## Returns the shared material [param id] (see [method _create] for the list).
static func get_material(id: StringName) -> Material:
	var key := StringName("mat_" + id)
	var mat: Material = ModelCache.fetch(key)
	if mat == null:
		mat = _create(id)
		ModelCache.store(key, mat)
	return mat


## An unshaded, glowing material for lamps and indicator lights.
static func emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


static func _create(id: StringName) -> Material:
	match id:
		# --- Siren Head ---
		&"siren_flesh":
			return _mat(_FLESH, {})
		&"siren_metal":
			return _mat(_METAL, {"rust_amount": 0.5, "scratch_amount": 0.55})
		&"siren_pole":
			return _mat(_METAL, {"paint_color": Color(0.075, 0.06, 0.05), "rust_amount": 0.6,
				"scratch_amount": 0.2, "paint_roughness": 0.85, "paint_metallic": 0.05,
				"rust_dark": Color(0.12, 0.06, 0.035), "rust_light": Color(0.3, 0.16, 0.08)})
		&"siren_teeth":
			return _mat(_TEETH, {})
		&"cable":
			return _mat(_RUBBER, {"base_color": Color(0.018, 0.018, 0.02), "dirt_amount": 0.25,
				"base_roughness": 0.5, "detail_scale": Vector2(1.0, 8.0)})
		# --- Helicopter ---
		&"heli_hull":
			return _mat(_HULL, {})
		&"heli_dark":
			return _mat(_HULL, {"paint": Color(0.06, 0.065, 0.055), "panel_size": Vector2(2.5, 2.5),
				"grime_amount": 0.3, "roughness_base": 0.55})
		&"heli_interior":
			return _mat(_HULL, {"paint": Color(0.16, 0.17, 0.14), "quilt": 1.0, "grime_amount": 0.35})
		&"heli_floor":
			return _mat(_METAL, {"paint_color": Color(0.11, 0.115, 0.1), "rust_amount": 0.15,
				"scratch_amount": 0.8, "paint_roughness": 0.75, "tile": 2.0})
		&"heli_frame":
			return _mat(_METAL, {"paint_color": Color(0.14, 0.15, 0.12), "rust_amount": 0.1,
				"scratch_amount": 0.45, "paint_roughness": 0.6})
		&"heli_glass":
			return _mat(_GLASS, {})
		&"rotor_blur":
			return _mat(_ROTOR_BLUR, {})
		&"reflector":
			return _mat(_METAL, {"paint_color": Color(0.78, 0.78, 0.76), "rust_amount": 0.0,
				"scratch_amount": 0.0, "paint_roughness": 0.16, "paint_metallic": 1.0})
		&"search_beam":
			return _mat(_BEAM, {})
		&"search_flare":
			return _mat(_FLARE, {})
		&"canvas_red":
			return _mat(_FABRIC, {"base_color": Color(0.36, 0.06, 0.045), "dirt_amount": 0.4,
				"weave_scale": 260.0})
		&"canvas_seat":
			return _mat(_FABRIC, {"base_color": Color(0.2, 0.2, 0.15), "dirt_amount": 0.45})
		&"cargo_net":
			return _mat(_NET, {"strap_color": Color(0.17, 0.16, 0.1), "cell_size": Vector2(0.2, 0.2),
				"strap_width": 0.026, "diagonal": 1.0})
		&"webbing_red":
			return _mat(_NET, {"strap_color": Color(0.4, 0.06, 0.045), "cell_size": Vector2(0.11, 0.11),
				"strap_width": 0.045})
		&"rubber_dark":
			return _mat(_RUBBER, {"base_color": Color(0.03, 0.03, 0.03), "dirt_amount": 0.2})
		# --- Soldier ---
		&"camo":
			return _mat(_FABRIC, {"camo": 1.0, "base_color": Color(0.3, 0.28, 0.19), "dirt_amount": 0.3})
		&"vest":
			return _mat(_FABRIC, {"base_color": Color(0.2, 0.21, 0.14), "dirt_amount": 0.35,
				"weave_scale": 120.0, "roughness_base": 0.8})
		&"balaclava":
			return _mat(_FABRIC, {"base_color": Color(0.03, 0.03, 0.03), "dirt_amount": 0.1,
				"weave_scale": 300.0})
		&"helmet":
			return _mat(_METAL, {"paint_color": Color(0.17, 0.18, 0.11), "rust_amount": 0.05,
				"scratch_amount": 0.35, "paint_roughness": 0.8, "paint_metallic": 0.0,
				"bare_metal": Color(0.3, 0.3, 0.28)})
		&"gear_black":
			return _mat(_METAL, {"paint_color": Color(0.025, 0.025, 0.025), "rust_amount": 0.0,
				"scratch_amount": 0.3, "paint_roughness": 0.45, "paint_metallic": 0.3})
		&"boots":
			return _mat(_RUBBER, {"base_color": Color(0.04, 0.035, 0.03), "dirt_color": Color(0.2, 0.16, 0.11),
				"dirt_amount": 0.55, "base_roughness": 0.7})
		&"gloves":
			return _mat(_RUBBER, {"base_color": Color(0.05, 0.045, 0.035), "dirt_amount": 0.3,
				"base_roughness": 0.75})
		&"lens":
			return _mat(_GLASS, {"tint": Color(0.02, 0.06, 0.04), "base_alpha": 0.85})
		# --- First-person arms ---
		&"sleeve":
			return _mat(_FABRIC, {"base_color": Color(0.17, 0.15, 0.1), "dirt_amount": 0.45,
				"weave_scale": 220.0})
		&"hand_skin":
			return _mat(_FLESH, {"crevice_color": Color(0.16, 0.09, 0.06), "dark_color": Color(0.42, 0.28, 0.21),
				"mid_color": Color(0.62, 0.45, 0.35), "dust_color": Color(0.33, 0.26, 0.19),
				"rust_color": Color(0.5, 0.3, 0.24), "keratin_color": Color(0.55, 0.45, 0.38),
				"detail_scale": 6.0, "crack_strength": 0.12, "rust_strength": 0.25, "dust_strength": 0.75,
				"normal_depth": 0.6, "base_roughness": 0.75, "rim_strength": 0.0})
		# --- Food ---
		&"apple":
			return _mat(_FOOD, {"kind": 0})
		&"can":
			return _mat(_FOOD, {"kind": 1, "color_a": Color(0.55, 0.1, 0.06), "color_b": Color(0.85, 0.7, 0.2),
				"color_c": Color(0.9, 0.85, 0.7)})
		&"pouch":
			return _mat(_FOOD, {"kind": 2, "color_a": Color(0.5, 0.42, 0.28)})
		&"beans":
			return _mat(_FOOD, {"kind": 3, "color_a": Color(0.45, 0.16, 0.06), "color_b": Color(0.6, 0.27, 0.1),
				"color_c": Color(0.75, 0.45, 0.2)})
		&"ration_bar":
			return _mat(_FOOD, {"kind": 3, "color_a": Color(0.5, 0.36, 0.2), "color_b": Color(0.62, 0.47, 0.28),
				"color_c": Color(0.75, 0.62, 0.42)})
	push_error("ModelMaterials: unknown material %s" % id)
	return StandardMaterial3D.new()


static func _mat(shader: Shader, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter(&"fine_noise", ModelTextures.get_texture(ModelTextures.FINE))
	m.set_shader_parameter(&"blotch_noise", ModelTextures.get_texture(ModelTextures.BLOTCH))
	m.set_shader_parameter(&"cell_noise", ModelTextures.get_texture(ModelTextures.CELLS))
	m.set_shader_parameter(&"detail_normal", ModelTextures.get_texture(ModelTextures.FLESH_NORMAL))
	m.set_shader_parameter(&"metal_normal", ModelTextures.get_texture(ModelTextures.METAL_NORMAL))
	m.set_shader_parameter(&"cloth_normal", ModelTextures.get_texture(ModelTextures.CLOTH_NORMAL))
	for key: String in params:
		m.set_shader_parameter(StringName(key), params[key])
	return m
