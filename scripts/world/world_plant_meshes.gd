class_name WorldPlantMeshes
extends RefCounted
## Procedural undergrowth and forest-floor debris meshes, cached statically.
##
## * Foliage (foliage.gdshader): ferns with serrated arching fronds, grass
##   tufts, woody brush with leaf clusters, twig litter.
## * Rocks (rock.gdshader): noise-displaced icospheres with flat-ish bottoms.
## * Stumps and fallen logs (tree shaders, bark only).
## Every mesh has its origin on the ground at its base.

const FERN_GREEN := Color(0.11, 0.16, 0.07)
const FERN_DRY := Color(0.2, 0.15, 0.08)
const GRASS_GREEN := Color(0.15, 0.17, 0.09)
const GRASS_DRY := Color(0.24, 0.2, 0.12)
const TWIG_BROWN := Color(0.16, 0.11, 0.07)
const LEAF_DARK := Color(0.08, 0.11, 0.05)

static var _cache: Dictionary[StringName, ArrayMesh] = {}


static func fern() -> ArrayMesh:
	return _cached(&"fern", _build_fern)


static func grass() -> ArrayMesh:
	return _cached(&"grass", _build_grass)


static func brush() -> ArrayMesh:
	return _cached(&"brush", _build_brush)


static func rock_small() -> ArrayMesh:
	return _cached(&"rock_small", func() -> ArrayMesh: return _build_rock(1, 71, 0.5))


static func rock_large() -> ArrayMesh:
	return _cached(&"rock_large", func() -> ArrayMesh: return _build_rock(2, 37, 1.0))


static func stump() -> ArrayMesh:
	return _cached(&"stump", _build_stump)


## Fallen trunk, LOG_LENGTH long along local X, centred on the origin.
static func fallen_log() -> ArrayMesh:
	return _cached(&"log", _build_log)


const LOG_LENGTH := 7.0
const LOG_RADIUS := 0.34


static func _cached(key: StringName, builder: Callable) -> ArrayMesh:
	if not _cache.has(key):
		_cache[key] = builder.call()
	return _cache[key]


# --- Foliage ---------------------------------------------------------------------

static func _build_fern() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var mb := WorldMeshBuilder.new()
	var fronds := 7
	for f in fronds:
		var a := TAU * float(f) / float(fronds) + rng.randf_range(-0.25, 0.25)
		var length := rng.randf_range(0.75, 1.15)
		var tint := FERN_GREEN.lerp(FERN_DRY, rng.randf() * 0.45)
		_add_frond(mb, a, length, rng.randf_range(0.45, 0.65), tint)
	_add_twigs(mb, rng, 2, 0.6)
	return mb.commit()


## One arching fern frond: a folded ribbon whose edges zig-zag (pinnae).
static func _add_frond(mb: WorldMeshBuilder, angle: float, length: float, rise: float, tint: Color) -> void:
	var radial := Vector3(cos(angle), 0.0, sin(angle))
	var side := Vector3(-sin(angle), 0.0, cos(angle))
	var stations := 7
	var left := PackedInt32Array()
	var mid := PackedInt32Array()
	var right := PackedInt32Array()
	mb.color = Color(tint.r, tint.g, tint.b, 1.0)
	for i in stations:
		var s := float(i) / float(stations - 1)
		var p := radial * (length * s) + Vector3.UP * (length * (rise * 1.4 * s - rise * 1.1 * s * s))
		var slope := rise * 1.4 - rise * 2.2 * s
		var fwd := (radial + Vector3.UP * slope).normalized()
		var n := side.cross(fwd).normalized()
		if n.y < 0.0:
			n = -n
		var width := length * 0.26 * sin(PI * minf(s * 1.15, 1.0)) * (1.0 if i % 2 == 1 else 0.45)
		var fold := Vector3.DOWN * width * 0.25
		left.append(mb.add_vertex(p - side * width + fold, n, fwd, 1.0, Vector2(s, -1.0)))
		mid.append(mb.add_vertex(p, n, fwd, 1.0, Vector2(s, 0.0)))
		right.append(mb.add_vertex(p + side * width + fold, n, fwd, 1.0, Vector2(s, 1.0)))
	for i in stations - 1:
		mb.add_quad_indices(left[i], mid[i], mid[i + 1], left[i + 1], Vector3.UP)
		mb.add_quad_indices(mid[i], right[i], right[i + 1], mid[i + 1], Vector3.UP)


