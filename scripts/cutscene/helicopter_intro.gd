class_name HelicopterIntro
extends Node3D
## Helicopter intro (scenes/cutscene/helicopter_intro.tscn), docs §9.4 / §9.5.
##
## Plays in the real world above the spawn point. A military helicopter (M1
## HelicopterModel) flies along the spawn's forward direction, flaring from
## ~15 m/s to a slow drift ~28 m above the spawn ground. Inside the red-lit,
## shaking cabin the camera looks out of the open right door; the helicopter's
## searchlight sweeps across the forest and catches Siren Head ~60 m away, the
## camera glances down at it with a slight focus zoom (1–3 s), whips round to the soldier (M1
## SoldierModel) as he rises (~2.5 s); at 4.0 s he lunges and on push_contact
## the camera is shoved out of the door into a tumbling fall whose path is
## solved to end exactly at the spawn point. Impact: instant black, thud,
## vibration, tinnitus and muffled audio. After ~1.5 s the view blinks open on
## the forest floor looking up at the canopy and the departing helicopter,
## then a stand-up animation ends exactly at the player's eye transform and
## control passes to the player (Game.begin_gameplay()). "TAP TO SKIP" after
## 1.5 s.

signal finished

const HELICOPTER_SCENE := "res://scenes/models/helicopter.tscn"
const SOLDIER_SCENE := "res://scenes/models/soldier.tscn"

enum Phase { IDLE, CABIN, FALL, BLACK, GROUND, DONE }

# --- Timeline (seconds) ------------------------------------------------------------
const FADE_IN_TIME := 1.1
const LOOK_DOWN_START := 0.9
const LOOK_DOWN_END := 1.7
const TURN_START := 2.35
const TURN_END := 3.05
const PUSH_TIME := 4.0
const PUSH_DURATION := 0.9
## Expected push_contact moment (the flight path is laid out for it).
const CONTACT_ESTIMATE := PUSH_TIME + PUSH_DURATION * 0.55
## push_contact never arrived: shove the camera out anyway.
const CONTACT_TIMEOUT := PUSH_TIME + PUSH_DURATION + 0.6
const FALL_TIME := 2.5
const BLACK_TIME := 1.5
const LIE_TIME := 3.4
const STAND_TIME := 2.9
const SKIP_HINT_TIME := 1.5
## The departing helicopter is removed this long after the drop.
const HELI_LIFETIME_AFTER_DROP := 30.0

# --- Flight -------------------------------------------------------------------------
const HELI_SPEED_START := 15.0
const HELI_SPEED_PUSH := 3.0
const HELI_DEPART_ACCEL := 3.2
const HELI_DEPART_SPEED := 26.0
const ARRIVAL_EXTRA_ALTITUDE := 12.0
const TERRAIN_CLEARANCE := 34.0
const PUSH_OUT_SPEED := 4.2
const PUSH_UP_SPEED := 0.9
const GRAVITY := 9.8
## Siren Head reveal point relative to the spawn (§9.5): the fallback aim when
## the AI's Siren Head is not in the scene (it stands near this point).
const REVEAL_RIGHT := 32.0
const REVEAL_FORWARD := 6.0
const REVEAL_AIM_HEIGHT := 8.0
## Field of view while the eyes focus on the figure in the searchlight.
const REVEAL_FOV := 48.0
# Searchlight sweep (seconds): switched on, lands on Siren Head, moves on.
const SEARCH_ON_TIME := 0.25
const SEARCH_ARRIVE_TIME := 1.55
const SEARCH_LEAVE_TIME := 2.75
const SEARCH_GONE_TIME := 3.9
const LYING_EYE_HEIGHT := 0.22
const CABIN_FOV := 70.0
const FALL_FOV := 86.0
const PLAYER_FOV := 75.0

var _world = null
var _player: Player = null
var _heli = null
var _soldier = null
var _camera: Camera3D
var _overlay: CanvasLayer
var _black: ColorRect
var _bars: Array[ColorRect] = []
var _skip_label: Label

