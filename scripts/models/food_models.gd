class_name FoodModels
extends RefCounted
## Procedural food items (contract §7.5): an apple, an opened can of beans and
## a field ration bar in a torn pouch. Origin at the bottom centre, Y up, items
## resting as they would on the ground (the ration lies flat, its open end
## towards +X).
##
## Every item also has an eaten state: [method set_bites] shows bite marks on
## the apple, lowers the beans in the can and shortens the ration bar. Meshes
## are generated once per process and shared by all instances.

const APPLE := &"apple"
const CANNED_BEANS := &"canned_beans"
const RATION := &"ration"
## Bites after which an item is finished.
const MAX_BITES := 3

const _APPLE_PROFILE: Array[Vector2] = [
	Vector2(0.0, 0.0065), Vector2(0.006, 0.005), Vector2(0.013, 0.0012), Vector2(0.02, 0.0),
	Vector2(0.029, 0.0045), Vector2(0.036, 0.013), Vector2(0.0405, 0.026), Vector2(0.0415, 0.038),
	Vector2(0.0395, 0.05), Vector2(0.034, 0.061), Vector2(0.025, 0.07), Vector2(0.015, 0.0745),
	Vector2(0.008, 0.0725), Vector2(0.003, 0.067), Vector2(0.0, 0.064)]
## Bite centres (apple space), radii and vertical squash of the three bites.
const _APPLE_BITES: Array[Vector4] = [
	Vector4(0.0, 0.042, 0.048, 0.022), Vector4(0.039, 0.052, 0.03, 0.02),
	Vector4(-0.036, 0.03, 0.031, 0.021)]
const _CAN_RADIUS := 0.037
const _CAN_HEIGHT := 0.11
const _CAN_INNER := 0.0352
const _BEANS_FULL := 0.092
const _BEAN_LEVELS: Array[float] = [0.092, 0.071, 0.05, 0.03]
const _POUCH_LENGTH := 0.18
const _POUCH_WIDTH := 0.06
const _POUCH_THICK := 0.015
const _BAR_OUT := 0.035


## Builds the food item [param food_id] (&"apple", &"canned_beans", &"ration").
static func build(food_id: StringName) -> Node3D:
	var root := Node3D.new()
	root.set_meta(&"food_id", food_id)
	root.set_meta(&"bites", 0)
	match food_id:
		APPLE:
			root.name = "Apple"
			_add_mesh(root, "Mesh", _apple_mesh(0))
		CANNED_BEANS:
			root.name = "CannedBeans"
			_add_mesh(root, "Can", _can_mesh())
			_add_mesh(root, "Beans", _beans_mesh())
		RATION:
			root.name = "Ration"
			_add_mesh(root, "Pouch", _pouch_mesh(0))
			_add_mesh(root, "Bar", _bar_mesh(0))
		_:
			push_error("FoodModels: unknown food id %s" % food_id)
	return root


## Shows [param food] (built by [method build]) after [param bites] bites
## (0 = untouched … [constant MAX_BITES] = finished).
static func set_bites(food: Node3D, bites: int) -> void:
	var b := clampi(bites, 0, MAX_BITES)
	food.set_meta(&"bites", b)
	var id: StringName = food.get_meta(&"food_id", &"")
	match id:
		APPLE:
			var apple: MeshInstance3D = food.get_node(^"Mesh")
			apple.mesh = _apple_mesh(b)
		CANNED_BEANS:
			var beans: Node3D = food.get_node(^"Beans")
			beans.position.y = _BEAN_LEVELS[b] - _BEANS_FULL
		RATION:
			var pouch: MeshInstance3D = food.get_node(^"Pouch")
			pouch.mesh = _pouch_mesh(b)
			var bar: MeshInstance3D = food.get_node(^"Bar")
			bar.mesh = _bar_mesh(b)


## Number of bites shown by [param food].
static func get_bites(food: Node3D) -> int:
	return food.get_meta(&"bites", 0)


## Point (item space) that is brought to the mouth for the next bite after
## [param bites] bites.
static func get_bite_point(food_id: StringName, bites: int) -> Vector3:
	var b := clampi(bites, 0, MAX_BITES - 1)
	match food_id:
		APPLE:
			var c := _APPLE_BITES[b]
			var dir := Vector3(c.x, 0.0, c.z).normalized()
			return Vector3(dir.x * 0.04, c.y, dir.z * 0.04)
		CANNED_BEANS:
			return Vector3(0.0, _CAN_HEIGHT, 0.0)
		RATION:
			return Vector3(_bar_end(b), _POUCH_THICK, 0.0)
	return Vector3.ZERO


