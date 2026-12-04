class_name AIVoice
extends RefCounted
## Siren Head's voice: wails, warbles, broadcasts and screams from its two
## siren sockets, plus short radio-static bursts while it stalks.
##
## Two positional emitters (created through the Audio autoload and owned by
## the sockets, so they follow the sirens) carry the sounds: the upper one
## for broadcasts, the lower one for screams and static bursts. `update()`
## schedules ambient broadcasts by state and aggression; the AI triggers the
## dramatic ones (hunt scream, besieging screams) directly.

## Broadcasts carry over the whole forest.
const BROADCAST_RANGE := 300.0
const PATROL_INTERVAL := Vector2(35.0, 70.0)
const FINAL_INTERVAL := Vector2(10.0, 18.0)
const SEARCH_INTERVAL := Vector2(12.0, 20.0)
const HUNT_INTERVAL := Vector2(6.0, 9.0)
const STATIC_INTERVAL := Vector2(20.0, 40.0)

var _upper: AudioStreamPlayer3D = null
var _lower: AudioStreamPlayer3D = null
var _rng := RandomNumberGenerator.new()
var _broadcast_timer: float = 20.0
var _static_timer: float = 25.0
var _static_left: float = 0.0


## Creates the emitters under the two siren sockets (the same node may be
## passed twice).
func setup(upper_socket: Node3D, lower_socket: Node3D) -> void:
	_rng.randomize()
	_upper = Audio.create_3d_emitter(&"siren_wail", upper_socket, false, 0.0, BROADCAST_RANGE)
	_lower = Audio.create_3d_emitter(&"siren_scream", lower_socket, false, 0.0, BROADCAST_RANGE)
	if _upper != null:
		_upper.name = "VoiceUpper"
	if _lower != null:
		_lower.name = "VoiceLower"


## Plays `id` (a siren broadcast) from the upper siren.
func broadcast(id: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	_play(_upper, id, volume_db, pitch)


## Overdriven shriek from the lower siren.
func scream(volume_db: float = 4.0, pitch: float = 1.0) -> void:
	_static_left = 0.0
	_play(_lower, &"siren_scream", volume_db, pitch)


## A short burst of radio static from the lower siren.
func static_burst(duration: float, volume_db: float = -5.0) -> void:
	_play(_lower, &"siren_static_loop", volume_db, _rng.randf_range(0.9, 1.1))
	_static_left = duration


## True while a broadcast is playing.
func is_broadcasting() -> bool:
	return _upper != null and _upper.playing


## Stops everything.
func silence() -> void:
	_static_left = 0.0
	if _upper != null:
		_upper.stop()
	if _lower != null:
		_lower.stop()


## Restarts the ambient schedule for a new state.
func on_state_changed(state: StringName, final_minute: bool) -> void:
	match state:
		&"patrol":
			_broadcast_timer = _rng.randf_range(6.0, 14.0) if final_minute else _rng.randf_range(14.0, 30.0)
		&"stalk", &"investigate":
			_broadcast_timer = _rng.randf_range(12.0, 20.0)
			_static_timer = _rng.randf_range(8.0, 18.0)
		&"hunt":
			_broadcast_timer = _rng.randf_range(4.0, 6.0)
		&"search":
			_broadcast_timer = _rng.randf_range(3.0, 7.0)
		_:
			_broadcast_timer = _rng.randf_range(8.0, 16.0)


## Ambient broadcast scheduling. `aggression` shortens the patrol interval;
## the final minute makes Siren Head wail constantly.
func update(delta: float, state: StringName, aggression: float, final_minute: bool) -> void:
	if _static_left > 0.0:
		_static_left -= delta
		if _static_left <= 0.0 and _lower != null:
			_lower.stop()
	if state == &"stalk" or state == &"investigate":
		_static_timer -= delta
		if _static_timer <= 0.0:
			_static_timer = _random_in(STATIC_INTERVAL)
			static_burst(_rng.randf_range(0.8, 2.2))
	_broadcast_timer -= delta
	if _broadcast_timer > 0.0 or is_broadcasting():
		return
	match state:
		&"patrol", &"retreat":
			_broadcast_ambient(final_minute)
			_broadcast_timer = _random_in(FINAL_INTERVAL if final_minute else PATROL_INTERVAL) * lerpf(1.0, 0.75, aggression)
		&"stalk", &"investigate":
			# Mostly silent; only the final minute makes it wail while stalking.
			if final_minute:
				_broadcast_ambient(true)
			_broadcast_timer = _random_in(FINAL_INTERVAL)
		&"search":
			broadcast(&"siren_broadcast", -1.0, _rng.randf_range(0.92, 1.05))
			_broadcast_timer = _random_in(SEARCH_INTERVAL)
		&"hunt":
			broadcast(&"siren_warble", 0.0, _rng.randf_range(0.95, 1.08))
			_broadcast_timer = _random_in(HUNT_INTERVAL)
		_:
			_broadcast_timer = 5.0


func _broadcast_ambient(final_minute: bool) -> void:
	var roll: float = _rng.randf()
	if roll < 0.6:
		broadcast(&"siren_wail", 0.0, _rng.randf_range(0.9, 1.04))
	elif roll < (0.8 if final_minute else 0.85):
		broadcast(&"siren_broadcast", -1.0, _rng.randf_range(0.94, 1.04))
	else:
		broadcast(&"siren_warble", -1.0, _rng.randf_range(0.94, 1.06))


func _play(player: AudioStreamPlayer3D, id: StringName, volume_db: float, pitch: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var stream: AudioStream = Audio.get_stream(id)
	if stream == null:
		return
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


func _random_in(range_seconds: Vector2) -> float:
	return _rng.randf_range(range_seconds.x, range_seconds.y)
