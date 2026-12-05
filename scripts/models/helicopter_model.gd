class_name HelicopterModel
extends Node3D
## Generic military transport helicopter (contract §7.2): olive drab, nose
## along -Z, the sliding door on the right (+X) open and slid back, a padded
## cabin with frames, a red troop bench, a passenger seat at the door, cargo
## under a net, a red tactical lamp (the only cabin light), glowing crew panel
## and cockpit instruments, spinning main and tail rotors with a blur disc at
## speed, navigation lights, a blinking strobe and a searchlight on a gimbal
## under the nose that can track a target, with a haze beam and lens glare.
##
## The origin is on the ground under the cabin (skids at y = 0). Adds itself to
## the "helicopter" group. The model never moves its own root. Real lights:
## the cabin lamp (limited to [constant CABIN_LIGHT_LAYER]: the cabin mesh and
## the soldier) and the searchlight's SpotLight3D.

## Default visual rotor speed (revolutions per second).
const DEFAULT_ROTOR_SPEED := 5.0
## Render layer of everything the red cabin lamp lights (the cabin interior
## mesh and the soldier). The lamp's cull mask is this layer only, so it never
## leaks onto the rotor, the outside of the hull or the ground.
const CABIN_LIGHT_LAYER := 1 << 19
## Half-angle of the searchlight's beam in degrees (the light's own cone is
## 1.5° wider for a soft rim).
const SEARCHLIGHT_HALF_ANGLE := 8.0

const _TAIL_RATIO := 4.6
const _CABIN_ENERGY := 1.7
## Default searchlight aim: straight ahead, 32° down, lit out to 60 m.
const _SEARCH_DEFAULT_PITCH := deg_to_rad(-32.0)
const _SEARCH_DEFAULT_DISTANCE := 60.0
const _SEARCH_PITCH_MIN := deg_to_rad(-95.0)
const _SEARCH_PITCH_MAX := deg_to_rad(25.0)
## Light (energy units) arriving at the searchlight's target at any distance:
## enough to lift a dark figure out of 60 m of fog without burning out the
## ground at 20 m.
const _SEARCH_TARGET_LIGHT := 5.0
## Distance falloff exponent of the searchlight (Godot's spot_attenuation).
const _SEARCH_FALLOFF := 0.5
const _SEARCH_WARMUP := 0.6

var _rotor_speed := DEFAULT_ROTOR_SPEED
var _cabin_intensity := 1.0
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

var _search_on := false
var _search_shadows := false
var _search_aimed := false
var _search_target := Vector3.ZERO
var _search_yaw := 0.0
var _search_pitch := _SEARCH_DEFAULT_PITCH
var _search_distance := _SEARCH_DEFAULT_DISTANCE
var _search_energy := 0.0
var _search_clock := 0.0
var _search_pan: Node3D
var _search_tilt: Node3D
var _searchlight: SpotLight3D
var _search_lens: MeshInstance3D
var _search_beam: MeshInstance3D
var _search_beam_material: ShaderMaterial
var _search_flare: MeshInstance3D
var _search_flare_material: ShaderMaterial


func _ready() -> void:
	add_to_group(&"helicopter")
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = HelicopterModel._mesh(&"heli_body")
	add_child(body)
	var cabin := MeshInstance3D.new()
	cabin.name = "Cabin"
	cabin.mesh = HelicopterModel._mesh(&"heli_cabin")
	cabin.layers = 1 | CABIN_LIGHT_LAYER
	add_child(cabin)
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
	_cabin_light.light_cull_mask = CABIN_LIGHT_LAYER
	_cabin_light.omni_range = 4.6
	_cabin_light.omni_attenuation = 1.3
	_cabin_light.shadow_enabled = false
	_cabin_light.light_specular = 0.4
	add_child(_cabin_light)
	_build_searchlight()
	set_rotor_speed(_rotor_speed)
	set_cabin_light(_cabin_intensity)
	set_searchlight(_search_on)
	set_searchlight_shadows(_search_shadows)
	if _search_aimed:
		_aim_at(_search_target)
	_process(0.0)


# --- Public API ------------------------------------------------------------------------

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


## Searchlight under the nose: a real SpotLight3D at the lens plus the glowing
## lens, a haze beam and a glare when looking into it. It strikes up over
## ~0.6 s and shines along its default aim (ahead, 32° down) unless aimed with
## [method aim_searchlight].
func set_searchlight(on: bool) -> void:
	if on and not _search_on:
		_search_clock = 0.0
	_search_on = on
	if _searchlight == null:
		return
	_searchlight.visible = on
	_search_lens.visible = on
	_search_beam.visible = on
	_search_flare.visible = on
	if on:
		_update_search_power()


