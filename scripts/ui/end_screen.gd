extends CanvasLayer
## End screens (scenes/ui/end_screen.tscn).
##
## Death: "IT FOUND YOU" (static-filled black) or "YOU STARVED TO DEATH"
## (black with a dying red pulse), time survived and food eaten, RETRY /
## MAIN MENU. Victory: "YOU SURVIVED" / "Rescued at 08:00" over a cold dawn,
## PLAY AGAIN / MAIN MENU. Left-aligned like every other menu.

const LEFT_MARGIN := 76.0

var _root: Control
var _background: TextureRect
var _fx: ColorRect
var _fx_mat: ShaderMaterial
var _column: VBoxContainer
var _title: UITitleText
var _subtitle: Label
var _stats: Label
var _primary: UIMenuButton
var _secondary: UIMenuButton
var _static_fade: float = 0.0


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()


func _process(delta: float) -> void:
	if _root.visible and _static_fade > 0.0:
		_static_fade = maxf(0.0, _static_fade - delta * 0.35)
		_fx_mat.set_shader_parameter("static_amount", 0.08 + 0.6 * _static_fade)


## Shows the death screen. cause is &"starvation" or &"siren_head".
func show_death(cause: StringName) -> void:
	var starved := cause == &"starvation"
	_title.text = "YOU STARVED TO DEATH" if starved else "IT FOUND YOU"
	_title.color_top = Color(0.82, 0.19, 0.09)
	_title.color_bottom = Color(0.42, 0.05, 0.03)
	_title.erosion = 0.36
	_subtitle.text = "Time survived   %s" % _format_time(Game.elapsed)
	_stats.text = "Food eaten   %d" % Game.food_eaten_count
	_background.texture = _gradient([Color(0.0, 0.0, 0.0), Color(0.02, 0.0, 0.0)])
	_fx_mat.set_shader_parameter("red_pulse", 0.55 if starved else 0.0)
	_fx_mat.set_shader_parameter("vignette", 0.8)
	_static_fade = 0.0 if starved else 1.0
	_fx_mat.set_shader_parameter("static_amount", 0.0 if starved else 0.68)
	_primary.caption = "RETRY"
	_secondary.caption = "MAIN MENU"
	_reveal(0.8)


## Shows the victory screen after the rescue.
func show_victory() -> void:
	_title.text = "YOU SURVIVED"
	_title.color_top = Color(0.94, 0.9, 0.82)
	_title.color_bottom = Color(0.6, 0.55, 0.48)
	_title.erosion = 0.26
	_subtitle.text = "Rescued at %s" % _format_time(Game.SURVIVAL_TIME)
	_stats.text = "Food eaten   %d" % Game.food_eaten_count
	_background.texture = _gradient([Color(0.13, 0.15, 0.19), Color(0.05, 0.05, 0.07), Color(0.3, 0.17, 0.1)])
	_fx_mat.set_shader_parameter("red_pulse", 0.0)
	_fx_mat.set_shader_parameter("vignette", 0.55)
	_fx_mat.set_shader_parameter("static_amount", 0.0)
	_static_fade = 0.0
	_primary.caption = "PLAY AGAIN"
	_secondary.caption = "MAIN MENU"
	_reveal(1.6)


func _build() -> void:
	_root = Control.new()
	_root.theme = UIStyle.get_theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_background = TextureRect.new()
	_background.set_anchors_preset(Control.PRESET_FULL_RECT)
	_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_background.stretch_mode = TextureRect.STRETCH_SCALE
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_background)

	_fx = ColorRect.new()
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_mat = UIStyle.make_screen_fx_material()
	_fx_mat.set_shader_parameter("grain", 0.08)
	_fx.material = _fx_mat
	_root.add_child(_fx)

	_column = VBoxContainer.new()
	_column.anchor_top = 0.0
	_column.anchor_bottom = 1.0
	_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_column.add_theme_constant_override("separation", 4)
	_root.add_child(_column)

	_title = UITitleText.new()
	_title.font_size = 92
	_title.tracking = 2
	_title.seed_value = 3.3
	_column.add_child(_title)

	_subtitle = _add_label(24, UIStyle.BONE, 3)
	_stats = _add_label(19, UIStyle.BONE_DIM, 2)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 34.0
	_column.add_child(spacer)

	_primary = _add_button(40)
	_primary.pressed.connect(_on_primary_pressed)
	_secondary = _add_button(32)
	_secondary.pressed.connect(_on_secondary_pressed)


func _add_label(font_size: int, color: Color, tracking: int) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(true), tracking))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	_column.add_child(label)
	return label


func _add_button(caption_size: int) -> UIMenuButton:
	var button := UIMenuButton.new()
	button.caption_size = caption_size
	button.custom_minimum_size.x = 340.0
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_column.add_child(button)
	return button


func _apply_safe_area() -> void:
	var left := LEFT_MARGIN + UIStyle.safe_insets(get_viewport()).position.x
	_column.offset_left = left
	_column.offset_right = left + 900.0


func _reveal(duration: float) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = true
	_root.modulate.a = 0.0
	_column.modulate.a = 0.0
	_primary.disabled = false
	_secondary.disabled = false
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 1.0, duration)
	tween.tween_property(_column, "modulate:a", 1.0, 0.9)
	if not Settings.use_touch_controls():
		tween.tween_callback(_primary.grab_focus)


func _gradient(colors: Array[Color]) -> GradientTexture2D:
	var gradient := Gradient.new()
	var offsets := PackedFloat32Array()
	for i in colors.size():
		offsets.append(float(i) / maxf(1.0, colors.size() - 1.0))
	gradient.offsets = offsets
	gradient.colors = PackedColorArray(colors)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	texture.width = 4
	texture.height = 256
	return texture


static func _format_time(seconds: float) -> String:
	var total := floori(seconds)
	return "%02d:%02d" % [floori(total / 60.0), total % 60]


func _on_primary_pressed() -> void:
	_primary.disabled = true
	_secondary.disabled = true
	Game.start_new_game(Game.state == Game.State.DEAD)


func _on_secondary_pressed() -> void:
	_primary.disabled = true
	_secondary.disabled = true
	Game.goto_main_menu()
