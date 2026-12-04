class_name ModelSirenHeadBody
extends RefCounted
## Generates Siren Head's skinned flesh surface.
##
## The torso is lofted from horizontal (rib-following) rings with anatomical
## features (ribs, costal arch, sunken belly, hip crests, spine, shoulder
## blades, collarbones, tendons gripping the pole). Arms, legs, hands, fingers,
## feet and toes are tapered tubes swept along the rig's bone chains with
## knobby joints and bony ridges. Every vertex gets smooth 4-bone skinning and
## baked colour masks: r = cavity/AO, g = tone mottling, b = dust patches,
## a = keratin (claws and nails).

const RIB_START := 6.05
const RIB_PERIOD := 0.172
const RIB_TILT := 0.15

var _rig: ModelSirenHeadRig
var _surface: ModelSurface
var _sw := ModelSkinWeights.new()
var _lump := FastNoiseLite.new()
var _fibre := FastNoiseLite.new()
var _tone := FastNoiseLite.new()


func _init(rig: ModelSirenHeadRig, surface: ModelSurface) -> void:
	_rig = rig
	_surface = surface
	_lump.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_lump.frequency = 1.25
	_lump.fractal_octaves = 3
	_lump.seed = 77
	_fibre.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_fibre.frequency = 1.0
	_fibre.fractal_octaves = 2
	_fibre.seed = 91
	_tone.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_tone.frequency = 0.5
	_tone.fractal_octaves = 3
	_tone.seed = 13


## Appends the whole body to the surface.
func build() -> void:
	_build_torso()
	for side in 2:
		_build_arm(side)
		_build_palm(side)
		for finger in ModelSirenHeadRig.FINGERS:
			_build_finger(side, finger)
		_build_leg(side)
		_build_foot(side)
		for toe in 5:
			_build_toe(side, toe)


# --- Torso ----------------------------------------------------------------------

const _TY: PackedFloat32Array = [4.70, 4.76, 4.86, 5.00, 5.15, 5.30, 5.45, 5.62, 5.80, 5.95, 6.10, 6.30, 6.55, 6.85, 7.15, 7.40, 7.58, 7.70, 7.80, 7.90, 8.00, 8.10, 8.20, 8.32, 8.43]
const _TW: PackedFloat32Array = [0.00, 0.24, 0.41, 0.52, 0.57, 0.585, 0.48, 0.38, 0.315, 0.33, 0.40, 0.52, 0.60, 0.64, 0.65, 0.68, 0.82, 1.06, 1.10, 0.92, 0.60, 0.36, 0.22, 0.15, 0.125]
const _TDF: PackedFloat32Array = [0.00, 0.13, 0.22, 0.27, 0.28, 0.27, 0.22, 0.18, 0.15, 0.16, 0.22, 0.31, 0.37, 0.40, 0.40, 0.37, 0.33, 0.27, 0.22, 0.19, 0.17, 0.16, 0.14, 0.12, 0.115]
const _TDB: PackedFloat32Array = [0.00, 0.17, 0.27, 0.32, 0.33, 0.31, 0.27, 0.25, 0.24, 0.25, 0.28, 0.32, 0.35, 0.36, 0.36, 0.34, 0.31, 0.27, 0.24, 0.21, 0.19, 0.17, 0.15, 0.12, 0.115]
const _TZ: PackedFloat32Array = [0.03, 0.03, 0.03, 0.03, 0.03, 0.03, 0.04, 0.05, 0.06, 0.06, 0.06, 0.06, 0.05, 0.04, 0.04, 0.05, 0.06, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07]


func _torso_rows() -> PackedFloat32Array:
	var ys := PackedFloat32Array()
	var y := 4.70
	while y < 8.43 - 0.02:
		ys.append(y)
		var step := 0.07
		if y < 4.92:
			step = 0.04
		elif y < 5.5:
			step = 0.06
		elif y < RIB_START - 0.001:
			step = minf(0.07, RIB_START - y)
		elif y < 7.62:
			step = RIB_PERIOD * 0.25
		elif y < 8.05:
			step = 0.04
		else:
			step = 0.05
		y += step
	ys.append(8.43)
	return ys


