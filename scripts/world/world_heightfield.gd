class_name WorldHeightfield
extends RefCounted
## Terrain heights on a square grid, plus the per-sample data the terrain
## shader and the placement code need.
##
## 257 x 257 samples (2^8 + 1, so Jolt builds a native height field) spaced
## SPACING metres apart and centred on the world origin. Heights are gentle
## noise hills, a shallow valley along the road, a ridge that closes the map
## beyond the play bounds, the shaped road bed (crown, shoulders, ditches) and
## flat pads under houses.
##
## get_height() interpolates on the same triangles the render mesh and the
## collision height field use, so props and characters sit exactly on the
## visible ground.

const RESOLUTION := 257
const SPACING := 2.0
const HALF_EXTENT := (RESOLUTION - 1) * SPACING * 0.5

const HILL_AMPLITUDE := 7.5
const RIDGE_START := 232.0
const RIDGE_HEIGHT := 15.0
const VALLEY_DEPTH := 2.6
const ROAD_RASTER_RADIUS := 20.0
const ROAD_SHAPE_RADIUS := 16.0
## Lateral offset stored for samples far from the road (keeps interpolation sane).
const FAR_LATERAL := 40.0
const ROAD_CROWN := 0.08
const SHOULDER_WIDTH := 0.8
const DITCH_WIDTH := 2.8
const DITCH_DEPTH := 0.32

var heights := PackedFloat32Array()
## Signed horizontal distance from the road centreline (clamped to ±FAR_LATERAL).
var road_lateral := PackedFloat32Array()
## Distance along the road of the nearest centreline point.
var road_along := PackedFloat32Array()
## Unit lateral axis (pointing towards +lateral) of the nearest road segment.
var road_axis := PackedVector2Array()
## 0..1 dampness (moss, dark soil, puddles).
var moisture := PackedFloat32Array()
## 0..1 trampled / bare ground (yards, clearings).
var disturbance := PackedFloat32Array()
## 0..1 extra ground-fog density in hollows.
var fog_valley := PackedFloat32Array()

var _road: WorldRoad
## Road surface height of the nearest centreline point (only valid near the road).
var _road_height := PackedFloat32Array()
var _hills := FastNoiseLite.new()
var _bumps := FastNoiseLite.new()
var _ripples := FastNoiseLite.new()
var _wetness := FastNoiseLite.new()


## Prepares the noise fields. The road must already be generated (the valley
## follows it) but does not need heights yet.
func setup(seed: int, road: WorldRoad) -> void:
	_road = road
	_configure_noise(_hills, seed, 1.0 / 210.0, 4, FastNoiseLite.TYPE_SIMPLEX_SMOOTH)
	_configure_noise(_bumps, seed + 11, 1.0 / 46.0, 3, FastNoiseLite.TYPE_SIMPLEX_SMOOTH)
	_configure_noise(_ripples, seed + 23, 1.0 / 13.0, 2, FastNoiseLite.TYPE_SIMPLEX)
	_configure_noise(_wetness, seed + 37, 1.0 / 70.0, 3, FastNoiseLite.TYPE_SIMPLEX_SMOOTH)


## Height of the untouched landscape (no road bed, no house pads).
func natural_height(x: float, z: float) -> float:
	var h := _hills.get_noise_2d(x, z) * HILL_AMPLITUDE
	h += _bumps.get_noise_2d(x, z) * 1.3
	h += _ripples.get_noise_2d(x, z) * 0.22
	var road_dz := absf(z - _road.z_at(x))
	h -= VALLEY_DEPTH * (1.0 - smoothstep(10.0, 75.0, road_dz))
	var e := pow(pow(absf(x), 8.0) + pow(absf(z), 8.0), 0.125)
	h += RIDGE_HEIGHT * pow(smoothstep(RIDGE_START, HALF_EXTENT + 6.0, e), 1.4)
	return h


