class_name UIStyle
extends RefCounted
## Shared look of every Gameplay-module screen: palette, system fonts (no font
## files ship with the game), the procedural Theme and common materials.
## Everything is created lazily once and cached in static variables.

# --- Palette ------------------------------------------------------------------
const BONE := Color(0.87, 0.84, 0.77)
const BONE_DIM := Color(0.62, 0.6, 0.56)
const BONE_FAINT := Color(0.62, 0.6, 0.56, 0.42)
const RUST := Color(0.66, 0.12, 0.06)
const RUST_BRIGHT := Color(0.93, 0.27, 0.13)
const RUST_DARK := Color(0.22, 0.035, 0.02)
const INK := Color(0.012, 0.01, 0.01)
const PANEL := Color(0.028, 0.022, 0.022, 0.92)
const LCD := Color(0.6, 1.0, 0.84)
const WARM := Color(1.0, 0.62, 0.28)

# --- Fonts ----------------------------------------------------------------------
## Heavy condensed display faces first; Android resolves "sans-serif-condensed"
## (Roboto Condensed) and desktop Linux/Windows find Impact or a bold sans.
const TITLE_FONT_NAMES: PackedStringArray = [
	"Impact", "Anton", "Oswald", "Bebas Neue", "Roboto Condensed", "sans-serif-condensed",
	"Arial Narrow", "sans-serif-black", "sans-serif",
]
const UI_FONT_NAMES: PackedStringArray = [
	"Roboto Condensed", "Oswald", "Barlow Condensed", "sans-serif-condensed", "Arial Narrow",
	"Helvetica Neue", "sans-serif",
]
## Families that are heavy enough without synthetic emboldening.
const _HEAVY_FAMILIES: PackedStringArray = ["Impact", "Anton", "Bebas", "Black", "Heavy"]
## Width of "SIREN HEAD" per pixel of font size for a condensed display face.
## Wider fonts get squeezed horizontally by UITitleText to reach it.
const TITLE_WIDTH_RATIO := 4.7

const SHADER_DISTRESSED := "res://shaders/ui/distressed_text.gdshader"
const SHADER_SCREEN_FX := "res://shaders/ui/screen_fx.gdshader"

static var _title_font: Font
static var _title_squeeze: float = -1.0
static var _ui_font: Font
static var _ui_font_bold: Font
static var _theme: Theme
static var _grabber: Texture2D
static var _grabber_hot: Texture2D


## Heavy display font for titles (draw it through UITitleText).
static func title_font() -> Font:
	if _title_font == null:
		var sys := _system_font(TITLE_FONT_NAMES, 800)
		if _is_heavy(sys):
			_title_font = sys
		else:
			var v := FontVariation.new()
			v.base_font = sys
			v.variation_embolden = 0.55
			_title_font = v
	return _title_font


## Horizontal scale that turns the resolved title font into a condensed face.
static func title_squeeze() -> float:
	if _title_squeeze < 0.0:
		var width := title_font().get_string_size("SIREN HEAD", HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0
		_title_squeeze = clampf(TITLE_WIDTH_RATIO / maxf(width, 0.01), 0.62, 1.0)
	return _title_squeeze


## Condensed UI font (labels, buttons). bold = semi-bold/bold weight.
static func ui_font(bold: bool = false) -> Font:
	if bold:
		if _ui_font_bold == null:
			_ui_font_bold = _system_font(UI_FONT_NAMES, 700)
		return _ui_font_bold
	if _ui_font == null:
		_ui_font = _system_font(UI_FONT_NAMES, 500)
	return _ui_font


## A letter-spaced variant of a font (tracking in pixels per glyph).
static func tracked(font: Font, spacing: int) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = font
	v.spacing_glyph = spacing
	return v


## The distressed horror text material (rust tint, erosion, scratches,
## flicker). Every caller gets its own instance so uniforms can differ.
static func make_distressed_material(text_height: float, seed_value: float = 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_DISTRESSED) as Shader
	mat.set_shader_parameter("text_height", text_height)
	mat.set_shader_parameter("seed", seed_value)
	return mat


## Full-screen vignette/grain/static material (see shaders/ui/screen_fx.gdshader).
static func make_screen_fx_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_SCREEN_FX) as Shader
	return mat


## Safe-area insets (left, top, right, bottom) in canvas units of `viewport`.
## Only phones report cut-outs; on desktop the window is the safe area.
static func safe_insets(viewport: Viewport) -> Rect2:
	if not OS.has_feature("mobile"):
		return Rect2()
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var screen := Vector2(DisplayServer.screen_get_size())
	var window := Vector2(DisplayServer.window_get_size())
	if safe.size.x <= 0.0 or window.x <= 0.0 or screen.x <= 0.0:
		return Rect2()
	var scale := viewport.get_visible_rect().size.x / window.x
	return Rect2(
			safe.position.x * scale,
			safe.position.y * scale,
			maxf(0.0, screen.x - safe.end.x) * scale,
			maxf(0.0, screen.y - safe.end.y) * scale)


