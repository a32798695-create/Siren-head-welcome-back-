class_name WorldTreeMeshes
extends RefCounted
## Procedural conifer meshes, built once (fixed seeds) and cached statically.
##
## Living trees are a tapered, slightly bent bark trunk with dead branch stubs
## below the crown, topped by stacked "whorls": drooping skirts of needles whose
## outer edge alternates long branch tips and short notches, so silhouettes are
## jagged rather than cone-smooth. The near LOD has inner/mid/outer rings per
## whorl; the far LOD keeps the same whorl plan with fewer vertices so the
## silhouette matches when the MultiMesh cells switch. A third, very light
## horizon mesh (a sparse spruce) fills the forest between the preset's tree
## draw distance and the fog's opaque distance.
## All meshes are REFERENCE_HEIGHT tall; instances scale them to 18–30 m.
## Vertex data layout: see shaders/world/tree_common.gdshaderinc.

enum Variant { SPRUCE, TALL_PINE, SCRAGGLY, SNAG }

const VARIANT_COUNT := 4
const REFERENCE_HEIGHT := 22.0
const SAPLING_HEIGHT := 2.6

const _SHAPES: Array[Dictionary] = [
	{"crown_base": 0.3, "crown_radius": 3.1, "whorls": 12, "tips": 8, "droop": 0.42, "trunk_radius": 0.34, "irregular": 0.15, "seed": 101},
	{"crown_base": 0.48, "crown_radius": 2.5, "whorls": 10, "tips": 8, "droop": 0.3, "trunk_radius": 0.3, "irregular": 0.25, "seed": 202},
	{"crown_base": 0.42, "crown_radius": 2.8, "whorls": 9, "tips": 7, "droop": 0.5, "trunk_radius": 0.3, "irregular": 0.65, "seed": 303},
	{"trunk_radius": 0.33, "seed": 404},
]
const _SAPLING_SHAPE := {"crown_base": 0.06, "crown_radius": 0.95, "whorls": 6, "tips": 6, "droop": 0.35, "trunk_radius": 0.045, "irregular": 0.3, "seed": 505}

static var _near: Array[ArrayMesh] = []
static var _far: Array[ArrayMesh] = []
static var _horizon: ArrayMesh = null
static var _sapling: ArrayMesh = null


## Detailed mesh of a variant (Variant enum).
static func near_mesh(variant: int) -> ArrayMesh:
	_ensure_built()
	return _near[variant]


## Cheap silhouette-preserving mesh of a variant.
static func far_mesh(variant: int) -> ArrayMesh:
	_ensure_built()
	return _far[variant]


## Sparse spruce silhouette (~70 triangles) for trees deep in the fog.
static func horizon_mesh() -> ArrayMesh:
	_ensure_built()
	return _horizon


## Small young spruce for the undergrowth (SAPLING_HEIGHT tall).
static func sapling_mesh() -> ArrayMesh:
	_ensure_built()
	return _sapling


## Trunk radius near the ground at REFERENCE_HEIGHT (scale with the instance width).
static func trunk_radius(variant: int) -> float:
	return float(_SHAPES[variant]["trunk_radius"])


static func _ensure_built() -> void:
	if not _near.is_empty():
		return
	for v in VARIANT_COUNT:
		var shape: Dictionary = _SHAPES[v]
		if v == Variant.SNAG:
			var plan := _plan_snag(int(shape["seed"]))
			_near.append(_build_snag(plan, shape, true))
			_far.append(_build_snag(plan, shape, false))
		else:
			var plan := _plan_conifer(shape, REFERENCE_HEIGHT)
			_near.append(_build_conifer(plan, shape, REFERENCE_HEIGHT, true))
			_far.append(_build_conifer(plan, shape, REFERENCE_HEIGHT, false))
			if v == Variant.SPRUCE:
				_horizon = _build_horizon(plan, shape)
	var sapling_plan := _plan_conifer(_SAPLING_SHAPE, SAPLING_HEIGHT)
	_sapling = _build_conifer(sapling_plan, _SAPLING_SHAPE, SAPLING_HEIGHT, true)


# --- Living conifers -------------------------------------------------------------

