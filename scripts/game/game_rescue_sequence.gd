class_name GameRescueSequence
extends Node3D
## The rescue at 08:00 (docs/ARCHITECTURE.md §9.2 "Win"), created by GameLevel
## on Events.player_won.
##
## A military helicopter (M1 HelicopterModel) comes in over the treetops from
## the direction the player is looking (out of the door they hide behind when
## indoors), flares and hovers above the canopy next to them with its
## searchlight (HelicopterModel.aim_searchlight) on them. The player's view is drawn up to it, the rotor wash
## swells and shakes the camera, the `victory` swell plays and the picture
## burns out to white; `finished` then hands over to the victory screen.

signal finished

const HELICOPTER_SCENE := "res://scenes/models/helicopter.tscn"

const APPROACH_TIME := 8.0
const APPROACH_DISTANCE := 240.0
const APPROACH_ALTITUDE := 62.0
## Sideways bulge of the approach curve.
const APPROACH_SWING := 45.0
## Hover height above the ground: over the canopy (pines reach 30 m).
const HOVER_ALTITUDE := 36.0
const HOVER_OFFSET := 28.0
const SEARCHLIGHT_ON_TIME := 4.6
const SWELL_TIME := 6.6
const VICTORY_TIME := 7.4
const WHITE_START := 10.8
const WHITE_TIME := 2.6
const WASH_INTERVAL := 0.9

var _world = null
var _player: Player = null
var _heli = null
var _rotor_sound = null
var _white: ColorRect

var _time: float = 0.0
var _start: Vector3
var _control: Vector3
var _hover: Vector3
var _approach_dir: Vector3
var _wash_timer: float = 0.0
var _searchlight_started: bool = false
var _swell_started: bool = false
var _victory_played: bool = false
var _white_started: bool = false


## Starts the sequence. `world` is the ForestWorld.
func play(world, player: Player) -> void:
	_world = world
	_player = player
	_player.set_control_enabled(false)
	_plan_flight()
	_spawn_helicopter()
	_build_white_out()
	Audio.stop_music(3.0)
	set_process(true)


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	_time += delta
	_fly()
	_update_searchlight()
	_update_player_view()
	_update_cues(delta)


# --- Setup -------------------------------------------------------------------------------------

## Approach from where the player looks (or out of the door of the house they
## are in), ending in a hover beside them above the treetops.
func _plan_flight() -> void:
	var center := _player.global_position
	_approach_dir = _flat(_player.get_look_direction())
	if _player.is_indoors():
		var house := _find_house(int(_world.get_house_at(center)))
		if not house.is_empty():
			var door_normal: Vector3 = house.get("door_normal", Vector3.ZERO)
			var door_position: Vector3 = house.get("door_position", center)
			if door_normal.length_squared() > 0.0001:
				_approach_dir = _flat(door_normal)
				center = door_position
	_hover = center + _approach_dir * HOVER_OFFSET
	_hover.y = maxf(float(_world.get_height(_hover.x, _hover.z)), center.y) + HOVER_ALTITUDE
	var side := _approach_dir.cross(Vector3.UP)
	_start = center + _approach_dir * APPROACH_DISTANCE + side * APPROACH_SWING * 0.4
	_start.y = float(_world.get_height(_start.x, _start.z)) + APPROACH_ALTITUDE
	_control = center + _approach_dir * APPROACH_DISTANCE * 0.45 - side * APPROACH_SWING
	_control.y = maxf(_start.y, _hover.y + 12.0)


func _find_house(house_id: int) -> Dictionary:
	if house_id < 0:
		return {}
	for house: Dictionary in _world.get_houses():
		if int(house.get("id", -1)) == house_id:
			return house
	return {}


func _spawn_helicopter() -> void:
	var scene := load(HELICOPTER_SCENE) as PackedScene
	_heli = scene.instantiate()
	add_child(_heli)
	_heli.global_transform = Transform3D(_heading_basis(_flight_point(0.0), _flight_point(0.01), 0.0), _start)
	_heli.set_rotor_speed(5.5)
	_heli.set_cabin_light(0.6)
	_heli.set_searchlight(false)
	# Indoors the beam falls through the door and windows: let it cast shadows.
	_heli.set_searchlight_shadows(_player.is_indoors())
	_rotor_sound = Audio.create_3d_emitter(&"heli_rotor_loop", _heli, true, 2.0, 600.0)