## Points the searchlight (lamp, light and beam) at [param world_target]; call
## it every frame while tracking, after moving the helicopter. The lamp turns
## on its gimbal (pan all round, tilt -95°..+25°), the SpotLight3D's -Z goes
## exactly through the target, its range becomes distance × 1.35 + 8 m and its
## energy is set so the target receives the same light at 20 m or 90 m; the
## beam reaches distance × 1.08.
func aim_searchlight(world_target: Vector3) -> void:
	_search_aimed = true
	_search_target = world_target
	if _search_pan != null and is_inside_tree():
		_aim_at(world_target)


## Hands the searchlight back to its fixed default aim (ahead, 32° down); the
## lamp swings back over about a second.
func release_searchlight() -> void:
	_search_aimed = false


## Global position of the searchlight lens, where the light and beam start.
func get_searchlight_origin() -> Vector3:
	if _searchlight != null and _searchlight.is_inside_tree():
		return _searchlight.global_position
	var gimbal := Transform3D(Basis(Vector3.UP, _search_yaw), ModelHelicopterBuilder.SEARCH_PAN_POS) \
			* Transform3D(Basis(Vector3.RIGHT, _search_pitch), ModelHelicopterBuilder.SEARCH_TILT_OFFSET)
	var root := global_transform if is_inside_tree() else transform
	return root * (gimbal * ModelHelicopterBuilder.SEARCH_LENS_OFFSET)


## Lets the searchlight cast shadows (off by default: a shadow map costs).
func set_searchlight_shadows(on: bool) -> void:
	_search_shadows = on
	if _searchlight != null:
		_searchlight.shadow_enabled = on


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


# --- Animation -------------------------------------------------------------------------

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
	if not _search_aimed:
		# Swing back to the default aim.
		var k := 1.0 - exp(-3.0 * delta)
		_search_yaw = lerp_angle(_search_yaw, 0.0, k)
		_search_pitch = lerpf(_search_pitch, _SEARCH_DEFAULT_PITCH, k)
		_search_distance = lerpf(_search_distance, _SEARCH_DEFAULT_DISTANCE, k)
		_apply_search_pose()
		_update_search_reach()
	if _search_on:
		_search_clock += delta
		_update_search_power()


# --- Searchlight -----------------------------------------------------------------------

func _build_searchlight() -> void:
	var off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_search_pan = Node3D.new()
	_search_pan.name = "SearchlightPan"
	_search_pan.position = ModelHelicopterBuilder.SEARCH_PAN_POS
	add_child(_search_pan)
	var yoke := MeshInstance3D.new()
	yoke.name = "Yoke"
	yoke.mesh = HelicopterModel._mesh(&"heli_search_yoke")
	yoke.cast_shadow = off
	_search_pan.add_child(yoke)
	_search_tilt = Node3D.new()
	_search_tilt.name = "SearchlightTilt"
	_search_tilt.position = ModelHelicopterBuilder.SEARCH_TILT_OFFSET
	_search_pan.add_child(_search_tilt)
	var lamp := MeshInstance3D.new()
	lamp.name = "Lamp"
	lamp.mesh = HelicopterModel._mesh(&"heli_search_head")
	lamp.cast_shadow = off
	_search_tilt.add_child(lamp)
	_search_lens = MeshInstance3D.new()
	_search_lens.name = "SearchLens"
	_search_lens.mesh = HelicopterModel._mesh(&"heli_search_lens")
	_search_lens.cast_shadow = off
	_search_tilt.add_child(_search_lens)
	_searchlight = SpotLight3D.new()
	_searchlight.name = "Searchlight"
	_searchlight.position = ModelHelicopterBuilder.SEARCH_LENS_OFFSET
	_searchlight.light_color = Color(0.86, 0.92, 1.0)
	_searchlight.light_specular = 0.25
	_searchlight.spot_angle = SEARCHLIGHT_HALF_ANGLE + 1.5
	_searchlight.spot_angle_attenuation = 0.7
	_searchlight.spot_attenuation = _SEARCH_FALLOFF
	_searchlight.shadow_bias = 0.04
	_searchlight.shadow_normal_bias = 1.0
	_searchlight.shadow_blur = 1.2
	_search_tilt.add_child(_searchlight)
	_search_beam = MeshInstance3D.new()
	_search_beam.name = "SearchBeam"
	_search_beam.mesh = HelicopterModel._mesh(&"heli_search_beam")
	_search_beam.cast_shadow = off
	_search_beam_material = (ModelMaterials.get_material(&"search_beam") as ShaderMaterial).duplicate()
	_search_beam.material_override = _search_beam_material
	_search_tilt.add_child(_search_beam)
	_search_flare = MeshInstance3D.new()
	_search_flare.name = "SearchGlare"
	_search_flare.mesh = HelicopterModel._mesh(&"heli_search_flare")
	_search_flare.position = ModelHelicopterBuilder.SEARCH_LENS_OFFSET
	_search_flare.cast_shadow = off
	_search_flare.custom_aabb = AABB(Vector3(-4.0, -4.0, -4.0), Vector3(8.0, 8.0, 8.0))
	_search_flare_material = (ModelMaterials.get_material(&"search_flare") as ShaderMaterial).duplicate()
	_search_flare.material_override = _search_flare_material
	_search_tilt.add_child(_search_flare)
	_apply_search_pose()
	_update_search_reach()


