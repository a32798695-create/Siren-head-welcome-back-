class_name SynthCreature
extends RefCounted
## Sound recipes for Siren Head's body: the earth-shaking footstep "BOOM",
## the quadruped sprint thumps, the drop onto all fours and the eerie
## distant metallic groans of the forest.
##
## Phone speakers cannot reproduce the 30-90 Hz sub layer, so every impact
## also carries saturated upper-bass harmonics and a low-mid thud that keep
## it heavy on small speakers while headphones get the full sub.

const RATE := 22050


## footstep_boom: heavy bass-boosted "BOOM": saturated 90 -> 32 Hz sub sweep,
## low-passed impact, crushed ground, rumble and a long echoing tail.
static func footstep_boom() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xB0057E
	var n: int = SynthDSP.samples(2.6, rate)
	var out := SynthDSP.silence(n)
	_impact(out, rate, rng, 0, 1.0, 92.0, 31.0, 0.45, 0.06)
	# Crushed earth and needles under the foot.
	var cl: int = SynthDSP.samples(0.3, rate)
	var crunch := SynthDSP.crackle(cl, rate, rng, 380.0, 1.0, 0.004)
	SynthDSP.biquad(crunch, rate, SynthDSP.Filter.BANDPASS, 1300.0, 0.8)
	SynthDSP.multiply(crunch, SynthDSP.env_ad(cl, rate, 0.002, 0.06))
	SynthDSP.mix(out, crunch, 0.3)
	# Ground rumble rolling away.
	var rumble := SynthDSP.brown(n, rng)
	SynthDSP.biquad(rumble, rate, SynthDSP.Filter.LOWPASS, 105.0, 0.7)
	SynthDSP.multiply(rumble, SynthDSP.env_ad(n, rate, 0.04, 0.75))
	SynthDSP.mix(out, rumble, 0.75)
	SynthDSP.biquad(out, rate, SynthDSP.Filter.LOW_SHELF, 85.0, 0.7, 5.0)
	_echo_tail(out, rate, [0.19, 0.36, 0.58, 0.86, 1.2], [0.36, 0.26, 0.18, 0.12, 0.07])
	SynthDSP.reverb(out, rate, 0.76, 0.72, 0.2, 1.0, 0.02, 3)
	SynthDSP.soft_clip(out, 1.35)
	_block_infrasound(out, rate)
	SynthDSP.normalize(out, 0.95)
	SynthDSP.fade_out(out, rate, 0.25)
	return SynthDSP.to_stream(out, RATE)


## crawl_thump: shorter, punchier limb impact with a claw click.
static func crawl_thump() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC2A71
	var n: int = SynthDSP.samples(0.72, rate)
	var out := SynthDSP.silence(n)
	_impact(out, rate, rng, 0, 0.85, 128.0, 46.0, 0.12, 0.025)
	# Flesh slap.
	var sl: int = SynthDSP.samples(0.08, rate)
	var slap := SynthDSP.white(sl, rng)
	SynthDSP.biquad(slap, rate, SynthDSP.Filter.BANDPASS, 640.0, 1.2)
	SynthDSP.multiply(slap, SynthDSP.env_ad(sl, rate, 0.001, 0.018))
	SynthDSP.mix(out, slap, 0.8)
	# Claws digging in.
	var cl: int = SynthDSP.samples(0.03, rate)
	var claw := SynthDSP.white(cl, rng)
	SynthDSP.biquad(claw, rate, SynthDSP.Filter.HIGHPASS, 3200.0, 0.9)
	SynthDSP.multiply(claw, SynthDSP.env_ad(cl, rate, 0.0005, 0.005))
	SynthDSP.mix(out, claw, 0.35, SynthDSP.samples(0.006, rate))
	SynthDSP.biquad(out, rate, SynthDSP.Filter.LOW_SHELF, 90.0, 0.7, 4.0)
	_echo_tail(out, rate, [0.12, 0.23], [0.2, 0.1])
	SynthDSP.reverb(out, rate, 0.5, 0.7, 0.12, 1.0, 0.008)
	SynthDSP.soft_clip(out, 1.5)
	_block_infrasound(out, rate)
	SynthDSP.normalize(out, 0.93)
	SynthDSP.fade_out(out, rate, 0.12)
	return SynthDSP.to_stream(out, RATE)


