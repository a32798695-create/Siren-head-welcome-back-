class_name UIIcons
extends RefCounted
## Small vector icons drawn with CanvasItem primitives (no image assets):
## food items for the HUD inventory and the touch buttons' pictograms.
## Every function draws centred on `c` inside a box of roughly `s` pixels.

const APPLE_RED := Color(0.72, 0.12, 0.08)
const LEAF_GREEN := Color(0.36, 0.52, 0.22)
const TIN := Color(0.62, 0.63, 0.66)
const OLIVE := Color(0.42, 0.45, 0.28)


static func draw_food(ci: CanvasItem, food_id: StringName, c: Vector2, s: float, alpha: float = 1.0) -> void:
	match food_id:
		FoodData.APPLE:
			draw_apple(ci, c, s, Color(APPLE_RED, alpha), Color(LEAF_GREEN, alpha))
		FoodData.CANNED_BEANS:
			draw_can(ci, c, s, alpha)
		FoodData.RATION:
			draw_ration(ci, c, s, alpha)


static func draw_apple(ci: CanvasItem, c: Vector2, s: float, body: Color, leaf: Color) -> void:
	var r := s * 0.34
	ci.draw_circle(c + Vector2(-r * 0.42, r * 0.12), r * 0.78, body)
	ci.draw_circle(c + Vector2(r * 0.42, r * 0.12), r * 0.78, body)
	ci.draw_circle(c + Vector2(0.0, r * 0.38), r * 0.72, body)
	ci.draw_line(c + Vector2(0.0, -r * 0.5), c + Vector2(r * 0.12, -r * 1.12), Color(0.3, 0.2, 0.1, body.a), maxf(1.0, s * 0.07))
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(r * 0.12, -r * 0.95), c + Vector2(r * 0.7, -r * 1.3),
		c + Vector2(r * 0.95, -r * 0.95), c + Vector2(r * 0.45, -r * 0.82)]), leaf)
	ci.draw_circle(c + Vector2(-r * 0.45, -r * 0.1), r * 0.16, Color(1, 1, 1, 0.25 * body.a))


static func draw_can(ci: CanvasItem, c: Vector2, s: float, alpha: float) -> void:
	var w := s * 0.52
	var h := s * 0.7
	var rect := Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h))
	ci.draw_rect(rect, Color(TIN, alpha))
	ci.draw_rect(Rect2(rect.position + Vector2(0.0, h * 0.28), Vector2(w, h * 0.44)), Color(0.62, 0.2, 0.1, alpha))
	ci.draw_rect(Rect2(rect.position + Vector2(w * 0.18, h * 0.4), Vector2(w * 0.64, h * 0.2)), Color(0.9, 0.82, 0.6, alpha))
	var rim := Color(0.85, 0.86, 0.88, alpha)
	ci.draw_line(rect.position, rect.position + Vector2(w, 0.0), rim, 1.5)
	ci.draw_line(rect.position + Vector2(0.0, h), rect.end, rim, 1.5)


static func draw_ration(ci: CanvasItem, c: Vector2, s: float, alpha: float) -> void:
	var w := s * 0.8
	var h := s * 0.5
	var p := c - Vector2(w, h) * 0.5
	var body := PackedVector2Array([
		p, p + Vector2(w * 0.78, 0.0), p + Vector2(w * 0.85, h * 0.12), p + Vector2(w, h * 0.06),
		p + Vector2(w, h), p + Vector2(0.0, h)])
	ci.draw_colored_polygon(body, Color(OLIVE, alpha))
	ci.draw_rect(Rect2(p + Vector2(w * 0.12, h * 0.32), Vector2(w * 0.55, h * 0.36)), Color(0.12, 0.13, 0.08, alpha * 0.8))
	ci.draw_line(p + Vector2(0.0, h * 0.14), p + Vector2(w * 0.7, h * 0.14), Color(0.6, 0.62, 0.45, alpha * 0.7), 1.0)


static func draw_bolt(ci: CanvasItem, c: Vector2, s: float, color: Color) -> void:
	var k := s * 0.5
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(0.15, -1.0) * k, c + Vector2(-0.55, 0.12) * k, c + Vector2(-0.05, 0.12) * k,
		c + Vector2(-0.2, 1.0) * k, c + Vector2(0.55, -0.18) * k, c + Vector2(0.05, -0.18) * k]), color)


## Two chevrons: "run".
static func draw_run(ci: CanvasItem, c: Vector2, s: float, color: Color) -> void:
	var k := s * 0.5
	var w := maxf(2.0, s * 0.11)
	for dx: float in [-0.32, 0.18]:
		ci.draw_polyline(PackedVector2Array([
			c + Vector2(dx - 0.22, -0.5) * k, c + Vector2(dx + 0.22, 0.0) * k, c + Vector2(dx - 0.22, 0.5) * k]),
			color, w, true)


## Open hand: "use".
static func draw_hand(ci: CanvasItem, c: Vector2, s: float, color: Color) -> void:
	var k := s * 0.5
	var w := maxf(2.0, s * 0.1)
	ci.draw_rect(Rect2(c + Vector2(-0.42, -0.05) * k, Vector2(0.84, 0.62) * k), color)
	ci.draw_circle(c + Vector2(0.0, 0.57) * k, 0.42 * k, color)
	for i in 4:
		var x := (-0.33 + 0.22 * i) * k
		var top := (-0.62 if i == 1 or i == 2 else -0.5) * k
		ci.draw_line(c + Vector2(x, 0.0), c + Vector2(x, top), color, w, true)
	ci.draw_line(c + Vector2(-0.4, 0.2) * k, c + Vector2(-0.72, -0.12) * k, color, w, true)


## Torch with a beam: "light".
static func draw_flashlight(ci: CanvasItem, c: Vector2, s: float, color: Color, beam: bool) -> void:
	var k := s * 0.5
	ci.draw_rect(Rect2(c + Vector2(-0.75, -0.14) * k, Vector2(0.6, 0.28) * k), color)
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(-0.15, -0.14) * k, c + Vector2(0.12, -0.3) * k,
		c + Vector2(0.12, 0.3) * k, c + Vector2(-0.15, 0.14) * k]), color)
	if beam:
		ci.draw_colored_polygon(PackedVector2Array([
			c + Vector2(0.14, -0.26) * k, c + Vector2(0.85, -0.62) * k,
			c + Vector2(0.85, 0.62) * k, c + Vector2(0.14, 0.26) * k]), Color(color, color.a * 0.35))


static func draw_pause(ci: CanvasItem, c: Vector2, s: float, color: Color) -> void:
	var k := s * 0.5
	ci.draw_rect(Rect2(c + Vector2(-0.38, -0.45) * k, Vector2(0.24, 0.9) * k), color)
	ci.draw_rect(Rect2(c + Vector2(0.14, -0.45) * k, Vector2(0.24, 0.9) * k), color)