## Fills the grid with the natural landscape and carves the road bed. The road
## heights must have been set (WorldRoad.set_heights) beforehand.
func generate() -> void:
	var n := RESOLUTION * RESOLUTION
	heights.resize(n)
	moisture.resize(n)
	disturbance.resize(n)
	disturbance.fill(0.0)
	for iz in RESOLUTION:
		var z := sample_z(iz)
		var row := iz * RESOLUTION
		for ix in RESOLUTION:
			heights[row + ix] = natural_height(sample_x(ix), z)
	_rasterize_road()
	_shape_road()


## Flattens an oriented rectangle to `height` and blends back to the existing
## ground over `blend` metres. The road bed itself is never altered.
func flatten_rect(center: Vector2, half: Vector2, yaw: float, height: float, blend: float, disturb := 0.6) -> void:
	var c := cos(yaw)
	var s := sin(yaw)
	var reach := half.length() + blend
	var ix0 := sample_index_x(center.x - reach)
	var ix1 := sample_index_x(center.x + reach)
	var iz0 := sample_index_z(center.y - reach)
	var iz1 := sample_index_z(center.y + reach)
	for iz in range(iz0, iz1 + 1):
		var dz := sample_z(iz) - center.y
		for ix in range(ix0, ix1 + 1):
			var dx := sample_x(ix) - center.x
			var lx := absf(dx * c - dz * s) - half.x
			var lz := absf(dx * s + dz * c) - half.y
			var outside := Vector2(maxf(lx, 0.0), maxf(lz, 0.0)).length()
			if outside >= blend:
				continue
			var idx := iz * RESOLUTION + ix
			var w := 1.0 - smoothstep(0.0, blend, outside)
			w *= smoothstep(WorldRoad.HALF_WIDTH + 1.2, WorldRoad.HALF_WIDTH + 3.6, absf(road_lateral[idx]))
			heights[idx] = lerpf(heights[idx], height, w)
			disturbance[idx] = maxf(disturbance[idx], w * disturb)


## Marks a circular area as trampled ground (shader detail only).
func disturb_circle(center: Vector2, radius: float, amount: float) -> void:
	var ix0 := sample_index_x(center.x - radius)
	var ix1 := sample_index_x(center.x + radius)
	var iz0 := sample_index_z(center.y - radius)
	var iz1 := sample_index_z(center.y + radius)
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var d := Vector2(sample_x(ix), sample_z(iz)).distance_to(center)
			var idx := iz * RESOLUTION + ix
			disturbance[idx] = maxf(disturbance[idx], amount * (1.0 - smoothstep(radius * 0.5, radius, d)))


## Computes moisture and the hollow fog factor. Call after every height edit.
func finalize() -> void:
	var blurred := _box_blur(heights, 9)
	blurred = _box_blur(blurred, 9)
	fog_valley.resize(heights.size())
	for iz in RESOLUTION:
		var z := sample_z(iz)
		var row := iz * RESOLUTION
		for ix in RESOLUTION:
			var idx := row + ix
			var hollow := blurred[idx] - heights[idx]
			var wet := _wetness.get_noise_2d(sample_x(ix), z)
			moisture[idx] = clampf(0.45 + wet * 0.55 + hollow * 0.22, 0.0, 1.0)
			fog_valley[idx] = clampf(0.5 + hollow * 0.3 - heights[idx] * 0.025, 0.0, 1.0)


# --- Queries -------------------------------------------------------------------

func sample_x(ix: int) -> float:
	return -HALF_EXTENT + float(ix) * SPACING


func sample_z(iz: int) -> float:
	return -HALF_EXTENT + float(iz) * SPACING


func sample_index_x(x: float) -> int:
	return clampi(int(round((x + HALF_EXTENT) / SPACING)), 0, RESOLUTION - 1)


func sample_index_z(z: float) -> int:
	return clampi(int(round((z + HALF_EXTENT) / SPACING)), 0, RESOLUTION - 1)