func _aim_at(world_target: Vector3) -> void:
	var local := global_transform.affine_inverse() * world_target - ModelHelicopterBuilder.SEARCH_PAN_POS
	if Vector2(local.x, local.z).length_squared() > 1e-6:
		_search_yaw = atan2(-local.x, -local.z)
	var rel := Basis(Vector3.UP, _search_yaw).inverse() * local - ModelHelicopterBuilder.SEARCH_TILT_OFFSET
	_search_pitch = clampf(atan2(rel.y, -rel.z), _SEARCH_PITCH_MIN, _SEARCH_PITCH_MAX)
	_apply_search_pose()
	_search_distance = maxf(_searchlight.global_position.distance_to(world_target), 2.0)
	_update_search_reach()
	if _search_on:
		_update_search_power()


func _apply_search_pose() -> void:
	_search_pan.rotation = Vector3(0.0, _search_yaw, 0.0)
	_search_tilt.rotation = Vector3(_search_pitch, 0.0, 0.0)


## Range, energy and beam length for the current aim distance. The energy
## cancels Godot's spot falloff at the target (window (1 - (d/range)^4)^2
## times d^-attenuation), so the target always receives _SEARCH_TARGET_LIGHT.
func _update_search_reach() -> void:
	var d := _search_distance
	var reach := d * 1.35 + 8.0
	_searchlight.spot_range = reach
	var window := pow(maxf(1.0 - pow(d / reach, 4.0), 0.0), 2.0)
	_search_energy = _SEARCH_TARGET_LIGHT * pow(d, _SEARCH_FALLOFF) / maxf(window, 0.05)
	var length := d * 1.08
	var radius := length * tan(deg_to_rad(SEARCHLIGHT_HALF_ANGLE))
	_search_beam.transform = Transform3D(Basis.from_scale(Vector3(radius, radius, length)),
			ModelHelicopterBuilder.SEARCH_LENS_OFFSET)


## Arc-lamp strike: a short stutter, then the light comes up to full.
func _update_search_power() -> void:
	var t := _search_clock
	var power := smoothstep(0.0, _SEARCH_WARMUP, t)
	if t < 0.22:
		power *= 0.35 + (0.65 if fposmod(t * 23.0, 1.0) >= 0.5 else 0.0)
	_searchlight.light_energy = _search_energy * power
	_search_beam_material.set_shader_parameter(&"intensity", power)
	_search_flare_material.set_shader_parameter(&"intensity", power)


static func _mesh(key: StringName) -> ArrayMesh:
	var mesh: ArrayMesh = ModelCache.fetch(key)
	if mesh != null:
		return mesh
	match key:
		&"heli_body", &"heli_cabin":
			var parts := ModelHelicopterBuilder.build_body()
			ModelCache.store(&"heli_body", parts[0])
			ModelCache.store(&"heli_cabin", parts[1])
			return parts[0] if key == &"heli_body" else parts[1]
		&"heli_main_rotor":
			mesh = ModelHelicopterBuilder.build_main_rotor()
		&"heli_tail_rotor":
			mesh = ModelHelicopterBuilder.build_tail_rotor()
		&"heli_blur":
			mesh = ModelHelicopterBuilder.build_blur_disc()
		&"heli_strobes":
			mesh = ModelHelicopterBuilder.build_strobes()
		&"heli_search_yoke":
			mesh = ModelHelicopterBuilder.build_search_yoke()
		&"heli_search_head":
			mesh = ModelHelicopterBuilder.build_search_head()
		&"heli_search_lens":
			mesh = ModelHelicopterBuilder.build_search_lens()
		&"heli_search_beam":
			mesh = ModelHelicopterBuilder.build_beam_cone()
		_:
			mesh = ModelHelicopterBuilder.build_flare_quad()
	ModelCache.store(key, mesh)
	return mesh
