extends Node
## Game flow autoload ("Game").
##
## Owns the high-level state machine (boot → menu → loading → intro → playing →
## dead / won), fade-to-black scene transitions with a "LOADING" overlay, the
## eight-minute survival clock (Events.survival_tick at 1 Hz), pausing (tree
## pause + Events.game_paused + muffled audio), the Siren Head director curve
## and the Android lifecycle: the back button (NOTIFICATION_WM_GO_BACK_REQUEST)
## and auto-pause when the app is backgrounded or loses focus.
## See docs/ARCHITECTURE.md §6.4 and §9.3.

const SURVIVAL_TIME := 480.0

enum State { BOOT, MENU, LOADING, INTRO, PLAYING, DEAD, WON }

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const GAME_SCENE := "res://scenes/game.tscn"

## Seconds to fade to black before a scene change.
const FADE_OUT_TIME := 0.45
## Default seconds to fade the new scene in (reveal_scene()).
const FADE_IN_TIME := 0.7
## Canvas layer of the transition curtain (above every gameplay UI layer).
const OVERLAY_LAYER := 100
## A scene that never calls reveal_scene() is revealed after this many frames.
const REVEAL_SAFETY_FRAMES := 240

## Director curve (§9.3): x = band start (s), y = band end (s), z = value at the
## start, w = value at the end. Smoothstep inside each band; 0 before the first.
const _AGGRESSION_BANDS: Array[Vector4] = [
	Vector4(45.0, 150.0, 0.15, 0.35),
	Vector4(150.0, 330.0, 0.35, 0.7),
	Vector4(330.0, 480.0, 0.7, 1.0),
]

## Current State value.
var state: int = State.BOOT
## Gameplay seconds; advances only in PLAYING while not paused.
var elapsed: float = 0.0
## Food items eaten during the current / last run (end screen statistic).
var food_eaten_count: int = 0
## Cause of the last death (&"starvation" or &"siren_head"), empty otherwise.
var death_cause: StringName = &""

var _paused: bool = false
var _skip_intro: bool = false
var _tick_accum: float = 0.0
## Set while a kill sequence or a fatal collapse plays: the rescue clock stops
## so the run cannot be "won" in the middle of dying.
var _clock_frozen: bool = false
var _transitioning: bool = false
var _awaiting_reveal: bool = false
var _back_handlers: Array[Callable] = []

var _overlay: CanvasLayer
var _curtain: Control
var _loading_label: Label
var _fade_tween: Tween
var _loading_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlay()
	Events.food_eaten.connect(_on_food_eaten)
	Events.kill_sequence_started.connect(_on_kill_sequence_started)
	Events.health_changed.connect(_on_health_changed)


func _process(delta: float) -> void:
	if state != State.PLAYING or _paused or _clock_frozen:
		return
	elapsed = minf(elapsed + delta, SURVIVAL_TIME)
	_tick_accum += delta
	if _tick_accum >= 1.0 or elapsed >= SURVIVAL_TIME:
		_tick_accum = fmod(_tick_accum, 1.0)
		Events.survival_tick.emit(elapsed, get_remaining_time())
	if elapsed >= SURVIVAL_TIME:
		trigger_victory()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not event.is_echo():
		get_viewport().set_input_as_handled()
		handle_back()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			handle_back()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			if _can_pause() and not _paused:
				set_paused(true)


# --- Scene flow -------------------------------------------------------------------

## Fades to black and loads the main menu (also used from the pause menu and the
## end screens). The menu reveals itself with reveal_scene().
func goto_main_menu() -> void:
	if _transitioning:
		return
	var from_game := state != State.BOOT and state != State.MENU
	if from_game:
		Audio.stop_music(FADE_OUT_TIME)
		Audio.stop_ambience(FADE_OUT_TIME)
	_change_scene(MAIN_MENU_SCENE, State.MENU, from_game)


