class_name UIMenuButton
extends Button
## Large, left-aligned menu entry for the main/pause/end menus.
##
## Bone-white condensed caps on nothing at rest; on hover, keyboard/gamepad
## focus or touch-down a rust sweep fades in behind the caption, a bright
## accent bar appears at the left edge and the caption slides right. Plays the
## UI click sound when pressed. At least 64 px tall for thumbs.

const MIN_HEIGHT := 64.0
const CAPTION_INDENT := 26.0
const CAPTION_SLIDE := 12.0

## Text shown on the button (drawn by a child Label, not by Button.text).
@export var caption: String = "":
	set(value):
		caption = value
		if _label:
			_label.text = value
			_refresh_minimum_size()
@export var caption_size: int = 34
## Narrowest the button gets (wider when the caption needs it).
@export var min_width: float = 340.0:
	set(value):
		min_width = value
		_refresh_minimum_size()
## Width of the hover sweep.
@export var sweep_width: float = 380.0

var _label: Label
var _hover: float = 0.0
var _tween: Tween


func _ready() -> void:
	flat = true
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var empty := StyleBoxEmpty.new()
	for style in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(style, empty)

	_label = Label.new()
	_label.text = caption
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), 3))
	_label.add_theme_font_size_override("font_size", caption_size)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	_label.add_theme_constant_override("shadow_offset_y", 2)
	_label.add_theme_constant_override("shadow_outline_size", 6)
	add_child(_label)

	mouse_entered.connect(_set_hot.bind(true))
	mouse_exited.connect(_on_mouse_exited)
	focus_entered.connect(_set_hot.bind(true))
	focus_exited.connect(_on_mouse_exited)
	button_down.connect(_set_hot.bind(true))
	pressed.connect(_on_pressed)
	resized.connect(_layout_label)
	_refresh_minimum_size()
	_apply_hover()


## Button computes its own minimum size natively (a script _get_minimum_size()
## is not consulted), so the caption's needs go into custom_minimum_size.
func _refresh_minimum_size() -> void:
	if _label == null:
		custom_minimum_size = Vector2(min_width, MIN_HEIGHT)
		return
	var label_size := _label.get_combined_minimum_size()
	custom_minimum_size = Vector2(maxf(min_width, CAPTION_INDENT + CAPTION_SLIDE + label_size.x + 16.0),
			maxf(MIN_HEIGHT, label_size.y + 12.0))


func _draw() -> void:
	if _hover <= 0.001:
		return
	var h := _hover
	var w := minf(sweep_width, size.x) * (0.35 + 0.65 * h)
	var top := size.y * 0.12
	var bottom := size.y * 0.88
	var strong := Color(UIStyle.RUST, 0.38 * h)
	var clear := Color(UIStyle.RUST, 0.0)
	draw_polygon(
			PackedVector2Array([Vector2(0, top), Vector2(w, top), Vector2(w, bottom), Vector2(0, bottom)]),
			PackedColorArray([strong, clear, clear, strong]))
	var bar_h := (bottom - top) * (0.45 + 0.55 * h)
	var bar_top := size.y * 0.5 - bar_h * 0.5
	draw_rect(Rect2(0.0, bar_top, 4.0, bar_h), Color(UIStyle.RUST_BRIGHT, h))
	draw_line(Vector2(10.0, bottom), Vector2(10.0 + w * 0.55, bottom), Color(UIStyle.BONE, 0.1 * h), 1.0)


func _set_hot(hot: bool) -> void:
	if disabled and hot:
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_hover, _hover, 1.0 if hot else 0.0, 0.16 if hot else 0.28) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _on_mouse_exited() -> void:
	if not has_focus() and not is_hovered():
		_set_hot(false)


func _set_hover(value: float) -> void:
	_hover = value
	_apply_hover()


func _apply_hover() -> void:
	if _label == null:
		return
	_label.add_theme_color_override("font_color", UIStyle.BONE_DIM.lerp(UIStyle.BONE, _hover))
	_layout_label()
	queue_redraw()


func _layout_label() -> void:
	if _label == null:
		return
	var label_size := _label.get_combined_minimum_size()
	_label.size = label_size
	_label.position = Vector2(CAPTION_INDENT + CAPTION_SLIDE * _hover, (size.y - label_size.y) * 0.5)


func _on_pressed() -> void:
	Audio.play_ui()