## A few loose beans (origin at their centre) that fall out of the tilted can.
static func build_spill() -> Node3D:
	var root := Node3D.new()
	root.name = "Spill"
	var mesh: ArrayMesh = ModelCache.fetch(&"food_spill")
	if mesh == null:
		mesh = ArrayMesh.new()
		var s := ModelSurface.new()
		var spots: Array[Vector3] = [Vector3(0.0, 0.0, 0.0), Vector3(0.009, 0.002, 0.004),
			Vector3(-0.007, 0.003, 0.006), Vector3(0.002, 0.004, -0.008), Vector3(-0.004, -0.003, -0.002)]
		for k in spots.size():
			var basis := Basis(Vector3.UP, float(k) * 1.3) * Basis(Vector3.RIGHT, 0.4 * float(k))
			var g := ModelShapes.ellipsoid(Vector3(0.0045, 0.0032, 0.0075), 4, 6, Transform3D(basis, spots[k]))
			g.colors.fill(Color(1.0, 0.0, 0.6 if k % 2 == 0 else 0.2))
			g.emit(s)
		s.commit(mesh, ModelMaterials.get_material(&"beans"), "beans")
		ModelCache.store(&"food_spill", mesh)
	_add_mesh(root, "Mesh", mesh)
	return root


static func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	parent.add_child(mi)
	return mi


# --- Apple ----------------------------------------------------------------------------

static func _apple_mesh(bites: int) -> ArrayMesh:
	var key := StringName("food_apple_%d" % bites)
	var mesh: ArrayMesh = ModelCache.fetch(key)
	if mesh != null:
		return mesh
	var keys := PackedVector3Array()
	for p in _APPLE_PROFILE:
		keys.append(Vector3(p.x, p.y, 0.0))
	var path := ModelPath.new(keys, 6)
	var rows := 23
	var prof := PackedVector2Array()
	for r in rows:
		var q := path.position_at(path.total_length() * float(r) / float(rows - 1))
		prof.append(Vector2(maxf(q.x, 0.0), q.y))
	prof[0] = Vector2(0.0, _APPLE_PROFILE[0].y)
	prof[rows - 1] = Vector2(0.0, _APPLE_PROFILE[_APPLE_PROFILE.size() - 1].y)
	var cols := 28
	var grid := ModelShapes.lathe(prof, cols)
	for r in rows:
		var y := prof[r].y
		var rad := prof[r].x
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var i := grid.index(r, c)
			# Five lobes at the bottom, a slight lean and an uneven shoulder.
			var lobe := 0.035 * cos(5.0 * th) * ModelPath.bump(y, 0.012, 0.012) \
					+ 0.018 * cos(5.0 * th + 0.6) * ModelPath.bump(y, 0.068, 0.006)
			var lean := 0.025 * sin(th + 1.3) * (y / 0.075)
			var p := grid.positions[i]
			grid.positions[i] = Vector3(p.x * (1.0 + lobe + lean), p.y, p.z * (1.0 + lobe + lean))
			var cavity := ModelPath.sstep(0.014, 0.004, rad) * (1.0 if y > 0.05 or y < 0.012 else 0.0)
			var red := 0.82 + 0.15 * cos(th - 0.8) - 0.45 * ModelPath.sstep(0.022, 0.008, rad) * ModelPath.sstep(0.05, 0.065, y)
			grid.colors[i] = Color(1.0 - 0.55 * cavity, clampf(red, 0.0, 1.0), 0.0)
	grid.bake_concavity(0.3, 60.0)
	for k in bites:
		_carve_bite(grid, _APPLE_BITES[k])
	var skin := ModelSurface.new()
	grid.emit(skin)
	mesh = ArrayMesh.new()
	skin.commit(mesh, ModelMaterials.get_material(&"apple"), "apple")
	var stem := ModelSurface.new()
	var stem_path := ModelPath.new(PackedVector3Array([Vector3(0.0, 0.062, 0.0),
		Vector3(0.001, 0.072, 0.0005), Vector3(0.0045, 0.083, 0.002)]), 6)
	var stem_len := stem_path.total_length()
	var sg := ModelShapes.sweep(stem_path, ModelShapes.cap_rows(stem_len, 0.006, 0.0015), 6, Vector3.BACK,
			func(s: float, _th: float) -> Vector2:
				var rr := (0.0024 - 0.0006 * s / stem_len) * ModelShapes.cap_factor(s, stem_len, 0.0015)
				return Vector2(rr, rr))
	sg.colors.fill(Color(0.45, 0.0, 0.0, 0.0))
	sg.emit(stem)
	stem.commit(mesh, ModelMaterials.get_material(&"ration_bar"), "stem")
	ModelCache.store(key, mesh)
	return mesh