## Fades to black, shows "LOADING" and loads scenes/game.tscn. With skip_intro
## (Retry) the level puts the player straight at the spawn point.
func start_new_game(skip_intro: bool = false) -> void:
	if _transitioning:
		return
	_skip_intro = skip_intro
	elapsed = 0.0
	food_eaten_count = 0
	death_cause = &""
	_tick_accum = 0.0
	_clock_frozen = false
	Audio.stop_music(FADE_OUT_TIME)
	_change_scene(GAME_SCENE, State.LOADING, true)


## Called by the intro cutscene (or the level on Retry) when control passes to
## the player: the eight-minute rescue clock starts now.
func begin_gameplay() -> void:
	if state == State.PLAYING or state == State.DEAD or state == State.WON:
		return
	state = State.PLAYING
	elapsed = 0.0
	_tick_accum = 0.0
	_clock_frozen = false
	Events.gameplay_started.emit()
	Events.survival_tick.emit(elapsed, get_remaining_time())


## Marks the helicopter intro as running (pausable, no clock). Called by the
## level right before the cutscene starts.
func begin_intro() -> void:
	if state == State.LOADING or state == State.BOOT:
		state = State.INTRO


## Lifts the transition curtain. Scenes call this once they finished loading
## and warming up (the game level after world generation and shader warm-up).
func reveal_scene(fade_time: float = FADE_IN_TIME) -> void:
	_awaiting_reveal = false
	_loading_label.visible = false
	if _loading_tween:
		_loading_tween.kill()
	await _fade_to(0.0, fade_time)


## True while a fade/scene change is running (UI ignores repeated clicks).
func is_transitioning() -> bool:
	return _transitioning


# --- Clock --------------------------------------------------------------------------

## Seconds left until the rescue helicopter arrives.
func get_remaining_time() -> float:
	return maxf(0.0, SURVIVAL_TIME - elapsed)


func is_playing() -> bool:
	return state == State.PLAYING


func should_skip_intro() -> bool:
	return _skip_intro


## Director aggression 0..1 over the eight minutes (docs/ARCHITECTURE.md §9.3).
func get_aggression() -> float:
	if elapsed < _AGGRESSION_BANDS[0].x:
		return 0.0
	for band in _AGGRESSION_BANDS:
		if elapsed < band.y:
			return lerpf(band.z, band.w, smoothstep(band.x, band.y, elapsed))
	return 1.0


# --- Pause ----------------------------------------------------------------------------

func is_paused() -> bool:
	return _paused


## Pauses / resumes the game: pauses the scene tree, muffles the audio and
## broadcasts Events.game_paused. Only possible during the intro and gameplay.
func set_paused(paused: bool) -> void:
	if paused == _paused:
		return
	if paused and not _can_pause():
		return
	_paused = paused
	get_tree().paused = paused
	Audio.set_muffled(paused, 0.85)
	Events.game_paused.emit(paused)


## Registers what the Android back button / Escape should do while a panel is
## open (close a sub-panel, resume from the pause menu, ...). The most recently
## pushed handler that is still valid runs; panels remove themselves on close.
func push_back_handler(handler: Callable) -> void:
	_back_handlers.erase(handler)
	_back_handlers.append(handler)


func remove_back_handler(handler: Callable) -> void:
	_back_handlers.erase(handler)


## Back button / Escape / gamepad Start: runs the newest back handler, otherwise
## toggles the pause during the intro and gameplay. Never quits the app.
func handle_back() -> void:
	if _transitioning:
		return
	while not _back_handlers.is_empty():
		var handler: Callable = _back_handlers.back()
		if handler.is_valid():
			handler.call()
			return
		_back_handlers.pop_back()
	if _can_pause():
		set_paused(not _paused)


# --- Run end ------------------------------------------------------------------------

## Ends the run in death. cause is &"starvation" or &"siren_head".
func trigger_death(cause: StringName) -> void:
	if state != State.PLAYING:
		return
	if _paused:
		set_paused(false)
	state = State.DEAD
	death_cause = cause
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Events.player_died.emit(cause)


