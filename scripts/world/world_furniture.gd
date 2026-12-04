class_name WorldFurniture
extends RefCounted
## Abandoned-house furniture and yard clutter, appended to a house's
## WorldMeshBuilder (structure.gdshader material ids). Every function takes a
## local transform whose origin is on the floor at the item's centre and whose
## -Z faces the room; it returns a Dictionary with optional "loot"
## (Array[Transform3D] of surfaces to put food on) and "colliders"
## (Array of [Transform3D, Vector3 size] boxes).

const MAT_WOOD := 0.05
const MAT_PAINT := 0.2
const MAT_METAL := 0.35
const MAT_FABRIC := 0.65
const MAT_BRICK := 0.8
const MAT_GLOSSY := 0.95


static func table(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float) -> Dictionary:
	var size := Vector2(rng.randf_range(1.1, 1.5), rng.randf_range(0.7, 0.9))
	var h := 0.76
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, h - 0.02, 0)), Vector3(size.x, 0.04, size.y))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, h - 0.09, size.y * 0.5 - 0.06)), Vector3(size.x - 0.1, 0.1, 0.025))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, h - 0.09, -size.y * 0.5 + 0.06)), Vector3(size.x - 0.1, 0.1, 0.025))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
			mb.add_box(xf * Transform3D(Basis(), Vector3(sx * (size.x * 0.5 - 0.07), (h - 0.04) * 0.5, sz * (size.y * 0.5 - 0.07))), Vector3(0.05, h - 0.04, 0.05))
	var loot: Array[Transform3D] = [xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-0.3, 0.3), h, rng.randf_range(-0.15, 0.15)))]
	return {"loot": loot, "colliders": [[xf * Transform3D(Basis(), Vector3(0, h * 0.5, 0)), Vector3(size.x, h, size.y)]]}


static func chair(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float, toppled: bool) -> Dictionary:
	var local := Transform3D.IDENTITY
	if toppled:
		local = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.22, 0.45))
	var c := xf * local
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	mb.add_box(c * Transform3D(Basis(), Vector3(0, 0.45, 0)), Vector3(0.42, 0.035, 0.42))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg_h := 0.45 if sz < 0.0 else 0.95
			mb.add_box(c * Transform3D(Basis(), Vector3(sx * 0.18, leg_h * 0.5, sz * 0.18)), Vector3(0.035, leg_h, 0.035))
	for i in 3:
		mb.add_box(c * Transform3D(Basis(), Vector3(0, 0.62 + float(i) * 0.12, 0.18)), Vector3(0.38, 0.05, 0.02))
	return {}


static func bed(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float) -> Dictionary:
	var length := 2.0
	var width := 1.0
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.55, length * 0.5)), Vector3(width + 0.08, 1.1, 0.06))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.35, -length * 0.5)), Vector3(width + 0.08, 0.7, 0.06))
	for sx in [-1.0, 1.0]:
		mb.add_box(xf * Transform3D(Basis(), Vector3(sx * width * 0.5, 0.3, 0)), Vector3(0.05, 0.16, length))
	var sag := rng.randf_range(0.0, 0.08)
	_part(mb, rng, MAT_FABRIC, Color(0.5, 0.46, 0.38), exposure)
	mb.add_box(xf * Transform3D(Basis(Vector3.RIGHT, sag), Vector3(0, 0.46, 0)), Vector3(width - 0.04, 0.18, length - 0.12))
	_part(mb, rng, MAT_FABRIC, Color(0.45, 0.43, 0.4), exposure)
	mb.add_box(xf * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(0, 0.6, length * 0.5 - 0.3)), Vector3(0.6, 0.1, 0.35))
	var loot: Array[Transform3D] = [xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-0.25, 0.25), 0.56, -0.2))]
	return {"loot": loot, "colliders": [[xf * Transform3D(Basis(), Vector3(0, 0.3, 0)), Vector3(width, 0.6, length)]]}


static func shelf(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float) -> Dictionary:
	var w := rng.randf_range(0.9, 1.3)
	var h := 1.8
	var dp := 0.35
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	for sx in [-1.0, 1.0]:
		mb.add_box(xf * Transform3D(Basis(), Vector3(sx * w * 0.5, h * 0.5, 0)), Vector3(0.03, h, dp))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, h * 0.5, dp * 0.5 - 0.01)), Vector3(w, h, 0.015))
	var loot: Array[Transform3D] = []
	for i in 4:
		var y := 0.1 + float(i) * 0.52
		_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
		var tilt := rng.randf_range(-0.12, 0.0) if rng.randf() < 0.2 else 0.0
		mb.add_box(xf * Transform3D(Basis(Vector3.FORWARD, tilt), Vector3(0, y, 0)), Vector3(w - 0.03, 0.025, dp - 0.02))
		_clutter(mb, rng, xf * Transform3D(Basis(), Vector3(0, y + 0.0125, 0)), w - 0.15, exposure)
		if i == 1 or i == 2:
			loot.append(xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-0.2, 0.2), y + 0.0125, -0.03)))
	return {"loot": loot, "colliders": [[xf * Transform3D(Basis(), Vector3(0, h * 0.5, 0)), Vector3(w, h, dp)]]}


