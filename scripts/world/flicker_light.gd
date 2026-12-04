class_name FlickerLight
extends Node3D
## A failing bare bulb hanging from its cord: warm OmniLight3D with an
## irregular flicker (steady jitter, dips, stutters and occasional blackouts),
## an emissive bulb that dims with it and an electrical buzz.
##
## Interior bulbs skip the outdoor render layer so they never light the forest
## through walls; porch bulbs (lights_outdoors) light the ground and fog too.

enum State { STEADY, DIP, STUTTER, BLACKOUT }

const BULB_EMISSION := 14.0
const BUZZ_DB := -14.0

@export var light_color := Color(1.0, 0.7, 0.42)
@export var energy := 1.7
@export var light_range := 6.0
@export var cord_length := 0.4
@export var lights_outdoors := false
@export var flicker_seed := 0

var _light: OmniLight3D
var _bulb_material: StandardMaterial3D
var _buzz: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()
var _state := State.STEADY
var _state_left := 0.0
var _time := 0.0
var _level := 1.0


func _ready() -> void:
	_rng.seed = flicker_seed
	_build()
	_buzz = Audio.create_3d_emitter(&"light_buzz_loop", self, true, BUZZ_DB, 14.0)
	_next_state()


## Turns real-time shadows of this bulb on or off (graphics preset).
func set_shadows_enabled(enabled: bool) -> void:
	_light.shadow_enabled = enabled


func _process(delta: float) -> void:
	_time += delta
	_state_left -= delta
	if _state_left <= 0.0:
		_next_state()
	var target := 1.0
	match _state:
		State.STEADY:
			target = 0.92 + 0.05 * sin(_time * 31.0) + 0.03 * sin(_time * 7.3 + 1.7)
		State.DIP:
			target = 0.45 + 0.15 * sin(_time * 23.0)
		State.STUTTER:
			target = 1.0 if fmod(_time * 13.0 + sin(_time * 5.0) * 2.0, 2.0) > 0.8 else 0.08
		State.BLACKOUT:
			target = 0.0
	# Filament warms up slower than it cools down.
	var speed := 30.0 if target < _level else 14.0
	_level = lerpf(_level, target, 1.0 - exp(-speed * delta))
	_apply_level()


func _next_state() -> void:
	var roll := _rng.randf()
	if _state != State.STEADY:
		_state = State.STEADY
		_state_left = _rng.randf_range(1.5, 7.0)
	elif roll < 0.45:
		_state = State.DIP
		_state_left = _rng.randf_range(0.08, 0.35)
	elif roll < 0.8:
		_state = State.STUTTER
		_state_left = _rng.randf_range(0.25, 1.2)
	else:
		_state = State.BLACKOUT
		_state_left = _rng.randf_range(0.4, 3.5)


func _apply_level() -> void:
	_light.light_energy = energy * _level
	_light.visible = _level > 0.02
	_bulb_material.emission_energy_multiplier = BULB_EMISSION * _level + 0.05
	if _buzz != null:
		_buzz.volume_db = BUZZ_DB + linear_to_db(maxf(_level, 0.05))


func _build() -> void:
	var mb := WorldMeshBuilder.new()
	mb.color = Color(0.03, 0.03, 0.03, 0.95)
	mb.uv2 = Vector2(0.5, 0.2)
	mb.add_cylinder(Transform3D(Basis(), Vector3(0.0, 0.03, 0.0)), 0.006, 0.006, cord_length, 4, false)
	mb.color = Color(0.2, 0.18, 0.15, 0.35)
	mb.add_cylinder(Transform3D(Basis(), Vector3(0.0, -0.02, 0.0)), 0.022, 0.018, 0.06, 8, true, true)
	var fixture := MeshInstance3D.new()
	fixture.name = "Fixture"
	fixture.mesh = mb.commit()
	fixture.material_override = WorldMaterials.structure_house()
	add_child(fixture)
	_bulb_material = WorldMaterials.bulb().duplicate() as StandardMaterial3D
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.04
	bulb_mesh.height = 0.1
	bulb_mesh.radial_segments = 12
	bulb_mesh.rings = 6
	var bulb := MeshInstance3D.new()
	bulb.name = "Bulb"
	bulb.mesh = bulb_mesh
	bulb.material_override = _bulb_material
	bulb.position = Vector3(0.0, -0.075, 0.0)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bulb)
	_light = OmniLight3D.new()
	_light.name = "Light"
	_light.position = Vector3(0.0, -0.09, 0.0)
	_light.light_color = light_color
	_light.light_energy = energy
	_light.omni_range = light_range
	_light.omni_attenuation = 1.3
	_light.shadow_enabled = false
	_light.shadow_bias = 0.06
	_light.light_cull_mask = 0xFFFFF if lights_outdoors else (0xFFFFF & ~WorldMaterials.OUTDOOR_LAYER)
	add_child(_light)