## Random decisions shared by both LODs of one conifer.
static func _plan_conifer(shape: Dictionary, height: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(shape["seed"])
	var irregular: float = shape["irregular"]
	var whorl_count: int = shape["whorls"]
	var tips: int = shape["tips"]
	var crown_base: float = shape["crown_base"] * height
	var crown_radius: float = shape["crown_radius"] * height / REFERENCE_HEIGHT
	var lean_dir := rng.randf() * TAU
	var whorls: Array[Dictionary] = []
	for i in whorl_count:
		var t := float(i) / float(whorl_count - 1)
		var y := lerpf(crown_base, height * 0.93, pow(t, 0.92)) + rng.randf_range(-0.25, 0.25) * height / REFERENCE_HEIGHT
		var radius := crown_radius * pow(1.0 - t * 0.93, 0.9) * rng.randf_range(0.85, 1.12)
		var tip_scale := PackedFloat32Array()
		for k in tips:
			var a := TAU * float(k) / float(tips)
			var lopsided := 1.0 + irregular * 0.45 * cos(a - lean_dir)
			var broken := 0.55 if rng.randf() < irregular * 0.25 else 1.0
			tip_scale.append(rng.randf_range(0.8, 1.15) * lopsided * broken)
		whorls.append({
			"t": t, "y": y, "radius": radius, "rot": rng.randf() * TAU,
			"droop": float(shape["droop"]) * rng.randf_range(0.8, 1.2),
			"skip": i > 0 and i < whorl_count - 2 and rng.randf() < irregular * 0.3,
			"rand": rng.randf(), "tips": tip_scale,
		})
	var stubs: Array[Dictionary] = []
	var stub_count := rng.randi_range(6, 10) if height > 5.0 else 0
	for i in stub_count:
		stubs.append({"y": rng.randf_range(1.6, maxf(crown_base, 2.0)), "a": rng.randf() * TAU,
				"len": rng.randf_range(0.4, 1.3), "drop": rng.randf_range(-0.35, 0.1)})
	return {
		"height": height, "bend": Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * height / REFERENCE_HEIGHT,
		"whorls": whorls, "stubs": stubs,
	}


static func _trunk_center(plan: Dictionary, y: float) -> Vector3:
	var h: float = plan["height"]
	var bend: Vector2 = plan["bend"]
	var k := (y / h) * (y / h)
	return Vector3(bend.x * k, y, bend.y * k)


static func _trunk_radius_at(base_radius: float, height: float, y: float) -> float:
	var taper := pow(maxf(1.0 - y / height, 0.0), 0.9) * 0.93 + 0.07 * (1.0 - y / height)
	var flare := 1.0 + 0.45 * exp(-y / 0.6)
	return maxf(base_radius * taper * flare, base_radius * 0.06)


static func _build_conifer(plan: Dictionary, shape: Dictionary, height: float, near: bool) -> ArrayMesh:
	var mb := WorldMeshBuilder.new()
	var base_radius: float = float(shape["trunk_radius"]) * height / REFERENCE_HEIGHT
	var scale := height / REFERENCE_HEIGHT
	# Trunk.
	var ring_heights: PackedFloat32Array
	if near:
		ring_heights = PackedFloat32Array([0.0, 0.3, 1.0, 3.0, 7.0, 12.0, 17.0, 21.4])
	else:
		ring_heights = PackedFloat32Array([0.0, 1.5, float(shape["crown_base"]) * REFERENCE_HEIGHT, 21.0])
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for rh in ring_heights:
		var y := rh * scale
		path.append(_trunk_center(plan, y) - Vector3(0.0, 0.15 if rh == 0.0 else 0.0, 0.0))
		radii.append(_trunk_radius_at(base_radius, height, y))
	mb.color = Color(1.0, 0.55, 0.0, 0.0)
	mb.add_tube(path, radii, 7 if near else 5)
	# Dead branch stubs on the bare lower trunk.
	if near:
		mb.color = Color(0.8, 0.3, 0.75, 0.0)
		for stub: Dictionary in plan["stubs"]:
			var y: float = stub["y"]
			var a: float = stub["a"]
			var dir := Vector3(cos(a), float(stub["drop"]), sin(a)).normalized()
			var root := _trunk_center(plan, y) + Vector3(cos(a), 0.0, sin(a)) * _trunk_radius_at(base_radius, height, y) * 0.8
			var stub_len: float = float(stub["len"]) * scale
			mb.add_tube(PackedVector3Array([root, root + dir * stub_len]), PackedFloat32Array([0.035 * scale + 0.01, 0.006]), 3)
	# Needle whorls (the far LOD drops every other one and widens the rest).
	var tips_per_whorl: int = shape["tips"]
	var index := 0
	for whorl: Dictionary in plan["whorls"]:
		index += 1
		if bool(whorl["skip"]):
			continue
		if not near and index % 2 == 0 and float(whorl["t"]) < 0.9:
			continue
		var widen := 1.0 if near else 1.08
		_add_whorl(mb, _trunk_center(plan, float(whorl["y"])), float(whorl["radius"]) * widen, whorl, tips_per_whorl if near else maxi(tips_per_whorl - 2, 5), near)
	# Leader spike.
	var top := _trunk_center(plan, height * 0.93)
	mb.color = Color(0.9, 0.9, 0.5, 1.0)
	mb.add_tube(PackedVector3Array([top, top + Vector3(0.0, height * 0.075, 0.0)]), PackedFloat32Array([0.28 * scale, 0.01]), 5 if near else 4)
	return mb.commit()


## Horizon LOD: a four-sided trunk up to the crown and every third whorl
## (widened to keep the crown's mass) with five tips each; no leader.
static func _build_horizon(plan: Dictionary, shape: Dictionary) -> ArrayMesh:
	var mb := WorldMeshBuilder.new()
	var base_radius := float(shape["trunk_radius"])
	var crown_y := float(shape["crown_base"]) * REFERENCE_HEIGHT
	mb.color = Color(1.0, 0.55, 0.0, 0.0)
	mb.add_tube(PackedVector3Array([_trunk_center(plan, 0.0) - Vector3(0.0, 0.15, 0.0), _trunk_center(plan, crown_y)]),
			PackedFloat32Array([_trunk_radius_at(base_radius, REFERENCE_HEIGHT, 0.0), _trunk_radius_at(base_radius, REFERENCE_HEIGHT, crown_y)]), 4)
	var index := 0
	for whorl: Dictionary in plan["whorls"]:
		index += 1
		if bool(whorl["skip"]) or (index % 3 != 1 and float(whorl["t"]) < 0.9):
			continue
		_add_whorl(mb, _trunk_center(plan, float(whorl["y"])), float(whorl["radius"]) * 1.18, whorl, 5, false)
	return mb.commit()


static func _add_whorl(mb: WorldMeshBuilder, center: Vector3, radius: float, whorl: Dictionary, tips: int, near: bool) -> void:
	var t: float = whorl["t"]
	var rot: float = whorl["rot"]
	var droop: float = whorl["droop"] * radius
	var rand: float = whorl["rand"]
	var tip_scale: PackedFloat32Array = whorl["tips"]
	var shade := lerpf(0.6, 1.0, t)
	var lift := radius * 0.12
	var inner := PackedInt32Array()
	var mid := PackedInt32Array()
	var outer := PackedInt32Array()
	var arc := TAU * radius * 0.6
	for k in tips:
		var a := rot + TAU * float(k) / float(tips)
		var a_notch := a + PI / float(tips)
		var ts := tip_scale[k % tip_scale.size()]
		inner.append(_whorl_vertex(mb, center, a, radius * 0.1, lift, 0.0, Color(0.22 * shade, 0.0, rand, 1.0), arc * float(k) / float(tips)))
		if near:
			mid.append(_whorl_vertex(mb, center, a, radius * 0.55 * ts, lift * 0.6 - droop * 0.12, 0.45, Color(0.55 * shade, 0.35, rand, 1.0), arc * float(k) / float(tips)))
		outer.append(_whorl_vertex(mb, center, a, radius * ts, -droop * ts, 1.0, Color(shade, 1.0, rand, 1.0), arc * float(k) / float(tips)))
		outer.append(_whorl_vertex(mb, center, a_notch, radius * 0.62, -droop * 0.5, 0.8, Color(0.8 * shade, 0.75, rand, 1.0), arc * (float(k) + 0.5) / float(tips)))
	var up := Vector3.UP
	for k in tips:
		var k1 := (k + 1) % tips
		var tip0 := outer[k * 2]
		var notch := outer[k * 2 + 1]
		var tip1 := outer[k1 * 2]
		var ring := mid if near else inner
		if near:
			mb.add_quad_indices(inner[k], inner[k1], mid[k1], mid[k], up)
		_face_up(mb, ring[k], tip0, notch)
		_face_up(mb, ring[k], notch, ring[k1])
		_face_up(mb, ring[k1], notch, tip1)


static func _whorl_vertex(mb: WorldMeshBuilder, center: Vector3, angle: float, dist: float, dy: float, outward: float, color: Color, u: float) -> int:
	var radial := Vector3(cos(angle), 0.0, sin(angle))
	var n := (radial * (0.45 + outward * 0.35) + Vector3.UP * 0.6).normalized()
	var tangent := Vector3(-sin(angle), 0.0, cos(angle))
	var sign := 1.0 if n.cross(tangent).dot(radial) >= 0.0 else -1.0
	mb.color = color
	return mb.add_vertex(center + radial * dist + Vector3(0.0, dy, 0.0), n, tangent, sign, Vector2(u, dist))


## Adds a triangle wound so its front face looks up.
static func _face_up(mb: WorldMeshBuilder, a: int, b: int, c: int) -> void:
	var pa := mb.vertices[a]
	var g := (pa - mb.vertices[c]).cross(pa - mb.vertices[b])
	if g.y >= 0.0:
		mb.add_triangle(a, b, c)
	else:
		mb.add_triangle(a, c, b)


# --- Dead snag -----------------------------------------------------------------

static func _plan_snag(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var top := REFERENCE_HEIGHT * rng.randf_range(0.64, 0.76)
	var branches: Array[Dictionary] = []
	for i in 11:
		var y := rng.randf_range(REFERENCE_HEIGHT * 0.28, top - 0.6)
		var reach := lerpf(3.6, 1.2, y / top) * rng.randf_range(0.7, 1.15)
		branches.append({"y": y, "a": rng.randf() * TAU, "len": reach, "rise": rng.randf_range(-0.45, 0.55),
				"kink": rng.randf_range(-0.4, 0.4), "major": i < 5})
	var splinters := PackedFloat32Array()
	for i in 5:
		splinters.append(rng.randf_range(0.5, 1.6))
	return {"height": REFERENCE_HEIGHT, "top": top, "bend": Vector2(rng.randf_range(-0.7, 0.7), rng.randf_range(-0.7, 0.7)),
			"branches": branches, "splinters": splinters}


static func _build_snag(plan: Dictionary, shape: Dictionary, near: bool) -> ArrayMesh:
	var mb := WorldMeshBuilder.new()
	var base_radius: float = shape["trunk_radius"]
	var top: float = plan["top"]
	var heights := PackedFloat32Array([0.0, 0.3, 1.0, 3.0, 7.0, 11.0, top]) if near else PackedFloat32Array([0.0, 1.5, top * 0.6, top])
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for y in heights:
		path.append(_trunk_center(plan, y) - Vector3(0.0, 0.15 if y == 0.0 else 0.0, 0.0))
		radii.append(_trunk_radius_at(base_radius, REFERENCE_HEIGHT * 1.15, y))
	mb.color = Color(1.0, 0.8, 0.85, 0.0)
	mb.add_tube(path, radii, 7 if near else 5, not near)
	var top_center := _trunk_center(plan, top)
	var top_radius := _trunk_radius_at(base_radius, REFERENCE_HEIGHT * 1.15, top)
	if near:
		# Splintered break: thin shards standing up from the rim.
		var splinters: PackedFloat32Array = plan["splinters"]
		for i in splinters.size():
			var a := TAU * float(i) / float(splinters.size()) + 0.4
			var root := top_center + Vector3(cos(a), 0.0, sin(a)) * top_radius * 0.6
			mb.add_tube(PackedVector3Array([root, root + Vector3(cos(a) * 0.08, splinters[i], sin(a) * 0.08)]),
					PackedFloat32Array([top_radius * 0.45, 0.01]), 3)
	for branch: Dictionary in plan["branches"]:
		if not near and not bool(branch["major"]):
			continue
		var y: float = branch["y"]
		var a: float = branch["a"]
		var out := Vector3(cos(a), 0.0, sin(a))
		var root := _trunk_center(plan, y) + out * _trunk_radius_at(base_radius, REFERENCE_HEIGHT * 1.15, y) * 0.7
		var reach: float = branch["len"]
		var mid := root + (out + Vector3(0.0, float(branch["rise"]), 0.0)).normalized() * reach * 0.55
		var side := out.cross(Vector3.UP).normalized() * float(branch["kink"])
		var tip := mid + (out + side + Vector3(0.0, float(branch["rise"]) * 1.4, 0.0)).normalized() * reach * 0.45
		mb.add_tube(PackedVector3Array([root, mid, tip]), PackedFloat32Array([0.1, 0.05, 0.012]), 4 if near else 3)
	return mb.commit()