## body_drop: Siren Head dropping onto all fours: hands, knees, a bony crack
## and a long stretched-flesh creak.
static func body_drop() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xD20B
	var n: int = SynthDSP.samples(1.6, rate)
	var out := SynthDSP.silence(n)
	_impact(out, rate, rng, 0, 1.0, 105.0, 38.0, 0.3, 0.04)
	_impact(out, rate, rng, SynthDSP.samples(0.11, rate), 0.9, 98.0, 36.0, 0.3, 0.04)
	_impact(out, rate, rng, SynthDSP.samples(0.26, rate), 0.6, 120.0, 45.0, 0.2, 0.03)
	# Bony crack.
	var kl: int = SynthDSP.samples(0.05, rate)
	var crack := SynthDSP.white(kl, rng)
	SynthDSP.biquad(crack, rate, SynthDSP.Filter.BANDPASS, 2100.0, 2.0)
	SynthDSP.multiply(crack, SynthDSP.env_ad(kl, rate, 0.0005, 0.008))
	SynthDSP.mix(out, crack, 0.7, SynthDSP.samples(0.05, rate))
	# Stretched-flesh creak: stick-slip pulses gliding down through resonances.
	var cr_start: float = 0.22
	var cr_len: int = SynthDSP.samples(1.0, rate)
	var creak := _creak(cr_len, rate, rng, [0.0, 135.0, 0.5, 95.0, 1.0, 62.0], [480.0, 1180.0, 2250.0], [6.0, 8.0, 9.0])
	SynthDSP.multiply(creak, SynthDSP.curve(cr_len, rate, [0.0, 0.0, 0.12, 1.0, 0.6, 0.7, 1.0, 0.0], 1))
	SynthDSP.mix(out, creak, 0.5, SynthDSP.samples(cr_start, rate))
	var rumble := SynthDSP.brown(n, rng)
	SynthDSP.biquad(rumble, rate, SynthDSP.Filter.LOWPASS, 110.0, 0.7)
	SynthDSP.multiply(rumble, SynthDSP.env_ad(n, rate, 0.05, 0.5))
	SynthDSP.mix(out, rumble, 0.55)
	_echo_tail(out, rate, [0.17, 0.33, 0.55], [0.26, 0.17, 0.1])
	SynthDSP.reverb(out, rate, 0.7, 0.65, 0.2, 1.0, 0.015, 3)
	SynthDSP.soft_clip(out, 1.3)
	_block_infrasound(out, rate)
	SynthDSP.normalize(out, 0.93)
	SynthDSP.fade_out(out, rate, 0.2)
	return SynthDSP.to_stream(out, RATE)


## distant_metal: eerie groan of stressed steel far away: slow stick-slip
## friction exciting inharmonic modes, an FM ring and a huge, dark space.
static func distant_metal() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x3E7A1
	var n: int = SynthDSP.samples(3.2, rate)
	var nb: int = SynthDSP.samples(2.4, rate)
	var excite := SynthDSP.impulse_train(SynthDSP.curve(nb, rate, [0.0, 16.0, 0.9, 41.0, 1.7, 33.0, 2.4, 21.0], 1), rate, rng, 0.45, 0.7)
	SynthDSP.multiply(excite, SynthDSP.curve(nb, rate, [0.0, 0.0, 0.45, 1.0, 1.6, 0.8, 2.4, 0.0], 1))
	var modes: PackedFloat32Array = [143.0, 367.0, 612.0, 1033.0, 1517.0, 2210.0]
	var gains: PackedFloat32Array = [1.0, 0.85, 0.6, 0.45, 0.3, 0.2]
	var body := SynthDSP.silence(nb)
	for m in modes.size():
		var band := excite.duplicate()
		SynthDSP.biquad(band, rate, SynthDSP.Filter.BANDPASS, modes[m], 38.0 + 5.0 * m)
		SynthDSP.mix(body, band, gains[m])
	# Ringing FM partial bending slightly flat.
	var ring_freq := SynthDSP.curve(nb, rate, [0.0, 233.0, 2.4, 221.0], 0)
	var ring := SynthDSP.fm(ring_freq, rate, 1.41, SynthDSP.curve(nb, rate, [0.0, 0.5, 1.0, 2.6, 2.4, 0.8], 1))
	SynthDSP.multiply(ring, SynthDSP.curve(nb, rate, [0.0, 0.0, 0.6, 1.0, 1.8, 0.6, 2.4, 0.0], 1))
	SynthDSP.normalize(body, 1.0)
	SynthDSP.mix(body, ring, 0.18)
	SynthDSP.pad(body, n - nb)
	SynthDSP.biquad(body, rate, SynthDSP.Filter.HIGHPASS, 110.0, 0.7)
	SynthDSP.biquad(body, rate, SynthDSP.Filter.HIGHPASS, 110.0, 0.7)
	SynthDSP.lowpass(body, rate, 2300.0)
	_echo_tail(body, rate, [0.31, 0.62], [0.3, 0.16])
	SynthDSP.reverb(body, rate, 0.93, 0.4, 0.65, 0.5, 0.04, 3)
	SynthDSP.normalize(body, 0.85)
	SynthDSP.fade_out(body, rate, 0.4)
	return SynthDSP.to_stream(body, RATE)


