class_name ModelSoldierBuilder
extends RefCounted
## Builds the soldier's rig and skinned mesh: woodland fatigues, plate carrier
## with pouches, belt and holster, boots, gloves, balaclava and a helmet with
## flipped-down night-vision goggles.
##
## Model space: feet on the ground at the origin, facing -Z, +X is the
## soldier's right. Rest pose: standing, arms hanging slightly away from the
## body.

const SIDES: Array[String] = ["_r", "_l"]


## Creates the soldier rig (identity rest rotations).
static func make_rig() -> ModelRig:
	var rig := ModelRig.new()
	rig.add("hips", "", Vector3(0.0, 0.98, 0.02))
	rig.add("spine", "hips", Vector3(0.0, 1.1, 0.03))
	rig.add("chest", "spine", Vector3(0.0, 1.3, 0.02))
	rig.add("neck", "chest", Vector3(0.0, 1.52, 0.0))
	rig.add("head", "neck", Vector3(0.0, 1.62, -0.01))
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var sfx := SIDES[side]
		rig.add("clavicle" + sfx, "chest", Vector3(0.035 * sx, 1.47, 0.0))
		rig.add("upper_arm" + sfx, "clavicle" + sfx, Vector3(0.19 * sx, 1.45, 0.02))
		rig.add("forearm" + sfx, "upper_arm" + sfx, Vector3(0.245 * sx, 1.165, 0.045))
		rig.add("hand" + sfx, "forearm" + sfx, Vector3(0.285 * sx, 0.915, 0.0))
		rig.add("fingers" + sfx, "hand" + sfx, Vector3(0.297 * sx, 0.835, -0.005))
		rig.add("thumb" + sfx, "hand" + sfx, Vector3(0.272 * sx, 0.895, -0.028))
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var sfx := SIDES[side]
		rig.add("thigh" + sfx, "hips", Vector3(0.1 * sx, 0.93, 0.02))
		rig.add("shin" + sfx, "thigh" + sfx, Vector3(0.11 * sx, 0.5, 0.0))
		rig.add("foot" + sfx, "shin" + sfx, Vector3(0.12 * sx, 0.09, 0.04))
		rig.add("toes" + sfx, "foot" + sfx, Vector3(0.13 * sx, 0.03, -0.1))
	return rig


## Builds the skinned soldier mesh for [param rig].
static func build_mesh(rig: ModelRig) -> ArrayMesh:
	var camo := ModelSurface.new(true)
	var vest := ModelSurface.new(true)
	var boots := ModelSurface.new(true)
	var gloves := ModelSurface.new(true)
	var head := ModelSurface.new(true)
	var helmet := ModelSurface.new(true)
	var gear := ModelSurface.new(true)
	var lens := ModelSurface.new(true)
	var sw := ModelSkinWeights.new()
	_torso(camo, rig, sw)
	for side in 2:
		_arm(camo, rig, sw, side)
		_leg(camo, rig, sw, side)
		_boot(boots, rig, sw, side)
		_glove(gloves, rig, side)
	_vest(vest, rig)
	_belt(vest, rig)
	_head(head, rig)
	_helmet(helmet, gear, lens, rig)
	var mesh := ArrayMesh.new()
	camo.commit(mesh, ModelMaterials.get_material(&"camo"), "fatigues")
	vest.commit(mesh, ModelMaterials.get_material(&"vest"), "vest")
	boots.commit(mesh, ModelMaterials.get_material(&"boots"), "boots")
	gloves.commit(mesh, ModelMaterials.get_material(&"gloves"), "gloves")
	head.commit(mesh, ModelMaterials.get_material(&"balaclava"), "balaclava")
	helmet.commit(mesh, ModelMaterials.get_material(&"helmet"), "helmet")
	gear.commit(mesh, ModelMaterials.get_material(&"gear_black"), "gear")
	lens.commit(mesh, ModelMaterials.get_material(&"lens"), "lenses")
	return mesh


# --- Body ------------------------------------------------------------------------------

