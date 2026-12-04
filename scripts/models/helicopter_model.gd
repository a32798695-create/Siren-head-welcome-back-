class_name HelicopterModel
extends Node3D
## Generic military transport helicopter (contract §7.2): olive drab, nose
## along -Z, the sliding door on the right (+X) open and slid back, a padded
## cabin with frames, a red troop bench, a passenger seat at the door, cargo
## under a net, a red tactical lamp (the only cabin light), glowing crew panel
## and cockpit instruments, spinning main and tail rotors with a blur disc at
## speed, navigation lights, a blinking strobe and an optional searchlight.
##
## The origin is on the ground under the cabin (skids at y = 0). Adds itself to
## the "helicopter" group. Real lights: the cabin lamp and the searchlight.

## Default visual rotor speed (revolutions per second).
const DEFAULT_ROTOR_SPEED := 5.0
const _TAIL_RATIO := 4.6
const _CABIN_ENERGY := 1.7

var _rotor_speed := DEFAULT_ROTOR_SPEED
var _cabin_intensity := 1.0
var _search_on := false
var _main_angle := 0.0
var _tail_angle := 0.0
var _clock := 0.0
var _dip := 0.0
var _next_dip := 3.0
var _main_rotor: Node3D
var _tail_rotor: Node3D
var _blur: MeshInstance3D
var _blur_material: ShaderMaterial
var _strobe: MeshInstance3D
var _cabin_light: OmniLight3D
var _searchlight: SpotLight3D
var _search_lens: MeshInstance3D


func _ready() -> void:
	add_to_group(&"helicopter")
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = HelicopterModel._mesh(&"heli_body")
	add_child(body)
	_main_rotor = Node3D.new()
	_main_rotor.name = "MainRotor"
	_main_rotor.position = ModelHelicopterBuilder.MAIN_ROTOR_POS
	add_child(_main_rotor)
	var blades := MeshInstance3D.new()
	blades.name = "Blades"
	blades.mesh = HelicopterModel._mesh(&"heli_main_rotor")
	_main_rotor.add_child(blades)
	_blur = MeshInstance3D.new()
	_blur.name = "BlurDisc"
	_blur.mesh = HelicopterModel._mesh(&"heli_blur")
	_blur.position = Vector3(0.0, 0.04, 0.0)
	_blur.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blur_material = (ModelMaterials.get_material(&"rotor_blur") as ShaderMaterial).duplicate()
	_blur.material_override = _blur_material
	_main_rotor.add_child(_blur)
	_tail_rotor = Node3D.new()
	_tail_rotor.name = "TailRotor"
	_tail_rotor.position = ModelHelicopterBuilder.TAIL_ROTOR_POS
	add_child(_tail_rotor)
	var tail_blades := MeshInstance3D.new()
	tail_blades.name = "Blades"
	tail_blades.mesh = HelicopterModel._mesh(&"heli_tail_rotor")
	_tail_rotor.add_child(tail_blades)
	_strobe = MeshInstance3D.new()
	_strobe.name = "Strobes"
	_strobe.mesh = HelicopterModel._mesh(&"heli_strobes")
	_strobe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_strobe)
	_cabin_light = OmniLight3D.new()
	_cabin_light.name = "CabinLight"
	_cabin_light.position = ModelHelicopterBuilder.CABIN_LIGHT_POS
	_cabin_light.light_color = Color(1.0, 0.13, 0.08)
	_cabin_light.omni_range = 4.6
	_cabin_light.omni_attenuation = 1.3
	_cabin_light.shadow_enabled = false
	_cabin_light.light_specular = 0.4
	add_child(_cabin_light)
	_searchlight = SpotLight3D.new()
	_searchlight.name = "Searchlight"
	_searchlight.position = ModelHelicopterBuilder.SEARCHLIGHT_POS + Vector3(0.0, -0.08, -0.12)
	_searchlight.rotation = Vector3(deg_to_rad(-32.0), 0.0, 0.0)
	_searchlight.light_color = Color(1.0, 0.96, 0.86)
	_searchlight.light_energy = 14.0
	_searchlight.spot_range = 85.0
	_searchlight.spot_angle = 11.0
	_searchlight.spot_attenuation = 0.8
	_searchlight.shadow_enabled = false
	add_child(_searchlight)
	_search_lens = MeshInstance3D.new()
	_search_lens.name = "SearchLens"
	_search_lens.mesh = HelicopterModel._mesh(&"heli_search_lens")
	_search_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_search_lens)
	set_rotor_speed(_rotor_speed)
	set_cabin_light(_cabin_intensity)
	set_searchlight(_search_on)
	_process(0.0)