func _build_torso() -> void:
	var ys := _torso_rows()
	var cols := 30
	var grid := ModelGrid.new(ys.size(), cols, true)
	var chain := PackedInt32Array([_rig.bone("hips"), _rig.bone("spine_1"), _rig.bone("spine_2"),
			_rig.bone("chest"), _rig.bone("neck")])
	var chain_joints := PackedFloat32Array([5.42, 6.05, 6.85, 7.93])
	var chain_blends := PackedFloat32Array([0.18, 0.2, 0.22, 0.1])
	var ribs := _rig.bone("ribs")
	var belly := _rig.bone("belly")
	var centers := PackedVector3Array()
	for r in ys.size():
		var y_p := ys[r]
		var tilt_zone := ModelPath.sstep(5.85, 6.1, y_p) * (1.0 - ModelPath.sstep(7.45, 7.7, y_p))
		centers.append(Vector3(0.0, y_p, ModelPath.profile(_TY, _TZ, y_p)))
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var ct := cos(th)
			var st := sin(th)
			var y_v := y_p + tilt_zone * RIB_TILT * (1.0 - ct) * 0.5
			var w := ModelPath.profile(_TY, _TW, y_v)
			var df := ModelPath.profile(_TY, _TDF, y_v)
			var db := ModelPath.profile(_TY, _TDB, y_v)
			var zc := ModelPath.profile(_TY, _TZ, y_v)
			var n := 2.2 + 0.5 * ModelPath.bump(y_v, 7.75, 0.12)
			var a := df if ct > 0.0 else db
			var radius := 0.0
			if a > 1e-4 and w > 1e-4:
				radius = pow(pow(absf(ct) / a, n) + pow(absf(st) / w, n), -1.0 / n)
			var xb := -radius * st
			var xf := absf(xb) / maxf(w, 1e-3)
			var feat := _torso_features(y_p, y_v, th, xf, xb, radius)
			var offset := feat.x
			var cav := feat.y
			var outward := Vector3(-st, 0.0, -ct)
			var base := Vector3(xb, y_v, zc - radius * ct)
			var amp := minf(1.0, radius / 0.2)
			offset += amp * (0.017 * _lump.get_noise_3d(base.x, base.y, base.z)
					+ 0.007 * _fibre.get_noise_2d(th * maxf(radius, 0.1) * 9.0, y_v * 1.1))
			var p := base + outward * offset
			grid.positions[grid.index(r, c)] = p
			grid.colors[grid.index(r, c)] = _tone_color(p, cav, 0.0)
			# Skinning: spine chain by height plus local influences.
			_sw.clear()
			_sw.add_chain(y_v, chain, chain_joints, chain_blends)
			var side_sfx := "_r" if xb > 0.0 else "_l"
			var w_clav := ModelPath.sstep(0.45, 0.92, absf(xb) / 1.1) * ModelPath.sstep(7.35, 7.62, y_v) \
					* (1.0 - ModelPath.sstep(7.95, 8.1, y_v))
			var w_arm := ModelPath.sstep(0.98, 1.14, absf(xb)) * ModelPath.sstep(7.5, 7.7, y_v) * 0.45
			var w_ribs := ModelPath.sstep(6.15, 6.4, y_v) * (1.0 - ModelPath.sstep(7.25, 7.5, y_v)) \
					* ModelPath.sstep(-0.5, 0.2, ct) * 0.85
			var w_belly := ModelPath.bump(y_v, 5.95, 0.25) * ModelPath.sstep(0.0, 0.5, ct) * 0.8
			var w_thigh := (1.0 - ModelPath.sstep(4.8, 5.08, y_v)) * ModelPath.sstep(0.12, 0.35, absf(xb)) * 0.55
			var extra := minf(w_clav + w_arm + w_ribs + w_belly + w_thigh, 0.92)
			var total := maxf(w_clav + w_arm + w_ribs + w_belly + w_thigh, 1e-5)
			_sw.scale_all(1.0 - extra)
			var k := extra / total
			_sw.add(_rig.bone("clavicle" + side_sfx), w_clav * k)
			_sw.add(_rig.bone("upper_arm" + side_sfx), w_arm * k)
			_sw.add(ribs, w_ribs * k)
			_sw.add(belly, w_belly * k)
			_sw.add(_rig.bone("thigh" + side_sfx), w_thigh * k)
			_sw.finish(chain[0])
			grid.set_skin(r, c, _sw.ids, _sw.w)
	grid.row_v = ys.duplicate()
	grid.u_length = 4.0
	grid.bake_concavity(0.55, 6.0)
	grid.emit(_surface)


