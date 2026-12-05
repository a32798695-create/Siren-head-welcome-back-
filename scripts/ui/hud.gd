extends CanvasLayer
## In-game HUD (scenes/ui/hud.tscn): minimal and subtle.
##
## Screen FX overlay underneath everything; top-left a wristwatch LCD counting
## down to the rescue, the hunger / stamina bars and the food slots; a centre
## dot with the interaction prompt; short objective and status messages.
## Hidden during the intro, the end screens and the rescue.

const MARGIN := Vector2(26.0, 22.0)
const MESSAGE_TIME := 3.6

var _fx: UIScreenFX
var _root: Control
var _top_left: VBoxContainer
var _watch: UIWatch
var _vitals: UIVitals
var _dot: Control
var _prompt_panel: PanelContainer
var _prompt: Label
var _message: Label
var _messages: Array[String] = []
var _message_tween: Tween
var _prompt_active: bool = false
var _hunger: float = 50.0
var _warned_starving: bool = false
var _warned_last_minute: bool = false


func _ready() -> void:
	layer = 10
	_fx = UIScreenFX.new()
	add_child(_fx)
	_build()
	_root.visible = false
	Events.gameplay_started.connect(_on_gameplay_started)
	Events.survival_tick.connect(_on_survival_tick)
	Events.hunger_changed.connect(_on_hunger_changed)
	Events.stamina_changed.connect(func(value: float, _max_value: float) -> void: _vitals.set_stamina(value))
	Events.inventory_changed.connect(_vitals.set_inventory)
	Events.interact_prompt_changed.connect(_on_prompt_changed)
	Events.food_eaten.connect(_on_food_eaten)
	Events.kill_sequence_started.connect(func(_killer: Node3D) -> void: _hide_hud(0.4))
	Events.player_died.connect(func(_cause: StringName) -> void: _hide_hud(0.2))
	Events.player_won.connect(func() -> void: _hide_hud(1.0))
	get_viewport().size_changed.connect(_apply_safe_area)
	var player := get_tree().get_first_node_in_group("player") as Player
	if player != null:
		player.message_requested.connect(show_message)
		_vitals.set_inventory(player.get_inventory())
		_on_hunger_changed(player.hunger, Player.MAX_HUNGER)
	_apply_safe_area()


func _process(_delta: float) -> void:
	if _root.visible:
		_watch.remaining = Game.get_remaining_time()


## Queues a short centred message (objectives, warnings).
func show_message(text: String) -> void:
	if text.is_empty() or (_messages.has(text)) or (_message.visible and _message.text == text):
		return
	_messages.append(text)
	if _message_tween == null or not _message_tween.is_running():
		_show_next_message()


## Screen FX controller (also used by the level for death cuts).
func get_screen_fx() -> UIScreenFX:
	return _fx


# --- Construction -------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_top_left = VBoxContainer.new()
	_top_left.add_theme_constant_override("separation", 12)
	_top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_top_left)
	_watch = UIWatch.new()
	_top_left.add_child(_watch)
	_vitals = UIVitals.new()
	_top_left.add_child(_vitals)

	_dot = Control.new()
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.set_anchors_preset(Control.PRESET_CENTER)
	_dot.draw.connect(_draw_dot)
	_root.add_child(_dot)

	_prompt_panel = PanelContainer.new()
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var prompt_style := StyleBoxFlat.new()
	prompt_style.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	prompt_style.set_corner_radius_all(4)
	prompt_style.content_margin_left = 14.0
	prompt_style.content_margin_right = 14.0
	prompt_style.content_margin_top = 5.0
	prompt_style.content_margin_bottom = 6.0
	_prompt_panel.add_theme_stylebox_override("panel", prompt_style)
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 0.5
	_prompt_panel.anchor_bottom = 0.5
	_prompt_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_panel.offset_top = 30.0
	_prompt_panel.visible = false
	_root.add_child(_prompt_panel)
	_prompt = Label.new()
	_prompt.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 1))
	_prompt.add_theme_font_size_override("font_size", 19)
	_prompt.add_theme_color_override("font_color", UIStyle.BONE)
	_prompt_panel.add_child(_prompt)

	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Middle half of the screen only, wrapping long lines: the touch buttons
	# (EAT, LIGHT) and the joystick sit at this height on either side.
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.anchor_left = 0.25
	_message.anchor_right = 0.75
	_message.anchor_top = 0.7
	_message.anchor_bottom = 0.7
	_message.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 2))
	_message.add_theme_font_size_override("font_size", 22)
	_message.add_theme_color_override("font_color", UIStyle.BONE)
	_message.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_message.add_theme_constant_override("shadow_offset_y", 2)
	_message.add_theme_constant_override("shadow_outline_size", 8)
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message.visible = false
	_root.add_child(_message)