var _phase: int = Phase.IDLE
var _time: float = 0.0
var _phase_time: float = 0.0
var _skipping: bool = false
var _push_started: bool = false

var _spawn: Transform3D
var _forward: Vector3
var _right: Vector3
var _landing: Vector3
var _reveal_point: Vector3
## The AI's Siren Head root (group "siren_head"), looked up once.
var _siren = null
## Where the searchlight sweep starts and ends (ground points beside the reveal).
var _sweep_from: Vector3
var _sweep_to: Vector3
var _searchlight_on: bool = false
var _searchlight_released: bool = false
var _heli_anchor: Vector3
## Passenger seat position in the helicopter's local space.
var _seat_offset: Vector3

var _fall_start: Vector3
var _fall_velocity: Vector3
var _fall_accel: Vector3
## Camera rotation at the moment of the shove (the fall view starts from it).
var _contact_look: Quaternion = Quaternion.IDENTITY
var _cabin_look: Quaternion = Quaternion.IDENTITY
var _stand_keys: Array[Transform3D] = []
var _shake_noise: FastNoiseLite = FastNoiseLite.new()
var _shake: float = 0.0
var _hearing_recovered: int = 0

var _interior_sound = null
var _wind_sound = null


func _ready() -> void:
	_shake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_shake_noise.frequency = 1.0
	_camera = Camera3D.new()
	_camera.name = "IntroCamera"
	_camera.fov = CABIN_FOV
	_camera.near = 0.05
	add_child(_camera)
	_build_overlay()
	set_process(false)
	set_process_unhandled_input(false)
	Events.graphics_settings_changed.connect(_apply_graphics)
	_apply_graphics(Settings.get_graphics_config())


## Builds the helicopter, the soldier and the camera at their t = 0 state (so
## the level can warm the shaders up before play()). `world` is the
## ForestWorld; the player must already stand at the spawn point.
func prepare(world, player: Player) -> void:
	_world = world
	_player = player
	_spawn = world.get_spawn_transform()
	_forward = _flat(-_spawn.basis.z, Vector3.FORWARD)
	_right = _flat(_spawn.basis.x, _forward.cross(Vector3.UP))
	var ground := _spawn.origin
	ground.y = float(world.get_height(ground.x, ground.z))
	_landing = ground + Vector3.UP * LYING_EYE_HEIGHT
	_reveal_point = _spawn.origin + _right * REVEAL_RIGHT + _forward * REVEAL_FORWARD
	_reveal_point.y = float(world.get_height(_reveal_point.x, _reveal_point.z)) + REVEAL_AIM_HEIGHT
	_sweep_from = _ground_point(_reveal_point + _right * 16.0 + _forward * 14.0)
	_sweep_to = _ground_point(_reveal_point - _right * 10.0 - _forward * 16.0)

	_spawn_helicopter()
	_spawn_soldier()
	_layout_flight()
	_update_helicopter(0.0)
	_cabin_look = Quaternion.IDENTITY
	_update_cabin_camera(0.0, 0.0)


## The cutscene camera (used by the level's shader warm-up).
func get_camera() -> Camera3D:
	return _camera


## Starts the cutscene and emits Events.intro_started.
func play() -> void:
	if _heli == null:
		push_error("HelicopterIntro: play() called before prepare()")
		_finish()
		return
	_phase = Phase.CABIN
	_time = 0.0
	_phase_time = 0.0
	_camera.make_current()
	_black.modulate.a = 1.0
	_overlay.visible = true
	set_process(true)
	set_process_unhandled_input(true)
	_interior_sound = Audio.create_2d_emitter(&"heli_interior_loop", self, true, 1.0)
	create_tween().tween_property(_black, "modulate:a", 0.0, FADE_IN_TIME).set_trans(Tween.TRANS_SINE)
	Events.intro_started.emit()


