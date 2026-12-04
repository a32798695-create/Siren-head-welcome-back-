extends CanvasLayer
## On-screen touch controls (scenes/ui/touch_controls.tscn).
##
## Visible only when Settings.use_touch_controls() (re-checked whenever the
## controls settings change) and while gameplay runs. True multi-touch: every
## finger is tracked by its index and owns exactly one role, so a thumb that
## lands on a button never leaks into the joystick or the look area.
##   * left ~45 %: floating joystick that spawns under the thumb and drives the
##     move_* actions with analog strength (Input.action_press(action, s));
##   * anywhere else: drag to look (Settings.look_sensitivity / invert_y via
##     Player.add_look_delta);
##   * buttons RUN (hold), USE (glows when something can be used), EAT (food
##     count, disabled at 0), LIGHT and PAUSE (top-right).
## Every pressed action is released when hidden, paused or on focus loss.

const JOYSTICK_ZONE := 0.45
const JOYSTICK_RADIUS := 76.0
const KNOB_RADIUS := 32.0
const JOYSTICK_DEADZONE := 0.1
## Look speed in radians per canvas pixel at look sensitivity 1.
const LOOK_RADIANS_PER_PIXEL := 0.0046
const MOVE_ACTIONS: PackedStringArray = ["move_left", "move_right", "move_forward", "move_back"]


## One round on-screen button.
class TouchButton:
	var id: StringName
	var action: StringName
	var caption: String
	var radius: float
	var center: Vector2 = Vector2.ZERO
	var finger: int = -1
	var enabled: bool = true
	var glow: float = 0.0

	func _init(button_id: StringName, input_action: StringName, text: String, button_radius: float) -> void:
		id = button_id
		action = input_action
		caption = text
		radius = button_radius

	func hit(point: Vector2) -> bool:
		return point.distance_to(center) <= radius * 1.12


var _surface: Control
var _font: Font
var _buttons: Array[TouchButton] = []
var _run: TouchButton
var _use: TouchButton
var _eat: TouchButton
var _light: TouchButton
var _pause: TouchButton
var _active: bool = false
var _gameplay: bool = false
var _joy_finger: int = -1
var _joy_center: Vector2 = Vector2.ZERO
var _joy_vector: Vector2 = Vector2.ZERO
var _joy_home: Vector2 = Vector2.ZERO
var _look_finger: int = -1
var _food_count: int = 0
var _flashlight_on: bool = true
var _use_target: float = 0.0


func _ready() -> void:
	layer = 20
	_font = UIStyle.tracked(UIStyle.ui_font(true), 1)
	_surface = Control.new()
	_surface.set_anchors_preset(Control.PRESET_FULL_RECT)
	_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_surface.visible = false
	_surface.draw.connect(_draw_controls)
	add_child(_surface)

	_run = _add_button(&"run", &"sprint", "RUN", 58.0)
	_use = _add_button(&"use", &"interact", "USE", 50.0)
	_eat = _add_button(&"eat", &"eat", "EAT", 47.0)
	_light = _add_button(&"light", &"flashlight", "LIGHT", 46.0)
	_pause = _add_button(&"pause", &"", "", 46.0)

	Events.controls_settings_changed.connect(_refresh_active)
	Events.gameplay_started.connect(_on_gameplay_started)
	Events.player_died.connect(func(_cause: StringName) -> void: _end_gameplay())
	Events.player_won.connect(_end_gameplay)
	Events.kill_sequence_started.connect(func(_killer: Node3D) -> void: _end_gameplay())
	Events.game_paused.connect(func(_paused: bool) -> void: _refresh_active())
	Events.inventory_changed.connect(func(food_ids: Array) -> void:
		_food_count = food_ids.size()
		_eat.enabled = _food_count > 0)
	Events.flashlight_toggled.connect(func(on: bool) -> void: _flashlight_on = on)
	Events.interact_prompt_changed.connect(_on_prompt_changed)
	get_viewport().size_changed.connect(_layout)
	_eat.enabled = false
	_layout()
	_refresh_active()


func _process(delta: float) -> void:
	if not _active:
		return
	_use.glow = move_toward(_use.glow, _use_target, delta * 5.0)
	_surface.queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_release_all()