func _apply_safe_area() -> void:
	var insets := UIStyle.safe_insets(get_viewport())
	_top_left.position = MARGIN + insets.position


func _draw_dot() -> void:
	if _prompt_active:
		_dot.draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 28, Color(UIStyle.BONE, 0.75), 1.6, true)
		_dot.draw_circle(Vector2.ZERO, 1.8, Color(UIStyle.BONE, 0.9))
	else:
		_dot.draw_circle(Vector2.ZERO, 2.2, Color(UIStyle.BONE, 0.5))


# --- Events ---------------------------------------------------------------------------

func _on_gameplay_started() -> void:
	_root.visible = true
	_root.modulate.a = 0.0
	create_tween().tween_property(_root, "modulate:a", 1.0, 1.2)
	_warned_starving = false
	_warned_last_minute = false
	show_message("Survive 8 minutes until rescue")
	show_message("You are hungry — find food in the abandoned houses")


func _on_survival_tick(_elapsed: float, remaining: float) -> void:
	if remaining <= 60.0 and remaining > 0.0 and not _warned_last_minute:
		_warned_last_minute = true
		show_message("Rotor blades in the distance. Hold on.")


func _on_hunger_changed(value: float, _max_value: float) -> void:
	_vitals.set_hunger(value)
	if value < 20.0 and _hunger >= 20.0 and not _warned_starving and Game.is_playing():
		_warned_starving = true
		show_message("You are starving. Eat something.")
	if value >= 30.0:
		_warned_starving = false
	_hunger = value


func _on_prompt_changed(text: String) -> void:
	_prompt.text = text
	_prompt_panel.visible = not text.is_empty()
	_prompt_panel.reset_size()
	_prompt_panel.offset_left = -_prompt_panel.size.x * 0.5
	_prompt_panel.offset_right = _prompt_panel.size.x * 0.5
	_prompt_active = not text.is_empty()
	_dot.queue_redraw()


func _on_food_eaten(food_id: StringName, amount: float) -> void:
	var pop := Label.new()
	pop.text = "+%d  %s" % [roundi(amount), FoodData.get_display_name(food_id)]
	pop.add_theme_font_override("font", UIStyle.ui_font(true))
	pop.add_theme_font_size_override("font_size", 16)
	pop.add_theme_color_override("font_color", UIVitals.HUNGER_COLOR)
	pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(pop)
	pop.global_position = _vitals.get_hunger_anchor() + Vector2(34.0, -6.0)
	var tween := pop.create_tween().set_parallel(true)
	tween.tween_property(pop, "position:y", pop.position.y - 18.0, 1.4).set_ease(Tween.EASE_OUT)
	tween.tween_property(pop, "modulate:a", 0.0, 1.4).set_delay(0.5)
	tween.chain().tween_callback(pop.queue_free)


func _show_next_message() -> void:
	if _messages.is_empty():
		_message.visible = false
		return
	_message.text = _messages.pop_front()
	_message.visible = true
	_message.modulate.a = 0.0
	_message_tween = create_tween()
	_message_tween.tween_property(_message, "modulate:a", 1.0, 0.35)
	_message_tween.tween_interval(MESSAGE_TIME)
	_message_tween.tween_property(_message, "modulate:a", 0.0, 0.6)
	_message_tween.tween_callback(_show_next_message)


func _hide_hud(duration: float) -> void:
	_messages.clear()
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 0.0, duration)
	tween.tween_callback(_root.hide)