## Cuts the cutscene short (TAP TO SKIP).
func skip() -> void:
	if _skipping or _phase == Phase.DONE or _phase == Phase.IDLE:
		return
	_skipping = true
	_skip_label.visible = false
	var tween := create_tween()
	tween.tween_property(_black, "modulate:a", 1.0, 0.25)
	tween.tween_callback(_finish)


func _unhandled_input(event: InputEvent) -> void:
	if _time < SKIP_HINT_TIME or _skipping or event.is_action("pause"):
		return
	var tapped := (event is InputEventScreenTouch and event.is_pressed()) \
			or (event is InputEventMouseButton and event.is_pressed()) \
			or (event is InputEventKey and event.is_pressed() and not event.is_echo()) \
			or (event is InputEventJoypadButton and event.is_pressed())
	if tapped:
		get_viewport().set_input_as_handled()
		skip()


func _process(delta: float) -> void:
	_time += delta
	_phase_time += delta
	_update_helicopter(_time)
	_update_searchlight(_time)
	match _phase:
		Phase.CABIN:
			_process_cabin(delta)
		Phase.FALL:
			_process_fall()
		Phase.BLACK:
			_process_black()
		Phase.GROUND:
			_process_ground()
		Phase.DONE:
			if not is_instance_valid(_heli):
				set_process(false)
	_update_skip_hint(delta)


# --- Setup ---------------------------------------------------------------------------

func _spawn_helicopter() -> void:
	var scene := load(HELICOPTER_SCENE) as PackedScene
	_heli = scene.instantiate()
	add_child(_heli)
	_heli.global_transform = Transform3D.IDENTITY
	_heli.set_rotor_speed(5.5)
	_heli.set_cabin_light(1.0)
	_heli.set_searchlight(false)
	var seat: Node3D = _heli.get_seat_marker()
	_seat_offset = seat.global_position


func _spawn_soldier() -> void:
	var scene := load(SOLDIER_SCENE) as PackedScene
	_soldier = scene.instantiate()
	var marker: Node3D = _heli.get_soldier_marker()
	marker.add_child(_soldier)
	_soldier.transform = Transform3D.IDENTITY
	_soldier.play_seated_idle()
	if _soldier.has_signal("push_contact"):
		_soldier.connect("push_contact", _on_push_contact)


## Places the flight so that, at the expected push contact, a body thrown out
## of the seat with the helicopter's velocity plus the shove lands on the
## spawn point after FALL_TIME seconds of free fall (~28 m above the ground).
func _layout_flight() -> void:
	var v0 := _forward * HELI_SPEED_PUSH + _right * PUSH_OUT_SPEED + Vector3.UP * PUSH_UP_SPEED
	var drop := _landing - v0 * FALL_TIME + Vector3.UP * (0.5 * GRAVITY * FALL_TIME * FALL_TIME)
	var seat_world_offset := _heli_basis(CONTACT_ESTIMATE) * _seat_offset
	_heli_anchor = drop - seat_world_offset - _forward * _track_offset(CONTACT_ESTIMATE) \
			- Vector3.UP * _altitude_offset(CONTACT_ESTIMATE)


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 30
	_overlay.visible = false
	add_child(_overlay)
	for i in 2:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		if i == 0:
			bar.anchor_bottom = 0.085
		else:
			bar.anchor_top = 0.915
			bar.anchor_bottom = 1.0
		_overlay.add_child(bar)
		_bars.append(bar)
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_black)
	_skip_label = Label.new()
	_skip_label.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 4))
	_skip_label.add_theme_font_size_override("font_size", 15)
	_skip_label.add_theme_color_override("font_color", Color(UIStyle.BONE, 0.7))
	_skip_label.anchor_left = 1.0
	_skip_label.anchor_right = 1.0
	_skip_label.anchor_top = 1.0
	_skip_label.anchor_bottom = 1.0
	_skip_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skip_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip_label.offset_right = -40.0
	_skip_label.offset_bottom = -22.0
	_skip_label.modulate.a = 0.0
	_overlay.add_child(_skip_label)