static func _torso(s: ModelSurface, rig: ModelRig, sw: ModelSkinWeights) -> void:
	# height, half width, half depth, centre z
	var keys: Array[Vector4] = [
		Vector4(0.8, 0.0, 0.0, 0.03), Vector4(0.83, 0.11, 0.09, 0.03), Vector4(0.87, 0.165, 0.115, 0.03),
		Vector4(0.95, 0.172, 0.118, 0.03), Vector4(1.05, 0.155, 0.11, 0.03), Vector4(1.16, 0.16, 0.115, 0.03),
		Vector4(1.28, 0.175, 0.125, 0.02), Vector4(1.39, 0.182, 0.12, 0.015), Vector4(1.46, 0.185, 0.105, 0.01),
		Vector4(1.505, 0.12, 0.085, 0.005), Vector4(1.53, 0.075, 0.068, 0.0), Vector4(1.575, 0.064, 0.062, 0.0)]
	var cols := 22
	var grid := ModelGrid.new(keys.size(), cols, true)
	var chain := PackedInt32Array([rig.bone("hips"), rig.bone("spine"), rig.bone("chest"), rig.bone("neck")])
	var joints := PackedFloat32Array([1.04, 1.2, 1.5])
	var blends := PackedFloat32Array([0.06, 0.08, 0.03])
	for r in keys.size():
		var k := keys[r]
		for c in cols:
			var th := TAU * float(c) / float(cols)
			# Front = -Z, side = -X (outward winding for rows going up).
			var x := -sin(th) * k.y
			var z := k.w - cos(th) * k.z
			# Shoulder blades and pecs.
			z += 0.012 * ModelPath.bump(k.x, 1.33, 0.06) * maxf(-cos(th), 0.0)
			var p := Vector3(x, k.x, z)
			var i := grid.index(r, c)
			grid.positions[i] = p
			sw.clear()
			sw.add_chain(k.x, chain, joints, blends)
			var ax := absf(x)
			var side := 0 if x >= 0.0 else 1
			var arm := ModelPath.sstep(0.1, 0.18, ax) * ModelPath.sstep(1.36, 1.46, k.x)
			var leg := ModelPath.sstep(0.97, 0.86, k.x) * ModelPath.sstep(0.02, 0.1, ax) * 0.6
			sw.scale_all(1.0 - arm - leg)
			sw.add(rig.bone("clavicle" + SIDES[side]), arm * 0.6)
			sw.add(rig.bone("upper_arm" + SIDES[side]), arm * 0.4)
			sw.add(rig.bone("thigh" + SIDES[side]), leg)
			sw.finish(chain[0])
			grid.set_skin(r, c, sw.ids, sw.w)
			grid.colors[i] = Color(1.0, 0.3 + 0.3 * ModelPath.sstep(1.0, 0.82, k.x), 0.0)
		grid.row_v[r] = k.x
	grid.u_length = 0.95
	grid.bake_concavity(0.4, 25.0)
	grid.emit(s)


static func _arm(s: ModelSurface, rig: ModelRig, sw: ModelSkinWeights, side: int) -> void:
	var sfx := SIDES[side]
	var sh := rig.joint("upper_arm" + sfx)
	var el := rig.joint("forearm" + sfx)
	var wr := rig.joint("hand" + sfx)
	var d0 := (el - sh).normalized()
	var path := ModelPath.new(PackedVector3Array([sh - d0 * 0.05 + Vector3(0.0, 0.015, 0.0), sh, el,
		wr + (wr - el).normalized() * 0.012]), 6)
	var kl := path.key_lengths
	var total := path.total_length()
	var rows := PackedFloat32Array([0.0, 0.025, kl[1], kl[1] + 0.05, kl[1] + 0.11, kl[1] + 0.17,
		kl[2] - 0.05, kl[2] - 0.02, kl[2], kl[2] + 0.03, kl[2] + 0.07, kl[2] + 0.12, kl[2] + 0.17,
		total - 0.035, total - 0.013, total - 0.004, total])
	var shoulder_end := kl[1]
	var elbow := kl[2]
	var grid := ModelShapes.sweep(path, rows, 12, Vector3.FORWARD, func(sv: float, th: float) -> Vector2:
		var rr := ModelPath.profile(PackedFloat32Array([0.0, shoulder_end, shoulder_end + 0.12, elbow, elbow + 0.07, total - 0.035, total - 0.012, total]),
			PackedFloat32Array([0.058, 0.068, 0.06, 0.053, 0.056, 0.047, 0.049, 0.031]), sv)
		# Baggy folds.
		rr += 0.003 * sin(th * 3.0 + sv * 31.0) + 0.002 * sin(th * 5.0 - sv * 47.0)
		return Vector2(rr * 0.95, rr))
	var chain := PackedInt32Array([rig.bone("clavicle" + sfx), rig.bone("upper_arm" + sfx),
		rig.bone("forearm" + sfx), rig.bone("hand" + sfx)])
	var joints := PackedFloat32Array([shoulder_end - 0.03, elbow, total - 0.012])
	var blends := PackedFloat32Array([0.04, 0.05, 0.02])
	for r in rows.size():
		sw.clear()
		sw.add_chain(rows[r], chain, joints, blends)
		sw.finish(chain[1])
		for c in grid.cols:
			grid.set_skin(r, c, sw.ids, sw.w)
			grid.colors[grid.index(r, c)] = Color(0.85 if r >= rows.size() - 2 else 1.0, 0.35, 0.0)
	grid.bake_concavity(0.4, 30.0)
	grid.emit(s)