## Pushes the apple surface out of the (vertically squashed) bite sphere and
## marks the exposed flesh. Tooth ridges scallop the rim.
static func _carve_bite(grid: ModelGrid, bite: Vector4) -> void:
	var dir := Vector3(bite.x, 0.0, bite.z).normalized()
	var center := Vector3(0.0, bite.y, 0.0) + dir * (0.0415 + 0.006)
	var radius := bite.w
	var squash := 1.3
	var side := Vector3.UP.cross(dir)
	for i in grid.positions.size():
		var d := grid.positions[i] - center
		var q := Vector3(d.x, d.y * squash, d.z)
		var ang := atan2(q.dot(side), q.y)
		var rr := radius * (1.0 - 0.06 * pow(absf(sin(ang * 4.5)), 3.0))
		var dist := q.length()
		if dist >= rr + 0.0015:
			continue
		var col := grid.colors[i]
		if dist < rr:
			q = q / maxf(dist, 1e-6) * rr
			grid.positions[i] = center + Vector3(q.x, q.y / squash, q.z)
			col.b = 1.0
			col.r = minf(col.r, 0.95)
		else:
			col.b = maxf(col.b, 0.35)
		grid.colors[i] = col


# --- Canned beans ---------------------------------------------------------------------

static func _can_mesh() -> ArrayMesh:
	var mesh: ArrayMesh = ModelCache.fetch(&"food_can")
	if mesh != null:
		return mesh
	var r := _CAN_RADIUS
	# Outside from the bottom pole, over the double seam, down the inside wall.
	var prof := PackedVector2Array([
		Vector2(0.0, 0.0045), Vector2(0.029, 0.0045), Vector2(0.0335, 0.0018), Vector2(0.0348, 0.0),
		Vector2(0.0364, 0.0018), Vector2(r + 0.0002, 0.0055), Vector2(r + 0.0004, 0.0085),
		Vector2(r - 0.0005, 0.0115), Vector2(r, 0.0145), Vector2(r + 0.0003, 0.016),
		Vector2(r + 0.0003, 0.055), Vector2(r + 0.0003, 0.095), Vector2(r - 0.0003, 0.0968),
		Vector2(r - 0.0001, 0.1), Vector2(r + 0.0003, 0.1035), Vector2(r + 0.0009, 0.107),
		Vector2(r + 0.0006, 0.1098), Vector2(r - 0.0012, _CAN_HEIGHT), Vector2(_CAN_INNER, 0.1075),
		Vector2(_CAN_INNER, 0.104), Vector2(_CAN_INNER + 0.0003, 0.012), Vector2(0.03, 0.0085),
		Vector2(0.0, 0.0085)])
	var cols := 24
	var grid := ModelShapes.lathe(prof, cols)
	for row in prof.size():
		var y := prof[row].y
		var outside := row <= 17
		var label := outside and y >= 0.0159 and y <= 0.0951
		var ao := 1.0
		if not outside:
			ao = 0.55 + 0.4 * ModelPath.sstep(0.02, 0.1, y)
		elif row <= 4:
			ao = 0.8
		for c in cols:
			grid.colors[grid.index(row, c)] = Color(ao, 1.0 if label else 0.0, 0.0)
		if label:
			grid.row_v[row] = (y - 0.016) / (0.095 - 0.016)
	grid.u_length = 1.0
	var s := ModelSurface.new()
	grid.emit(s)
	# Lid: cut most of the way round and bent back on its hinge (-Z side).
	var lid_prof := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.026, 0.0), Vector2(0.0318, 0.0008),
		Vector2(0.0336, 0.0016), Vector2(0.0318, 0.0024), Vector2(0.026, 0.0012), Vector2(0.0, 0.0012)])
	var hinge := Vector3(0.0, 0.1075, -0.0325)
	var lid_basis := Basis(Vector3.RIGHT, deg_to_rad(-112.0)) * Basis(Vector3.FORWARD, 0.06)
	var lid_xform := Transform3D(lid_basis, hinge) * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0325))
	var lid := ModelShapes.lathe(lid_prof, cols, lid_xform)
	for i in lid.positions.size():
		# A slight dish where the opener bent it.
		var local := lid_xform.affine_inverse() * lid.positions[i]
		local.y += 0.004 * (1.0 - Vector2(local.x, local.z).length_squared() / (0.034 * 0.034))
		lid.positions[i] = lid_xform * local
	lid.colors.fill(Color(0.9, 0.0, 0.0))
	lid.emit(s)
	mesh = ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"can"), "can")
	ModelCache.store(&"food_can", mesh)
	return mesh


