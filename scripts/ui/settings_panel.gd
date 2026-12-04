class_name UISettingsPanel
extends Control
## Settings screen shared by the main menu and the pause menu
## (scenes/ui/settings_panel.tscn).
##
## A dark panel slides in from the left edge: graphics quality (Low / Medium /
## High / Ultra, applied live through Settings.set_quality), Master / Music /
## Effects volume, look sensitivity, invert look, touch controls (Auto / On /
## Off) and vibration. Every change is applied and saved immediately by the
## Settings autoload. Closes with BACK, the Android back button or Escape.

signal closed

const PANEL_WIDTH := 660.0
const SLIDE_TIME := 0.24
const ROW_CAPTION_WIDTH := 210.0
const ROW_HEIGHT := 54.0

var _dim: ColorRect
var _panel: PanelContainer
var _margin: MarginContainer
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _back: UIMenuButton
var _quality_buttons: Array[Button] = []
var _touch_buttons: Array[Button] = []
var _invert_buttons: Array[Button] = []
var _vibration_buttons: Array[Button] = []
var _volume_sliders: Dictionary[StringName, HSlider] = {}
var _sensitivity: HSlider
var _is_open: bool = false
var _tween: Tween


func _ready() -> void:
	theme = UIStyle.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


## Shows the panel with the current Settings values.
func open() -> void:
	if _is_open:
		return
	_is_open = true
	_sync_from_settings()
	visible = true
	_scroll.scroll_vertical = 0
	Game.push_back_handler(close)
	_animate(true)
	if not Settings.use_touch_controls():
		_quality_buttons[clampi(Settings.quality, 0, _quality_buttons.size() - 1)].grab_focus()
		# follow_focus scrolls while the panel is still sliding in; start at the top.
		_scroll.set_deferred("scroll_vertical", 0)


## Hides the panel and emits `closed`.
func close() -> void:
	if not _is_open:
		return
	_is_open = false
	Game.remove_back_handler(close)
	Audio.play_ui()
	await _animate(false)
	visible = false
	closed.emit()


func is_open() -> bool:
	return _is_open


# --- Construction ---------------------------------------------------------------------

func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.0, 0.0, 0.0, 0.55)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)

	_panel = PanelContainer.new()
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	add_child(_panel)

	_margin = MarginContainer.new()
	_margin.add_theme_constant_override("margin_right", 40)
	_margin.add_theme_constant_override("margin_top", 30)
	_margin.add_theme_constant_override("margin_bottom", 22)
	_panel.add_child(_margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_margin.add_child(column)

	var header := UITitleText.new()
	header.text = "SETTINGS"
	header.font_size = 58
	header.tracking = 2
	header.glow_size = 12
	header.erosion = 0.3
	header.seed_value = 4.0
	column.add_child(header)

	var hint := Label.new()
	hint.text = "Changes are applied and saved instantly."
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", UIStyle.BONE_FAINT)
	column.add_child(hint)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	column.add_child(_scroll)

	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 6)
	_scroll.add_child(_rows)

	_section("GRAPHICS")
	_quality_buttons = _segmented("Quality", Array(Settings.QUALITY_NAMES), _on_quality_selected)
	_section("AUDIO")
	_volume_sliders[&"Master"] = _slider("Master volume", 0.0, 1.0, 0.05, _set_volume.bind(&"Master"), _percent)
	_volume_sliders[&"Music"] = _slider("Music", 0.0, 1.0, 0.05, _set_volume.bind(&"Music"), _percent)
	_volume_sliders[&"SFX"] = _slider("Effects", 0.0, 1.0, 0.05, _set_volume.bind(&"SFX"), _percent)
	_section("CONTROLS")
	_sensitivity = _slider("Look sensitivity", 0.2, 3.0, 0.05, _on_sensitivity_changed, _multiplier)
	_invert_buttons = _segmented("Invert look", ["Off", "On"], _on_invert_selected)
	_touch_buttons = _segmented("Touch controls", ["Auto", "On", "Off"], _on_touch_selected)
	_vibration_buttons = _segmented("Vibration", ["Off", "On"], _on_vibration_selected)

	_back = UIMenuButton.new()
	_back.caption = "BACK"
	_back.caption_size = 30
	_back.pressed.connect(close)
	column.add_child(_back)