## The procedural Theme used by menus, the settings panel and end screens.
static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build_theme()
	return _theme


# --- Internals ----------------------------------------------------------------------

static func _system_font(names: PackedStringArray, weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = names
	f.font_weight = weight
	f.font_stretch = 75
	f.allow_system_fallback = true
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.hinting = TextServer.HINTING_LIGHT
	f.generate_mipmaps = true
	return f


static func _is_heavy(f: Font) -> bool:
	var family := f.get_font_name() + " " + f.get_font_style_name()
	for heavy in _HEAVY_FAMILIES:
		if family.containsn(heavy):
			return true
	return false


static func _flat(bg: Color, border: Color = Color.TRANSPARENT, border_width: int = 0,
		radius: int = 3, margin_h: float = 14.0, margin_v: float = 8.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin_h
	s.content_margin_right = margin_h
	s.content_margin_top = margin_v
	s.content_margin_bottom = margin_v
	s.anti_aliasing = radius > 0
	return s


static func _circle_texture(fill: Color, ring: Color, size: int) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.56, 0.64, 0.78, 0.86])
	g.colors = PackedColorArray([fill, fill, ring, ring, Color(ring, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = size
	t.height = size
	return t


static func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = ui_font()
	t.default_font_size = 20

	t.set_color("font_color", "Label", BONE_DIM)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("shadow_offset_y", "Label", 2)

	# Buttons: dark glassy slabs with a bone hairline; rust when pressed/toggled.
	t.set_stylebox("normal", "Button", _flat(Color(0.06, 0.05, 0.05, 0.72), Color(BONE, 0.14), 1))
	t.set_stylebox("hover", "Button", _flat(Color(0.1, 0.07, 0.065, 0.85), Color(BONE, 0.38), 1))
	t.set_stylebox("pressed", "Button", _flat(Color(RUST, 0.92), RUST_BRIGHT, 1))
	t.set_stylebox("hover_pressed", "Button", _flat(Color(RUST.lightened(0.08), 0.95), RUST_BRIGHT, 1))
	t.set_stylebox("disabled", "Button", _flat(Color(0.04, 0.035, 0.035, 0.5), Color(BONE, 0.06), 1))
	var focus := _flat(Color.TRANSPARENT, RUST_BRIGHT, 2)
	focus.draw_center = false
	t.set_stylebox("focus", "Button", focus)
	t.set_font("font", "Button", ui_font(true))
	t.set_font_size("font_size", "Button", 20)
	t.set_color("font_color", "Button", BONE_DIM)
	t.set_color("font_hover_color", "Button", BONE)
	t.set_color("font_focus_color", "Button", BONE)
	t.set_color("font_pressed_color", "Button", Color(1.0, 0.95, 0.9))
	t.set_color("font_hover_pressed_color", "Button", Color(1.0, 0.95, 0.9))
	t.set_color("font_disabled_color", "Button", Color(BONE_DIM, 0.35))

	# Sliders: thin dark track, rust fill, bone grabber; tall hit area for thumbs.
	var track := _flat(Color(0.0, 0.0, 0.0, 0.55), Color(BONE, 0.1), 1, 3, 0.0, 3.0)
	var fill := _flat(Color(RUST, 0.95), Color.TRANSPARENT, 0, 3, 0.0, 3.0)
	var fill_hot := _flat(RUST_BRIGHT, Color.TRANSPARENT, 0, 3, 0.0, 3.0)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hot)
	_grabber = _circle_texture(BONE, Color(0.05, 0.03, 0.03), 30)
	_grabber_hot = _circle_texture(Color(1.0, 0.97, 0.92), RUST_BRIGHT, 30)
	t.set_icon("grabber", "HSlider", _grabber)
	t.set_icon("grabber_highlight", "HSlider", _grabber_hot)
	t.set_icon("grabber_disabled", "HSlider", _grabber)
	var slider_focus := StyleBoxEmpty.new()
	t.set_stylebox("focus", "HSlider", slider_focus)
	t.set_constant("center_grabber", "HSlider", 0)

	# Scrollbars: a slim bone thumb that stays out of the way.
	var scroll_bg := _flat(Color(0, 0, 0, 0.25), Color.TRANSPARENT, 0, 3, 3.0, 3.0)
	var scroll_thumb := _flat(Color(BONE, 0.22), Color.TRANSPARENT, 0, 3, 3.0, 3.0)
	t.set_stylebox("scroll", "VScrollBar", scroll_bg)
	t.set_stylebox("grabber", "VScrollBar", scroll_thumb)
	t.set_stylebox("grabber_highlight", "VScrollBar", _flat(Color(BONE, 0.4), Color.TRANSPARENT, 0, 3, 3.0, 3.0))
	t.set_stylebox("grabber_pressed", "VScrollBar", _flat(Color(RUST_BRIGHT, 0.7), Color.TRANSPARENT, 0, 3, 3.0, 3.0))

	t.set_stylebox("panel", "PanelContainer", _flat(PANEL, Color(BONE, 0.07), 1, 0, 0.0, 0.0))
	return t