static func _beans_mesh() -> ArrayMesh:
	var mesh: ArrayMesh = ModelCache.fetch(&"food_beans")
	if mesh != null:
		return mesh
	var lumps := FastNoiseLite.new()
	lumps.noise_type = FastNoiseLite.TYPE_CELLULAR
	lumps.frequency = 95.0
	lumps.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	lumps.seed = 77
	var rings := PackedFloat32Array([0.0, 0.006, 0.012, 0.018, 0.024, 0.029, 0.0335, _CAN_INNER])
	var cols := 24
	var grid := ModelGrid.new(rings.size(), cols, true)
	for r in rings.size():
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var x := sin(th) * rings[r]
			var z := cos(th) * rings[r]
			var bump := 1.0 - clampf(lumps.get_noise_2d(x, z) * 0.5 + 0.5, 0.0, 1.0)
			var wall := ModelPath.sstep(0.03, _CAN_INNER, rings[r])
			var y := _BEANS_FULL + 0.004 * bump * (1.0 - wall) + 0.002 * wall
			grid.positions[grid.index(r, c)] = Vector3(x, y, z)
			grid.colors[grid.index(r, c)] = Color(0.75 + 0.25 * bump, 0.0, clampf(bump * 1.4 - 0.4, 0.0, 1.0))
		grid.row_v[r] = rings[r]
	grid.u_length = TAU * _CAN_INNER
	var s := ModelSurface.new()
	grid.emit(s, true)
	mesh = ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"beans"), "beans")
	ModelCache.store(&"food_beans", mesh)
	return mesh


# --- Ration ---------------------------------------------------------------------------

## X of the open pouch end after [param bites] bites.
static func _pouch_end(bites: int) -> float:
	return -_POUCH_LENGTH * 0.5 + _POUCH_LENGTH - 0.035 * float(bites)


## X of the bar's (bitten) end after [param bites] bites.
static func _bar_end(bites: int) -> float:
	return _pouch_end(bites) + _BAR_OUT


static func _pouch_mesh(bites: int) -> ArrayMesh:
	var key := StringName("food_pouch_%d" % bites)
	var mesh: ArrayMesh = ModelCache.fetch(key)
	if mesh != null:
		return mesh
	var x0 := -_POUCH_LENGTH * 0.5
	var x1 := _pouch_end(bites)
	var xs := PackedFloat32Array([x0, x0 + 0.004, x0 + 0.012, x0 + 0.02])
	var n := maxi(2, ceili((x1 - 0.012 - (x0 + 0.02)) / 0.03))
	for k in range(1, n + 1):
		xs.append(x0 + 0.02 + (x1 - 0.012 - (x0 + 0.02)) * float(k) / float(n))
	xs.append_array(PackedFloat32Array([x1 - 0.004, x1]))
	var cols := 20
	var outer := _pouch_grid(xs, cols, 0.0)
	var s := ModelSurface.new()
	outer.emit(s)
	# Inside of the torn mouth, visible around the bar.
	var mouth := _pouch_grid(PackedFloat32Array([x1 - 0.03, x1 - 0.012, x1 - 0.004, x1]), cols, 0.0008)
	mouth.colors.fill(Color(0.45, 0.0, 0.0, 0.0))
	mouth.emit(s, true)
	mesh = ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"pouch"), "pouch")
	ModelCache.store(key, mesh)
	return mesh


