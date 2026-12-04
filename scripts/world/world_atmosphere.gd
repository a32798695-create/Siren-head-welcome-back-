class_name WorldAtmosphere
extends Node3D
## Night sky, moon, fog and post-processing for a world scene (ForestWorld and
## MenuBackdrop each own one).
##
## Calibrated for phone screens: the scene is dark but never black. A cool
## ambient term keeps the near forest floor readable, the moon gives a faint
## key light and rims, and depth fog lit by the moon (with forward scatter
## around it) turns everything beyond ~40 m into layered silhouettes, so a
## 12 m figure stays readable as a dark shape at 30-50 m while the tree draw
## distance always ends inside fully opaque fog. A mild height fog thickens
## the hollows. Dust motes drift around the camera on High and Ultra.

const MOON_COLOR := Color(0.66, 0.75, 0.98)
const FOG_COLOR := Color(0.052, 0.064, 0.086)
const AMBIENT_COLOR := Color(0.13, 0.15, 0.2)

## Fraction of the tree draw distance at which the depth fog is opaque.
@export var fog_end_factor := 0.94
@export var fog_begin := 1.5
@export var fog_curve := 0.8
@export var ambient_energy := 0.55
@export var moon_energy := 0.32
@export var exposure := 1.25

var environment: Environment
var world_environment: WorldEnvironment
var moon: DirectionalLight3D

var _dust: CPUParticles3D
var _structure_materials: Array[ShaderMaterial] = []
var _fog_end_override := 0.0


## Creates the environment and moon. Azimuth is measured in degrees from -Z
## towards +X (compass-like); elevation above the horizon.
func setup(moon_azimuth_deg: float, moon_elevation_deg: float) -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = WorldMaterials.sky()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = AMBIENT_COLOR
	environment.ambient_light_energy = ambient_energy
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = exposure
	environment.tonemap_white = 6.0
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = FOG_COLOR
	environment.fog_light_energy = 1.0
	environment.fog_sun_scatter = 0.45
	environment.fog_density = 1.0
	environment.fog_depth_begin = fog_begin
	environment.fog_depth_end = 100.0
	environment.fog_depth_curve = fog_curve
	environment.fog_sky_affect = 0.62
	environment.fog_height = -3.0
	environment.fog_height_density = 0.045
	environment.glow_enabled = false
	environment.glow_intensity = 0.55
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 0.85
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.adjustment_enabled = true
	environment.adjustment_brightness = 1.0
	environment.adjustment_contrast = 1.08
	environment.adjustment_saturation = 0.78
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	var az := deg_to_rad(moon_azimuth_deg)
	var el := deg_to_rad(moon_elevation_deg)
	var to_moon := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	moon.basis = Basis.looking_at(-to_moon, Vector3.UP if absf(to_moon.y) < 0.99 else Vector3.FORWARD)
	moon.light_color = MOON_COLOR
	moon.light_energy = moon_energy
	moon.light_specular = 0.35
	moon.shadow_enabled = false
	moon.shadow_bias = 0.08
	moon.shadow_normal_bias = 1.6
	moon.shadow_blur = 1.5
	moon.directional_shadow_max_distance = 70.0
	moon.directional_shadow_fade_start = 0.75
	moon.directional_shadow_blend_splits = true
	add_child(moon)

	_dust = CPUParticles3D.new()
	_dust.name = "Dust"
	_dust.amount = 160
	_dust.lifetime = 9.0
	_dust.preprocess = 9.0
	_dust.local_coords = false
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_dust.emission_box_extents = Vector3(9.0, 3.5, 9.0)
	_dust.direction = Vector3(0.3, 0.1, 0.2)
	_dust.spread = 180.0
	_dust.gravity = Vector3(0.0, -0.015, 0.0)
	_dust.initial_velocity_min = 0.02
	_dust.initial_velocity_max = 0.12
	_dust.scale_amount_min = 0.5
	_dust.scale_amount_max = 1.2
	var quad := QuadMesh.new()
	quad.size = Vector2(0.025, 0.025)
	quad.material = WorldMaterials.dust()
	_dust.mesh = quad
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.emitting = false
	_dust.visible = false
	add_child(_dust)

	_structure_materials = [WorldMaterials.structure_house(), WorldMaterials.structure_props()]


## Forces a fixed depth-fog end (the menu clearing), 0 = follow the preset.
func set_fog_end_override(distance: float) -> void:
	_fog_end_override = distance
	environment.fog_depth_end = distance if distance > 0.0 else environment.fog_depth_end


## Applies a Settings.get_graphics_config() dictionary.
func apply_graphics(config: Dictionary) -> void:
	var draw := float(config.get("tree_draw_distance", 100.0))
	environment.fog_depth_end = _fog_end_override if _fog_end_override > 0.0 else draw * fog_end_factor
	environment.glow_enabled = bool(config.get("glow", false))
	environment.ssao_enabled = bool(config.get("ssao", false)) and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	environment.ssao_radius = 1.2
	environment.ssao_intensity = 1.6
	var shadows := bool(config.get("moon_shadows", false))
	moon.shadow_enabled = shadows
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if int(config.get("quality", 1)) >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# Without shadows the structure shader darkens moonlight indoors itself.
	for mat in _structure_materials:
		mat.set_shader_parameter(&"moon_occlusion", 0.0 if shadows else 1.0)
	var dust_on := int(config.get("quality", 1)) >= 2
	_dust.emitting = dust_on
	_dust.visible = dust_on
	set_process(dust_on)


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		_dust.global_position = camera.global_position
