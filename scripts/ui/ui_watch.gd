class_name UIWatch
extends Control
## Wristwatch-style LCD countdown: "RESCUE IN" over slanted seven-segment
## digits (MM:SS) with faintly visible unlit segments, a blinking colon and a
## soft backlight glow. Turns amber during the last minute.

const WATCH_SIZE := Vector2(176.0, 64.0)
const DIGIT_SIZE := Vector2(16.0, 27.0)
const SEGMENT_WIDTH := 3.6
const DIGIT_GAP := 6.0
const SLANT := 0.1
## Segments a..g lit for 0..9 (bit 0 = a ... bit 6 = g).
const DIGIT_SEGMENTS: PackedInt32Array = [0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F]
const LAST_MINUTE_COLOR := Color(1.0, 0.72, 0.4)

## Seconds left; the HUD sets it every frame.
var remaining: float = 480.0:
	set(value):
		remaining = maxf(0.0, value)
		queue_redraw()

var _case_style: StyleBoxFlat
var _lcd_style: StyleBoxFlat
var _caption_font: Font
var _backlight: GradientTexture2D


func _ready() -> void:
	custom_minimum_size = WATCH_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_case_style = StyleBoxFlat.new()
	_case_style.bg_color = Color(0.05, 0.05, 0.055, 0.82)
	_case_style.border_color = Color(0.32, 0.31, 0.3, 0.55)
	_case_style.set_border_width_all(2)
	_case_style.set_corner_radius_all(12)
	_case_style.shadow_color = Color(0, 0, 0, 0.45)
	_case_style.shadow_size = 6
	_lcd_style = StyleBoxFlat.new()
	_lcd_style.bg_color = Color(0.02, 0.06, 0.055, 0.95)
	_lcd_style.border_color = Color(UIStyle.LCD, 0.12)
	_lcd_style.set_border_width_all(1)
	_lcd_style.set_corner_radius_all(5)
	_caption_font = UIStyle.tracked(UIStyle.ui_font(true), 2)
	var glow := Gradient.new()
	glow.colors = PackedColorArray([Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.0)])
	_backlight = GradientTexture2D.new()
	_backlight.gradient = glow
	_backlight.fill = GradientTexture2D.FILL_RADIAL
	_backlight.fill_from = Vector2(0.5, 0.5)
	_backlight.fill_to = Vector2(1.0, 0.5)
	_backlight.width = 64
	_backlight.height = 32


func _process(_delta: float) -> void:
	# The colon blinks with the real seconds, so keep redrawing.
	queue_redraw()


func _draw() -> void:
	var color := UIStyle.LCD if remaining > 60.0 else LAST_MINUTE_COLOR
	draw_style_box(_case_style, Rect2(Vector2.ZERO, WATCH_SIZE))
	var lcd := Rect2(Vector2(7.0, 7.0), WATCH_SIZE - Vector2(14.0, 14.0))
	draw_style_box(_lcd_style, lcd)
	# Backlight bloom in the middle of the LCD.
	draw_texture_rect(_backlight, lcd, false, color)

	draw_string(_caption_font, lcd.position + Vector2(8.0, 13.0), "RESCUE IN", HORIZONTAL_ALIGNMENT_LEFT,
			-1, 10, Color(color, 0.6))

	var total := ceili(remaining)
	var minutes := mini(floori(total / 60.0), 99)
	var seconds := total % 60
	var digits: PackedInt32Array = [floori(minutes / 10.0), minutes % 10, floori(seconds / 10.0), seconds % 10]
	var origin := Vector2(lcd.end.x - 8.0 - _digits_width(), lcd.position.y + 17.0)
	var x := origin.x
	for i in digits.size():
		_draw_digit(Vector2(x, origin.y), digits[i], color)
		x += DIGIT_SIZE.x + DIGIT_GAP
		if i == 1:
			_draw_colon(Vector2(x + 4.0 - DIGIT_GAP * 0.5, origin.y), color)
			x += 8.0


func _digits_width() -> float:
	return DIGIT_SIZE.x * 4.0 + DIGIT_GAP * 3.0 + 8.0


func _draw_colon(top_left: Vector2, color: Color) -> void:
	var blink := fmod(remaining, 1.0) > 0.5 or remaining <= 0.0
	var dot_color := Color(color, 0.95) if blink else Color(color, 0.08)
	for y: float in [DIGIT_SIZE.y * 0.3, DIGIT_SIZE.y * 0.72]:
		var p := top_left + Vector2((DIGIT_SIZE.y - y) * SLANT, y)
		draw_rect(Rect2(p - Vector2(1.6, 1.6), Vector2(3.2, 3.2)), dot_color)


func _draw_digit(top_left: Vector2, value: int, color: Color) -> void:
	var mask := DIGIT_SEGMENTS[clampi(value, 0, 9)]
	var t := SEGMENT_WIDTH
	var gap := 1.1
	var x0 := t * 0.5
	var x1 := DIGIT_SIZE.x - t * 0.5
	var y0 := t * 0.5
	var ym := DIGIT_SIZE.y * 0.5
	var y1 := DIGIT_SIZE.y - t * 0.5
	var segments: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(x0 + gap, y0), Vector2(x1 - gap, y0)]),
		PackedVector2Array([Vector2(x1, y0 + gap), Vector2(x1, ym - gap)]),
		PackedVector2Array([Vector2(x1, ym + gap), Vector2(x1, y1 - gap)]),
		PackedVector2Array([Vector2(x0 + gap, y1), Vector2(x1 - gap, y1)]),
		PackedVector2Array([Vector2(x0, ym + gap), Vector2(x0, y1 - gap)]),
		PackedVector2Array([Vector2(x0, y0 + gap), Vector2(x0, ym - gap)]),
		PackedVector2Array([Vector2(x0 + gap, ym), Vector2(x1 - gap, ym)]),
	]
	for i in segments.size():
		var lit := (mask >> i) & 1 == 1
		var a := _slanted(top_left, segments[i][0])
		var b := _slanted(top_left, segments[i][1])
		if lit:
			draw_colored_polygon(_segment(a, b, t + 3.0), Color(color, 0.12))
			draw_colored_polygon(_segment(a, b, t), color)
		else:
			draw_colored_polygon(_segment(a, b, t), Color(color, 0.06))


func _slanted(top_left: Vector2, p: Vector2) -> Vector2:
	return top_left + Vector2(p.x + (DIGIT_SIZE.y - p.y) * SLANT, p.y)


## Hexagonal LCD segment along a→b with pointed ends.
func _segment(a: Vector2, b: Vector2, thickness: float) -> PackedVector2Array:
	var dir := (b - a).normalized()
	var n := Vector2(-dir.y, dir.x) * thickness * 0.5
	var tip := dir * thickness * 0.5
	return PackedVector2Array([a, a + tip + n, b - tip + n, b, b - tip - n, a + tip - n])