## Ground height at (x, z), interpolated on the render/collision triangles.
func get_height(x: float, z: float) -> float:
	var fx := clampf((x + HALF_EXTENT) / SPACING, 0.0, float(RESOLUTION - 1) - 0.0001)
	var fz := clampf((z + HALF_EXTENT) / SPACING, 0.0, float(RESOLUTION - 1) - 0.0001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * RESOLUTION + ix
	var h00 := heights[i00]
	var h10 := heights[i00 + 1]
	var h01 := heights[i00 + RESOLUTION]
	var h11 := heights[i00 + RESOLUTION + 1]
	if tx >= tz:
		return h00 + (h10 - h00) * tx + (h11 - h10) * tz
	return h00 + (h11 - h01) * tx + (h01 - h00) * tz


## Smoothed surface normal at (x, z).
func get_normal(x: float, z: float) -> Vector3:
	var e := SPACING * 0.5
	var dx := get_height(x + e, z) - get_height(x - e, z)
	var dz := get_height(x, z + e) - get_height(x, z - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()


## Nearest-sample signed lateral road offset (cheap, for bulk placement tests).
func lateral_at(x: float, z: float) -> float:
	return road_lateral[sample_index_z(z) * RESOLUTION + sample_index_x(x)]


func moisture_at(x: float, z: float) -> float:
	return moisture[sample_index_z(z) * RESOLUTION + sample_index_x(x)]


## Grid normal at a sample (used to build the render mesh).
func sample_normal(ix: int, iz: int) -> Vector3:
	var x0 := heights[iz * RESOLUTION + maxi(ix - 1, 0)]
	var x1 := heights[iz * RESOLUTION + mini(ix + 1, RESOLUTION - 1)]
	var z0 := heights[maxi(iz - 1, 0) * RESOLUTION + ix]
	var z1 := heights[mini(iz + 1, RESOLUTION - 1) * RESOLUTION + ix]
	return Vector3(x0 - x1, 2.0 * SPACING, z0 - z1).normalized()


## RGH texture: R = ground height, G = hollow fog factor. Sampled by the
## ground-fog shader so its sheets hug the terrain.
func build_height_texture() -> ImageTexture:
	var data := PackedFloat32Array()
	data.resize(heights.size() * 2)
	for i in heights.size():
		data[i * 2] = heights[i]
		data[i * 2 + 1] = fog_valley[i]
	var img := Image.create_from_data(RESOLUTION, RESOLUTION, false, Image.FORMAT_RGF, data.to_byte_array())
	img.convert(Image.FORMAT_RGH)
	return ImageTexture.create_from_image(img)


## World-space rectangle (x, z, width, depth) covered by the grid.
func get_rect() -> Rect2:
	return Rect2(-HALF_EXTENT, -HALF_EXTENT, HALF_EXTENT * 2.0, HALF_EXTENT * 2.0)


# --- Internals -----------------------------------------------------------------

static func _configure_noise(noise: FastNoiseLite, seed: int, frequency: float, octaves: int, type: FastNoiseLite.NoiseType) -> void:
	noise.seed = seed
	noise.noise_type = type
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.fractal_lacunarity = 2.05
	noise.fractal_gain = 0.47


## Records, for every sample near the road, the nearest centreline point
## (signed lateral offset, distance along, road height, lateral axis).
func _rasterize_road() -> void:
	var n := RESOLUTION * RESOLUTION
	road_lateral.resize(n)
	road_along.resize(n)
	road_axis.resize(n)
	var best := PackedFloat32Array()
	best.resize(n)
	best.fill(INF)
	_road_height.resize(n)
	_road_height.fill(0.0)
	var pts := _road.points
	var r := ROAD_RASTER_RADIUS
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		if maxf(absf(a.x), absf(b.x)) > HALF_EXTENT + r and maxf(absf(a.z), absf(b.z)) > HALF_EXTENT + r:
			continue
		var abx := b.x - a.x
		var abz := b.z - a.z
		var len2 := maxf(abx * abx + abz * abz, 0.0001)
		var inv_len := 1.0 / sqrt(len2)
		var axis := Vector2(-abz * inv_len, abx * inv_len)
		var s0 := _road.distances[i]
		var s1 := _road.distances[i + 1]
		var ix0 := sample_index_x(minf(a.x, b.x) - r)
		var ix1 := sample_index_x(maxf(a.x, b.x) + r)
		var iz0 := sample_index_z(minf(a.z, b.z) - r)
		var iz1 := sample_index_z(maxf(a.z, b.z) + r)
		for iz in range(iz0, iz1 + 1):
			var pz := sample_z(iz)
			var row := iz * RESOLUTION
			for ix in range(ix0, ix1 + 1):
				var px := sample_x(ix)
				var t := clampf(((px - a.x) * abx + (pz - a.z) * abz) / len2, 0.0, 1.0)
				var qx := a.x + abx * t
				var qz := a.z + abz * t
				var d2 := (px - qx) * (px - qx) + (pz - qz) * (pz - qz)
				var idx := row + ix
				if d2 < best[idx]:
					best[idx] = d2
					var d := sqrt(d2)
					road_lateral[idx] = d if (px - a.x) * axis.x + (pz - a.z) * axis.y >= 0.0 else -d
					road_along[idx] = lerpf(s0, s1, t)
					_road_height[idx] = lerpf(a.y, b.y, t)
					road_axis[idx] = axis
	for iz in RESOLUTION:
		var pz := sample_z(iz)
		var row := iz * RESOLUTION
		for ix in RESOLUTION:
			var idx := row + ix
			if best[idx] == INF:
				var px := sample_x(ix)
				road_lateral[idx] = FAR_LATERAL if pz >= _road.z_at(px) else -FAR_LATERAL
				road_along[idx] = 0.0
				road_axis[idx] = Vector2(0.0, 1.0)
			else:
				road_lateral[idx] = clampf(road_lateral[idx], -FAR_LATERAL, FAR_LATERAL)


## Reshapes the ground near the road: crowned bed, shoulders, shallow ditches
## and a smooth blend back into the natural slope.
func _shape_road() -> void:
	var hw := WorldRoad.HALF_WIDTH
	var ditch_start := hw + SHOULDER_WIDTH
	var ditch_end := ditch_start + DITCH_WIDTH
	for idx in heights.size():
		var d := absf(road_lateral[idx])
		if d >= ROAD_SHAPE_RADIUS:
			continue
		var rh := _road_height[idx]
		var edge := rh - 0.06
		var target: float
		if d <= hw:
			var k := d / hw
			target = rh + ROAD_CROWN * (1.0 - k * k)
		elif d <= ditch_start:
			target = rh - 0.06 * (d - hw) / SHOULDER_WIDTH
		elif d <= ditch_end:
			target = edge - DITCH_DEPTH * sin(PI * (d - ditch_start) / DITCH_WIDTH)
		else:
			target = lerpf(edge, heights[idx], smoothstep(ditch_end, ROAD_SHAPE_RADIUS, d))
		heights[idx] = target
	_road_height = PackedFloat32Array()


## Separable box blur of a grid (radius in samples) using running sums.
static func _box_blur(src: PackedFloat32Array, radius: int) -> PackedFloat32Array:
	var res := RESOLUTION
	var tmp := PackedFloat32Array()
	tmp.resize(src.size())
	var out := PackedFloat32Array()
	out.resize(src.size())
	var window := float(radius * 2 + 1)
	for iz in res:
		var row := iz * res
		var sum := 0.0
		for k in range(-radius, radius + 1):
			sum += src[row + clampi(k, 0, res - 1)]
		for ix in res:
			tmp[row + ix] = sum / window
			sum += src[row + mini(ix + radius + 1, res - 1)] - src[row + maxi(ix - radius, 0)]
	for ix in res:
		var sum := 0.0
		for k in range(-radius, radius + 1):
			sum += tmp[clampi(k, 0, res - 1) * res + ix]
		for iz in res:
			out[iz * res + ix] = sum / window
			sum += tmp[mini(iz + radius + 1, res - 1) * res + ix] - tmp[maxi(iz - radius, 0) * res + ix]
	return out
