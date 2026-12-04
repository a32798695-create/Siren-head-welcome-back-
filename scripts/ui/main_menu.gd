extends Node3D
## Main menu (scenes/main_menu.tscn).
##
## A live 3D backdrop (M2 MenuBackdrop) with Siren Head (M1 SirenHeadModel)
## standing ~15 m away in the fog, swaying and staring at a slowly drifting
## handheld camera that frames it on the right third of the screen. On the left:
## the distressed "SIREN HEAD: WELCOME BACK" title and the PLAY / SETTINGS
## (/ QUIT on desktop) buttons. Audio: menu drone, wind, faint siren static from
## the creature and an occasional very quiet distant siren wail.

const SETTINGS_PANEL_SCENE := preload("res://scenes/ui/settings_panel.tscn")

## SirenHeadModel.Mode.IDLE (docs/ARCHITECTURE.md §7.1).
const SIREN_MODE_IDLE := 0
## SirenHeadModel.HEIGHT (docs/ARCHITECTURE.md §7.1).
const CREATURE_HEIGHT := 12.0
## Horizontal screen position of the creature (0 = left edge, 1 = right edge).
const CREATURE_SCREEN_X := 0.7
## Fraction of the creature's height the camera centres on.
const CREATURE_AIM_HEIGHT := 0.47
## Handheld drift amplitude (degrees) and position sway (metres).
const DRIFT_DEGREES := Vector3(0.45, 0.7, 0.35)
const DRIFT_SWAY := 0.03
## Seconds between distant siren wails.
const WAIL_INTERVAL := Vector2(26.0, 52.0)
const LEFT_MARGIN := 76.0

@onready var _backdrop = $Backdrop
@onready var _siren = $SirenHead
@onready var _camera: Camera3D = $Camera3D
@onready var _ui: CanvasLayer = $UI

var _base_camera: Transform3D = Transform3D.IDENTITY
var _time: float = 0.0
var _wail_timer: float = 0.0
var _root: Control
var _layout: MarginContainer
var _menu: VBoxContainer
var _title_lines: Array[UITitleText] = []
var _buttons: Array[UIMenuButton] = []
var _settings_button: UIMenuButton
var _settings: UISettingsPanel
var _leaving: bool = false


func _ready() -> void:
	_setup_scene()
	_build_ui()
	_start_audio()
	Events.graphics_settings_changed.connect(_apply_graphics)
	_apply_graphics(Settings.get_graphics_config())
	get_viewport().size_changed.connect(_on_viewport_resized)
	_wail_timer = randf_range(WAIL_INTERVAL.x * 0.4, WAIL_INTERVAL.y * 0.5)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Render a few frames behind the transition curtain so the backdrop's
	# shaders are compiled before the player sees anything.
	for i in 3:
		await get_tree().process_frame
	Game.reveal_scene(1.2)
	_animate_in()


func _process(delta: float) -> void:
	_time += delta
	_update_camera_drift()
	_wail_timer -= delta
	if _wail_timer <= 0.0:
		_wail_timer = randf_range(WAIL_INTERVAL.x, WAIL_INTERVAL.y)
		Audio.play_2d(&"siren_wail", -22.0, randf_range(0.86, 0.95))


# --- 3D scene -----------------------------------------------------------------------

func _setup_scene() -> void:
	_siren.global_transform = _backdrop.get_siren_head_transform()
	_siren.set_mode(SIREN_MODE_IDLE)
	_siren.set_move_speed(0.0)
	_siren.set_idle_sway(1.0)
	_camera.make_current()
	_frame_camera()


## Keeps the backdrop's camera position and aims it so the creature stands on
## the right third of the screen at any aspect ratio (16:9 .. 21:9).
func _frame_camera() -> void:
	var cam_t: Transform3D = _backdrop.get_camera_transform()
	var creature: Transform3D = _backdrop.get_siren_head_transform()
	var eye := cam_t.origin
	var to := creature.origin + Vector3.UP * (CREATURE_HEIGHT * CREATURE_AIM_HEIGHT) - eye
	var yaw := atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	var view := get_viewport().get_visible_rect().size
	var tan_half_w := tan(deg_to_rad(_camera.fov) * 0.5) * view.x / maxf(view.y, 1.0)
	yaw += atan((CREATURE_SCREEN_X - 0.5) * 2.0 * tan_half_w)
	_base_camera = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0.0)), eye)
	_update_camera_drift()
	_siren.set_look_target(eye, 1.0)


func _update_camera_drift() -> void:
	var t := _time
	var rot := Vector3(
			sin(t * 0.23 + 0.4) * 0.7 + sin(t * 0.61 + 2.1) * 0.3,
			sin(t * 0.17) * 0.65 + sin(t * 0.47 + 1.3) * 0.35,
			sin(t * 0.29 + 0.9) * 0.6 + sin(t * 0.71) * 0.4)
	rot = Vector3(deg_to_rad(rot.x * DRIFT_DEGREES.x), deg_to_rad(rot.y * DRIFT_DEGREES.y),
			deg_to_rad(rot.z * DRIFT_DEGREES.z))
	var sway := Vector3(sin(t * 0.37 + 0.2), sin(t * 0.53 + 1.7) * 0.6, 0.0) * DRIFT_SWAY
	_camera.global_transform = _base_camera * Transform3D(Basis.from_euler(rot), sway)


func _apply_graphics(config: Dictionary) -> void:
	_camera.far = float(config.get("camera_far", 180.0))


func _start_audio() -> void:
	Audio.play_music(&"music_menu", 2.5)
	Audio.play_ambience(&"wind_loop", 2.5)
	var anchor := Node3D.new()
	anchor.name = "SirenStatic"
	add_child(anchor)
	anchor.global_position = _siren.get_head_position()
	Audio.create_3d_emitter(&"siren_static_loop", anchor, true, -12.0, 40.0)