static func _leg(s: ModelSurface, rig: ModelRig, sw: ModelSkinWeights, side: int) -> void:
	var sfx := SIDES[side]
	var sx := 1.0 if side == 0 else -1.0
	var hip := rig.joint("thigh" + sfx)
	var knee := rig.joint("shin" + sfx)
	var ankle := rig.joint("foot" + sfx)
	var path := ModelPath.new(PackedVector3Array([hip + Vector3(-0.02 * sx, 0.08, 0.0), hip, knee,
		ankle + Vector3(0.0, 0.1, 0.0)]), 6)
	var kl := path.key_lengths
	var total := path.total_length()
	var rows := PackedFloat32Array()
	var n := 18
	for k in n + 1:
		rows.append(total * float(k) / float(n))
	var hip_s := kl[1]
	var knee_s := kl[2]
	var grid := ModelShapes.sweep(path, rows, 12, Vector3.FORWARD, func(sv: float, th: float) -> Vector2:
		var rr := ModelPath.profile(PackedFloat32Array([0.0, hip_s, hip_s + 0.15, knee_s - 0.02, knee_s + 0.1, total - 0.06, total]),
			PackedFloat32Array([0.1, 0.097, 0.088, 0.068, 0.07, 0.064, 0.066]), sv)
		# Cargo pocket on the outer thigh, knee bulge, folds.
		var outer := maxf(sin(th) * sx, 0.0)
		rr += 0.014 * outer * outer * ModelPath.bump(sv, hip_s + 0.2, 0.06)
		rr += 0.006 * maxf(cos(th), 0.0) * ModelPath.bump(sv, knee_s, 0.03)
		rr += 0.003 * sin(th * 4.0 + sv * 37.0)
		return Vector2(rr, rr * 0.97))
	var chain := PackedInt32Array([rig.bone("hips"), rig.bone("thigh" + sfx), rig.bone("shin" + sfx),
		rig.bone("foot" + sfx)])
	var joints := PackedFloat32Array([hip_s - 0.02, knee_s, total + 0.04])
	var blends := PackedFloat32Array([0.06, 0.05, 0.03])
	for r in rows.size():
		sw.clear()
		sw.add_chain(rows[r], chain, joints, blends)
		sw.finish(chain[1])
		for c in grid.cols:
			grid.set_skin(r, c, sw.ids, sw.w)
			grid.colors[grid.index(r, c)] = Color(1.0, 0.35 + 0.4 * ModelPath.sstep(total - 0.3, total, rows[r]), 0.0)
	grid.bake_concavity(0.4, 30.0)
	grid.emit(s)