## Returns (radial offset, cavity) for a torso vertex.
func _torso_features(y_p: float, y_v: float, th: float, xf: float, xb: float, radius: float) -> Vector2:
	var ct := cos(th)
	var st := sin(th)
	var ang := absf(wrapf(th, -PI, PI))
	var front := maxf(ct, 0.0)
	var d := 0.0
	var cav := 1.0
	# Costal arch: the lower edge of the ribcage rises to a point at the sternum.
	var arch_y := 6.12 + 0.42 * pow(front, 3.0)
	var above_arch := ModelPath.sstep(arch_y - 0.04, arch_y + 0.05, y_v)
	# Ribs: rows follow the rib contours, so the phase depends on the row only.
	var rib_zone := ModelPath.sstep(RIB_START - 0.02, RIB_START + 0.1, y_p) * (1.0 - ModelPath.sstep(7.42, 7.62, y_p))
	if rib_zone > 0.0:
		var phase := (y_p - RIB_START) / RIB_PERIOD
		var ridge := 0.5 - 0.5 * cos(TAU * phase)
		var side_w := 0.35 + 0.65 * ModelPath.sstep(-0.6, 0.3, ct)
		var sternum := 0.45 + 0.55 * ModelPath.sstep(0.05, 0.3, absf(st))
		var strength := rib_zone * side_w * above_arch
		d += 0.036 * strength * sternum * (ridge - 0.45)
		cav *= 1.0 - 0.6 * (1.0 - ridge) * strength
	# Sunken belly under the arch, deepest just below the ribs.
	var belly := ModelPath.bump(y_v, 5.95, 0.3) * pow(front, 1.4) * (1.0 - above_arch)
	d -= 0.065 * belly
	cav *= 1.0 - 0.4 * belly * ModelPath.sstep(5.7, 6.15, y_v)
	# Shadowed overhang right under the costal arch.
	cav *= 1.0 - 0.35 * ModelPath.bump(y_v, arch_y - 0.06, 0.06) * front
	# Sternum groove.
	d -= 0.016 * ModelPath.bump(ang, 0.0, 0.12) * ModelPath.sstep(6.5, 6.7, y_v) * (1.0 - ModelPath.sstep(7.5, 7.7, y_v))
	# Hip crests (anterior iliac spines) and the iliac crest ridge round the flank.
	d += 0.08 * ModelPath.bump(y_v, 5.27, 0.07) * ModelPath.bump(ang, 0.85, 0.3)
	var crest_y := 5.33 + 0.05 * (ang - 0.85)
	d += 0.035 * ModelPath.bump(y_v, crest_y, 0.05) * ModelPath.sstep(0.6, 1.0, ang) * (1.0 - ModelPath.sstep(2.3, 2.7, ang))
	cav *= 1.0 - 0.35 * ModelPath.bump(y_v, 5.45, 0.08) * ModelPath.bump(ang, 1.0, 0.5)
	# Groin creases where the thighs leave the pelvis.
	cav *= 1.0 - 0.4 * ModelPath.bump(y_v, 4.95, 0.1) * ModelPath.bump(ang, 0.7, 0.35)
	# Spine: vertebrae bumps between two wasted muscle grooves.
	var spine_zone := ModelPath.sstep(5.1, 5.3, y_v) * (1.0 - ModelPath.sstep(7.9, 8.05, y_v))
	if spine_zone > 0.0:
		var vert := 0.5 + 0.5 * cos(TAU * (y_v - 5.1) / 0.135)
		d += spine_zone * ModelPath.bump(ang, PI, 0.11) * (0.01 + 0.02 * vert)
		d -= spine_zone * 0.024 * ModelPath.bump(ang, PI - 0.32, 0.12)
		cav *= 1.0 - 0.4 * spine_zone * ModelPath.bump(ang, PI - 0.3, 0.13)
	# Shoulder blades with a sharp inner edge and the scapular spine.
	d += 0.055 * ModelPath.bump(y_v, 7.2, 0.24) * ModelPath.bump(ang, PI - 0.85, 0.3)
	cav *= 1.0 - 0.3 * ModelPath.bump(y_v, 7.15, 0.3) * ModelPath.bump(ang, PI - 0.48, 0.07)
	d += 0.03 * ModelPath.bump(y_v, 7.5 + 0.08 * xf, 0.04) * ModelPath.sstep(-0.2, -0.6, ct) * ModelPath.sstep(0.25, 0.5, xf)
	# Collarbones with hollows above them.
	var clav_y := 7.66 + 0.1 * xf
	var clav_front := ModelPath.sstep(-0.05, 0.4, ct)
	var clav_span := ModelPath.sstep(0.08, 0.2, xf) * (1.0 - ModelPath.sstep(0.86, 1.0, xf))
	d += 0.045 * ModelPath.bump(y_v, clav_y, 0.045) * clav_span * clav_front
	var hollow := ModelPath.bump(y_v, clav_y + 0.1, 0.045) * ModelPath.sstep(0.1, 0.25, xf) * (1.0 - ModelPath.sstep(0.6, 0.8, xf)) * clav_front
	d -= 0.03 * hollow
	cav *= 1.0 - 0.45 * hollow
	cav *= 1.0 - 0.3 * ModelPath.bump(y_v, clav_y - 0.07, 0.04) * clav_span * clav_front
	# Armpits: the sides of the upper ribcage sit in the shadow of the arms.
	cav *= 1.0 - 0.45 * ModelPath.bump(y_v, 7.3, 0.25) * ModelPath.sstep(0.7, 0.97, absf(st)) * (1.0 - ModelPath.sstep(0.75, 0.95, xf * absf(st)) * 0.0)
	# Crotch.
	cav *= lerpf(0.45, 1.0, ModelPath.sstep(4.72, 4.95, y_v))
	# Tendons gripping the base of the pole.
	var tz := ModelPath.sstep(7.92, 8.15, y_v)
	if tz > 0.0:
		var twist := th + (y_v - 8.0) * 1.6
		var cord := pow(maxf(cos(7.0 * twist + 0.9 * sin(3.0 * twist)), 0.0), 3.0)
		d += 0.03 * tz * cord * (1.0 - 0.5 * ModelPath.sstep(8.3, 8.43, y_v))
		cav *= 1.0 - 0.45 * tz * (1.0 - cord)
	cav *= lerpf(1.0, 0.5, ModelPath.sstep(8.2, 8.43, y_v))
	# Keep the very bottom and the lip around the pole closed.
	d *= ModelPath.sstep(0.02, 0.12, radius)
	if xb == 0.0:
		pass
	return Vector2(d, clampf(cav, 0.0, 1.0))


