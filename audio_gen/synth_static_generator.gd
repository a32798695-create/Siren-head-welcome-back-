class_name SynthStaticGenerator
extends AudioStreamPlayer
## Live radio static for Siren Head's proximity, rendered into an
## AudioStreamGenerator every frame: band-limited hiss with a slow flutter
## plus crackle pops whose density rises with the amount. The level eases
## towards the requested amount and the player stops itself when silent, so
## it costs nothing while Siren Head is far away.

const MIX_RATE := 22050.0
const BUFFER_SECONDS := 0.15
## Ease rates (amount per second) towards a higher / lower target.
const ATTACK_RATE := 6.0
const RELEASE_RATE := 2.0

var _target: float = 0.0
var _amount: float = 0.0
var _playback: AudioStreamGeneratorPlayback = null
var _rng := RandomNumberGenerator.new()
var _lp: float = 0.0
var _hp: float = 0.0
var _pop: float = 0.0
var _pop_decay: float = 0.0
var _flutter: float = 0.0
var _quiet_time: float = 0.0


func _ready() -> void:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE
	generator.buffer_length = BUFFER_SECONDS
	stream = generator
	_rng.seed = 0x57A71C


## Requested static amount 0..1 (0 = silent).
func set_amount(amount: float) -> void:
	_target = clampf(amount, 0.0, 1.0)


## Current (eased) static amount 0..1.
func get_amount() -> float:
	return _amount


func _process(delta: float) -> void:
	var rate: float = ATTACK_RATE if _target > _amount else RELEASE_RATE
	_amount = move_toward(_amount, _target, rate * delta)
	if _amount <= 0.001 and _target <= 0.001:
		if playing:
			_quiet_time += delta
			if _quiet_time > 0.3:
				stop()
				_playback = null
		return
	_quiet_time = 0.0
	if not playing:
		play()
		_playback = get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback != null:
		_fill()


## Pushes every free frame of the generator buffer.
func _fill() -> void:
	var frames: int = _playback.get_frames_available()
	if frames <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(frames)
	var a: float = _amount
	var level: float = 0.42 * a * sqrt(a)
	var pop_chance: float = (2.0 + 70.0 * a * a) / MIX_RATE
	var pop_level: float = 0.25 + 0.55 * a
	var lp: float = _lp
	var hp: float = _hp
	var pop: float = _pop
	var pop_decay: float = _pop_decay
	var flutter: float = _flutter
	for i in frames:
		var w: float = _rng.randf() * 2.0 - 1.0
		lp += 0.55 * (w - lp)
		hp += 0.07 * (lp - hp)
		if _rng.randf() < pop_chance:
			pop = pop_level * (0.3 + 0.7 * _rng.randf())
			pop_decay = 0.6 + 0.35 * _rng.randf()
		var crackle: float = pop * (_rng.randf() * 2.0 - 1.0)
		pop *= pop_decay
		flutter += 0.0006
		var wobble: float = 0.8 + 0.2 * sin(flutter * 11.0) * sin(flutter * 2.7)
		var s: float = (lp - hp) * level * wobble + crackle * a
		buf[i] = Vector2(s, s)
	_lp = lp
	_hp = hp
	_pop = pop
	_pop_decay = pop_decay
	_flutter = fmod(flutter, 10000.0)
	_playback.push_buffer(buf)
