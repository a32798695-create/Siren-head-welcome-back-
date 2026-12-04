class_name WorldPlacementMask
extends RefCounted
## 1 m occupancy grid over the map that keeps vegetation and props out of
## houses, yards, the spawn clearing and other reserved spots. Also produces
## the ground-fog mask texture (no fog inside houses).

## Bit flags stored per cell.
const HOUSE := 1      ## house footprint and porch: nothing grows here
const YARD := 2       ## around houses: no trees, no boulders or logs
const CLEARING := 4   ## the spawn clearing: no trees or colliders
const PROP := 8       ## poles, wires, wrecks, signs: no trees or colliders
const CORE := 16      ## landing spot / doorways: no undergrowth at all

const CELL := 1.0

var _size := 0
var _half := 0.0
var _cells := PackedByteArray()
var _fog := PackedByteArray()


func _init(half_extent: float) -> void:
	_half = half_extent
	_size = int(half_extent * 2.0 / CELL)
	_cells.resize(_size * _size)
	_cells.fill(0)
	_fog.resize(_size * _size)
	_fog.fill(255)


## True if the cell at (x, z) carries any of `flags`. Outside the grid is free.
func has(x: float, z: float, flags: int) -> bool:
	var ix := int((x + _half) / CELL)
	var iz := int((z + _half) / CELL)
	if ix < 0 or iz < 0 or ix >= _size or iz >= _size:
		return false
	return (_cells[iz * _size + ix] & flags) != 0


## Marks an oriented rectangle. Houses also clear the fog mask.
func mark_rect(center: Vector2, half: Vector2, yaw: float, flag: int) -> void:
	var c := cos(yaw)
	var s := sin(yaw)
	var reach := half.length() + CELL
	var ix0 := maxi(int((center.x - reach + _half) / CELL), 0)
	var ix1 := mini(int((center.x + reach + _half) / CELL), _size - 1)
	var iz0 := maxi(int((center.y - reach + _half) / CELL), 0)
	var iz1 := mini(int((center.y + reach + _half) / CELL), _size - 1)
	for iz in range(iz0, iz1 + 1):
		var dz := (float(iz) + 0.5) * CELL - _half - center.y
		for ix in range(ix0, ix1 + 1):
			var dx := (float(ix) + 0.5) * CELL - _half - center.x
			if absf(dx * c - dz * s) <= half.x and absf(dx * s + dz * c) <= half.y:
				var idx := iz * _size + ix
				_cells[idx] |= flag
				if flag == HOUSE:
					_fog[idx] = 0


func mark_circle(center: Vector2, radius: float, flag: int) -> void:
	var ix0 := maxi(int((center.x - radius + _half) / CELL), 0)
	var ix1 := mini(int((center.x + radius + _half) / CELL), _size - 1)
	var iz0 := maxi(int((center.y - radius + _half) / CELL), 0)
	var iz1 := mini(int((center.y + radius + _half) / CELL), _size - 1)
	var r2 := radius * radius
	for iz in range(iz0, iz1 + 1):
		var dz := (float(iz) + 0.5) * CELL - _half - center.y
		for ix in range(ix0, ix1 + 1):
			var dx := (float(ix) + 0.5) * CELL - _half - center.x
			if dx * dx + dz * dz <= r2:
				_cells[iz * _size + ix] |= flag


## Marks a thick line segment (e.g. the ground track under power lines).
func mark_segment(a: Vector2, b: Vector2, half_width: float, flag: int) -> void:
	var mid := (a + b) * 0.5
	var dir := b - a
	var half := Vector2(dir.length() * 0.5 + half_width, half_width)
	mark_rect(mid, half, -atan2(dir.y, dir.x), flag)


## L8 texture over the map: 255 where ground fog may form, 0 inside houses.
func build_fog_texture() -> ImageTexture:
	var img := Image.create_from_data(_size, _size, false, Image.FORMAT_L8, _fog)
	return ImageTexture.create_from_image(img)


## World rectangle (x, z, w, d) covered by the fog texture.
func get_rect() -> Rect2:
	return Rect2(-_half, -_half, _half * 2.0, _half * 2.0)