static func _boot(s: ModelSurface, rig: ModelRig, sw: ModelSkinWeights, side: int) -> void:
	var sfx := SIDES[side]
	var ankle := rig.joint("foot" + sfx)
	var foot := rig.bone("foot" + sfx)
	var shin := rig.bone("shin" + sfx)
	# Foot: rows from the heel to the toe along -Z; flat sole on the ground.
	var ts := PackedFloat32Array([0.0, 0.04, 0.12, 0.25, 0.4, 0.55, 0.7, 0.8, 0.88, 0.94, 0.98, 1.0])
	var cols := 12
	var grid := ModelGrid.new(ts.size(), cols, true)
	var z0 := ankle.z + 0.075
	var z1 := ankle.z - 0.2
	for r in ts.size():
		var t := ts[r]
		var w := ModelPath.profile(PackedFloat32Array([0.0, 0.08, 0.4, 0.7, 0.9, 1.0]),
			PackedFloat32Array([0.036, 0.043, 0.048, 0.052, 0.045, 0.03]), t)
		var h := ModelPath.profile(PackedFloat32Array([0.0, 0.1, 0.4, 0.7, 0.9, 1.0]),
			PackedFloat32Array([0.12, 0.13, 0.105, 0.075, 0.06, 0.045]), t)
		var cap := minf(ModelPath.sstep(0.0, 0.04, t), ModelPath.sstep(1.0, 0.94, t))
		var roundness := sqrt(maxf(cap, 0.0))
		var cx := ankle.x + 0.006 * t * (1.0 if side == 0 else -1.0)
		var yc := h * 0.5
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var sn := sin(th)
			var cs := cos(th)
			var x := cx + w * roundness * signf(sn) * pow(absf(sn), 0.6)
			var y := yc + h * 0.5 * pow(cs, 0.8) if cs >= 0.0 else yc - yc * pow(-cs, 0.22)
			y = lerpf(yc, y, maxf(roundness, 0.35))
			var z := lerpf(z0, z1, t)
			grid.positions[grid.index(r, c)] = Vector3(x, maxf(y, 0.0), z)
			var sole := ModelPath.sstep(-0.55, -0.85, cs)
			grid.colors[grid.index(r, c)] = Color(1.0 - 0.45 * sole, 0.0, 0.0)
		grid.row_v[r] = lerpf(0.0, 0.275, t)
	grid.u_length = 0.32
	grid.set_rigid_bone(foot)
	grid.bake_concavity(0.3, 40.0)
	grid.emit(s)
	# Shaft around the ankle, bending with the shin above.
	var prof := PackedVector2Array([Vector2(0.056, 0.0), Vector2(0.058, 0.08), Vector2(0.06, 0.15),
		Vector2(0.064, 0.175), Vector2(0.061, 0.19)])
	var shaft := ModelShapes.lathe(prof, cols, Transform3D(Basis.IDENTITY, Vector3(ankle.x, 0.05, ankle.z - 0.005)))
	for r in prof.size():
		sw.clear()
		var t := ModelPath.sstep(0.03, 0.17, prof[r].y)
		sw.blend(foot, shin, t)
		sw.finish(foot)
		for c in cols:
			shaft.set_skin(r, c, sw.ids, sw.w)
	shaft.emit(s)


static func _glove(s: ModelSurface, rig: ModelRig, side: int) -> void:
	var sfx := SIDES[side]
	var sx := 1.0 if side == 0 else -1.0
	var wrist := rig.joint("hand" + sfx)
	var knuckle := rig.joint("fingers" + sfx)
	var dir := (knuckle - wrist).normalized()
	var basis := ModelShapes.basis_y(dir, Vector3.BACK)
	s.rigid_bone = rig.bone("hand" + sfx)
	ModelShapes.rounded_box(s, Transform3D(basis, (wrist + knuckle) * 0.5 + Vector3(0.0, 0.004, 0.0)),
			Vector3(0.016, 0.05, 0.043), 0.012)
	# Gauntlet cuff tucked into the sleeve.
	var cuff := ModelShapes.rod(wrist + dir * 0.012, wrist - dir * 0.05, 0.036, 10, false)
	cuff.set_rigid_bone(rig.bone("hand" + sfx))
	cuff.emit(s)
	var fingers := rig.bone("fingers" + sfx)
	var offsets := PackedFloat32Array([-0.03, -0.01, 0.01, 0.028])
	var lengths := PackedFloat32Array([0.08, 0.088, 0.083, 0.068])
	for f in 4:
		var base := knuckle + basis.z * offsets[f] - dir * 0.012
		var g := _digit(base, dir, lengths[f], 0.0105 - 0.0005 * float(f))
		g.set_rigid_bone(fingers)
		g.emit(s)
	var tb := rig.joint("thumb" + sfx)
	var tdir := Vector3(0.12 * sx, -0.55, -0.83).normalized()
	var thumb := _digit(tb - tdir * 0.01, tdir, 0.072, 0.012)
	thumb.set_rigid_bone(rig.bone("thumb" + sfx))
	thumb.emit(s)


## A gloved finger: a tube open at the (hidden) base with a rounded tip.
static func _digit(base: Vector3, dir: Vector3, length: float, radius: float) -> ModelGrid:
	var prof := PackedVector2Array([Vector2(radius, 0.0), Vector2(radius, length - radius * 0.5),
		Vector2(radius * 0.62, length - radius * 0.08), Vector2(0.0, length)])
	return ModelShapes.lathe(prof, 6, Transform3D(ModelShapes.basis_y(dir, Vector3.BACK), base))