# --- Generic limb sweep -----------------------------------------------------------

## Sweeps a tube along [param path] with rows at the arc lengths [param rows].
## [param shape] is func(s: float, th: float) -> Vector4(front radius, side
## radius, radial offset, cavity). [param skin] is func(s: float, th: float) ->
## void and must fill [member _sw] (cleared beforehand). Vertices beyond arc
## length [param keratin_from] blend into claw/nail keratin.
func _sweep(path: ModelPath, rows: PackedFloat32Array, cols: int, front_ref: Vector3,
		shape: Callable, skin: Callable, keratin_from: float = 1e9, lump_amp: float = 0.012,
		floor_y: float = -1e9) -> void:
	var grid := ModelGrid.new(rows.size(), cols, true)
	var centers := PackedVector3Array()
	var circ := 0.0
	var fallback := 0
	for r in rows.size():
		var s := rows[r]
		var center := path.position_at(s)
		var frame := ModelPath.ring_frame(path.tangent_at(s), front_ref)
		centers.append(center)
		var ker := ModelPath.sstep(keratin_from - 0.012, keratin_from + 0.012, s)
		var ring_r := 0.0
		for c in cols:
			var th := TAU * float(c) / float(cols)
			var ct := cos(th)
			var st := sin(th)
			var sh: Vector4 = shape.call(s, th)
			var radial := frame.x * ct + frame.y * st
			var base := center + frame.x * (ct * sh.x) + frame.y * (st * sh.y)
			var rr := maxf(sh.x, sh.y)
			ring_r = maxf(ring_r, rr)
			var amp := lump_amp * minf(1.0, rr / 0.15) * (1.0 - ker)
			var offset := sh.z + amp * (_lump.get_noise_3d(base.x, base.y, base.z)
					+ 0.45 * _fibre.get_noise_2d(th * maxf(rr, 0.05) * 14.0, s * 1.3))
			var p := base + radial * offset
			if p.y < floor_y:
				p.y = floor_y + (p.y - floor_y) * 0.08
			grid.positions[grid.index(r, c)] = p
			grid.colors[grid.index(r, c)] = _tone_color(p, sh.w, ker)
			_sw.clear()
			skin.call(s, th)
			_sw.finish(fallback)
			grid.set_skin(r, c, _sw.ids, _sw.w)
		circ += TAU * ring_r
	grid.row_v = rows.duplicate()
	grid.u_length = maxf(1.0, roundf(circ / float(rows.size())))
	grid.bake_concavity(0.45, 8.0)
	grid.emit(_surface)


## Arc-length rows from [param s0] to [param s1] with step [param base],
## refined inside zones given as Vector3(centre, half width, step).
func _rows(s0: float, s1: float, base: float, zones: Array[Vector3]) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var s := s0
	while s < s1 - base * 0.35:
		out.append(s)
		var step := base
		for z in zones:
			if absf(s - z.x) < z.y:
				step = minf(step, z.z)
		s += step
	out.append(s1)
	return out


func _side_sign(side: int) -> float:
	return 1.0 if side == 0 else -1.0


# --- Arms ---------------------------------------------------------------------------