func _section(title: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 8.0
	box.add_child(spacer)
	var label := Label.new()
	label.text = title
	label.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 5))
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(UIStyle.RUST_BRIGHT, 0.9))
	box.add_child(label)
	var rule := ColorRect.new()
	rule.color = Color(UIStyle.BONE, 0.1)
	rule.custom_minimum_size.y = 1.0
	box.add_child(rule)
	_rows.add_child(box)


func _row(caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = ROW_HEIGHT
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = ROW_CAPTION_WIDTH
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 20)
	row.add_child(label)
	_rows.add_child(row)
	return row


func _segmented(caption: String, options: Array, on_select: Callable) -> Array[Button]:
	var row := _row(caption)
	var group := ButtonGroup.new()
	var strip := HBoxContainer.new()
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_theme_constant_override("separation", 6)
	row.add_child(strip)
	var buttons: Array[Button] = []
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0.0, 48.0)
		b.add_theme_font_size_override("font_size", 19)
		b.pressed.connect(_on_segment_pressed.bind(on_select, i))
		strip.add_child(b)
		buttons.append(b)
	return buttons


func _slider(caption: String, min_value: float, max_value: float, step: float,
		on_change: Callable, formatter: Callable) -> HSlider:
	var row := _row(caption)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_FILL
	slider.custom_minimum_size.y = 44.0
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size.x = 70.0
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_label.add_theme_font_override("font", UIStyle.ui_font(true))
	value_label.add_theme_font_size_override("font_size", 19)
	value_label.add_theme_color_override("font_color", UIStyle.BONE)
	row.add_child(value_label)
	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = formatter.call(v)
		on_change.call(v))
	slider.set_meta(&"value_label", value_label)
	slider.set_meta(&"formatter", formatter)
	return slider


func _apply_safe_area() -> void:
	var insets := UIStyle.safe_insets(get_viewport())
	_panel.offset_left = 0.0
	_panel.offset_right = PANEL_WIDTH + insets.position.x
	_margin.add_theme_constant_override("margin_left", int(52.0 + insets.position.x))


# --- State -----------------------------------------------------------------------------

func _sync_from_settings() -> void:
	_select(_quality_buttons, Settings.quality)
	_select(_invert_buttons, 1 if Settings.invert_y else 0)
	_select(_touch_buttons, Settings.touch_controls_mode)
	_select(_vibration_buttons, 1 if Settings.vibration_enabled else 0)
	for bus: StringName in _volume_sliders:
		_set_slider(_volume_sliders[bus], Settings.get_bus_volume(bus))
	_set_slider(_sensitivity, Settings.look_sensitivity)


func _select(buttons: Array[Button], index: int) -> void:
	for i in buttons.size():
		buttons[i].set_pressed_no_signal(i == index)


func _set_slider(slider: HSlider, value: float) -> void:
	slider.set_value_no_signal(value)
	var value_label: Label = slider.get_meta(&"value_label")
	var formatter: Callable = slider.get_meta(&"formatter")
	value_label.text = formatter.call(slider.value)


func _animate(opening: bool) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	var hidden_x := -_panel.offset_right - 24.0
	if opening:
		_panel.position.x = hidden_x
		_dim.modulate.a = 0.0
		_panel.modulate.a = 0.0
	_tween.tween_property(_panel, "position:x", 0.0 if opening else hidden_x, SLIDE_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if opening else Tween.EASE_IN)
	_tween.tween_property(_panel, "modulate:a", 1.0 if opening else 0.0, SLIDE_TIME)
	_tween.tween_property(_dim, "modulate:a", 1.0 if opening else 0.0, SLIDE_TIME)
	await _tween.finished


# --- Callbacks ---------------------------------------------------------------------------

func _on_segment_pressed(on_select: Callable, index: int) -> void:
	Audio.play_ui()
	on_select.call(index)


func _on_quality_selected(index: int) -> void:
	Settings.set_quality(index)


func _on_invert_selected(index: int) -> void:
	Settings.set_invert_y(index == 1)


func _on_touch_selected(index: int) -> void:
	Settings.set_touch_controls_mode(index)


func _on_vibration_selected(index: int) -> void:
	Settings.set_vibration_enabled(index == 1)
	if index == 1:
		Settings.vibrate(70, 0.6)


func _on_sensitivity_changed(value: float) -> void:
	Settings.set_look_sensitivity(value)


func _set_volume(value: float, bus: StringName) -> void:
	Settings.set_bus_volume(bus, value)


static func _percent(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


static func _multiplier(v: float) -> String:
	return "%.2f×" % v