static func _head(s: ModelSurface, rig: ModelRig) -> void:
	var prof := PackedVector2Array([Vector2(0.05, 1.49), Vector2(0.055, 1.55), Vector2(0.064, 1.6),
		Vector2(0.082, 1.655), Vector2(0.09, 1.71), Vector2(0.085, 1.76), Vector2(0.066, 1.795),
		Vector2(0.036, 1.812), Vector2(0.0, 1.817)])
	var cols := 14
	var grid := ModelShapes.lathe(prof, cols, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.01)))
	var head := rig.bone("head")
	var neck := rig.bone("neck")
	for r in prof.size():
		var y := prof[r].y
		for c in cols:
			var i := grid.index(r, c)
			var p := grid.positions[i]
			p.z = -0.01 + (p.z + 0.01) * 1.12
			# Nose, brow and chin on the face (-Z).
			var face := maxf(-(p.z + 0.01) / 0.1, 0.0)
			var mid := ModelPath.bump(p.x, 0.0, 0.018)
			p.z -= face * mid * (0.016 * ModelPath.bump(y, 1.675, 0.02) + 0.006 * ModelPath.bump(y, 1.61, 0.015))
			p.z -= face * 0.006 * ModelPath.bump(y, 1.715, 0.012)
			grid.positions[i] = p
			var w := ModelPath.sstep(1.56, 1.62, y)
			grid.set_skin(r, c, Vector4i(head, neck, 0, 0), Vector4(w, 1.0 - w, 0.0, 0.0))
			var eyes := face * ModelPath.bump(y, 1.7, 0.012) * (1.0 - mid)
			grid.colors[i] = Color(1.0 - 0.6 * eyes, 0.1, 0.0)
	grid.bake_concavity(0.4, 40.0)
	grid.emit(s)


static func _helmet(s: ModelSurface, gear: ModelSurface, lens: ModelSurface, rig: ModelRig) -> void:
	var head := rig.bone("head")
	var prof := PackedVector2Array([Vector2(0.094, 1.712), Vector2(0.101, 1.694), Vector2(0.109, 1.7),
		Vector2(0.113, 1.73), Vector2(0.108, 1.775), Vector2(0.089, 1.815), Vector2(0.055, 1.842),
		Vector2(0.0, 1.85)])
	var dome := ModelShapes.lathe(prof, 16, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0)))
	for i in dome.positions.size():
		var p := dome.positions[i]
		p.z *= 1.14
		# High-cut sides: the rim rises above the ears.
		var ear := ModelPath.bump(absf(p.x) / 0.11, 1.0, 0.25) * ModelPath.sstep(1.74, 1.69, p.y)
		p.y += 0.03 * ear
		dome.positions[i] = p
	dome.set_rigid_bone(head)
	dome.emit(s)
	s.rigid_bone = head
	gear.rigid_bone = head
	lens.rigid_bone = head
	# Rails, shroud, mount and counterweight battery pack.
	for sx: float in [1.0, -1.0]:
		ModelShapes.rounded_box(gear, Transform3D(Basis(Vector3.UP, 0.0), Vector3(0.112 * sx, 1.745, 0.0)),
				Vector3(0.007, 0.013, 0.06), 0.004, Color.WHITE, true)
	ModelShapes.rounded_box(gear, Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(0.0, 1.77, -0.128)),
			Vector3(0.026, 0.02, 0.009), 0.005)
	ModelShapes.rounded_box(gear, Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0.0, 1.735, -0.145)),
			Vector3(0.018, 0.035, 0.011), 0.005)
	ModelShapes.rounded_box(gear, Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3(0.0, 1.765, 0.14)),
			Vector3(0.042, 0.027, 0.018), 0.008)
	# Binocular night-vision goggles in front of the eyes.
	ModelShapes.rounded_box(gear, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.7, -0.145)),
			Vector3(0.045, 0.014, 0.016), 0.008)
	for sx: float in [1.0, -1.0]:
		var a := Vector3(0.033 * sx, 1.692, -0.14)
		var b := Vector3(0.033 * sx, 1.692, -0.205)
		var tube := ModelShapes.rod(a, b, 0.0175, 10, false)
		tube.set_rigid_bone(head)
		tube.emit(gear)
		var lens_prof := PackedVector2Array([Vector2(0.0, -0.003), Vector2(0.0145, 0.0), Vector2(0.0, 0.0)])
		var disc := ModelShapes.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.015, 0.0), Vector2(0.015, 0.002), Vector2(0.0, 0.004)]),
				10, Transform3D(ModelShapes.basis_y(Vector3.FORWARD, Vector3.UP), b + Vector3(0.0, 0.0, 0.004)))
		disc.set_rigid_bone(head)
		disc.emit(lens)
		var cap_disc := ModelShapes.lathe(lens_prof, 10, Transform3D(ModelShapes.basis_y(Vector3.BACK, Vector3.UP), a))
		cap_disc.set_rigid_bone(head)
		cap_disc.emit(gear)