func _build_arm(side: int) -> void:
	var sfx := ModelSirenHeadRig.SIDES[side]
	var lat := _side_sign(side)
	var shoulder := _rig.joint("upper_arm" + sfx)
	var elbow := _rig.joint("forearm" + sfx)
	var wrist := _rig.joint("hand" + sfx)
	var down := (_rig.point("middle_tip" + sfx) - wrist).normalized()
	var top := shoulder + Vector3(-0.03 * lat, 0.27, -0.01)
	var path := ModelPath.new(PackedVector3Array([top, shoulder, elbow, wrist, wrist + down * 0.09]), 12)
	var s_sh := path.key_lengths[1]
	var s_el := path.key_lengths[2]
	var s_wr := path.key_lengths[3]
	var s_end := path.total_length()
	var prof_s := PackedFloat32Array([0.0, 0.05, 0.13, s_sh, s_sh + 0.25, s_sh + 0.7, (s_sh + s_el) * 0.5,
			s_el - 0.35, s_el - 0.12, s_el, s_el + 0.15, s_el + 0.45, s_el + 1.0, s_wr - 0.35, s_wr - 0.08, s_wr, s_end])
	var prof_r := PackedFloat32Array([0.0, 0.13, 0.2, 0.235, 0.2, 0.16, 0.15,
			0.145, 0.165, 0.18, 0.175, 0.165, 0.135, 0.105, 0.1, 0.115, 0.1])
	var shape := func(s: float, th: float) -> Vector4:
		var ct := cos(th)
		var la := sin(th) * lat
		var front := maxf(ct, 0.0)
		var back := maxf(-ct, 0.0)
		var r := ModelPath.profile(prof_s, prof_r, s)
		var fore := ModelPath.sstep(s_el, s_wr - 0.2, s)
		var rf := r * lerpf(1.0, 1.25, fore)
		var rs := r * lerpf(0.95, 0.8, fore)
		var d := 0.0
		var cav := 1.0
		# Acromion and deltoid.
		d += 0.04 * ModelPath.bump(s, 0.13, 0.07) * maxf(la, 0.0)
		d += 0.02 * ModelPath.bump(s, s_sh + 0.12, 0.15) * maxf(la, 0.0)
		# Wasted upper arm: groove between front and back muscle remnants.
		var upper := ModelPath.sstep(s_sh + 0.2, s_sh + 0.4, s) * (1.0 - ModelPath.sstep(s_el - 0.4, s_el - 0.2, s))
		d -= 0.016 * upper * ModelPath.bump(absf(la), 1.0, 0.3)
		cav *= 1.0 - 0.25 * upper * ModelPath.bump(absf(la), 1.0, 0.25)
		# Elbow: olecranon, epicondyles, shadowed pit.
		d += 0.075 * ModelPath.bump(s, s_el + 0.03, 0.09) * back * back
		d += 0.035 * ModelPath.bump(s, s_el - 0.05, 0.08) * pow(absf(la), 4.0)
		var pit := ModelPath.bump(s, s_el, 0.11) * front * front
		d -= 0.03 * pit
		cav *= 1.0 - 0.55 * pit
		# Forearm: ulna ridge, brachioradialis, tendons near the wrist.
		var fz := ModelPath.sstep(s_el, s_el + 0.2, s) * (1.0 - ModelPath.sstep(s_wr - 0.1, s_wr, s))
		d += 0.013 * fz * pow(back, 6.0)
		d += 0.03 * ModelPath.bump(s, s_el + 0.42, 0.28) * maxf(cos(th - lat * 0.8), 0.0)
		var tz := ModelPath.sstep(s_el + 0.9, s_wr - 0.3, s) * (1.0 - ModelPath.sstep(s_wr - 0.12, s_wr, s))
		var tendon := pow(maxf(cos(6.0 * th), 0.0), 6.0) * front
		d += 0.012 * tz * tendon
		cav *= 1.0 - 0.25 * tz * (1.0 - tendon) * front
		# Wrist knobs.
		d += 0.025 * ModelPath.bump(s, s_wr - 0.02, 0.05) * ModelPath.bump(th, PI - 0.5 * lat, 0.5)
		# Armpit shadow on the inner upper arm.
		cav *= 1.0 - 0.5 * ModelPath.bump(s, s_sh + 0.35, 0.35) * ModelPath.sstep(0.2, 0.8, -la)
		cav *= 1.0 - 0.3 * (1.0 - ModelPath.sstep(0.05, 0.25, s))
		return Vector4(rf, rs, d, cav)
	var chain := PackedInt32Array([_rig.bone("clavicle" + sfx), _rig.bone("upper_arm" + sfx),
			_rig.bone("forearm" + sfx), _rig.bone("hand" + sfx)])
	var joints := PackedFloat32Array([s_sh - 0.02, s_el, s_wr])
	var blends := PackedFloat32Array([0.16, 0.2, 0.07])
	var skin := func(s: float, _th: float) -> void:
		_sw.add_chain(s, chain, joints, blends)
	var zones: Array[Vector3] = [Vector3(0.0, 0.25, 0.04), Vector3(s_el, 0.3, 0.05), Vector3(s_wr, 0.15, 0.045)]
	_sweep(path, _rows(0.0, s_end, 0.09, zones), 14, Vector3.FORWARD, shape, skin, 1e9, 0.014)


# --- Hands ----------------------------------------------------------------------------

