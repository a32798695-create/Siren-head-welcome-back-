class_name UIVitals
extends Control
## Top-left survival readout: hunger bar with an apple icon (turns red and
## pulses below 20), a thin stamina bar that only appears while stamina is
## below 100 (red while exhausted), and the four food inventory slots.

const BAR_WIDTH := 150.0
const SLOT_SIZE := 24.0
const HUNGER_COLOR := Color(0.92, 0.66, 0.3)
const HUNGER_LOW_COLOR := Color(0.95, 0.16, 0.1)
const STAMINA_COLOR := Color(0.82, 0.84, 0.8)

var _hunger: float = 50.0
var _hunger_shown: float = 50.0
var _stamina: float = 100.0
var _stamina_shown: float = 100.0
var _stamina_alpha: float = 0.0
var _exhausted: bool = false
var _inventory: Array[StringName] = []
var _time: float = 0.0
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(BAR_WIDTH + 64.0, 92.0)
	_font = UIStyle.ui_font(true)


func set_hunger(value: float) -> void:
	_hunger = value


func set_stamina(value: float) -> void:
	if value <= 0.0:
		_exhausted = true
	elif value >= 25.0:
		_exhausted = false
	_stamina = value


func set_inventory(food_ids: Array) -> void:
	_inventory.assign(food_ids)
	queue_redraw()


## Global position of the hunger bar's end (for "+25" pop-ups).
func get_hunger_anchor() -> Vector2:
	return global_position + Vector2(30.0 + BAR_WIDTH, 0.0)


func _process(delta: float) -> void:
	_time += delta
	_hunger_shown = lerpf(_hunger_shown, _hunger, 1.0 - exp(-6.0 * delta))
	_stamina_shown = lerpf(_stamina_shown, _stamina, 1.0 - exp(-12.0 * delta))
	var want := 1.0 if _stamina < 99.5 else 0.0
	_stamina_alpha = move_toward(_stamina_alpha, want, delta * (4.0 if want > 0.0 else 1.2))
	queue_redraw()


func _draw() -> void:
	var low := _hunger < 20.0
	var pulse := 0.5 + 0.5 * sin(_time * 6.5) if low else 1.0
	var hunger_color := HUNGER_LOW_COLOR.lerp(Color(0.6, 0.05, 0.03), 1.0 - pulse) if low else HUNGER_COLOR

	# Hunger: icon + bar + value.
	var icon_color := Color(hunger_color, 0.95)
	UIIcons.draw_apple(self, Vector2(11.0, 11.0), 22.0, icon_color, Color(icon_color.darkened(0.3), 0.9))
	_draw_bar(Vector2(30.0, 8.0), Vector2(BAR_WIDTH, 7.0), _hunger_shown / 100.0, hunger_color)
	draw_string(_font, Vector2(38.0 + BAR_WIDTH, 16.0), str(roundi(_hunger)), HORIZONTAL_ALIGNMENT_LEFT,
			-1, 15, Color(hunger_color, 0.85))

	# Stamina: only while recovering / sprinting.
	if _stamina_alpha > 0.01:
		var stamina_color := Color(0.9, 0.25, 0.15) if _exhausted else STAMINA_COLOR
		stamina_color.a = _stamina_alpha * 0.9
		UIIcons.draw_bolt(self, Vector2(11.0, 33.0), 16.0, stamina_color)
		_draw_bar(Vector2(30.0, 31.0), Vector2(BAR_WIDTH, 4.0), _stamina_shown / 100.0, stamina_color,
				_stamina_alpha)

	# Inventory slots.
	var y := 50.0
	for i in 4:
		var rect := Rect2(Vector2(30.0 + i * (SLOT_SIZE + 6.0), y), Vector2(SLOT_SIZE, SLOT_SIZE))
		draw_rect(rect, Color(0.0, 0.0, 0.0, 0.42))
		draw_rect(rect, Color(UIStyle.BONE, 0.14), false, 1.0)
		if i < _inventory.size():
			UIIcons.draw_food(self, _inventory[i], rect.get_center(), SLOT_SIZE * 0.95)
	draw_string(_font, Vector2(30.0 + 4.0 * (SLOT_SIZE + 6.0) + 2.0, y + 17.0), "FOOD",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(UIStyle.BONE_DIM, 0.6))


func _draw_bar(pos: Vector2, bar_size: Vector2, fraction: float, color: Color, alpha: float = 1.0) -> void:
	draw_rect(Rect2(pos - Vector2(1.0, 1.0), bar_size + Vector2(2.0, 2.0)), Color(0.0, 0.0, 0.0, 0.5 * alpha))
	draw_rect(Rect2(pos, bar_size), Color(UIStyle.BONE, 0.07 * alpha))
	var filled := Vector2(bar_size.x * clampf(fraction, 0.0, 1.0), bar_size.y)
	if filled.x > 0.5:
		draw_rect(Rect2(pos, filled), color)
		draw_rect(Rect2(pos, Vector2(filled.x, 1.0)), Color(1.0, 1.0, 1.0, 0.18 * alpha))
