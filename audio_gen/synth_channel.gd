class_name SynthChannel
extends Node
## A crossfading channel for looped music or ambience, owned by the Audio
## autoload. Two AudioStreamPlayers alternate so that a new stream fades in
## while the previous one fades out (equal-power curves). `duck` scales the
## whole channel, which the autoload uses to layer the hunt music against
## the ambient drone. Lives under the autoload, so it survives scene changes
## and keeps fading while the game is paused.

## Extra linear gain (0..1) applied on top of each stream's own volume.
var duck: float = 1.0

var _players: Array[AudioStreamPlayer] = []
var _ids: Array[StringName] = [&"", &""]
var _gain := PackedFloat32Array([0.0, 0.0])
var _target := PackedFloat32Array([0.0, 0.0])
var _speed := PackedFloat32Array([1.0, 1.0])
var _base_db := PackedFloat32Array([0.0, 0.0])
var _active: int = 0


## Creates the two players on `bus`. Call once after adding the channel.
func setup(bus: StringName) -> void:
	for k in 2:
		var player := AudioStreamPlayer.new()
		player.name = "Player%d" % k
		player.bus = bus
		player.volume_db = -80.0
		add_child(player)
		_players.append(player)


## Id of the stream that is playing or fading in; empty when stopped/fading out.
func current_id() -> StringName:
	if _target[_active] > 0.0 and _players[_active].playing:
		return _ids[_active]
	return &""


## Crossfades to `stream` over `fade_time` seconds at `volume_db`. Requesting
## the stream that is already playing only retargets its volume.
func play(id: StringName, stream: AudioStream, fade_time: float, volume_db: float) -> void:
	if stream == null:
		return
	if _ids[_active] == id and _players[_active].playing and _target[_active] > 0.0:
		_base_db[_active] = volume_db
		_fade(_active, 1.0, fade_time)
		return
	_fade(_active, 0.0, fade_time)
	_active = 1 - _active
	var player := _players[_active]
	player.stream = stream
	_ids[_active] = id
	_base_db[_active] = volume_db
	_gain[_active] = 0.0 if fade_time > 0.001 else 1.0
	_fade(_active, 1.0, fade_time)
	_apply(_active)
	player.play()


## Fades everything out over `fade_time` seconds, then stops.
func stop(fade_time: float) -> void:
	for k in 2:
		_fade(k, 0.0, fade_time)


func _process(delta: float) -> void:
	for k in 2:
		var player := _players[k]
		if not player.playing:
			continue
		_gain[k] = move_toward(_gain[k], _target[k], _speed[k] * delta)
		_apply(k)
		if _gain[k] <= 0.0 and _target[k] <= 0.0:
			player.stop()
			_ids[k] = &""


func _fade(k: int, target: float, time: float) -> void:
	_target[k] = target
	_speed[k] = 1.0 / time if time > 0.001 else 1000000.0


func _apply(k: int) -> void:
	var linear: float = sin(_gain[k] * PI * 0.5) * clampf(duck, 0.0, 1.0)
	_players[k].volume_db = _base_db[k] + linear_to_db(maxf(linear, 0.00001))
