extends Node
## Settings autoload ("Settings"): graphics quality presets, audio bus volumes
## and control options.
##
## Persists everything to user://settings.cfg. Global render settings (root
## viewport scale/AA, shadow atlas sizes, frame cap) are applied here; every
## scene-local graphics option (environment, fog, tree distance, light shadows,
## camera far) is applied by the node that owns it when it receives
## Events.graphics_settings_changed(get_graphics_config()).
## See docs/ARCHITECTURE.md §6.2 and §10.

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

const QUALITY_NAMES: PackedStringArray = ["Low", "Medium", "High", "Ultra"]

## Values for touch_controls_mode.
const TOUCH_AUTO := 0
const TOUCH_ALWAYS := 1
const TOUCH_OFF := 2

const LOOK_SENSITIVITY_MIN := 0.2
const LOOK_SENSITIVITY_MAX := 3.0

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_VERSION := 1

## Buses whose volume the player can change, with their first-launch volumes.
const DEFAULT_VOLUMES: Dictionary = {
	&"Master": 1.0,
	&"Music": 0.8,
	&"SFX": 1.0,
	&"Ambience": 0.9,
}

## Resolved preset table, indexed by Quality (docs/ARCHITECTURE.md §10).
const _PRESETS: Array[Dictionary] = [
	{
		"quality": Quality.LOW, "name": "Low",
		"render_scale": 0.6, "msaa": Viewport.MSAA_DISABLED, "fxaa": false,
		"moon_shadows": false, "directional_shadow_size": 1024, "positional_shadow_atlas_size": 1024,
		"flashlight_shadows": false, "house_light_shadows": false,
		"fog_layers": 2, "fog_detail": 0,
		"tree_draw_distance": 70.0, "detail_draw_distance": 20.0, "detail_density": 0.35,
		"camera_far": 140.0, "glow": false, "ssao": false, "max_fps": 30,
	},
	{
		"quality": Quality.MEDIUM, "name": "Medium",
		"render_scale": 0.75, "msaa": Viewport.MSAA_DISABLED, "fxaa": true,
		"moon_shadows": false, "directional_shadow_size": 1024, "positional_shadow_atlas_size": 1024,
		"flashlight_shadows": true, "house_light_shadows": false,
		"fog_layers": 4, "fog_detail": 1,
		"tree_draw_distance": 100.0, "detail_draw_distance": 30.0, "detail_density": 0.6,
		"camera_far": 180.0, "glow": true, "ssao": false, "max_fps": 60,
	},
	{
		"quality": Quality.HIGH, "name": "High",
		"render_scale": 0.9, "msaa": Viewport.MSAA_2X, "fxaa": false,
		"moon_shadows": true, "directional_shadow_size": 2048, "positional_shadow_atlas_size": 2048,
		"flashlight_shadows": true, "house_light_shadows": false,
		"fog_layers": 6, "fog_detail": 2,
		"tree_draw_distance": 140.0, "detail_draw_distance": 45.0, "detail_density": 1.0,
		"camera_far": 240.0, "glow": true, "ssao": true, "max_fps": 60,
	},
	{
		"quality": Quality.ULTRA, "name": "Ultra",
		"render_scale": 1.0, "msaa": Viewport.MSAA_4X, "fxaa": false,
		"moon_shadows": true, "directional_shadow_size": 4096, "positional_shadow_atlas_size": 4096,
		"flashlight_shadows": true, "house_light_shadows": true,
		"fog_layers": 8, "fog_detail": 3,
		"tree_draw_distance": 200.0, "detail_draw_distance": 60.0, "detail_density": 1.0,
		"camera_far": 320.0, "glow": true, "ssao": true, "max_fps": 0,
	},
]

## Active Quality preset. First launch: MEDIUM on phones, HIGH on desktop.
var quality: int = Quality.HIGH
## Camera look speed multiplier (LOOK_SENSITIVITY_MIN .. LOOK_SENSITIVITY_MAX).
var look_sensitivity: float = 1.0
var invert_y: bool = false
## TOUCH_AUTO, TOUCH_ALWAYS or TOUCH_OFF.
var touch_controls_mode: int = TOUCH_AUTO
var vibration_enabled: bool = true

var _volumes: Dictionary[StringName, float] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reset_to_defaults()
	load_settings()


# --- Graphics ------------------------------------------------------------------

## Switches the graphics preset, applies it immediately, saves and broadcasts
## Events.graphics_settings_changed.
func set_quality(q: int) -> void:
	quality = clampi(q, Quality.LOW, Quality.ULTRA)
	_apply_graphics()
	save_settings()


## Returns a copy of the resolved preset for the active quality (keys per
## docs/ARCHITECTURE.md §10).
func get_graphics_config() -> Dictionary:
	return _PRESETS[clampi(quality, Quality.LOW, Quality.ULTRA)].duplicate()


# --- Audio ---------------------------------------------------------------------

## Sets a bus volume (0..1 linear, 0 mutes), applies it to the AudioServer,
## saves and emits Events.audio_settings_changed.
func set_bus_volume(bus: StringName, linear: float) -> void:
	if not DEFAULT_VOLUMES.has(bus):
		push_warning("Settings: unknown audio bus '%s'" % bus)
		return
	_volumes[bus] = clampf(linear, 0.0, 1.0)
	_apply_bus_volume(bus)
	save_settings()
	Events.audio_settings_changed.emit()


