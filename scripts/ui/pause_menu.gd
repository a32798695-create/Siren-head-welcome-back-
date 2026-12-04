extends CanvasLayer
## Pause menu (scenes/ui/pause_menu.tscn): RESUME / SETTINGS / MAIN MENU.
##
## Opens on Events.game_paused(true) — the pause action (Esc/P/Start), the
## touch PAUSE button, the Android back button or focus loss — and closes on
## resume. MAIN MENU asks for confirmation first. Runs while the tree is
## paused (PROCESS_MODE_ALWAYS). The back button closes the confirmation, then
## the settings panel, then resumes.

const SETTINGS_PANEL_SCENE := preload("res://scenes/ui/settings_panel.tscn")
const LEFT_MARGIN := 76.0

var _root: Control
var _menu: VBoxContainer
var _remaining: Label
var _resume: UIMenuButton
var _settings_button: UIMenuButton
var _quit_button: UIMenuButton
var _confirm: Control
var _confirm_yes: UIMenuButton
var _settings: UISettingsPanel
var _tween: Tween


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	Events.game_paused.connect(_on_game_paused)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


func _build() -> void:
	_root = Control.new()
	_root.theme = UIStyle.get_theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	var fx := ColorRect.new()
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fx_mat := UIStyle.make_screen_fx_material()
	fx_mat.set_shader_parameter("vignette", 0.7)
	fx_mat.set_shader_parameter("grain", 0.07)
	fx.material = fx_mat
	_root.add_child(fx)

	_menu = VBoxContainer.new()
	_menu.anchor_top = 0.0
	_menu.anchor_bottom = 1.0
	_menu.alignment = BoxContainer.ALIGNMENT_CENTER
	_menu.add_theme_constant_override("separation", 2)
	_root.add_child(_menu)

	var title := UITitleText.new()
	title.text = "PAUSED"
	title.font_size = 84
	title.tracking = 4
	title.seed_value = 6.0
	_menu.add_child(title)
	_remaining = Label.new()
	_remaining.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 3))
	_remaining.add_theme_font_size_override("font_size", 17)
	_remaining.add_theme_color_override("font_color", Color(UIStyle.LCD, 0.75))
	_menu.add_child(_remaining)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 28.0
	_menu.add_child(spacer)

	_resume = _add_button("RESUME", 40)
	_resume.pressed.connect(_on_resume_pressed)
	_settings_button = _add_button("SETTINGS", 32)
	_settings_button.pressed.connect(_on_settings_pressed)
	_quit_button = _add_button("MAIN MENU", 32)
	_quit_button.pressed.connect(_show_confirm)

	_confirm = _build_confirm()
	_root.add_child(_confirm)

	_settings = SETTINGS_PANEL_SCENE.instantiate()
	_root.add_child(_settings)
	_settings.closed.connect(_on_settings_closed)


func _build_confirm() -> Control:
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.7)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(shade)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.anchor_top = 0.0
	box.anchor_bottom = 1.0
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)
	overlay.add_child(box)
	var question := UITitleText.new()
	question.text = "ABANDON THIS RUN?"
	question.font_size = 56
	question.tracking = 2
	question.seed_value = 9.0
	box.add_child(question)
	var detail := Label.new()
	detail.text = "The forest will still be waiting. Your progress will be lost."
	detail.add_theme_font_size_override("font_size", 18)
	detail.add_theme_color_override("font_color", UIStyle.BONE_DIM)
	box.add_child(detail)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 22.0
	box.add_child(spacer)
	var cancel := UIMenuButton.new()
	cancel.caption = "KEEP SURVIVING"
	cancel.caption_size = 32
	cancel.custom_minimum_size.x = 380.0
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cancel.pressed.connect(_hide_confirm)
	box.add_child(cancel)
	_confirm_yes = UIMenuButton.new()
	_confirm_yes.caption = "QUIT TO MAIN MENU"
	_confirm_yes.caption_size = 32
	_confirm_yes.custom_minimum_size.x = 380.0
	_confirm_yes.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_confirm_yes.pressed.connect(_on_quit_confirmed)
	box.add_child(_confirm_yes)
	return overlay


func _add_button(caption: String, caption_size: int) -> UIMenuButton:
	var button := UIMenuButton.new()
	button.caption = caption
	button.caption_size = caption_size
	button.custom_minimum_size.x = 340.0
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_menu.add_child(button)
	return button


func _apply_safe_area() -> void:
	var left := LEFT_MARGIN + UIStyle.safe_insets(get_viewport()).position.x
	_menu.offset_left = left
	_menu.offset_right = left + 600.0
	var box := _confirm.get_node("Box") as Control
	box.offset_left = left
	box.offset_right = left + 760.0


# --- Flow -------------------------------------------------------------------------------

func _on_game_paused(paused: bool) -> void:
	if paused:
		_open()
	else:
		_close()


func _open() -> void:
	var remaining := ceili(Game.get_remaining_time())
	if Game.is_playing():
		_remaining.text = "RESCUE IN %02d:%02d" % [floori(remaining / 60.0), remaining % 60]
	else:
		_remaining.text = "THE NIGHT HAS NOT BEGUN"
	_confirm.visible = false
	_menu.visible = true
	_menu.modulate.a = 1.0
	_root.visible = true
	_root.modulate.a = 0.0
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", 1.0, 0.18)
	Game.push_back_handler(_on_resume_pressed)
	if not Settings.use_touch_controls():
		_resume.grab_focus()


func _close() -> void:
	Game.remove_back_handler(_on_resume_pressed)
	Game.remove_back_handler(_hide_confirm)
	if _settings.is_open():
		_settings.close()
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", 0.0, 0.15)
	_tween.tween_callback(_root.hide)


func _on_resume_pressed() -> void:
	Game.set_paused(false)


func _on_settings_pressed() -> void:
	_menu.visible = false
	_settings.open()


func _on_settings_closed() -> void:
	_menu.visible = true
	if not Settings.use_touch_controls():
		_settings_button.grab_focus()


func _show_confirm() -> void:
	_confirm.visible = true
	_menu.visible = false
	Game.push_back_handler(_hide_confirm)
	if not Settings.use_touch_controls():
		_confirm_yes.grab_focus()


func _hide_confirm() -> void:
	Game.remove_back_handler(_hide_confirm)
	Audio.play_ui()
	_confirm.visible = false
	_menu.visible = true
	if not Settings.use_touch_controls():
		_quit_button.grab_focus()


func _on_quit_confirmed() -> void:
	Game.goto_main_menu()