func _build_palm(side: int) -> void:
	var sfx := ModelSirenHeadRig.SIDES[side]
	var lat := _side_sign(side)
	var wrist := _rig.joint("hand" + sfx)
	var knuckle := (_rig.joint("index_1" + sfx) + _rig.joint("middle_1" + sfx)
			+ _rig.joint("ring_1" + sfx) + _rig.joint("pinky_1" + sfx)) * 0.25
	var down := (knuckle - wrist).normalized()
	var path := ModelPath.new(PackedVector3Array([wrist - down * 0.07, wrist + down * 0.22, knuckle + down * 0.04]), 8)
	var s_end := path.total_length()
	var s_k := s_end - 0.05
	var shape := func(s: float, th: float) -> Vector4:
		var ct := cos(th)
		var dors := sin(th) * lat
		var close := 1.0 - ModelPath.sstep(s_end - 0.07, s_end, s)
		var width := lerpf(0.12, 0.2, ModelPath.sstep(0.0, s_k, s)) * close
		var thick := lerpf(0.075, 0.06, ModelPath.sstep(0.0, s_k, s)) * maxf(close, 0.35) * ModelPath.sstep(-0.02, 0.06, s + 0.06)
		var d := 0.0
		var cav := 1.0
		# Metacarpal ridges and knuckles on the back of the hand.
		var ridges := pow(maxf(cos(ct * 7.5), 0.0), 3.0) * maxf(dors, 0.0)
		d += 0.012 * ridges * ModelPath.sstep(0.1, 0.25, s)
		d += 0.025 * ModelPath.bump(s, s_k, 0.04) * maxf(dors, 0.0) * pow(maxf(cos(ct * 7.5), 0.0), 2.0)
		cav *= 1.0 - 0.25 * (1.0 - ridges) * maxf(dors, 0.0) * ModelPath.sstep(0.1, 0.25, s)
		# Hollow palm.
		cav *= 1.0 - 0.35 * maxf(-dors, 0.0) * ModelPath.bump(s, s_k * 0.6, 0.2)
		return Vector4(width, thick, d, cav)
	var hand := _rig.bone("hand" + sfx)
	var fore := _rig.bone("forearm" + sfx)
	var thumb := _rig.bone("thumb_1" + sfx)
	var skin := func(s: float, th: float) -> void:
		_sw.add_chain(s, PackedInt32Array([fore, hand]), PackedFloat32Array([0.07]), PackedFloat32Array([0.07]))
		var w_thumb := ModelPath.bump(s, 0.18, 0.1) * maxf(cos(th), 0.0) * 0.4
		_sw.scale_all(1.0 - w_thumb)
		_sw.add(thumb, w_thumb)
	var zones: Array[Vector3] = [Vector3(s_end, 0.08, 0.025)]
	_sweep(path, _rows(0.0, s_end, 0.06, zones), 16, Vector3.FORWARD, shape, skin, 1e9, 0.006)


func _build_finger(side: int, finger: String) -> void:
	var sfx := ModelSirenHeadRig.SIDES[side]
	var j1 := _rig.joint(finger + "_1" + sfx)
	var j2 := _rig.joint(finger + "_2" + sfx)
	var j3 := _rig.joint(finger + "_3" + sfx)
	var tip := _rig.point(finger + "_tip" + sfx)
	var claw := _rig.point(finger + "_claw" + sfx)
	var palm_dir: Vector3 = _rig.point(finger + "_palm" + sfx)
	var start := j1 - (j2 - j1).normalized() * 0.07
	var path := ModelPath.new(PackedVector3Array([start, j1, j2, j3, tip, claw]), 8)
	var s1 := path.key_lengths[1]
	var s2 := path.key_lengths[2]
	var s3 := path.key_lengths[3]
	var st := path.key_lengths[4]
	var s_end := path.total_length()
	var thumb := finger == "thumb"
	var scale := 1.12 if thumb else 1.0
	var prof_s := PackedFloat32Array([0.0, 0.03, s1, (s1 + s2) * 0.5, s2, (s2 + s3) * 0.5, s3, (s3 + st) * 0.5, st - 0.01, st + 0.02, s_end])
	var prof_r := PackedFloat32Array([0.0, 0.04, 0.05, 0.036, 0.046, 0.031, 0.039, 0.028, 0.03, 0.026, 0.002])
	var shape := func(s: float, th: float) -> Vector4:
		var r := ModelPath.profile(prof_s, prof_r, s) * scale
		var claw_t := ModelPath.sstep(st - 0.02, st + 0.03, s)
		var rf := r * lerpf(0.9, 1.25, claw_t)
		var rs := r * lerpf(1.0, 0.55, claw_t)
		var cav := 1.0
		var knuckle := ModelPath.bump(s, s2, 0.025) + ModelPath.bump(s, s3, 0.022)
		cav *= 1.0 - 0.35 * knuckle * maxf(-cos(th), 0.0)
		cav *= 1.0 - 0.3 * (1.0 - ModelPath.sstep(0.0, 0.06, s))
		var d := 0.008 * knuckle * maxf(cos(th), 0.0)
		return Vector4(rf, rs, d, cav)
	var chain := PackedInt32Array([_rig.bone("hand" + sfx), _rig.bone(finger + "_1" + sfx),
			_rig.bone(finger + "_2" + sfx), _rig.bone(finger + "_3" + sfx)])
	var joints := PackedFloat32Array([s1, s2, s3])
	var blends := PackedFloat32Array([0.035, 0.028, 0.022])
	var skin := func(s: float, _th: float) -> void:
		_sw.add_chain(s, chain, joints, blends)
	var zones: Array[Vector3] = [Vector3(s2, 0.04, 0.022), Vector3(s3, 0.035, 0.02), Vector3(s_end, 0.08, 0.025)]
	_sweep(path, _rows(0.0, s_end, 0.05, zones), 6, -palm_dir, shape, skin, st + 0.005, 0.004)


# --- Legs ----------------------------------------------------------------------------------

