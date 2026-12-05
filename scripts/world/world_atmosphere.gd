class_name WorldAtmosphere
extends Node3D
## Night sky, moon, fog and post-processing for a world scene (ForestWorld and
## MenuBackdrop each own one).
##
## Calibrated for phone screens: the scene is dark but never black. A cool
## ambient term keeps the near forest floor readable, the moon gives a faint
## key light and rims, and a pale moonlit depth fog (brighter around the moon
## through forward scatter) turns the forest into layered silhouettes. The
## fog is the same on every preset. At eye level it is ~20 % at 30 m, ~45 %
## at 50 m and opaque at `fog_end`, so a 12 m figure reads as a dark shape
## at 30-50 m and vanishes beyond ~90 m. Seen from well above the trees (the
## intro helicopter) the dense mist lies below the line of sight: the owner
## blends towards the aerial profile with set_aerial_blend(), where a figure
## at 80-90 m still stands out against the mist. Trees beyond the preset's
## draw distance continue as a horizon LOD up to get_opaque_distance(), and
## the sky below the horizon has the fog colour, so neither the end of the
## forest nor the camera far plane ever shows. A mild height fog thickens
## the hollows. Dust motes drift around the camera on High and Ultra.

const MOON_COLOR := Color(0.66, 0.75, 0.98)
## Keep in sync with horizon_color/ground_color in night_sky.gdshader.
const FOG_COLOR := Color(0.16, 0.19, 0.235)
const AMBIENT_COLOR := Color(0.13, 0.15, 0.2)
## Fraction of fog_end beyond which the fog hides everything (> 97 %).
const OPAQUE_FRACTION := 0.92

## Eye-level depth fog: opaque at fog_end (m).
@export var fog_end := 120.0
@export var fog_begin := 1.5
@export var fog_curve := 0.85
## Aerial depth fog (camera high above the canopy).
@export var aerial_fog_begin := 25.0
@export var aerial_fog_end := 158.0
@export var aerial_fog_curve := 1.0
@export var ambient_energy := 2.0
@export var moon_energy := 0.42
@export var exposure := 1.3

var environment: Environment
var world_environment: WorldEnvironment
var moon: DirectionalLight3D

var _dust: CPUParticles3D
var _structure_materials: Array[ShaderMaterial] = []
var _fog_end_override := 0.0
var _aerial := 0.0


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
	_apply_fog()
	environment.fog_sky_affect = 0.62
	environment.fog_height = -3.0
	environment.fog_height_density = 0.045
	environment.glow_enabled = false
	# SSAO (High/Ultra): contact darkening where trunks, walls, furniture and
	# props meet the ground. The night is mostly ambient-lit, so it acts on the
	# ambient term with a little on direct light (the flashlight) too.
	environment.ssao_enabled = false
	environment.ssao_radius = 1.1
	environment.ssao_intensity = 2.2
	environment.ssao_power = 1.6
	environment.ssao_detail = 0.6
	environment.ssao_horizon = 0.06
	environment.ssao_sharpness = 0.98
	environment.ssao_light_affect = 0.2
	environment.ssao_ao_channel_affect = 0.0
	environment.glow_intensity = 0.55
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 0.85
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.adjustment_enabled = true
	environment.adjustment_brightness = 1.0
	# Contrast stays at 1: the adjustment pivots around mid-grey after
	# tonemapping and would clip the dimly lit forest floor to black.
	environment.adjustment_contrast = 1.0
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


## Forces a fixed depth-fog end (the small menu clearing), 0 = use fog_end.
func set_fog_end_override(distance: float) -> void:
	_fog_end_override = distance
	_apply_fog()


## 0 = eye-level fog, 1 = aerial fog (see the class description).
func set_aerial_blend(weight: float) -> void:
	_aerial = clampf(weight, 0.0, 1.0)
	_apply_fog()


## Distance (m) beyond which the fog hides everything: scenery must reach it.
func get_opaque_distance() -> float:
	return _current_fog_end() * OPAQUE_FRACTION


## Applies a Settings.get_graphics_config() dictionary.
func apply_graphics(config: Dictionary) -> void:
	_apply_fog()
	environment.glow_enabled = bool(config.get("glow", false))
	environment.ssao_enabled = bool(config.get("ssao", false))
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


func _current_fog_end() -> float:
	return _fog_end_override if _fog_end_override > 0.0 else lerpf(fog_end, aerial_fog_end, _aerial)


func _apply_fog() -> void:
	environment.fog_depth_begin = lerpf(fog_begin, aerial_fog_begin, _aerial)
	environment.fog_depth_end = _current_fog_end()
	environment.fog_depth_curve = lerpf(fog_curve, aerial_fog_curve, _aerial)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		_dust.global_position = camera.global_position