func _input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_on_touch_down(touch.index, touch.position)
		else:
			_on_touch_up(touch.index, touch.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_on_drag(drag.index, drag.position, drag.relative)
		get_viewport().set_input_as_handled()


## True while the on-screen controls are shown and accept touches.
func is_active() -> bool:
	return _active


# --- Touch handling ------------------------------------------------------------------

func _on_touch_down(finger: int, pos: Vector2) -> void:
	for button in _buttons:
		if button.hit(pos):
			if button.finger < 0:
				button.finger = finger
				if button.enabled and not button.action.is_empty():
					Input.action_press(button.action)
			return
	if pos.x < _surface.size.x * JOYSTICK_ZONE and _joy_finger < 0:
		_joy_finger = finger
		_joy_center = _clamp_joystick_center(pos)
		_update_joystick(pos)
	elif _look_finger < 0:
		_look_finger = finger


func _on_touch_up(finger: int, pos: Vector2) -> void:
	for button in _buttons:
		if button.finger == finger:
			button.finger = -1
			if not button.action.is_empty():
				Input.action_release(button.action)
			elif button == _pause and button.hit(pos):
				Game.set_paused(true)
			return
	if finger == _joy_finger:
		_joy_finger = -1
		_joy_vector = Vector2.ZERO
		_apply_move(Vector2.ZERO)
	elif finger == _look_finger:
		_look_finger = -1


func _on_drag(finger: int, pos: Vector2, relative: Vector2) -> void:
	if finger == _joy_finger:
		_update_joystick(pos)
	elif finger == _look_finger:
		var player := get_tree().get_first_node_in_group("player") as Player
		if player != null:
			player.add_look_delta(relative * LOOK_RADIANS_PER_PIXEL * Settings.look_sensitivity)


func _update_joystick(pos: Vector2) -> void:
	var deflection := pos - _joy_center
	if deflection.length() > JOYSTICK_RADIUS:
		# Dynamic base: it follows the thumb so the stick never "runs out".
		_joy_center = pos - deflection.normalized() * JOYSTICK_RADIUS
		deflection = pos - _joy_center
	_joy_vector = deflection / JOYSTICK_RADIUS
	_apply_move(_joy_vector)


func _apply_move(vector: Vector2) -> void:
	var length := vector.length()
	var v := Vector2.ZERO
	if length > JOYSTICK_DEADZONE:
		v = vector / length * minf(1.0, (length - JOYSTICK_DEADZONE) / (1.0 - JOYSTICK_DEADZONE))
	_set_action(&"move_right", maxf(v.x, 0.0))
	_set_action(&"move_left", maxf(-v.x, 0.0))
	_set_action(&"move_back", maxf(v.y, 0.0))
	_set_action(&"move_forward", maxf(-v.y, 0.0))


func _set_action(action: StringName, strength: float) -> void:
	if strength > 0.001:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _release_all() -> void:
	for button in _buttons:
		button.finger = -1
		if not button.action.is_empty():
			Input.action_release(button.action)
	for action in MOVE_ACTIONS:
		Input.action_release(action)
	_joy_finger = -1
	_joy_vector = Vector2.ZERO
	_look_finger = -1
	if _surface:
		_surface.queue_redraw()


func _clamp_joystick_center(pos: Vector2) -> Vector2:
	var area := _surface.size
	var m := JOYSTICK_RADIUS + 12.0
	return Vector2(clampf(pos.x, m, maxf(m, area.x * JOYSTICK_ZONE - m * 0.5)), clampf(pos.y, m, area.y - m))


# --- State ----------------------------------------------------------------------------

func _on_gameplay_started() -> void:
	_gameplay = true
	_refresh_active()


func _end_gameplay() -> void:
	_gameplay = false
	_refresh_active()


func _refresh_active() -> void:
	var active := _gameplay and Settings.use_touch_controls() and not Game.is_paused()
	if active == _active:
		return
	_active = active
	_surface.visible = active
	if not active:
		_release_all()


func _on_prompt_changed(_text: String) -> void:
	var player := get_tree().get_first_node_in_group("player") as Player
	_use_target = 1.0 if player != null and player.has_usable_target() else 0.0


func _add_button(id: StringName, action: StringName, caption: String, radius: float) -> TouchButton:
	var button := TouchButton.new(id, action, caption, radius)
	_buttons.append(button)
	return button


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	var insets := UIStyle.safe_insets(get_viewport())
	var right := view.x - insets.size.x
	var bottom := view.y - insets.size.y
	_run.center = Vector2(right - 112.0, bottom - 118.0)
	_use.center = Vector2(right - 246.0, bottom - 92.0)
	_eat.center = Vector2(right - 238.0, bottom - 224.0)
	_light.center = Vector2(right - 104.0, bottom - 256.0)
	_pause.center = Vector2(right - 66.0, insets.position.y + 64.0)
	_joy_home = Vector2(insets.position.x + 168.0, bottom - 150.0)
	if _surface:
		_surface.queue_redraw()


# --- Drawing ------------------------------------------------------------------------------

func _draw_controls() -> void:
	_draw_joystick()
	for button in _buttons:
		_draw_button(button)


func _draw_joystick() -> void:
	var held := _joy_finger >= 0
	var center := _joy_center if held else _joy_home
	var alpha := 1.0 if held else 0.45
	_surface.draw_circle(center, JOYSTICK_RADIUS, Color(0.0, 0.0, 0.0, 0.22 * alpha))
	_surface.draw_arc(center, JOYSTICK_RADIUS, 0.0, TAU, 48, Color(UIStyle.BONE, 0.28 * alpha), 2.0, true)
	for i in 4:
		var dir := Vector2.RIGHT.rotated(i * PI * 0.5)
		var tip := center + dir * (JOYSTICK_RADIUS - 12.0)
		var side := dir.orthogonal() * 6.0
		_surface.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 8.0 + side, tip - dir * 8.0 - side]),
				Color(UIStyle.BONE, 0.25 * alpha))
	var knob := center + _joy_vector * JOYSTICK_RADIUS
	_surface.draw_circle(knob, KNOB_RADIUS, Color(UIStyle.BONE, 0.3 if held else 0.12))
	_surface.draw_arc(knob, KNOB_RADIUS, 0.0, TAU, 32, Color(UIStyle.BONE, 0.5 * alpha), 1.5, true)