static func _build_grass() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var mb := WorldMeshBuilder.new()
	for tuft in 4:
		var center := Vector3(rng.randf_range(-0.45, 0.45), 0.0, rng.randf_range(-0.45, 0.45))
		var blades := rng.randi_range(6, 9)
		for b in blades:
			var a := rng.randf() * TAU
			var h := rng.randf_range(0.25, 0.6)
			var lean := rng.randf_range(0.1, 0.45)
			var tint := GRASS_GREEN.lerp(GRASS_DRY, rng.randf())
			_add_blade(mb, center + Vector3(cos(a), 0.0, sin(a)) * 0.04, a, h, lean, 0.022, tint)
	_add_twigs(mb, rng, 2, 0.7)
	return mb.commit()


## A single tapered, bending blade (3 triangles).
static func _add_blade(mb: WorldMeshBuilder, base: Vector3, angle: float, height: float, lean: float, width: float, tint: Color) -> void:
	var out := Vector3(cos(angle), 0.0, sin(angle))
	var side := Vector3(-sin(angle), 0.0, cos(angle))
	var mid := base + Vector3.UP * height * 0.55 + out * lean * height * 0.3
	var tip := base + Vector3.UP * height + out * lean * height
	var n := (out * 0.3 + Vector3.UP).normalized()
	mb.color = Color(tint.r * 0.6, tint.g * 0.6, tint.b * 0.6, 1.0)
	var a0 := mb.add_vertex(base - side * width, n, side, 1.0, Vector2(0.0, -1.0))
	var a1 := mb.add_vertex(base + side * width, n, side, 1.0, Vector2(0.0, 1.0))
	mb.color = Color(tint.r, tint.g, tint.b, 1.0)
	var b0 := mb.add_vertex(mid - side * width * 0.7, n, side, 1.0, Vector2(0.55, -1.0))
	var b1 := mb.add_vertex(mid + side * width * 0.7, n, side, 1.0, Vector2(0.55, 1.0))
	var c := mb.add_vertex(tip, n, side, 1.0, Vector2(1.0, 0.0))
	mb.add_quad_indices(a0, a1, b1, b0, -out)
	_add_tri_facing(mb, b0, b1, c, -out)


static func _build_brush() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	var mb := WorldMeshBuilder.new()
	for stem in 6:
		var a := rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var h := rng.randf_range(0.5, 1.1)
		var mid := out * h * 0.25 + Vector3.UP * h * 0.55
		var tip := out * h * 0.55 + Vector3.UP * h
		mb.color = Color(TWIG_BROWN.r, TWIG_BROWN.g, TWIG_BROWN.b, 0.0)
		mb.add_tube(PackedVector3Array([Vector3.ZERO, mid, tip]), PackedFloat32Array([0.018, 0.012, 0.004]), 3)
		for cluster in 3:
			var p := mid.lerp(tip, 0.35 + 0.32 * float(cluster)) + Vector3(rng.randf_range(-0.08, 0.08), 0.0, rng.randf_range(-0.08, 0.08))
			_add_leaf_cluster(mb, rng, p, rng.randf_range(0.09, 0.15))
	return mb.commit()