# --- Gear -----------------------------------------------------------------------------

static func _vest(s: ModelSurface, rig: ModelRig) -> void:
	var chest := rig.bone("chest")
	s.rigid_bone = chest
	ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.RIGHT, 0.06), Vector3(0.0, 1.27, -0.142)),
			Vector3(0.135, 0.155, 0.03), 0.022)
	ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.RIGHT, -0.05), Vector3(0.0, 1.28, 0.15)),
			Vector3(0.135, 0.16, 0.028), 0.02)
	for sx: float in [1.0, -1.0]:
		ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.FORWARD, 0.22 * sx), Vector3(0.105 * sx, 1.465, 0.005)),
				Vector3(0.036, 0.012, 0.13), 0.008, Color(0.85, 0.3, 0.0))
	# Magazine pouches, admin pouch, radio.
	for k in 3:
		ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.RIGHT, 0.06), Vector3(-0.078 + 0.078 * float(k), 1.19, -0.19)),
				Vector3(0.033, 0.062, 0.022), 0.01, Color(0.9, 0.45, 0.0), true)
		ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.RIGHT, 0.06), Vector3(-0.078 + 0.078 * float(k), 1.245, -0.2)),
				Vector3(0.035, 0.012, 0.024), 0.006, Color(0.8, 0.5, 0.0), true)
	ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.RIGHT, 0.06), Vector3(0.0, 1.36, -0.182)),
			Vector3(0.085, 0.042, 0.016), 0.01, Color(0.9, 0.35, 0.0), true)
	ModelShapes.rounded_box(s, Transform3D(Basis.IDENTITY, Vector3(-0.175, 1.21, 0.0)),
			Vector3(0.026, 0.075, 0.042), 0.01, Color(0.85, 0.4, 0.0), true)
	# Cummerbund wrapping the sides.
	var band := ModelShapes.lathe(PackedVector2Array([Vector2(0.176, 1.1), Vector2(0.186, 1.115),
		Vector2(0.186, 1.23), Vector2(0.176, 1.245)]), 20, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.01)))
	for i in band.positions.size():
		var p := band.positions[i]
		p.z *= 0.8
		band.positions[i] = p
	band.set_rigid_bone(rig.bone("spine"))
	band.colors.fill(Color(0.9, 0.4, 0.0))
	band.emit(s)


static func _belt(s: ModelSurface, rig: ModelRig) -> void:
	var hips := rig.bone("hips")
	var band := ModelShapes.lathe(PackedVector2Array([Vector2(0.174, 0.945), Vector2(0.182, 0.955),
		Vector2(0.182, 0.998), Vector2(0.174, 1.008)]), 20, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.03)))
	for i in band.positions.size():
		var p := band.positions[i]
		p.z = 0.03 + (p.z - 0.03) * 0.72
		band.positions[i] = p
	band.set_rigid_bone(hips)
	band.colors.fill(Color(0.8, 0.5, 0.0))
	band.emit(s)
	s.rigid_bone = hips
	ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.UP, 0.5), Vector3(-0.13, 0.95, 0.12)),
			Vector3(0.04, 0.05, 0.025), 0.01, Color(0.85, 0.5, 0.0), true)
	ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.UP, -0.35), Vector3(0.12, 0.95, 0.13)),
			Vector3(0.05, 0.045, 0.028), 0.01, Color(0.85, 0.5, 0.0), true)
	# Drop-leg holster on the right thigh.
	s.rigid_bone = rig.bone("thigh_r")
	ModelShapes.rounded_box(s, Transform3D(Basis(Vector3.FORWARD, 0.05), Vector3(0.188, 0.8, 0.005)),
			Vector3(0.024, 0.085, 0.048), 0.012, Color(0.8, 0.45, 0.0), true)
	s.rigid_bone = 0