## Pillow-shaped pouch section swept along X (heat seal at -X, torn open at the
## last row), inset by [param inset].
static func _pouch_grid(xs: PackedFloat32Array, cols: int, inset: float) -> ModelGrid:
	var grid := ModelGrid.new(xs.size(), cols, true)
	var x0 := -_POUCH_LENGTH * 0.5
	var x_last := xs[xs.size() - 1]
	for r in xs.size():
		var x := xs[r]
		var seal := ModelPath.sstep(x0 + 0.02, x0 + 0.01, x)
		var thick := lerpf(_POUCH_THICK - inset, 0.0009, seal) * (1.0 + 0.08 * ModelPath.sstep(x_last - 0.02, x_last, x))
		var width := _POUCH_WIDTH - inset + 0.002 * seal
		for c in cols:
			var th := PI + TAU * float(c) / float(cols)
			var cs := cos(th)
			var sn := sin(th)
			var y := _POUCH_THICK + thick * signf(cs) * pow(absf(cs), 0.8)
			var z := width * signf(sn) * pow(absf(sn), 0.45)
			var px := x
			if r == xs.size() - 1:
				px += 0.0035 * sin(float(c) * 2.7) + 0.002 * sin(float(c) * 7.3)
			if x <= x0 + 0.0001:
				px += 0.0012 * sin(float(c) * 3.1)
			grid.positions[grid.index(r, c)] = Vector3(px, y, z)
			var top := ModelPath.sstep(0.55, 0.8, cs)
			var crease := 1.0 - 0.25 * pow(absf(sn), 6.0) - 0.2 * seal
			grid.colors[grid.index(r, c)] = Color(crease, 0.0, 0.0, top * (1.0 - seal))
		grid.row_v[r] = x
	grid.u_length = 4.0 * _POUCH_WIDTH
	grid.u_offset = -grid.u_length * 0.5
	return grid


static func _bar_mesh(bites: int) -> ArrayMesh:
	var key := StringName("food_bar_%d" % bites)
	var mesh: ArrayMesh = ModelCache.fetch(key)
	if mesh != null:
		return mesh
	var x0 := -_POUCH_LENGTH * 0.5 + 0.03
	var x1 := _bar_end(bites)
	var hw := 0.05
	var ht := 0.0105
	var rows := PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 0.88, 0.95, 1.0])
	var cols := 20
	var grid := ModelGrid.new(rows.size() + 1, cols, true)
	for r in rows.size():
		for c in cols:
			var th := PI + TAU * float(c) / float(cols)
			var cs := cos(th)
			var sn := sin(th)
			var y := _POUCH_THICK + ht * signf(cs) * pow(absf(cs), 0.35)
			var z := hw * signf(sn) * pow(absf(sn), 0.3)
			var end := x1
			if bites > 0:
				end -= 0.006 * absf(sin(z * 95.0 + float(bites))) + 0.01 * pow(absf(z) / hw, 2.0) \
						+ 0.0025 * absf(sin(z * 260.0))
			var t := rows[r]
			var x := lerpf(x0, end, t)
			# Round the end edge.
			var edge := ModelPath.sstep(0.88, 1.0, t)
			var shrink := 1.0 - 0.12 * edge
			grid.positions[grid.index(r, c)] = Vector3(x, _POUCH_THICK + (y - _POUCH_THICK) * shrink, z * shrink)
			var bitten := ModelPath.sstep(0.9, 1.0, t) * (1.0 if bites > 0 else 0.4)
			grid.colors[grid.index(r, c)] = Color(1.0, 0.0, bitten)
		grid.row_v[r] = lerpf(x0, x1, rows[r])
	# End cap collapsing onto the centre line.
	var last := rows.size()
	for c in cols:
		var p := grid.positions[grid.index(last - 1, c)]
		grid.positions[grid.index(last, c)] = Vector3(p.x + 0.0012, _POUCH_THICK, 0.0)
		grid.colors[grid.index(last, c)] = Color(0.95, 0.0, 1.0 if bites > 0 else 0.4)
	grid.row_v[last] = x1 + 0.03
	grid.u_length = 0.12
	var s := ModelSurface.new()
	grid.emit(s)
	mesh = ArrayMesh.new()
	s.commit(mesh, ModelMaterials.get_material(&"ration_bar"), "bar")
	ModelCache.store(key, mesh)
	return mesh