func _apply_graphics(config: Dictionary) -> void:
	_camera.far = float(config.get("camera_far", 180.0))


# --- Helicopter flight --------------------------------------------------------------------

## Distance flown along the spawn's forward direction since t = 0.
func _track_offset(t: float) -> float:
	var decel := (HELI_SPEED_START - HELI_SPEED_PUSH) / CONTACT_ESTIMATE
	if t <= CONTACT_ESTIMATE:
		return HELI_SPEED_START * t - 0.5 * decel * t * t
	var at_contact := HELI_SPEED_START * CONTACT_ESTIMATE - 0.5 * decel * CONTACT_ESTIMATE * CONTACT_ESTIMATE
	var dt := t - CONTACT_ESTIMATE
	var ramp := (HELI_DEPART_SPEED - HELI_SPEED_PUSH) / HELI_DEPART_ACCEL
	if dt <= ramp:
		return at_contact + HELI_SPEED_PUSH * dt + 0.5 * HELI_DEPART_ACCEL * dt * dt
	var ramp_distance := HELI_SPEED_PUSH * ramp + 0.5 * HELI_DEPART_ACCEL * ramp * ramp
	return at_contact + ramp_distance + HELI_DEPART_SPEED * (dt - ramp)


func _track_speed(t: float) -> float:
	if t <= CONTACT_ESTIMATE:
		return lerpf(HELI_SPEED_START, HELI_SPEED_PUSH, t / CONTACT_ESTIMATE)
	return minf(HELI_DEPART_SPEED, HELI_SPEED_PUSH + HELI_DEPART_ACCEL * (t - CONTACT_ESTIMATE))


## Height above the drop altitude: arrives high, sinks for the push, climbs away.
func _altitude_offset(t: float) -> float:
	if t <= CONTACT_ESTIMATE:
		return ARRIVAL_EXTRA_ALTITUDE * (1.0 - smoothstep(0.0, CONTACT_ESTIMATE, t))
	var dt := t - CONTACT_ESTIMATE
	return 1.6 * dt + 0.35 * dt * dt


func _heli_basis(t: float) -> Basis:
	var facing := Basis.looking_at(_forward, Vector3.UP)
	# Nose up while flaring, nose down while accelerating away, gentle sway.
	var flare := 0.1 * smoothstep(1.0, CONTACT_ESTIMATE, t) \
			* (1.0 - smoothstep(CONTACT_ESTIMATE, CONTACT_ESTIMATE + 1.5, t))
	var dive := -0.14 * smoothstep(CONTACT_ESTIMATE + 0.8, CONTACT_ESTIMATE + 3.0, t)
	var roll := sin(t * 0.9) * 0.025
	return facing * Basis.from_euler(Vector3(flare + dive + sin(t * 1.3) * 0.01, 0.0, roll))


func _update_helicopter(t: float) -> void:
	if not is_instance_valid(_heli):
		return
	if t > CONTACT_ESTIMATE + HELI_LIFETIME_AFTER_DROP:
		_heli.queue_free()
		_heli = null
		_soldier = null
		return
	var pos := _heli_anchor + _forward * _track_offset(t) + Vector3.UP * _altitude_offset(t)
	# Early in the approach stay well above rising terrain behind the spawn.
	var settle := CONTACT_ESTIMATE - 1.2
	if t < settle and _world != null:
		var clearance := float(_world.get_height(pos.x, pos.z)) + TERRAIN_CLEARANCE
		pos.y = maxf(pos.y, lerpf(clearance, pos.y, smoothstep(0.0, settle, t)))
	_heli.global_transform = Transform3D(_heli_basis(t), pos)


# --- Searchlight ----------------------------------------------------------------------------