## A few small leaf diamonds around a point.
static func _add_leaf_cluster(mb: WorldMeshBuilder, rng: RandomNumberGenerator, center: Vector3, size: float) -> void:
	var tint := LEAF_DARK.lerp(FERN_DRY, rng.randf() * 0.5)
	mb.color = Color(tint.r, tint.g, tint.b, 1.0)
	for leaf in 3:
		var a := rng.randf() * TAU
		var dir := Vector3(cos(a), rng.randf_range(-0.2, 0.5), sin(a)).normalized()
		var side := dir.cross(Vector3.UP).normalized()
		var n := side.cross(dir).normalized()
		if n.y < 0.0:
			n = -n
		var p0 := center
		var p1 := center + dir * size * 0.5 + side * size * 0.28
		var p2 := center + dir * size
		var p3 := center + dir * size * 0.5 - side * size * 0.28
		var i0 := mb.add_vertex(p0, n, dir, 1.0, Vector2(0.0, 0.0))
		var i1 := mb.add_vertex(p1, n, dir, 1.0, Vector2(0.5, 1.0))
		var i2 := mb.add_vertex(p2, n, dir, 1.0, Vector2(1.0, 0.0))
		var i3 := mb.add_vertex(p3, n, dir, 1.0, Vector2(0.5, -1.0))
		mb.add_quad_indices(i0, i1, i2, i3, n)


## Thin dead twigs lying on the ground.
static func _add_twigs(mb: WorldMeshBuilder, rng: RandomNumberGenerator, count: int, spread: float) -> void:
	mb.color = Color(TWIG_BROWN.r, TWIG_BROWN.g, TWIG_BROWN.b, 0.0)
	for i in count:
		var a := rng.randf() * TAU
		var c := Vector3(rng.randf_range(-spread, spread), 0.02, rng.randf_range(-spread, spread))
		var d := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.25, 0.5)
		mb.add_tube(PackedVector3Array([c - d, c + Vector3(0.0, 0.03, 0.0), c + d]), PackedFloat32Array([0.012, 0.009, 0.004]), 3)


static func _add_tri_facing(mb: WorldMeshBuilder, a: int, b: int, c: int, facing: Vector3) -> void:
	var pa := mb.vertices[a]
	var g := (pa - mb.vertices[c]).cross(pa - mb.vertices[b])
	if g.dot(facing) >= 0.0:
		mb.add_triangle(a, b, c)
	else:
		mb.add_triangle(a, c, b)


# --- Rocks -----------------------------------------------------------------------

## Noise-displaced icosphere, squashed and sunk so it sits on the ground.
static func _build_rock(subdivisions: int, seed: int, size: float) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = 1.6
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	var sphere := _icosphere(subdivisions)
	var points: PackedVector3Array = sphere[0]
	var tris: PackedInt32Array = sphere[1]
	for i in points.size():
		var p := points[i]
		var r := 1.0 + noise.get_noise_3dv(p) * 0.32
		var q := p * r * size
		q.y = q.y * 0.62 + 0.18 * size
		q.y = maxf(q.y, -0.12 * size)
		points[i] = q
	var normals := PackedVector3Array()
	normals.resize(points.size())
	for t in range(0, tris.size(), 3):
		var a := points[tris[t]]
		var b := points[tris[t + 1]]
		var c := points[tris[t + 2]]
		var fn := (a - c).cross(a - b)
		normals[tris[t]] += fn
		normals[tris[t + 1]] += fn
		normals[tris[t + 2]] += fn
	var mb := WorldMeshBuilder.new()
	mb.color = Color.WHITE
	for i in points.size():
		var n := normals[i].normalized()
		var t := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
		mb.add_vertex(points[i], n, t, 1.0, Vector2(points[i].x + points[i].z, points[i].y))
	mb.indices = tris
	return mb.commit()