static func counter(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, length: float, exposure: float) -> Dictionary:
	var h := 0.9
	var dp := 0.6
	var paint := Color(0.42, 0.46, 0.4) if rng.randf() < 0.5 else Color(0.5, 0.47, 0.38)
	_part(mb, rng, MAT_PAINT, paint, exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, h * 0.5 - 0.02, 0.02)), Vector3(length, h - 0.04, dp - 0.04))
	var doors := maxi(1, int(length / 0.55))
	for i in doors:
		var x := (float(i) + 0.5) / float(doors) * length - length * 0.5
		_part(mb, rng, MAT_PAINT, paint * 1.1, exposure)
		var open := rng.randf() < 0.25
		var door_xf := Transform3D(Basis(Vector3.UP, 0.9 if open else 0.0), Vector3(x, 0.45, -dp * 0.5 + 0.01))
		mb.add_box(xf * door_xf, Vector3(length / float(doors) - 0.05, 0.72, 0.02))
		_part(mb, rng, MAT_METAL, Color(0.3, 0.3, 0.28), exposure)
		mb.add_box(xf * door_xf * Transform3D(Basis(), Vector3(0.15, 0.25, -0.02)), Vector3(0.02, 0.08, 0.02))
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, h - 0.02, 0)), Vector3(length + 0.04, 0.04, dp + 0.03))
	var loot: Array[Transform3D] = [xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-length * 0.35, length * 0.35), h, 0.0))]
	_clutter(mb, rng, xf * Transform3D(Basis(), Vector3(0, h, 0.12)), length * 0.8, exposure)
	return {"loot": loot, "colliders": [[xf * Transform3D(Basis(), Vector3(0, h * 0.5, 0)), Vector3(length, h, dp)]]}


## Old cast-iron wood stove with a pipe rising to `pipe_top` (local height).
static func stove(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, pipe_top: float, exposure: float) -> Dictionary:
	_part(mb, rng, MAT_METAL, Color(0.08, 0.08, 0.08), exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.55, 0)), Vector3(0.75, 0.55, 0.55))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.84, 0)), Vector3(0.8, 0.04, 0.6))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			mb.add_box(xf * Transform3D(Basis(), Vector3(sx * 0.3, 0.14, sz * 0.2)), Vector3(0.05, 0.28, 0.05))
	mb.add_box(xf * Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(0, 0.55, -0.3)), Vector3(0.35, 0.3, 0.02))
	mb.add_cylinder(xf * Transform3D(Basis(), Vector3(0.15, 0.86, 0.12)), 0.075, 0.075, pipe_top - 0.86, 8, true)
	return {"colliders": [[xf * Transform3D(Basis(), Vector3(0, 0.45, 0)), Vector3(0.8, 0.9, 0.6)]]}


## Brick fireplace against a wall (the room is towards -Z).
static func fireplace(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float) -> Dictionary:
	var brick := Color(0.36, 0.2, 0.15)
	_part(mb, rng, MAT_BRICK, brick, exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(-0.55, 0.6, 0)), Vector3(0.35, 1.2, 0.6))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0.55, 0.6, 0)), Vector3(0.35, 1.2, 0.6))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 1.05, 0)), Vector3(0.8, 0.3, 0.6))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.6, 0.22)), Vector3(0.8, 0.9, 0.15))
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 1.9, 0.12)), Vector3(0.9, 1.4, 0.36))
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 1.23, -0.05)), Vector3(1.6, 0.06, 0.4))
	_part(mb, rng, MAT_METAL, Color(0.02, 0.02, 0.02), 0.0)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.08, 0.0)), Vector3(0.75, 0.04, 0.5))
	var loot: Array[Transform3D] = [xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-0.5, 0.5), 1.26, -0.05))]
	return {"loot": loot, "colliders": [[xf * Transform3D(Basis(), Vector3(0, 0.65, 0)), Vector3(1.6, 1.3, 0.6)]]}