## The searchlight (M1 HelicopterModel) scans the forest beside the flight
## path, catches Siren Head and holds on him while the camera looks, then moves
## on and is released to its default aim (seen again from the ground as the
## helicopter leaves).
func _update_searchlight(t: float) -> void:
	if not is_instance_valid(_heli) or not _heli.has_method("aim_searchlight"):
		return
	if t < SEARCH_ON_TIME:
		return
	if not _searchlight_on:
		_searchlight_on = true
		_heli.set_searchlight(true)
	if t >= SEARCH_GONE_TIME:
		if not _searchlight_released:
			_searchlight_released = true
			_heli.release_searchlight()
		return
	var target := _reveal_target()
	var aim: Vector3
	if t < SEARCH_ARRIVE_TIME:
		var u := smoothstep(SEARCH_ON_TIME, SEARCH_ARRIVE_TIME, t)
		aim = _sweep_from.lerp(target, u)
	elif t < SEARCH_LEAVE_TIME:
		# Hold on the figure with the slight wobble of a hand-steered light.
		var w := t * 1.7
		aim = target + Vector3(sin(w) * 0.6, sin(w * 1.3 + 1.0) * 0.8, cos(w * 0.9) * 0.6)
	else:
		aim = target.lerp(_sweep_to, smoothstep(SEARCH_LEAVE_TIME, SEARCH_GONE_TIME, t))
	_heli.aim_searchlight(aim)


## Where the camera and the searchlight look for Siren Head: the AI's figure
## (it chooses a clear spot near the contract point), else the contract point.
func _reveal_target() -> Vector3:
	if _siren == null or not is_instance_valid(_siren):
		_siren = get_tree().get_first_node_in_group(&"siren_head")
	if _siren != null:
		if _siren.has_method("get_chest_position"):
			return _siren.get_chest_position()
		if _siren.has_method("get_head_position"):
			return _siren.get_head_position() - Vector3.UP * 3.0
	return _reveal_point


func _ground_point(p: Vector3) -> Vector3:
	return Vector3(p.x, float(_world.get_height(p.x, p.z)) + 0.5, p.z)


# --- Cabin ----------------------------------------------------------------------------------

func _process_cabin(delta: float) -> void:
	if _time >= PUSH_TIME and not _push_started:
		_push_started = true
		if is_instance_valid(_soldier):
			_soldier.play_push(PUSH_DURATION)
		_shake = 0.6
	if _push_started and _time >= CONTACT_TIMEOUT:
		_on_push_contact()
		return
	_update_cabin_camera(_time, delta)


func _update_cabin_camera(t: float, delta: float) -> void:
	if not is_instance_valid(_heli):
		return
	var seat: Node3D = _heli.get_seat_marker()
	var seat_t := seat.global_transform.orthonormalized()
	var eye := seat_t.origin
	var out_door := Quaternion(Basis.from_euler(Vector3(deg_to_rad(-7.0), 0.0, 0.0)))
	var reveal := _local_look(seat_t, _reveal_target() - eye, deg_to_rad(65.0), deg_to_rad(-45.0), deg_to_rad(4.0))
	var soldier_look := _local_look(seat_t, _soldier_head_position(t) - eye, PI, deg_to_rad(-30.0), deg_to_rad(40.0))
	var look := out_door.slerp(reveal, smoothstep(LOOK_DOWN_START, LOOK_DOWN_END, t))
	look = look.slerp(soldier_look, smoothstep(TURN_START, TURN_END, t))
	_cabin_look = look if delta <= 0.0 else _cabin_look.slerp(look, 1.0 - exp(-10.0 * delta))
	_shake = maxf(0.18, _shake - delta * 0.5)
	var jitter := _noise_rotation(t * 9.0, 0.35 * _shake) * _noise_rotation(t * 0.7 + 40.0, 1.1)
	var bump := Vector3(0.0, _shake_noise.get_noise_2d(t * 6.0, 300.0) * 0.036 * _shake, 0.0)
	_camera.global_transform = Transform3D(seat_t.basis * Basis(_cabin_look) * jitter, eye + seat_t.basis * bump)
	var focus := smoothstep(LOOK_DOWN_END - 0.3, LOOK_DOWN_END + 0.35, t) * (1.0 - smoothstep(TURN_START - 0.1, TURN_START + 0.4, t))
	_camera.fov = lerpf(CABIN_FOV, REVEAL_FOV, focus)


