class_name WorldRoad
extends RefCounted
## The single winding dirt road that crosses the whole map from west to east.
##
## Generated as a Catmull-Rom spline through randomly offset control points,
## then resampled to an even POINT_SPACING polyline. The control points march
## monotonically along +X, so for any x there is exactly one road z, which the
## heightfield uses to tell which side of the road a far sample is on.

const HALF_WIDTH := 2.8
const POINT_SPACING := 3.0
const CONTROL_SPACING := 64.0
const MAX_OFFSET := 105.0
const MAX_STEP := 58.0

## Centreline points; y is the road surface height once set_heights() ran.
var points := PackedVector3Array()
## Unit travel direction (horizontal) at each point.
var directions := PackedVector3Array()
## Cumulative arc length at each point.
var distances := PackedFloat32Array()

var _z_lookup := PackedFloat32Array()
var _z_lookup_min_x := 0.0
const _Z_LOOKUP_STEP := 2.0


## Builds the centreline. `x_extent` is how far past the origin (both ways) the
## road must reach. Offsets are damped near x = 0 so the road passes close to
## the map centre.
func generate(rng: RandomNumberGenerator, x_extent: float) -> void:
	var controls := PackedVector2Array()
	var x := -x_extent - CONTROL_SPACING * 2.5
	var z := rng.randf_range(-40.0, 40.0)
	while x <= x_extent + CONTROL_SPACING * 2.5:
		controls.append(Vector2(x, z))
		x += CONTROL_SPACING * rng.randf_range(0.85, 1.15)
		var pull := 1.0 - smoothstep(0.0, 160.0, absf(x))
		z = clampf(z + rng.randf_range(-MAX_STEP, MAX_STEP), -MAX_OFFSET, MAX_OFFSET)
		z = lerpf(z, z * 0.25, pull * 0.6)
	var dense := _sample_spline(controls, 1.0)
	_resample(dense)
	_build_z_lookup()


## Assigns the road surface height of every point from `height_of` (a
## Callable(x, z) -> float, usually the natural terrain), smoothed along the
## road so it keeps gentle grades.
func set_heights(height_of: Callable, smoothing_passes := 3, radius := 7) -> void:
	var raw := PackedFloat32Array()
	raw.resize(points.size())
	for i in points.size():
		raw[i] = float(height_of.call(points[i].x, points[i].z))
	for _pass in smoothing_passes:
		var smoothed := PackedFloat32Array()
		smoothed.resize(raw.size())
		for i in raw.size():
			var total := 0.0
			var weight := 0.0
			for k in range(-radius, radius + 1):
				var j := clampi(i + k, 0, raw.size() - 1)
				var w := 1.0 - absf(float(k)) / float(radius + 1)
				total += raw[j] * w
				weight += w
			smoothed[i] = total / weight
		raw = smoothed
	for i in points.size():
		points[i].y = raw[i]


func get_length() -> float:
	return distances[distances.size() - 1] if not distances.is_empty() else 0.0


## Road centre z at a given x (the road is monotonic along X).
func z_at(x: float) -> float:
	var f := (x - _z_lookup_min_x) / _Z_LOOKUP_STEP
	var i := clampi(int(floor(f)), 0, _z_lookup.size() - 2)
	var t := clampf(f - float(i), 0.0, 1.0)
	return lerpf(_z_lookup[i], _z_lookup[i + 1], t)


## Projects a horizontal point onto the road. Returns
## Vector4(signed lateral offset (+ = larger z side), distance along the road,
## road surface height there, index of the segment start).
func project(x: float, z: float) -> Vector4:
	var best := Vector4(INF, 0.0, 0.0, 0.0)
	var best_d2 := INF
	var p := Vector2(x, z)
	for i in points.size() - 1:
		var a := Vector2(points[i].x, points[i].z)
		var b := Vector2(points[i + 1].x, points[i + 1].z)
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var q := a + ab * t
		var d2 := p.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			var side := signf(ab.x * (p.y - a.y) - ab.y * (p.x - a.x))
			best = Vector4(sqrt(d2) * (side if side != 0.0 else 1.0),
					lerpf(distances[i], distances[i + 1], t),
					lerpf(points[i].y, points[i + 1].y, t), float(i))
	return best


## Returns the point at arc length `s` (clamped), with its height.
func point_at(s: float) -> Vector3:
	var i := _segment_at(s)
	var seg := maxf(distances[i + 1] - distances[i], 0.0001)
	return points[i].lerp(points[i + 1], clampf((s - distances[i]) / seg, 0.0, 1.0))


## Returns the travel direction at arc length `s`.
func direction_at(s: float) -> Vector3:
	var i := _segment_at(s)
	return (points[i + 1] - points[i]).normalized()


## Arc length at which the road crosses the given x (the road is monotonic in x).
func distance_at_x(x: float) -> float:
	for i in points.size() - 1:
		if points[i + 1].x >= x:
			var t := clampf((x - points[i].x) / maxf(points[i + 1].x - points[i].x, 0.0001), 0.0, 1.0)
			return lerpf(distances[i], distances[i + 1], t)
	return get_length()


# --- Internals -----------------------------------------------------------------

func _segment_at(s: float) -> int:
	var lo := 0
	var hi := distances.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if distances[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	return lo


static func _catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _sample_spline(controls: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(1, controls.size() - 2):
		var span := controls[i].distance_to(controls[i + 1])
		var steps := maxi(4, int(span / step))
		for s in steps:
			out.append(_catmull_rom(controls[i - 1], controls[i], controls[i + 1], controls[i + 2], float(s) / float(steps)))
	out.append(controls[controls.size() - 2])
	return out


func _resample(dense: PackedVector2Array) -> void:
	points.clear()
	distances.clear()
	directions.clear()
	var travelled := 0.0
	var next_mark := 0.0
	for i in dense.size() - 1:
		var a := dense[i]
		var b := dense[i + 1]
		var seg := a.distance_to(b)
		while next_mark <= travelled + seg:
			var p := a.lerp(b, (next_mark - travelled) / maxf(seg, 0.0001))
			points.append(Vector3(p.x, 0.0, p.y))
			distances.append(next_mark)
			next_mark += POINT_SPACING
		travelled += seg
	for i in points.size():
		var a := points[maxi(i - 1, 0)]
		var b := points[mini(i + 1, points.size() - 1)]
		directions.append(Vector3(b.x - a.x, 0.0, b.z - a.z).normalized())


func _build_z_lookup() -> void:
	_z_lookup.clear()
	_z_lookup_min_x = points[0].x
	var x := _z_lookup_min_x
	var i := 0
	while x <= points[points.size() - 1].x:
		while i < points.size() - 2 and points[i + 1].x < x:
			i += 1
		var a := points[i]
		var b := points[i + 1]
		var t := clampf((x - a.x) / maxf(b.x - a.x, 0.0001), 0.0, 1.0)
		_z_lookup.append(lerpf(a.z, b.z, t))
		x += _Z_LOOKUP_STEP
	_z_lookup.append(points[points.size() - 1].z)