## Returns the stored linear volume (0..1) of a player-adjustable bus.
func get_bus_volume(bus: StringName) -> float:
	return _volumes.get(bus, 1.0)


# --- Controls ------------------------------------------------------------------

func set_look_sensitivity(v: float) -> void:
	look_sensitivity = clampf(v, LOOK_SENSITIVITY_MIN, LOOK_SENSITIVITY_MAX)
	_controls_changed()


func set_invert_y(v: bool) -> void:
	invert_y = v
	_controls_changed()


func set_touch_controls_mode(mode: int) -> void:
	touch_controls_mode = clampi(mode, TOUCH_AUTO, TOUCH_OFF)
	_controls_changed()


func set_vibration_enabled(v: bool) -> void:
	vibration_enabled = v
	_controls_changed()


## True when the on-screen touch controls should be shown. "Auto" resolves to
## true on phones/tablets or whenever a touchscreen is present.
func use_touch_controls() -> bool:
	match touch_controls_mode:
		TOUCH_ALWAYS:
			return true
		TOUCH_OFF:
			return false
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


## Vibrates the device (no-op when vibration is disabled or unsupported).
## amplitude is 0..1, or -1 for the device default.
func vibrate(duration_ms: int, amplitude: float = -1.0) -> void:
	if vibration_enabled and duration_ms > 0:
		Input.vibrate_handheld(duration_ms, amplitude)


# --- Persistence ---------------------------------------------------------------

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SETTINGS_VERSION)
	cfg.set_value("graphics", "quality", quality)
	for bus: StringName in DEFAULT_VOLUMES:
		cfg.set_value("audio", String(bus), _volumes[bus])
	cfg.set_value("controls", "look_sensitivity", look_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "touch_controls_mode", touch_controls_mode)
	cfg.set_value("controls", "vibration_enabled", vibration_enabled)
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Settings: could not save %s (error %d)" % [SETTINGS_PATH, err])


## Loads user://settings.cfg (keeping defaults for anything missing or on first
## launch), applies all values and broadcasts every settings signal.
func load_settings() -> void:
	var cfg := ConfigFile.new()
	var first_launch := cfg.load(SETTINGS_PATH) != OK
	if first_launch:
		_reset_to_defaults()
	else:
		quality = clampi(int(cfg.get_value("graphics", "quality", quality)), Quality.LOW, Quality.ULTRA)
		for bus: StringName in DEFAULT_VOLUMES:
			var v: float = float(cfg.get_value("audio", String(bus), _volumes[bus]))
			_volumes[bus] = clampf(v, 0.0, 1.0)
		look_sensitivity = clampf(float(cfg.get_value("controls", "look_sensitivity", look_sensitivity)),
				LOOK_SENSITIVITY_MIN, LOOK_SENSITIVITY_MAX)
		invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
		touch_controls_mode = clampi(int(cfg.get_value("controls", "touch_controls_mode", touch_controls_mode)),
				TOUCH_AUTO, TOUCH_OFF)
		vibration_enabled = bool(cfg.get_value("controls", "vibration_enabled", vibration_enabled))
	_apply_graphics()
	_apply_all_volumes()
	Events.audio_settings_changed.emit()
	Events.controls_settings_changed.emit()
	if first_launch:
		save_settings()


# --- Internals -----------------------------------------------------------------

func _reset_to_defaults() -> void:
	quality = Quality.MEDIUM if OS.has_feature("mobile") else Quality.HIGH
	look_sensitivity = 1.0
	invert_y = false
	touch_controls_mode = TOUCH_AUTO
	vibration_enabled = true
	_volumes.clear()
	for bus: StringName in DEFAULT_VOLUMES:
		_volumes[bus] = float(DEFAULT_VOLUMES[bus])


## Applies the global (non scene-local) part of the active preset and
## broadcasts the full config so scene nodes can apply their part.
func _apply_graphics() -> void:
	var cfg := get_graphics_config()
	var root := get_tree().root
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	root.scaling_3d_scale = float(cfg["render_scale"])
	root.msaa_3d = int(cfg["msaa"]) as Viewport.MSAA
	# Screen-space AA only exists in the RenderingDevice renderers; the GL
	# Compatibility renderer (our phone target) ignores it with a warning.
	if _screen_space_aa_supported():
		root.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if bool(cfg["fxaa"]) else Viewport.SCREEN_SPACE_AA_DISABLED
	root.positional_shadow_atlas_size = int(cfg["positional_shadow_atlas_size"])
	RenderingServer.directional_shadow_atlas_set_size(int(cfg["directional_shadow_size"]), true)
	Engine.max_fps = int(cfg["max_fps"])
	Events.graphics_settings_changed.emit(cfg)


func _screen_space_aa_supported() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"


func _apply_all_volumes() -> void:
	for bus: StringName in DEFAULT_VOLUMES:
		_apply_bus_volume(bus)


func _apply_bus_volume(bus: StringName) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	var linear: float = _volumes[bus]
	AudioServer.set_bus_mute(idx, linear <= 0.0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))


func _controls_changed() -> void:
	save_settings()
	Events.controls_settings_changed.emit()