## Look rotation relative to the seat towards a world direction, limited in
## yaw / pitch so the head stays humanly plausible.
func _local_look(seat_t: Transform3D, world_dir: Vector3, max_yaw: float, min_pitch: float,
		max_pitch: float) -> Quaternion:
	var local := seat_t.basis.inverse() * world_dir
	if local.length_squared() < 0.0001:
		return Quaternion.IDENTITY
	var yaw := clampf(atan2(-local.x, -local.z), -max_yaw, max_yaw)
	var pitch := clampf(atan2(local.y, Vector2(local.x, local.z).length()), min_pitch, max_pitch)
	return Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))


## Where the soldier's face is while he rises and lunges.
func _soldier_head_position(t: float) -> Vector3:
	var rise := lerpf(0.95, 1.55, smoothstep(TURN_START - 0.2, PUSH_TIME + 0.2, t))
	var lunge := 0.5 * smoothstep(PUSH_TIME, PUSH_TIME + PUSH_DURATION * 0.55, t)
	var marker: Node3D = _heli.get_soldier_marker()
	var mt := marker.global_transform.orthonormalized()
	return mt.origin + mt.basis.y * rise - mt.basis.z * lunge


func _noise_rotation(t: float, degrees: float) -> Basis:
	var r := deg_to_rad(degrees)
	return Basis.from_euler(Vector3(
			_shake_noise.get_noise_2d(t, 1.0) * r,
			_shake_noise.get_noise_2d(t, 51.0) * r,
			_shake_noise.get_noise_2d(t, 97.0) * r * 1.3))


# --- Push & fall ------------------------------------------------------------------------------

func _on_push_contact() -> void:
	if _phase != Phase.CABIN:
		return
	_phase = Phase.FALL
	_phase_time = 0.0
	Audio.play_2d(&"heli_push_whoosh", 0.0)
	_wind_sound = Audio.play_2d(&"fall_wind_rush", -2.0)
	Settings.vibrate(140, 0.8)
	if is_instance_valid(_heli):
		Audio.create_3d_emitter(&"heli_rotor_loop", _heli, true, 6.0, 400.0)
	if _interior_sound != null:
		var tween := create_tween()
		tween.tween_property(_interior_sound, "volume_db", -40.0, 1.0)
		tween.tween_callback(Callable(_interior_sound, "stop"))
	# Free fall from where the camera is, with the helicopter's velocity plus
	# the shove, solved to land exactly on the spawn point.
	_contact_look = _camera.global_basis.get_rotation_quaternion()
	_fall_start = _camera.global_position
	_fall_velocity = _forward * _track_speed(_time) + _right * PUSH_OUT_SPEED + Vector3.UP * PUSH_UP_SPEED
	_fall_accel = 2.0 * (_landing - _fall_start - _fall_velocity * FALL_TIME) / (FALL_TIME * FALL_TIME)