# --- UI ---------------------------------------------------------------------------------

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.theme = UIStyle.get_theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_root)

	_root.add_child(_make_left_shade())
	var fx := ColorRect.new()
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fx_mat := UIStyle.make_screen_fx_material()
	fx_mat.set_shader_parameter("vignette", 0.62)
	fx_mat.set_shader_parameter("grain", 0.08)
	fx.material = fx_mat
	_root.add_child(fx)

	_layout = MarginContainer.new()
	_layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_layout)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	_layout.add_child(column)

	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 0)
	_menu.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_menu)

	var line1 := _add_title("SIREN HEAD:", 116, 0, 16, 0.0)
	var line2 := _add_title("WELCOME BACK", 56, 0, 12, 2.6)
	line2.color_top = Color(0.62, 0.11, 0.06)
	line2.color_bottom = Color(0.3, 0.035, 0.02)
	# Track the second line out so both lines end at the same edge.
	var chars := maxi(line2.text.length() - 1, 1)
	var squeeze := UIStyle.title_squeeze()
	line2.tracking = clampi(roundi((line1.get_text_width() - line2.get_text_width()) / (chars * squeeze)), 0, 40)

	var tagline := Label.new()
	tagline.text = "SURVIVE EIGHT MINUTES.  DON'T LET IT HEAR YOU."
	tagline.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(), 3))
	tagline.add_theme_font_size_override("font_size", 16)
	tagline.add_theme_color_override("font_color", UIStyle.BONE_FAINT)
	_menu.add_child(_spacer(14.0))
	_menu.add_child(tagline)
	_menu.add_child(_spacer(46.0))

	var play := _add_button("PLAY", 44)
	play.pressed.connect(_on_play_pressed)
	_settings_button = _add_button("SETTINGS", 34)
	_settings_button.pressed.connect(_on_settings_pressed)
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		var quit := _add_button("QUIT", 34)
		quit.pressed.connect(_on_quit_pressed)

	var footer := Label.new()
	footer.text = "v%s   ·   HEADPHONES RECOMMENDED" % str(ProjectSettings.get_setting("application/config/version", "1.0"))
	footer.add_theme_font_override("font", UIStyle.tracked(UIStyle.ui_font(), 3))
	footer.add_theme_font_size_override("font_size", 13)
	footer.add_theme_color_override("font_color", Color(UIStyle.BONE_DIM, 0.35))
	column.add_child(footer)

	_settings = SETTINGS_PANEL_SCENE.instantiate()
	_root.add_child(_settings)
	_settings.closed.connect(_on_settings_closed)
	_apply_safe_area()
	_menu.modulate.a = 0.0


func _add_title(text: String, size: int, tracking: int, glow: int, seed_value: float) -> UITitleText:
	var title := UITitleText.new()
	title.text = text
	title.font_size = size
	title.tracking = tracking
	title.glow_size = glow
	title.seed_value = seed_value
	_menu.add_child(title)
	_title_lines.append(title)
	return title


func _add_button(caption: String, caption_size: int) -> UIMenuButton:
	var button := UIMenuButton.new()
	button.caption = caption
	button.caption_size = caption_size
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.custom_minimum_size.x = 340.0
	_menu.add_child(button)
	_buttons.append(button)
	return button


func _spacer(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = height
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Darkens the left part of the screen so the title and buttons stay legible
## over any backdrop.
func _make_left_shade() -> TextureRect:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	gradient.colors = PackedColorArray([Color(0, 0, 0, 0.78), Color(0, 0, 0, 0.42), Color(0, 0, 0, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(1.0, 0.0)
	texture.width = 256
	texture.height = 4
	var shade := TextureRect.new()
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.anchor_bottom = 1.0
	shade.anchor_right = 0.66
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return shade


func _apply_safe_area() -> void:
	var insets := UIStyle.safe_insets(get_viewport())
	_layout.add_theme_constant_override("margin_left", int(LEFT_MARGIN + insets.position.x))
	_layout.add_theme_constant_override("margin_top", int(40.0 + insets.position.y))
	_layout.add_theme_constant_override("margin_bottom", int(26.0 + insets.size.y))
	_layout.add_theme_constant_override("margin_right", int(40.0 + insets.size.x))


func _animate_in() -> void:
	var tween := create_tween()
	tween.tween_property(_menu, "modulate:a", 1.0, 0.9).set_delay(0.35)
	for i in _buttons.size():
		var button := _buttons[i]
		button.modulate.a = 0.0
		var t := create_tween()
		t.tween_property(button, "modulate:a", 1.0, 0.5).set_delay(0.9 + 0.12 * i)
	if not Settings.use_touch_controls():
		_buttons[0].grab_focus()


func _set_menu_visible(menu_visible: bool) -> void:
	_menu.mouse_filter = Control.MOUSE_FILTER_PASS if menu_visible else Control.MOUSE_FILTER_IGNORE
	for button in _buttons:
		button.disabled = not menu_visible
	var tween := create_tween()
	tween.tween_property(_menu, "modulate:a", 1.0 if menu_visible else 0.0, 0.22)


# --- Callbacks -----------------------------------------------------------------------------

func _on_play_pressed() -> void:
	if _leaving or Game.is_transitioning():
		return
	_leaving = true
	for button in _buttons:
		button.disabled = true
	Game.start_new_game()


func _on_settings_pressed() -> void:
	if _leaving:
		return
	_set_menu_visible(false)
	_settings.open()


func _on_settings_closed() -> void:
	_set_menu_visible(true)
	if not Settings.use_touch_controls():
		_settings_button.grab_focus()


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_viewport_resized() -> void:
	_frame_camera()
	_apply_safe_area()