static func crate(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, size: float, exposure: float) -> Dictionary:
	var s := size
	for i in 4:
		var y := (float(i) + 0.5) * s / 4.0
		_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
		mb.add_box(xf * Transform3D(Basis(), Vector3(0, y, -s * 0.5)), Vector3(s, s / 4.0 - 0.01, 0.02))
		mb.add_box(xf * Transform3D(Basis(), Vector3(0, y, s * 0.5)), Vector3(s, s / 4.0 - 0.01, 0.02))
		mb.add_box(xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-s * 0.5, y, 0)), Vector3(s, s / 4.0 - 0.01, 0.02))
		mb.add_box(xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(s * 0.5, y, 0)), Vector3(s, s / 4.0 - 0.01, 0.02))
	_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
	mb.add_box(xf * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(0, s - 0.01, 0)), Vector3(s + 0.02, 0.02, s * 0.9))
	var loot: Array[Transform3D] = [xf * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(0, s, 0))]
	return {"loot": loot, "colliders": [[xf * Transform3D(Basis(), Vector3(0, s * 0.5, 0)), Vector3(s, s, s)]]}


## Rusted 200 l drum (outdoors).
static func barrel(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float) -> Dictionary:
	var paint := [Color(0.25, 0.3, 0.2), Color(0.35, 0.12, 0.08), Color(0.15, 0.2, 0.3)][rng.randi() % 3] as Color
	_part(mb, rng, MAT_METAL, paint, exposure)
	mb.add_cylinder(xf, 0.29, 0.29, 0.88, 12, true)
	for y in [0.29, 0.59]:
		mb.add_cylinder(xf * Transform3D(Basis(), Vector3(0, y - 0.02, 0)), 0.3, 0.3, 0.04, 12, false)
	return {"colliders": [[xf * Transform3D(Basis(), Vector3(0, 0.44, 0)), Vector3(0.58, 0.88, 0.58)]]}


static func rug(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, exposure: float) -> Dictionary:
	_part(mb, rng, MAT_FABRIC, Color(0.32, 0.14, 0.1) if rng.randf() < 0.5 else Color(0.2, 0.22, 0.28), exposure)
	mb.add_box(xf * Transform3D(Basis(), Vector3(0, 0.006, 0)), Vector3(rng.randf_range(1.4, 2.0), 0.012, rng.randf_range(1.0, 1.4)))
	return {}


## Scattered broken boards on the floor.
static func debris(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, spread: float, count: int, exposure: float) -> Dictionary:
	for i in count:
		_part(mb, rng, MAT_WOOD, Color.WHITE, exposure)
		var p := Vector3(rng.randf_range(-spread, spread), 0.02 + float(i) * 0.025, rng.randf_range(-spread, spread))
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.FORWARD, rng.randf_range(-0.25, 0.25))
		mb.add_box(xf * Transform3D(b, p), Vector3(rng.randf_range(0.6, 2.0), 0.025, rng.randf_range(0.1, 0.18)))
	return {}


## Small jars, tins and books along a surface (width along local X).
static func _clutter(mb: WorldMeshBuilder, rng: RandomNumberGenerator, xf: Transform3D, width: float, exposure: float) -> void:
	var x := -width * 0.5
	while x < width * 0.5 - 0.1:
		var roll := rng.randf()
		if roll < 0.3:
			_part(mb, rng, MAT_GLOSSY, Color(0.12, 0.16, 0.12) if rng.randf() < 0.5 else Color(0.2, 0.15, 0.08), exposure)
			mb.add_cylinder(xf * Transform3D(Basis(), Vector3(x + 0.05, 0.0, rng.randf_range(-0.05, 0.05))), 0.04, 0.035, rng.randf_range(0.1, 0.2), 6, true)
			x += 0.12
		elif roll < 0.55:
			_part(mb, rng, MAT_METAL, Color(0.4, 0.38, 0.35), exposure)
			mb.add_cylinder(xf * Transform3D(Basis(), Vector3(x + 0.05, 0.0, rng.randf_range(-0.05, 0.05))), 0.04, 0.04, 0.11, 7, true)
			x += 0.11
		elif roll < 0.75:
			var lean := rng.randf_range(-0.3, 0.3)
			for b in rng.randi_range(2, 5):
				_part(mb, rng, MAT_PAINT, Color(rng.randf_range(0.15, 0.4), rng.randf_range(0.1, 0.25), rng.randf_range(0.08, 0.2)), exposure)
				mb.add_box(xf * Transform3D(Basis(Vector3.FORWARD, lean), Vector3(x + 0.03, 0.11, 0.0)), Vector3(0.035, 0.22, 0.16))
				x += 0.04
		else:
			x += rng.randf_range(0.1, 0.3)


## Sets the builder's material id, colour and a fresh per-part random.
static func _part(mb: WorldMeshBuilder, rng: RandomNumberGenerator, mat: float, paint: Color, exposure: float) -> void:
	mb.color = Color(paint.r, paint.g, paint.b, mat)
	mb.uv2 = Vector2(rng.randf(), exposure)
