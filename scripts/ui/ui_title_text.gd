class_name UITitleText
extends Control
## Distressed horror title text.
##
## Draws `text` with the heavy display font (UIStyle.title_font()) in three
## passes — soft dark glow, dark outline, white fill — through
## shaders/ui/distressed_text.gdshader, which turns the fill into eroded,
## scratched, flickering rust. Fonts that resolve to a wide family are squeezed
## horizontally (UIStyle.title_squeeze()) so the title always reads tall and
## condensed on every platform. Reports the size of the text itself as its
## minimum size (the glow spills outside the rect), so it works in containers.

@export var text: String = "":
	set(value):
		text = value
		_refresh()
@export var font_size: int = 96:
	set(value):
		font_size = value
		_refresh()
## Extra pixels between glyphs (before the horizontal squeeze).
@export var tracking: int = 0:
	set(value):
		tracking = value
		_font = null
		_refresh()
## Thickness of the soft dark halo behind the letters.
@export var glow_size: int = 16
## Thickness of the dark outline.
@export var outline_size: int = 5
## 0 = clean, 1 = almost fully eaten away.
@export_range(0.0, 1.0) var erosion: float = 0.36:
	set(value):
		erosion = value
		if _material:
			_material.set_shader_parameter("erosion", value)
## Different seeds give different damage patterns to titles on one screen.
@export var seed_value: float = 0.0
@export var color_top: Color = Color(0.82, 0.19, 0.09):
	set(value):
		color_top = value
		if _material:
			_material.set_shader_parameter("color_top", value)
@export var color_bottom: Color = Color(0.42, 0.05, 0.03):
	set(value):
		color_bottom = value
		if _material:
			_material.set_shader_parameter("color_bottom", value)

var _font: Font
var _material: ShaderMaterial


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = UIStyle.make_distressed_material(_line_height(), seed_value)
	_material.set_shader_parameter("erosion", erosion)
	_material.set_shader_parameter("color_top", color_top)
	_material.set_shader_parameter("color_bottom", color_bottom)
	material = _material
	_refresh()


## Sets the flicker/jitter intensity of the shader (0 = steady).
func set_unrest(flicker: float, jitter_px: float) -> void:
	if _material:
		_material.set_shader_parameter("flicker", flicker)
		_material.set_shader_parameter("jitter", jitter_px)


func _get_minimum_size() -> Vector2:
	return Vector2(get_text_width(), _line_height())


## Width of the rendered text in local pixels (after the condensing squeeze).
func get_text_width() -> float:
	return _get_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * UIStyle.title_squeeze()


func _draw() -> void:
	if text.is_empty():
		return
	var font := _get_font()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(UIStyle.title_squeeze(), 1.0))
	var baseline := Vector2(0.0, font.get_ascent(font_size))
	draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, glow_size,
			Color(0.02, 0.0, 0.0, 0.16))
	draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, int(glow_size * 0.5),
			Color(0.03, 0.0, 0.0, 0.28))
	draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline_size,
			Color(0.05, 0.004, 0.0, 0.92))
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _get_font() -> Font:
	if _font == null:
		_font = UIStyle.title_font() if tracking == 0 else UIStyle.tracked(UIStyle.title_font(), tracking)
	return _font


func _line_height() -> float:
	return _get_font().get_height(font_size)


func _refresh() -> void:
	if _material:
		_material.set_shader_parameter("text_height", _line_height())
	update_minimum_size()
	queue_redraw()