func _build_white_out() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 45
	add_child(layer)
	_white = ColorRect.new()
	_white.color = Color(1.0, 0.98, 0.95)
	_white.set_anchors_preset(Control.PRESET_FULL_RECT)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white.modulate.a = 0.0
	layer.add_child(_white)


# --- Flight -------------------------------------------------------------------------------------

## Quadratic Bézier from the far start over the swing point to the hover point.
func _flight_point(s: float) -> Vector3:
	var a := _start.lerp(_control, s)
	var b := _control.lerp(_hover, s)
	return a.lerp(b, s)


func _fly() -> void:
	if not is_instance_valid(_heli):
		return
	var u := clampf(_time / APPROACH_TIME, 0.0, 1.0)
	var s := 1.0 - pow(1.0 - u, 2.4)
	var pos := _flight_point(s)
	var ahead := _flight_point(minf(1.0, s + 0.02))
	# Hovering: slow bob and drift in the wash.
	var hover := smoothstep(0.85, 1.0, u)
	pos += Vector3(sin(_time * 0.7) * 0.6, sin(_time * 1.1) * 0.45, cos(_time * 0.5) * 0.5) * hover
	# Nose down while cruising, flare nose up on arrival, level in the hover.
	var pitch := -0.16 * (1.0 - smoothstep(0.5, 0.8, u)) + 0.15 * smoothstep(0.6, 0.85, u) * (1.0 - smoothstep(0.92, 1.0, u))
	var bank := 0.16 * sin(u * PI) * (1.0 - hover)
	_heli.global_transform = Transform3D(_heading_basis(pos, ahead, hover) * Basis.from_euler(
			Vector3(pitch + sin(_time * 1.3) * 0.015, 0.0, bank + sin(_time * 0.9) * 0.02)), pos)


## Faces along the flight path, turning to face the player for the hover.
func _heading_basis(from: Vector3, to: Vector3, face_player: float) -> Basis:
	var travel := _flat(to - from)
	var at_player := _flat(_player.global_position - from)
	var dir := travel.slerp(at_player, face_player) if travel.dot(at_player) > -0.99 else at_player
	return Basis.looking_at(dir, Vector3.UP)


# --- Searchlight & view ------------------------------------------------------------------------

## Switches the helicopter's searchlight on as it arrives and keeps it on the
## player (the model aims the lamp, light and haze beam and scales its power).
func _update_searchlight() -> void:
	if not is_instance_valid(_heli):
		return
	if _time >= SEARCHLIGHT_ON_TIME and not _searchlight_started:
		_searchlight_started = true
		_heli.set_searchlight(true)
	if _searchlight_started:
		_heli.aim_searchlight(_player.global_position + Vector3.UP * 1.1)


func _update_player_view() -> void:
	if is_instance_valid(_heli):
		_player.look_towards(_heli.global_position, lerpf(0.9, 2.2, smoothstep(2.0, 6.0, _time)))


func _update_cues(delta: float) -> void:
	if _time >= SWELL_TIME and not _swell_started:
		_swell_started = true
		if is_instance_valid(_heli):
			_heli.set_rotor_speed(6.4)
		if _rotor_sound != null and is_instance_valid(_rotor_sound):
			create_tween().tween_property(_rotor_sound, "volume_db", 9.0, 2.5).set_trans(Tween.TRANS_SINE)
		Settings.vibrate(350, 0.5)
	if _swell_started and not _white_started:
		_wash_timer -= delta
		if _wash_timer <= 0.0:
			_wash_timer = WASH_INTERVAL
			Events.camera_shake.emit(0.3, 1.6)
	if _time >= VICTORY_TIME and not _victory_played:
		_victory_played = true
		Audio.play_2d(&"victory", 0.0, 1.0, &"Music")
	if _time >= WHITE_START and not _white_started:
		_white_started = true
		Audio.stop_ambience(WHITE_TIME + 1.5)
		var tween := create_tween()
		tween.tween_property(_white, "modulate:a", 1.0, WHITE_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tween.tween_callback(finished.emit)
		if _rotor_sound != null and is_instance_valid(_rotor_sound):
			create_tween().tween_property(_rotor_sound, "volume_db", -30.0, WHITE_TIME + 1.5)


static func _flat(v: Vector3) -> Vector3:
	var flat := Vector3(v.x, 0.0, v.z)
	return flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