func _draw_button(button: TouchButton) -> void:
	var pressed := button.finger >= 0 and button.enabled
	var alpha := 1.0 if button.enabled else 0.38
	var fill := Color(UIStyle.RUST, 0.55) if pressed else Color(0.0, 0.0, 0.0, 0.3 * alpha)
	var c := button.center
	var r := button.radius
	if button.glow > 0.01:
		_surface.draw_circle(c, r + 7.0 * button.glow, Color(UIStyle.WARM, 0.16 * button.glow))
	_surface.draw_circle(c, r, fill)
	var ring := UIStyle.WARM.lerp(UIStyle.BONE, 1.0 - button.glow)
	_surface.draw_arc(c, r, 0.0, TAU, 48, Color(ring, (0.75 if pressed else 0.38 + 0.4 * button.glow) * alpha),
			2.0, true)
	var ink := Color(UIStyle.BONE, 0.9 * alpha)
	var icon_center := c + Vector2(0.0, -r * 0.16)
	var icon_size := r * 0.72
	match button.id:
		&"run":
			UIIcons.draw_run(_surface, icon_center, icon_size, ink)
		&"use":
			UIIcons.draw_hand(_surface, icon_center, icon_size * 0.9, ink)
		&"eat":
			UIIcons.draw_apple(_surface, icon_center, icon_size, ink, ink)
		&"light":
			UIIcons.draw_flashlight(_surface, icon_center, icon_size, ink, _flashlight_on)
		&"pause":
			UIIcons.draw_pause(_surface, c, r * 0.62, ink)
	if button.caption.is_empty():
		return
	var caption := button.caption
	if button == _eat:
		caption = "EAT %d" % _food_count
	var font_size := 13 if r < 52.0 else 15
	var width := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_surface.draw_string(_font, c + Vector2(-width * 0.5, r * 0.56), caption, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, Color(UIStyle.BONE, 0.85 * alpha))
