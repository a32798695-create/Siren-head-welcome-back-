class_name ModelPath
extends RefCounted
## A smooth centre line (Catmull-Rom through key points) resampled densely and
## addressable by arc length. Used to sweep limbs, poles, cables and fingers.

## Dense samples along the curve.
var points := PackedVector3Array()
## Accumulated arc length at every dense sample.
var lengths := PackedFloat32Array()
## Arc length at which the curve passes each key point.
var key_lengths := PackedFloat32Array()


## Builds the path through [param keys] with [param per_segment] samples per span.
func _init(keys: PackedVector3Array, per_segment: int = 10) -> void:
	var n := keys.size()
	if n < 2:
		points = keys.duplicate()
		lengths.resize(points.size())
		key_lengths.resize(points.size())
		return
	for i in n - 1:
		var p0 := keys[maxi(i - 1, 0)]
		var p1 := keys[i]
		var p2 := keys[i + 1]
		var p3 := keys[mini(i + 2, n - 1)]
		if i == 0:
			p0 = p1 * 2.0 - p2
		if i + 2 > n - 1:
			p3 = p2 * 2.0 - p1
		for k in per_segment:
			points.append(ModelPath.catmull_rom(p0, p1, p2, p3, float(k) / float(per_segment)))
	points.append(keys[n - 1])
	lengths.resize(points.size())
	lengths[0] = 0.0
	for i in range(1, points.size()):
		lengths[i] = lengths[i - 1] + points[i].distance_to(points[i - 1])
	key_lengths.resize(n)
	for i in n:
		key_lengths[i] = lengths[mini(i * per_segment, points.size() - 1)]


## Total length of the path.
func total_length() -> float:
	return lengths[lengths.size() - 1]


## Point at arc length [param s] (clamped to the path).
func position_at(s: float) -> Vector3:
	var i := _segment(s)
	var seg := maxf(lengths[i + 1] - lengths[i], 1e-6)
	return points[i].lerp(points[i + 1], clampf((s - lengths[i]) / seg, 0.0, 1.0))


## Unit tangent at arc length [param s].
func tangent_at(s: float) -> Vector3:
	var a := position_at(s - 0.03)
	var b := position_at(s + 0.03)
	var t := b - a
	if t.length_squared() < 1e-12:
		var i := _segment(s)
		t = points[i + 1] - points[i]
	return t.normalized()


func _segment(s: float) -> int:
	var lo := 0
	var hi := lengths.size() - 2
	if s <= 0.0:
		return 0
	if s >= lengths[hi]:
		return hi
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if lengths[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	return lo


## Uniform Catmull-Rom interpolation between [param p1] and [param p2].
static func catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
			+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)


## Orthonormal ring frame for a tube: x = front, y = side, z = tangent, with
## side = tangent × front (the winding [ModelGrid] expects).
static func ring_frame(tangent: Vector3, front_ref: Vector3) -> Basis:
	var t := tangent.normalized()
	var f := front_ref - t * t.dot(front_ref)
	if f.length_squared() < 1e-8:
		f = ModelSurface.any_perpendicular(t)
	f = f.normalized()
	var s := t.cross(f).normalized()
	return Basis(f, s, t)


## Smooth 0..1 step.
static func sstep(edge0: float, edge1: float, x: float) -> float:
	if edge0 == edge1:
		return 1.0 if x >= edge1 else 0.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Gaussian bump of width [param sigma] centred on [param center].
static func bump(x: float, center: float, sigma: float) -> float:
	var d := (x - center) / sigma
	return exp(-d * d)


## Smooth (cubic Hermite, Catmull-Rom tangents) interpolation of [param ys]
## over the ascending keys [param xs].
static func profile(xs: PackedFloat32Array, ys: PackedFloat32Array, x: float) -> float:
	var n := xs.size()
	if x <= xs[0]:
		return ys[0]
	if x >= xs[n - 1]:
		return ys[n - 1]
	var i := 0
	while i < n - 2 and x > xs[i + 1]:
		i += 1
	var h := maxf(xs[i + 1] - xs[i], 1e-6)
	var t := (x - xs[i]) / h
	var m0 := (ys[i + 1] - ys[i]) / h
	if i > 0:
		m0 = (ys[i + 1] - ys[i - 1]) / maxf(xs[i + 1] - xs[i - 1], 1e-6)
	var m1 := (ys[i + 1] - ys[i]) / h
	if i + 2 < n:
		m1 = (ys[i + 2] - ys[i]) / maxf(xs[i + 2] - xs[i], 1e-6)
	var t2 := t * t
	var t3 := t2 * t
	return (2.0 * t3 - 3.0 * t2 + 1.0) * ys[i] + (t3 - 2.0 * t2 + t) * h * m0 \
			+ (-2.0 * t3 + 3.0 * t2) * ys[i + 1] + (t3 - t2) * h * m1
