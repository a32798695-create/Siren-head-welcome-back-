class_name UIScreenFX
extends ColorRect
## Drives the full-screen horror overlay (shaders/ui/screen_fx.gdshader) from
## gameplay events: vignette and film grain always; radio static that grows
## with the threat level and spikes while Siren Head is seen; pulsing red
## edges at low health / starvation; a warm glow when eating; black flashes on
## heavy impacts; maximum interference during the kill sequence.

const BASE_VIGNETTE := 0.5
const BASE_GRAIN := 0.055

var _threat: float = 0.0
var _seen: bool = false
var _seen_level: float = 0.0
var _health: float = 100.0
var _hunger: float = 50.0
var _warm: float = 0.0
var _black: float = 0.0
var _kill: float = 0.0
var _killing: bool = false
var _static: float = 0.0
var _red: float = 0.0
var _mat: ShaderMaterial


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color.WHITE
	_mat = UIStyle.make_screen_fx_material()
	material = _mat
	Events.threat_level_changed.connect(func(level: float) -> void: _threat = clampf(level, 0.0, 1.0))
	Events.siren_head_seen.connect(_on_seen)
	Events.health_changed.connect(func(value: float, max_value: float) -> void: _health = 100.0 * value / maxf(max_value, 1.0))
	Events.hunger_changed.connect(func(value: float, _max_value: float) -> void: _hunger = value)
	Events.food_eaten.connect(func(_id: StringName, _amount: float) -> void: pulse_warm(1.0))
	Events.camera_shake.connect(_on_camera_shake)
	Events.kill_sequence_started.connect(func(_killer: Node3D) -> void: _killing = true)
	_apply()


## Warm edge glow (eating), 0..1, fades by itself.
func pulse_warm(amount: float) -> void:
	_warm = maxf(_warm, amount)


## Momentary black-out, 0..1, fades by itself.
func flash_black(amount: float) -> void:
	_black = maxf(_black, amount)


func _process(delta: float) -> void:
	if _seen:
		_seen_level = minf(1.0, _seen_level + delta * 3.0)
	else:
		_seen_level = maxf(0.0, _seen_level - delta * 0.6)
	if _killing:
		_kill = minf(1.0, _kill + delta * 1.4)
	var static_target := clampf(_threat * 0.28 + _seen_level * 0.5 + _kill, 0.0, 1.0)
	_static = lerpf(_static, static_target, 1.0 - exp(-8.0 * delta))
	var starving := 0.32 if _hunger <= 0.0 else (0.12 if _hunger < 12.0 else 0.0)
	var red_target := clampf((1.0 - _health / 100.0) * 1.3 + starving, 0.0, 1.0)
	_red = lerpf(_red, red_target, 1.0 - exp(-3.0 * delta))
	_warm = maxf(0.0, _warm - delta * 0.55)
	_black = maxf(0.0, _black - delta * 2.2)
	_apply()


func _apply() -> void:
	_mat.set_shader_parameter("vignette", BASE_VIGNETTE + 0.25 * _threat + 0.2 * _red)
	_mat.set_shader_parameter("grain", BASE_GRAIN + 0.05 * _static)
	_mat.set_shader_parameter("static_amount", _static)
	_mat.set_shader_parameter("red_pulse", _red)
	_mat.set_shader_parameter("warm_pulse", _warm)
	_mat.set_shader_parameter("darkness", _black)


func _on_seen(is_seen: bool) -> void:
	_seen = is_seen
	if is_seen:
		_seen_level = maxf(_seen_level, 0.6)


func _on_camera_shake(intensity: float, _duration: float) -> void:
	if intensity >= 0.7:
		flash_black(0.45 * intensity)