## Visual rotor speed in revolutions per second (default 5). Above ~2 rev/s a
## translucent blur disc fades in over the blades.
func set_rotor_speed(revs_per_second: float) -> void:
	_rotor_speed = maxf(revs_per_second, 0.0)
	if _blur_material == null:
		return
	var k := clampf((_rotor_speed - 1.8) / 3.2, 0.0, 1.0)
	_blur_material.set_shader_parameter(&"intensity", k * 0.95)
	_blur.visible = k > 0.01


## Red tactical cabin light, 0..1 (flickers subtly by itself).
func set_cabin_light(intensity: float) -> void:
	_cabin_intensity = clampf(intensity, 0.0, 1.0)
	if _cabin_light != null:
		_cabin_light.visible = _cabin_intensity > 0.001
		_cabin_light.light_energy = _CABIN_ENERGY * _cabin_intensity


## Searchlight under the nose, aimed down and ahead.
func set_searchlight(on: bool) -> void:
	_search_on = on
	if _searchlight != null:
		_searchlight.visible = on
		_search_lens.visible = on


## Passenger eye position, looking out of the open door (-Z of the marker = +X).
func get_seat_marker() -> Marker3D:
	return get_node(^"SeatMarker") as Marker3D


## Centre of the door opening; -Z of the marker points outward (+X).
func get_door_marker() -> Marker3D:
	return get_node(^"DoorMarker") as Marker3D


## Where the soldier sits (floor level in front of the bench, behind the
## passenger), facing the passenger and the door (-Z of the marker = +X).
func get_soldier_marker() -> Marker3D:
	return get_node(^"SoldierMarker") as Marker3D


func _process(delta: float) -> void:
	_clock += delta
	_main_angle = fposmod(_main_angle + TAU * _rotor_speed * delta, TAU)
	_main_rotor.rotation.y = -_main_angle
	_tail_angle = fposmod(_tail_angle + TAU * _rotor_speed * _TAIL_RATIO * delta, TAU)
	_tail_rotor.rotation.x = _tail_angle
	var phase := fmod(_clock, 1.25)
	_strobe.visible = phase < 0.06 or (phase > 0.17 and phase < 0.23)
	if _clock > _next_dip:
		_dip = 1.0
		_next_dip = _clock + randf_range(2.5, 6.5)
	_dip = maxf(_dip - delta * 8.0, 0.0)
	var hum := (sin(_clock * 37.0) * 0.5 + 0.5) * (sin(_clock * 13.0 + 1.0) * 0.5 + 0.5)
	_cabin_light.light_energy = _CABIN_ENERGY * _cabin_intensity * (1.0 - 0.06 * hum - 0.35 * _dip)


static func _mesh(key: StringName) -> ArrayMesh:
	var mesh: ArrayMesh = ModelCache.fetch(key)
	if mesh != null:
		return mesh
	match key:
		&"heli_body":
			mesh = ModelHelicopterBuilder.build_body()
		&"heli_main_rotor":
			mesh = ModelHelicopterBuilder.build_main_rotor()
		&"heli_tail_rotor":
			mesh = ModelHelicopterBuilder.build_tail_rotor()
		&"heli_blur":
			mesh = ModelHelicopterBuilder.build_blur_disc()
		&"heli_strobes":
			mesh = ModelHelicopterBuilder.build_strobes()
		_:
			mesh = ModelHelicopterBuilder.build_search_lens()
	ModelCache.store(key, mesh)
	return mesh