func _process_fall() -> void:
	var t := minf(_phase_time, FALL_TIME)
	var pos := _fall_start + _fall_velocity * t + 0.5 * _fall_accel * t * t
	var u := t / FALL_TIME
	var heli_point := pos + Vector3.UP * 10.0
	if is_instance_valid(_heli):
		heli_point = _heli.global_position
	# Looking back up at the door, tumbling through the horizon, then the
	# ground rushing up.
	var to_heli := _look_basis(heli_point - pos).get_rotation_quaternion()
	var to_horizon := _look_basis(_forward * 0.8 + _right * 0.4 - Vector3.UP * 0.15).get_rotation_quaternion()
	var ground_dir := _landing + _forward * 0.8 - pos
	if ground_dir.length() < 0.5:
		ground_dir = Vector3.DOWN
	var to_ground := _look_basis(ground_dir).get_rotation_quaternion()
	var look := _contact_look.slerp(to_heli, smoothstep(0.0, 0.12, u))
	look = look.slerp(to_horizon, smoothstep(0.2, 0.55, u)).slerp(to_ground, smoothstep(0.55, 0.85, u))
	var roll := deg_to_rad(250.0) * smoothstep(0.1, 0.9, u) + sin(t * 7.0) * 0.12
	var jitter := _noise_rotation(_time * 14.0, 2.5 * (1.0 - u * 0.4))
	_camera.global_transform = Transform3D(Basis(look) * Basis(Vector3.BACK, roll) * jitter, pos)
	_camera.fov = lerpf(CABIN_FOV, FALL_FOV, smoothstep(0.3, 1.0, u))
	if _phase_time >= FALL_TIME:
		_impact()


## Camera basis looking along `dir`; the up hint slides to the flight
## direction when looking (almost) straight up or down so it never flips.
func _look_basis(dir: Vector3) -> Basis:
	var d := dir.normalized() if dir.length_squared() > 0.0001 else _forward
	var up := Vector3.UP.lerp(_forward, smoothstep(0.75, 0.97, absf(d.y))).normalized()
	return Basis.looking_at(d, up)


func _impact() -> void:
	_phase = Phase.BLACK
	_phase_time = 0.0
	_black.modulate.a = 1.0
	if _wind_sound != null and is_instance_valid(_wind_sound):
		_wind_sound.volume_db = -80.0
	Audio.play_2d(&"impact_thud", 3.0)
	Audio.play_2d(&"tinnitus", -7.0)
	Audio.set_muffled(true, 1.0)
	Settings.vibrate(450, 1.0)
	# Prepare the waking view on the ground while the screen is black.
	_camera.fov = PLAYER_FOV
	_place_lying_camera(0.0)


func _process_black() -> void:
	if _phase_time < BLACK_TIME:
		return
	_phase = Phase.GROUND
	_phase_time = 0.0
	Audio.set_muffled(true, 0.8)
	# Eyes blinking open.
	var tween := create_tween()
	tween.tween_property(_black, "modulate:a", 0.15, 0.9).set_trans(Tween.TRANS_SINE)
	tween.tween_property(_black, "modulate:a", 0.85, 0.22)
	tween.tween_property(_black, "modulate:a", 0.0, 1.1).set_trans(Tween.TRANS_SINE)


# --- Ground ------------------------------------------------------------------------------------

func _process_ground() -> void:
	# Hearing comes back in steps while lying there and getting up.
	if _hearing_recovered == 0 and _phase_time >= 1.8:
		_hearing_recovered = 1
		Audio.set_muffled(true, 0.5)
	if _phase_time < LIE_TIME:
		_place_lying_camera(_phase_time)
		return
	if _stand_keys.is_empty():
		_build_stand_keys()
	if _hearing_recovered == 1:
		_hearing_recovered = 2
		Audio.set_muffled(true, 0.2)
	var u := clampf((_phase_time - LIE_TIME) / STAND_TIME, 0.0, 1.0)
	_camera.global_transform = _sample_stand(u)
	_camera.fov = PLAYER_FOV
	var bars := 1.0 - smoothstep(0.55, 1.0, u)
	for bar in _bars:
		bar.modulate.a = bars
	if u >= 1.0:
		_finish()


## Lying on the back after the fall: breathing, looking up at the canopy and
## the helicopter leaving.
func _place_lying_camera(t: float) -> void:
	var target := _landing + Vector3.UP * 20.0 + _forward * 6.0
	if is_instance_valid(_heli):
		target = target.lerp(_heli.global_position, 0.65)
	var breathe := sin(t * 1.7) * 0.012
	var view := _look_basis(target - _landing) * Basis(Vector3.BACK, deg_to_rad(-8.0) + sin(t * 0.6) * 0.03)
	_camera.global_transform = Transform3D(view, _landing + Vector3.UP * breathe)