func _build_leg(side: int) -> void:
	var sfx := ModelSirenHeadRig.SIDES[side]
	var lat := _side_sign(side)
	var hip := _rig.joint("thigh" + sfx)
	var knee := _rig.joint("shin" + sfx)
	var ankle := _rig.joint("foot" + sfx)
	var top := hip + Vector3(-0.07 * lat, 0.26, 0.01)
	var path := ModelPath.new(PackedVector3Array([top, hip, knee, ankle, ankle + Vector3(0.0, -0.2, 0.02)]), 12)
	var s_hip := path.key_lengths[1]
	var s_kn := path.key_lengths[2]
	var s_an := path.key_lengths[3]
	var s_end := path.total_length()
	var prof_s := PackedFloat32Array([0.0, 0.08, s_hip - 0.05, s_hip + 0.15, s_hip + 0.5, s_hip + 1.1, s_kn - 0.45,
			s_kn - 0.15, s_kn, s_kn + 0.15, s_kn + 0.45, s_kn + 0.9, s_an - 0.7, s_an - 0.3, s_an, s_an + 0.1, s_end])
	var prof_r := PackedFloat32Array([0.0, 0.2, 0.27, 0.29, 0.25, 0.2, 0.175,
			0.18, 0.2, 0.19, 0.175, 0.15, 0.12, 0.1, 0.11, 0.13, 0.12])
	var shape := func(s: float, th: float) -> Vector4:
		var ct := cos(th)
		var la := sin(th) * lat
		var front := maxf(ct, 0.0)
		var back := maxf(-ct, 0.0)
		var r := ModelPath.profile(prof_s, prof_r, s)
		var shin := ModelPath.sstep(s_kn, s_kn + 0.3, s)
		var rf := r * lerpf(1.05, 1.0, shin)
		var rs := r * lerpf(0.95, 0.88, shin)
		var d := 0.0
		var cav := 1.0
		# Greater trochanter.
		d += 0.06 * ModelPath.bump(s, s_hip + 0.1, 0.13) * pow(maxf(la, 0.0), 2.0)
		# Wasted thigh: inner hollow and a groove down the outside.
		var thigh := ModelPath.sstep(s_hip + 0.3, s_hip + 0.6, s) * (1.0 - ModelPath.sstep(s_kn - 0.5, s_kn - 0.25, s))
		d -= 0.022 * thigh * maxf(-la, 0.0)
		d -= 0.012 * thigh * ModelPath.bump(la, 0.9, 0.25)
		cav *= 1.0 - 0.3 * thigh * maxf(-la, 0.0)
		# Knee: cap, condyles, hollow behind.
		d += 0.065 * ModelPath.bump(s, s_kn - 0.08, 0.11) * front * front
		d += 0.04 * ModelPath.bump(s, s_kn, 0.1) * pow(absf(sin(th)), 3.0)
		var pop := ModelPath.bump(s, s_kn, 0.14) * back * back
		d -= 0.035 * pop
		cav *= 1.0 - 0.55 * pop
		cav *= 1.0 - 0.3 * ModelPath.bump(s, s_kn + 0.08, 0.05) * front
		# Shin: tuberosity, sharp tibia crest, thin calf, Achilles tendon.
		d += 0.025 * ModelPath.bump(s, s_kn + 0.2, 0.06) * pow(front, 4.0)
		var crest := ModelPath.sstep(s_kn + 0.25, s_kn + 0.5, s) * (1.0 - ModelPath.sstep(s_an - 0.5, s_an - 0.2, s))
		d += 0.022 * crest * pow(front, 8.0)
		cav *= 1.0 - 0.2 * crest * ModelPath.bump(absf(sin(th)), 0.6, 0.2) * front
		d += 0.05 * ModelPath.bump(s, s_kn + 0.55, 0.3) * pow(back, 1.5)
		d += 0.02 * ModelPath.bump(s, s_an - 0.25, 0.2) * pow(back, 6.0)
		# Ankle bones.
		d += 0.035 * ModelPath.bump(s, s_an + 0.02, 0.05) * pow(absf(sin(th)), 4.0)
		cav *= 1.0 - 0.35 * (1.0 - ModelPath.sstep(0.05, 0.3, s))
		return Vector4(rf, rs, d, cav)
	var chain := PackedInt32Array([_rig.bone("hips"), _rig.bone("thigh" + sfx), _rig.bone("shin" + sfx), _rig.bone("foot" + sfx)])
	var joints := PackedFloat32Array([s_hip, s_kn, s_an])
	var blends := PackedFloat32Array([0.16, 0.18, 0.08])
	var skin := func(s: float, _th: float) -> void:
		_sw.add_chain(s, chain, joints, blends)
	var zones: Array[Vector3] = [Vector3(0.0, 0.2, 0.05), Vector3(s_kn, 0.35, 0.05), Vector3(s_an, 0.2, 0.05)]
	_sweep(path, _rows(0.0, s_end, 0.095, zones), 14, Vector3.FORWARD, shape, skin, 1e9, 0.014)