## Ends the run with the rescue (normally reached by the clock at 480 s).
func trigger_victory() -> void:
	if state != State.PLAYING:
		return
	if _paused:
		set_paused(false)
	elapsed = SURVIVAL_TIME
	state = State.WON
	Events.player_won.emit()


# --- Internals ------------------------------------------------------------------------

func _can_pause() -> bool:
	return (state == State.PLAYING or state == State.INTRO) and not _transitioning


func _change_scene(path: String, next_state: int, show_loading: bool) -> void:
	_transitioning = true
	_back_handlers.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_loading(show_loading)
	await _fade_to(1.0, FADE_OUT_TIME)
	# Leave the old state before unpausing so nothing in the outgoing scene
	# (survival, mouse capture, the rescue clock) resumes behind the curtain.
	state = next_state
	if _paused:
		_paused = false
		get_tree().paused = false
		Events.game_paused.emit(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Audio.set_muffled(false)
	Audio.set_proximity_static(0.0)
	Audio.set_threat_level(0.0)
	# Let one frame render the curtain (and the LOADING text) before the
	# possibly long, blocking load of the next scene.
	await get_tree().process_frame
	_awaiting_reveal = true
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("Game: could not load %s (%s)" % [path, error_string(err)])
		_transitioning = false
		reveal_scene()
		return
	await get_tree().scene_changed
	_transitioning = false
	_reveal_if_forgotten()


## Safety net: a scene that never calls reveal_scene() must not leave the
## player in front of a black screen.
func _reveal_if_forgotten() -> void:
	for i in REVEAL_SAFETY_FRAMES:
		if not _awaiting_reveal:
			return
		await get_tree().process_frame
	if _awaiting_reveal:
		push_warning("Game: scene did not call Game.reveal_scene(); revealing it now")
		reveal_scene()


func _fade_to(alpha: float, duration: float) -> void:
	if _fade_tween:
		_fade_tween.kill()
	_curtain.mouse_filter = Control.MOUSE_FILTER_STOP if alpha > 0.0 else Control.MOUSE_FILTER_IGNORE
	if duration <= 0.0 or is_equal_approx(_curtain.modulate.a, alpha):
		_curtain.modulate.a = alpha
		_curtain.visible = alpha > 0.0
		return
	_curtain.visible = true
	_fade_tween = _curtain.create_tween()
	_fade_tween.tween_property(_curtain, "modulate:a", alpha, duration * absf(_curtain.modulate.a - alpha)) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await _fade_tween.finished
	_curtain.visible = alpha > 0.0


func _show_loading(on: bool) -> void:
	_loading_label.visible = on
	if _loading_tween:
		_loading_tween.kill()
	if not on:
		return
	_loading_label.modulate.a = 1.0
	_loading_tween = _loading_label.create_tween().set_loops()
	_loading_tween.tween_property(_loading_label, "modulate:a", 0.35, 0.9).set_trans(Tween.TRANS_SINE)
	_loading_tween.tween_property(_loading_label, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE)


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "TransitionOverlay"
	_overlay.layer = OVERLAY_LAYER
	_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_overlay)

	_curtain = Control.new()
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain.modulate.a = 0.0
	_curtain.visible = false
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_curtain)

	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.add_child(black)

	_loading_label = Label.new()
	_loading_label.text = "LOADING"
	_loading_label.visible = false
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_loading_label.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 6))
	_loading_label.add_theme_font_size_override("font_size", 20)
	_loading_label.add_theme_color_override("font_color", UIStyle.BONE_DIM)
	_loading_label.add_theme_constant_override("outline_size", 0)
	_loading_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 48)
	_loading_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_loading_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_curtain.add_child(_loading_label)


func _on_food_eaten(_food_id: StringName, _amount: float) -> void:
	food_eaten_count += 1


func _on_kill_sequence_started(_killer: Node3D) -> void:
	if state == State.PLAYING:
		_clock_frozen = true


func _on_health_changed(value: float, _max_value: float) -> void:
	if value <= 0.0 and state == State.PLAYING:
		_clock_frozen = true