## Returns [vertices, indices] of a unit icosphere (Godot clockwise winding, outward).
static func _icosphere(subdivisions: int) -> Array:
	var g := (1.0 + sqrt(5.0)) * 0.5
	var verts := PackedVector3Array([
		Vector3(-1, g, 0), Vector3(1, g, 0), Vector3(-1, -g, 0), Vector3(1, -g, 0),
		Vector3(0, -1, g), Vector3(0, 1, g), Vector3(0, -1, -g), Vector3(0, 1, -g),
		Vector3(g, 0, -1), Vector3(g, 0, 1), Vector3(-g, 0, -1), Vector3(-g, 0, 1),
	])
	for i in verts.size():
		verts[i] = verts[i].normalized()
	var faces := PackedInt32Array([
		0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
	])
	for s in subdivisions:
		var cache: Dictionary[int, int] = {}
		var next := PackedInt32Array()
		for t in range(0, faces.size(), 3):
			var a := faces[t]
			var b := faces[t + 1]
			var c := faces[t + 2]
			var ab := _midpoint(verts, cache, a, b)
			var bc := _midpoint(verts, cache, b, c)
			var ca := _midpoint(verts, cache, c, a)
			next.append_array(PackedInt32Array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]))
		faces = next
	# The table above is counter-clockwise from outside; flip to Godot's clockwise.
	for t in range(0, faces.size(), 3):
		var tmp := faces[t + 1]
		faces[t + 1] = faces[t + 2]
		faces[t + 2] = tmp
	return [verts, faces]


static func _midpoint(verts: PackedVector3Array, cache: Dictionary[int, int], a: int, b: int) -> int:
	var key := mini(a, b) * 100000 + maxi(a, b)
	if cache.has(key):
		return cache[key]
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	cache[key] = verts.size() - 1
	return verts.size() - 1


# --- Stumps and logs ------------------------------------------------------------

static func _build_stump() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var mb := WorldMeshBuilder.new()
	mb.color = Color(0.9, 0.7, 0.35, 0.0)
	mb.add_tube(PackedVector3Array([Vector3(0, -0.1, 0), Vector3(0, 0.15, 0), Vector3(0, 0.45, 0), Vector3(0.02, 0.62, 0)]),
			PackedFloat32Array([0.55, 0.42, 0.34, 0.32]), 8)
	# Jagged broken top: a ring of splinters around a sunken heartwood disc.
	mb.color = Color(0.7, 0.2, 0.6, 0.0)
	mb.add_disc(Vector3(0.02, 0.56, 0), Vector3.UP, 0.31, 8)
	for i in 6:
		var a := TAU * float(i) / 6.0 + rng.randf_range(-0.2, 0.2)
		var root := Vector3(0.02 + cos(a) * 0.26, 0.55, sin(a) * 0.26)
		mb.add_tube(PackedVector3Array([root, root + Vector3(cos(a) * 0.04, rng.randf_range(0.12, 0.38), sin(a) * 0.04)]),
				PackedFloat32Array([0.08, 0.008]), 3)
	# Root buttresses.
	mb.color = Color(0.8, 0.8, 0.3, 0.0)
	for i in 4:
		var a := TAU * float(i) / 4.0 + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0.0, sin(a))
		mb.add_tube(PackedVector3Array([out * 0.2 + Vector3(0, 0.25, 0), out * 0.65 + Vector3(0, 0.05, 0), out * 1.0 + Vector3(0, -0.08, 0)]),
				PackedFloat32Array([0.16, 0.09, 0.03]), 4)
	return mb.commit()


static func _build_log() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 67
	var mb := WorldMeshBuilder.new()
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in 6:
		var s := float(i) / 5.0
		path.append(Vector3((s - 0.5) * LOG_LENGTH, LOG_RADIUS * 0.85 + sin(s * PI) * 0.06, sin(s * 2.4) * 0.12))
		radii.append(LOG_RADIUS * lerpf(1.0, 0.78, s))
	mb.color = Color(0.85, 0.75, 0.45, 0.0)
	mb.add_tube(path, radii, 8, true, true)
	for i in 4:
		var s := rng.randf_range(0.2, 0.9)
		var a := rng.randf_range(-1.2, 1.6)
		var root := Vector3((s - 0.5) * LOG_LENGTH, LOG_RADIUS * 0.85, 0.0) + Vector3(0.0, sin(a), cos(a)) * LOG_RADIUS * 0.7
		var dir := Vector3(rng.randf_range(-0.3, 0.3), sin(a), cos(a)).normalized()
		mb.add_tube(PackedVector3Array([root, root + dir * rng.randf_range(0.3, 0.9)]), PackedFloat32Array([0.06, 0.012]), 3)
	return mb.commit()