# --- Building blocks ---------------------------------------------------------------

## Adds one heavy impact at sample `at`: saturated sub sweep (`f_hi` -> `f_lo`
## Hz, decaying with `sub_decay`), an upper-bass punch and a low-passed noise
## thud (`thud_decay`), scaled by `gain`.
static func _impact(out: PackedFloat32Array, rate: float, rng: RandomNumberGenerator, at: int, gain: float, f_hi: float, f_lo: float, sub_decay: float, thud_decay: float) -> void:
	var sl: int = SynthDSP.samples(sub_decay * 4.0 + 0.1, rate)
	var sub := SynthDSP.sine_curve(SynthDSP.glide(sl, rate, f_hi, f_lo, sub_decay * 0.28), rate)
	SynthDSP.multiply(sub, SynthDSP.env_ad(sl, rate, 0.003, sub_decay))
	SynthDSP.soft_clip(sub, 2.2)
	SynthDSP.mix(out, sub, 0.9 * gain, at)
	var pl: int = SynthDSP.samples(0.35, rate)
	var punch := SynthDSP.sine_curve(SynthDSP.glide(pl, rate, f_hi * 1.65, f_lo * 2.2, 0.045), rate)
	SynthDSP.multiply(punch, SynthDSP.env_ad(pl, rate, 0.002, 0.07))
	SynthDSP.mix(out, punch, 0.42 * gain, at)
	var tl: int = SynthDSP.samples(thud_decay * 7.0, rate)
	var thud := SynthDSP.white(tl, rng)
	SynthDSP.biquad(thud, rate, SynthDSP.Filter.LOWPASS, 430.0, 0.9)
	SynthDSP.biquad(thud, rate, SynthDSP.Filter.LOWPASS, 430.0, 0.7)
	SynthDSP.multiply(thud, SynthDSP.env_ad(tl, rate, 0.0015, thud_decay))
	SynthDSP.mix(out, thud, 1.5 * gain, at)


## Removes DC and sub-sonic drift (< 22 Hz) that would only waste headroom.
static func _block_infrasound(buf: PackedFloat32Array, rate: float) -> void:
	SynthDSP.biquad(buf, rate, SynthDSP.Filter.HIGHPASS, 22.0, 0.7)


## Echo of an impact off the surrounding trees: a copy without sub-bass or
## highs is delayed to `times` (s) with `gains`.
static func _echo_tail(out: PackedFloat32Array, rate: float, times: PackedFloat32Array, gains: PackedFloat32Array) -> void:
	var refl := out.duplicate()
	SynthDSP.biquad(refl, rate, SynthDSP.Filter.HIGHPASS, 75.0, 0.7)
	SynthDSP.lowpass(refl, rate, 1100.0)
	for t in times.size():
		SynthDSP.mix(out, refl, gains[t], SynthDSP.samples(times[t], rate))


## Friction creak: stick-slip pulses at a rate following `rate_points`
## ([t, Hz, ...] breakpoints) through resonators at `freqs` with Q `qs`.
static func _creak(n: int, rate: float, rng: RandomNumberGenerator, rate_points: PackedFloat32Array, freqs: PackedFloat32Array, qs: PackedFloat32Array) -> PackedFloat32Array:
	var pulses := SynthDSP.impulse_train(SynthDSP.curve(n, rate, rate_points, 1), rate, rng, 0.35, 0.6)
	var out := SynthDSP.silence(n)
	for r in freqs.size():
		var band := pulses.duplicate()
		SynthDSP.biquad(band, rate, SynthDSP.Filter.BANDPASS, freqs[r], qs[r])
		SynthDSP.mix(out, band, 1.0 / (1.0 + r * 0.5))
	SynthDSP.normalize(out, 1.0)
	return out