func _build_stand_keys() -> void:
	var start := _camera.global_transform
	var roll_pos := _landing + _right * 0.18 + Vector3.UP * 0.05
	var roll_view := _look_basis(_right * 0.9 + _forward * 0.3 - Vector3.UP * 0.2) * Basis(Vector3.BACK, deg_to_rad(68.0))
	var kneel_pos := _landing.lerp(_spawn.origin, 0.5) + Vector3.UP * 0.92 + _forward * 0.1
	var kneel_view := _look_basis(_forward - Vector3.UP * 0.75) * Basis(Vector3.BACK, deg_to_rad(6.0))
	var final := Transform3D(Basis.looking_at(_forward), _spawn.origin + Vector3.UP * Player.EYE_HEIGHT)
	if _player != null:
		final = _player.get_eye_transform()
	_stand_keys = [start, Transform3D(roll_view, roll_pos), Transform3D(kneel_view, kneel_pos), final]


## Stand-up animation: roll onto the side, push up onto the knees, rise to the
## player's eye transform (reached exactly at u = 1).
func _sample_stand(u: float) -> Transform3D:
	if u >= 1.0:
		return _stand_keys[3]
	var times: PackedFloat32Array = [0.0, 0.3, 0.62, 1.0]
	var seg := 0
	while seg < 2 and u > times[seg + 1]:
		seg += 1
	var w := smoothstep(0.0, 1.0, (u - times[seg]) / (times[seg + 1] - times[seg]))
	var a := _stand_keys[seg]
	var b := _stand_keys[seg + 1]
	var before := _stand_keys[maxi(seg - 1, 0)].origin
	var after := _stand_keys[mini(seg + 2, 3)].origin
	var pos := a.origin.cubic_interpolate(b.origin, before, after, w)
	var rot := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)
	var effort := sin(u * PI) * 0.6
	return Transform3D(Basis(rot) * _noise_rotation(_time * 2.0, effort), pos)


# --- End ------------------------------------------------------------------------------------------

func _finish() -> void:
	if _phase == Phase.DONE:
		return
	var skipped := _skipping or _phase == Phase.IDLE
	_phase = Phase.DONE
	set_process_unhandled_input(false)
	if _interior_sound != null and is_instance_valid(_interior_sound):
		_interior_sound.stop()
	if _wind_sound != null and is_instance_valid(_wind_sound):
		_wind_sound.volume_db = -80.0
	Audio.set_muffled(false)
	if _player != null:
		_player.get_camera().make_current()
		_player.set_control_enabled(true)
		_player.set_flashlight(true, skipped)
	for bar in _bars:
		bar.modulate.a = 0.0
	_skip_label.visible = false
	if skipped and is_instance_valid(_heli):
		_heli.queue_free()
		_heli = null
		_soldier = null
	var tween := create_tween()
	tween.tween_property(_black, "modulate:a", 0.0, 0.6 if skipped else 0.01)
	tween.tween_callback(_overlay.hide)
	Game.begin_gameplay()
	finished.emit()
	# The departing helicopter keeps flying away until it is removed.
	set_process(is_instance_valid(_heli))


func _update_skip_hint(delta: float) -> void:
	var show_hint := _time >= SKIP_HINT_TIME and _phase != Phase.DONE and not _skipping
	if show_hint and _skip_label.text.is_empty():
		_skip_label.text = "TAP TO SKIP" if Settings.use_touch_controls() else "PRESS ANY KEY TO SKIP"
	_skip_label.modulate.a = move_toward(_skip_label.modulate.a, 1.0 if show_hint else 0.0, delta * 2.0)


static func _flat(v: Vector3, fallback: Vector3) -> Vector3:
	var flat := Vector3(v.x, 0.0, v.z)
	return flat.normalized() if flat.length_squared() > 0.0001 else fallback.normalized()