func _build_foot(side: int) -> void:
	var sfx := ModelSirenHeadRig.SIDES[side]
	var lat := _side_sign(side)
	var ankle := _rig.joint("foot" + sfx)
	var ball := _rig.joint("toes" + sfx)
	var heel := _rig.point("heel" + sfx)
	var keys := PackedVector3Array([heel + Vector3(0.0, 0.0, 0.05), Vector3(ankle.x, 0.2, ankle.z + 0.05),
			(Vector3(ankle.x, 0.2, ankle.z) + ball) * 0.5 + Vector3(0.0, 0.02, 0.0), ball, ball + Vector3(0.0, -0.02, -0.1)])
	var path := ModelPath.new(keys, 8)
	var s_an := path.key_lengths[1]
	var s_ball := path.key_lengths[3]
	var s_end := path.total_length()
	var prof_s := PackedFloat32Array([0.0, 0.06, 0.2, s_an, (s_an + s_ball) * 0.5, s_ball, s_end - 0.03, s_end])
	var prof_h := PackedFloat32Array([0.0, 0.1, 0.13, 0.2, 0.12, 0.075, 0.05, 0.0])
	var prof_w := PackedFloat32Array([0.0, 0.09, 0.12, 0.14, 0.17, 0.2, 0.16, 0.0])
	var shape := func(s: float, th: float) -> Vector4:
		var ct := cos(th)
		var la := sin(th) * lat
		var h := ModelPath.profile(prof_s, prof_h, s)
		var w := ModelPath.profile(prof_s, prof_w, s)
		var d := 0.0
		var cav := 1.0
		# Metatarsal ridges across the top of the foot.
		var top := maxf(ct, 0.0)
		var ridges := pow(maxf(cos(la * 7.0), 0.0), 3.0) * top * ModelPath.sstep(s_an, s_an + 0.2, s) * (1.0 - ModelPath.sstep(s_ball - 0.05, s_ball + 0.05, s))
		d += 0.014 * ridges
		cav *= 1.0 - 0.25 * (1.0 - ridges) * top * ModelPath.sstep(s_an, s_an + 0.2, s)
		# The sole sits in the dirt.
		cav *= 1.0 - 0.45 * maxf(-ct, 0.0)
		return Vector4(h, w, d, cav)
	var foot := _rig.bone("foot" + sfx)
	var toes := _rig.bone("toes" + sfx)
	var skin := func(s: float, _th: float) -> void:
		_sw.add_chain(s, PackedInt32Array([foot, toes]), PackedFloat32Array([s_ball - 0.02]), PackedFloat32Array([0.06]))
	_sweep(path, _rows(0.0, s_end, 0.07, [] as Array[Vector3]), 14, Vector3.UP, shape, skin, 1e9, 0.006, 0.012)


func _build_toe(side: int, toe: int) -> void:
	var sfx := ModelSirenHeadRig.SIDES[side]
	var lat := _side_sign(side)
	var ball := _rig.joint("toes" + sfx)
	var offsets := PackedFloat32Array([-0.135, -0.065, 0.0, 0.06, 0.115])
	var lengths := PackedFloat32Array([0.33, 0.3, 0.28, 0.25, 0.21])
	var radii := PackedFloat32Array([0.05, 0.04, 0.037, 0.034, 0.03])
	var x := ball.x + offsets[toe] * lat
	var length := lengths[toe]
	var base := Vector3(x, 0.08, ball.z + 0.06 - 0.02 * absf(offsets[toe]) * 5.0)
	var joint := base + Vector3(0.012 * offsets[toe] * lat, 0.03, -length * 0.5)
	var tip := base + Vector3(0.02 * offsets[toe] * lat * 3.0, -0.035, -length)
	var nail := tip + Vector3(0.0, -0.035, -0.06)
	var path := ModelPath.new(PackedVector3Array([base, joint, tip, nail]), 6)
	var s_j := path.key_lengths[1]
	var s_t := path.key_lengths[2]
	var s_end := path.total_length()
	var rad := radii[toe]
	var prof_s := PackedFloat32Array([0.0, 0.04, s_j, (s_j + s_t) * 0.5, s_t, s_end])
	var prof_r := PackedFloat32Array([rad * 0.6, rad, rad * 1.1, rad * 0.8, rad * 0.75, 0.003])
	var shape := func(s: float, th: float) -> Vector4:
		var r := ModelPath.profile(prof_s, prof_r, s)
		var cav := 1.0 - 0.35 * maxf(-cos(th), 0.0) - 0.25 * (1.0 - ModelPath.sstep(0.0, 0.06, s))
		return Vector4(r * 0.85, r, 0.0, cav)
	var toes_bone := _rig.bone("toes" + sfx)
	var skin := func(_s: float, _th: float) -> void:
		_sw.add(toes_bone, 1.0)
	_sweep(path, _rows(0.0, s_end, 0.05, [] as Array[Vector3]), 5, Vector3.UP, shape, skin, s_t + 0.005, 0.003, 0.005)


# --- Colour masks ------------------------------------------------------------------------

func _tone_color(p: Vector3, cavity: float, keratin: float) -> Color:
	var g := clampf(0.5 + 0.6 * _tone.get_noise_3d(p.x, p.y * 0.8, p.z), 0.0, 1.0)
	var b := clampf(0.5 + 0.75 * _tone.get_noise_3d(p.x * 1.7 + 31.0, p.y * 1.3, p.z * 1.7 - 17.0), 0.0, 1.0)
	return Color(clampf(cavity, 0.0, 1.0), g, b, keratin)
