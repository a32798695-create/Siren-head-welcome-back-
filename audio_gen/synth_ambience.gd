class_name SynthAmbience
extends RefCounted
## Sound recipes for the environment: night wind, insects, the military
## helicopter (interior and exterior), a failing light bulb, and distant
## forest one-shots (owl, twig snap).
##
## Loops are built to be exactly periodic: tonal partials complete whole
## cycles per loop, events wrap around the loop end, stateful filters run on
## SynthDSP.wrap()ped buffers, and the free-running wind bed is closed with
## an equal-power loop crossfade.

const RATE := 22050
const WIND_RATE := 16000
const CRISP_RATE := 32000

## Helicopter loop geometry: one blade pass every 1838 samples (12.0 Hz at
## 22050 Hz: 4 blades x 3 rev/s) and 48 passes per loop (= 4.0 s), so the
## loop holds whole blade periods and whole rotor revolutions.
const HELI_PERIOD := 1838
const HELI_PASSES := 48


## wind_loop: pink/brown noise through a slowly swept band-pass with gusts,
## needle rustle and faint whistles in the strongest gusts.
static func wind_loop() -> AudioStreamWAV:
	var rate: float = WIND_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x317D
	var loop_n: int = SynthDSP.samples(16.0, rate)
	var xfade: int = SynthDSP.samples(1.5, rate)
	var n: int = loop_n + xfade
	var gust := SynthDSP.random_walk(n, rate, rng, 0.14)
	var sweep := SynthDSP.random_walk(n, rate, rng, 0.09)
	var level := PackedFloat32Array()
	level.resize(n)
	var centre := PackedFloat32Array()
	centre.resize(n)
	var whistle_gain := PackedFloat32Array()
	whistle_gain.resize(n)
	for i in n:
		var g: float = 0.5 + 0.5 * gust[i]
		g = g * g * (3.0 - 2.0 * g)
		level[i] = 0.28 + 0.72 * g
		centre[i] = 240.0 + 460.0 * (0.5 + 0.5 * sweep[i]) + 420.0 * g
		whistle_gain[i] = maxf(0.0, g - 0.68) * 2.4
	var body := SynthDSP.pink(n, rng)
	SynthDSP.svf(body, rate, centre, 0.3, SynthDSP.Filter.BANDPASS)
	SynthDSP.multiply(body, level)
	# Low rumble of the whole forest moving.
	var rumble := SynthDSP.brown(n, rng)
	SynthDSP.biquad(rumble, rate, SynthDSP.Filter.LOWPASS, 95.0, 0.7)
	SynthDSP.multiply(rumble, level)
	SynthDSP.mix(body, rumble, 0.55)
	# Needle rustle, stronger in gusts.
	var rustle := SynthDSP.white(n, rng)
	SynthDSP.highpass(rustle, rate, 2400.0)
	SynthDSP.highpass(rustle, rate, 2400.0)
	for i in n:
		rustle[i] *= level[i] * level[i] * 0.16
	SynthDSP.mix(body, rustle)
	# Whistles through gaps in the canopy.
	var whistle := SynthDSP.white(n, rng)
	var pitch := SynthDSP.random_walk(n, rate, rng, 0.22)
	SynthDSP.remap(pitch, 720.0, 1450.0)
	SynthDSP.svf(whistle, rate, pitch, 0.97, SynthDSP.Filter.BANDPASS)
	SynthDSP.multiply(whistle, whistle_gain)
	SynthDSP.mix(body, whistle, 0.55)
	var out := SynthDSP.loop_crossfade(body, loop_n, xfade, true)
	SynthDSP.finalize(out, 0.6)
	return SynthDSP.to_stream(out, WIND_RATE, true)


## night_insects_loop: sparse crickets at three distances plus a whisper of
## far insect hiss. Chirp periods divide the 12 s loop exactly.
static func night_insects_loop() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x1D5EC7
	var n: int = SynthDSP.samples(12.0, rate)
	var out := SynthDSP.silence(n)
	# Cricket A: near, 13 chirps per loop, 3 pulses each.
	_crickets(out, rate, rng, 4650.0, 12.0 / 13.0, 3, 0.042, 0.016, 0.26, 0.0)
	# Cricket B: farther, 9 chirps per loop, 4 short pulses.
	_crickets(out, rate, rng, 3920.0, 12.0 / 9.0, 4, 0.031, 0.011, 0.14, 0.37)
	# Cricket C: faint trills at irregular times.
	var trill_pulse := _cricket_pulse(rate, 5280.0, 0.009)
	for k in 4:
		var start: float = rng.randf_range(0.0, 12.0)
		for p in 11:
			var gain: float = 0.07 * sin(PI * (p + 0.5) / 11.0)
			SynthDSP.mix(out, trill_pulse, gain, SynthDSP.samples(start + p * 0.046, rate), true)
	# Distant insect hiss bed (periodic: white noise filtered on a wrapped buffer).
	var warm: int = SynthDSP.samples(0.05, rate)
	var bed := SynthDSP.wrap(SynthDSP.white(n, rng), warm)
	SynthDSP.biquad(bed, rate, SynthDSP.Filter.BANDPASS, 6200.0, 1.2)
	bed = SynthDSP.unwrap(bed, warm)
	SynthDSP.mix(out, bed, 0.012)
	SynthDSP.normalize(out, 0.35)
	return SynthDSP.to_stream(out, RATE, true)


## heli_interior_loop: inside a military helicopter: heavy rotor thump, muffled
## blade slap, gearbox hum, turbine whine and rattling cabin panels (loud).
static func heli_interior_loop() -> AudioStreamWAV:
	return _helicopter(true)


## heli_rotor_loop: the same aircraft from outside: brighter blade slap,
## turbine exhaust whine and tail-rotor buzz for fly-bys and the rescue.
static func heli_rotor_loop() -> AudioStreamWAV:
	return _helicopter(false)


## light_buzz_loop: failing bulb: rectified 60 Hz mains buzz with flicker
## drop-outs and arcing sizzles (4 s, 240 whole mains cycles).
static func light_buzz_loop() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xB0B1
	var n: int = SynthDSP.samples(4.0, rate)
	var hum := PackedFloat32Array()
	hum.resize(n)
	var k: float = TAU * 60.0 / rate
	for i in n:
		var v: float = absf(sin(k * i))
		hum[i] = v * sqrt(v) + 0.25 * sin(2.0 * k * i)
	SynthDSP.remove_dc(hum)
	# Flicker: brief drop-outs with sizzling arcs.
	var gate := SynthDSP.constant(n, 1.0)
	var sizzle := SynthDSP.silence(n)
	for e in 5:
		var start: int = rng.randi_range(0, n - 1)
		var length: int = SynthDSP.samples(rng.randf_range(0.04, 0.24), rate)
		var depth: float = rng.randf_range(0.5, 0.9)
		for j in length:
			var idx: int = (start + j) % n
			gate[idx] = minf(gate[idx], 1.0 - depth * sin(PI * float(j) / length))
		var arc := SynthDSP.crackle(length, rate, rng, 900.0, 1.0, 0.002)
		SynthDSP.mix(arc, SynthDSP.white(length, rng, 0.25))
		SynthDSP.highpass(arc, rate, 2500.0)
		SynthDSP.mix(sizzle, arc, 0.5, start, true)
	SynthDSP.multiply(hum, gate)
	SynthDSP.mix(hum, sizzle, 0.6)
	var warm: int = SynthDSP.samples(0.05, rate)
	hum = SynthDSP.wrap(hum, warm)
	SynthDSP.biquad(hum, rate, SynthDSP.Filter.LOWPASS, 5200.0, 0.7)
	SynthDSP.biquad(hum, rate, SynthDSP.Filter.PEAK, 240.0, 2.0, 4.0)
	hum = SynthDSP.unwrap(hum, warm)
	SynthDSP.finalize(hum, 0.6)
	return SynthDSP.to_stream(hum, RATE, true)


## owl_hoot: distant great horned owl: "hoo, h'hoo, hoo... hoo".
static func owl_hoot() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x0771
	var n: int = SynthDSP.samples(2.2, rate)
	var out := SynthDSP.silence(n)
	var notes: PackedFloat32Array = [0.0, 0.3, 386.0, 0.36, 0.11, 402.0, 0.5, 0.32, 392.0, 0.95, 0.38, 371.0]
	for k in range(0, notes.size(), 3):
		var dur: float = notes[k + 1]
		var f0: float = notes[k + 2]
		var length: int = SynthDSP.samples(dur, rate)
		var freq := SynthDSP.curve(length, rate, [0.0, f0 * 0.97, 0.03, f0 * 1.02, dur, f0 * 0.95], 1)
		var tone := SynthDSP.additive(freq, rate, [1.0, 0.14, 0.05])
		var breath := SynthDSP.white(length, rng, 0.06)
		SynthDSP.biquad(breath, rate, SynthDSP.Filter.BANDPASS, f0 * 2.0, 3.0)
		SynthDSP.mix(tone, breath)
		SynthDSP.multiply(tone, SynthDSP.curve(length, rate, [0.0, 0.0, minf(0.045, dur * 0.3), 1.0, dur - 0.07, 0.8, dur, 0.0], 1))
		SynthDSP.mix(out, tone, 1.0, SynthDSP.samples(notes[k], rate))
	SynthDSP.lowpass(out, rate, 1500.0)
	SynthDSP.multitap(out, rate, [0.23, 0.41], [0.22, 0.12], 1200.0)
	SynthDSP.reverb(out, rate, 0.85, 0.5, 0.5, 0.6, 0.03, 3)
	SynthDSP.normalize(out, 0.7)
	SynthDSP.fade_out(out, rate, 0.2)
	return SynthDSP.to_stream(out, RATE)


## twig_snap: dry twig cracking somewhere in the dark: a sharp crack, a few
## splinters and a short woody resonance, slightly reverberant.
static func twig_snap() -> AudioStreamWAV:
	var rate: float = CRISP_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x7716
	var n: int = SynthDSP.samples(0.45, rate)
	var out := SynthDSP.silence(n)
	var cracks: PackedFloat32Array = [0.0, 1.0, 0.017, 0.55, 0.041, 0.38, 0.072, 0.22]
	for k in range(0, cracks.size(), 2):
		var length: int = SynthDSP.samples(0.05, rate)
		var crack := SynthDSP.white(length, rng)
		SynthDSP.multiply(crack, SynthDSP.env_ad(length, rate, 0.0002, 0.0012 + 0.0008 * k))
		var wood := crack.duplicate()
		SynthDSP.biquad(wood, rate, SynthDSP.Filter.BANDPASS, rng.randf_range(820.0, 1050.0), 5.0)
		SynthDSP.highpass(crack, rate, 900.0)
		SynthDSP.mix(crack, wood, 3.0)
		var high := crack.duplicate()
		SynthDSP.biquad(high, rate, SynthDSP.Filter.BANDPASS, rng.randf_range(2300.0, 3400.0), 6.0)
		SynthDSP.mix(crack, high, 2.0)
		SynthDSP.mix(out, crack, cracks[k + 1], SynthDSP.samples(cracks[k], rate))
	SynthDSP.reverb(out, rate, 0.62, 0.45, 0.28, 1.0, 0.01)
	SynthDSP.normalize(out, 0.85)
	SynthDSP.fade_out(out, rate, 0.08)
	return SynthDSP.to_stream(out, CRISP_RATE)


# --- Building blocks ---------------------------------------------------------------

## One cricket pulse: a sine carrier under a raised-cosine envelope.
static func _cricket_pulse(rate: float, carrier: float, length_s: float) -> PackedFloat32Array:
	var length: int = SynthDSP.samples(length_s, rate)
	var pulse := SynthDSP.sine(length, rate, carrier)
	for i in length:
		pulse[i] *= 0.5 - 0.5 * cos(TAU * float(i) / length)
	return pulse


## Adds a cricket chirping every `period` seconds (pulses per chirp, pulse
## spacing and length in seconds) at `gain`, starting at `offset` seconds.
static func _crickets(out: PackedFloat32Array, rate: float, rng: RandomNumberGenerator, carrier: float, period: float, pulses: int, spacing: float, pulse_len: float, gain: float, offset: float) -> void:
	var pulse := _cricket_pulse(rate, carrier, pulse_len)
	var loop_s: float = out.size() / rate
	var chirps: int = roundi(loop_s / period)
	for c in chirps:
		var start: float = offset + c * period
		var chirp_gain: float = gain * rng.randf_range(0.75, 1.0)
		for p in pulses:
			SynthDSP.mix(out, pulse, chirp_gain * (1.0 - 0.12 * p), SynthDSP.samples(start + p * spacing, rate), true)


## Shared helicopter builder. Everything is periodic over the loop: blade
## events wrap around, tonal partials complete whole cycles, broadband noise
## is filtered on a wrapped buffer.
static func _helicopter(interior: bool) -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4E11 if interior else 0x4E12
	var n: int = HELI_PERIOD * HELI_PASSES
	var cycle_hz: float = rate / n
	var out := SynthDSP.silence(n)
	# Blade slap and rotor thump on every blade pass (4 slightly uneven blades).
	var blade_gain: PackedFloat32Array = [1.0, 0.9, 0.96, 0.86]
	var slap_len: int = SynthDSP.samples(0.11, rate)
	var thump_len: int = SynthDSP.samples(0.2, rate)
	var thump := SynthDSP.sine_curve(SynthDSP.glide(thump_len, rate, 70.0 if interior else 88.0, 44.0 if interior else 56.0, 0.035), rate)
	SynthDSP.multiply(thump, SynthDSP.env_ad(thump_len, rate, 0.003, 0.055 if interior else 0.03))
	# Each blade has its own slap signature (real rotors are very periodic).
	var slaps: Array[PackedFloat32Array] = []
	for blade in 4:
		var slap := SynthDSP.white(slap_len, rng)
		if interior:
			SynthDSP.biquad(slap, rate, SynthDSP.Filter.LOWPASS, 520.0, 0.9)
			SynthDSP.biquad(slap, rate, SynthDSP.Filter.PEAK, 190.0, 1.0, 6.0)
			SynthDSP.multiply(slap, SynthDSP.env_ad(slap_len, rate, 0.002, 0.03))
		else:
			SynthDSP.biquad(slap, rate, SynthDSP.Filter.BANDPASS, 950.0, 0.8)
			SynthDSP.biquad(slap, rate, SynthDSP.Filter.PEAK, 2600.0, 1.5, 5.0)
			SynthDSP.multiply(slap, SynthDSP.env_ad(slap_len, rate, 0.0015, 0.017))
		slaps.append(slap)
	var rattles: Array[PackedFloat32Array] = []
	if interior:
		for r in 6:
			var rattle := SynthDSP.silence(SynthDSP.samples(0.06, rate))
			_rattle(rattle, rate, rng, 0)
			rattles.append(rattle)
	for b in HELI_PASSES:
		var g: float = blade_gain[b % 4] * rng.randf_range(0.94, 1.0)
		var at: int = b * HELI_PERIOD
		SynthDSP.mix(out, slaps[b % 4], (1.5 if interior else 1.7) * g, at, true)
		SynthDSP.mix(out, thump, (1.1 if interior else 0.55) * g, at, true)
		if interior:
			SynthDSP.mix(out, rattles[rng.randi_range(0, rattles.size() - 1)], rng.randf_range(0.7, 1.0), at, true)
	# Tonal machinery: partials quantised to whole cycles per loop.
	var turbine: PackedFloat32Array = [1180.0, 2365.0, 3545.0, 5910.0]
	var turbine_amp: PackedFloat32Array = PackedFloat32Array([0.05, 0.025, 0.014, 0.006]) if interior else PackedFloat32Array([0.08, 0.05, 0.03, 0.016])
	SynthDSP.mix(out, SynthDSP.partials(n, rate, _quantise(turbine, cycle_hz), turbine_amp, 0.004, 2.0))
	var gearbox: PackedFloat32Array = [96.0, 192.0, 288.0, 384.0, 113.0]
	var gearbox_amp: PackedFloat32Array = PackedFloat32Array([0.07, 0.045, 0.025, 0.012, 0.03]) if interior else PackedFloat32Array([0.025, 0.018, 0.01, 0.005, 0.01])
	SynthDSP.mix(out, SynthDSP.partials(n, rate, _quantise(gearbox, cycle_hz), gearbox_amp, 0.002, 1.0))
	var tail_rotor: PackedFloat32Array = [68.0, 136.0, 204.0, 272.0, 340.0, 408.0]
	var tail_amp: PackedFloat32Array = PackedFloat32Array([0.02, 0.012, 0.008, 0.005, 0.003, 0.002]) if interior else PackedFloat32Array([0.06, 0.045, 0.035, 0.025, 0.018, 0.012])
	SynthDSP.mix(out, SynthDSP.partials(n, rate, _quantise(tail_rotor, cycle_hz), tail_amp, 0.0, 1.0))
	# Engine/air roar breathing with the blade rate.
	var warm: int = SynthDSP.samples(0.1, rate)
	var roar := SynthDSP.wrap(SynthDSP.white(n, rng), warm)
	if interior:
		SynthDSP.biquad(roar, rate, SynthDSP.Filter.LOWPASS, 850.0, 0.7)
		SynthDSP.biquad(roar, rate, SynthDSP.Filter.LOWPASS, 850.0, 0.7)
	else:
		SynthDSP.biquad(roar, rate, SynthDSP.Filter.BANDPASS, 1400.0, 0.5)
	roar = SynthDSP.unwrap(roar, warm)
	var blade_k: float = TAU * HELI_PASSES / n
	for i in n:
		roar[i] *= 0.85 + 0.15 * cos(blade_k * i)
	SynthDSP.mix(out, roar, 0.35 if interior else 0.22)
	# Final colour: muffled cabin, or bright open air without rumble.
	out = SynthDSP.wrap(out, warm)
	if interior:
		SynthDSP.biquad(out, rate, SynthDSP.Filter.LOWPASS, 2600.0, 0.7)
		SynthDSP.biquad(out, rate, SynthDSP.Filter.LOW_SHELF, 110.0, 0.7, 4.0)
	else:
		SynthDSP.biquad(out, rate, SynthDSP.Filter.HIGHPASS, 45.0, 0.7)
	out = SynthDSP.unwrap(out, warm)
	SynthDSP.finalize(out, 1.0)
	SynthDSP.soft_clip(out, 1.2)
	SynthDSP.normalize(out, 0.9 if interior else 0.85)
	return SynthDSP.to_stream(out, RATE, true)


## Cabin rattle after a rotor thump: a few metallic ticks of loose panels.
static func _rattle(out: PackedFloat32Array, rate: float, rng: RandomNumberGenerator, at: int) -> void:
	var tick_len: int = SynthDSP.samples(0.02, rate)
	for t in rng.randi_range(2, 4):
		var tick := SynthDSP.white(tick_len, rng)
		SynthDSP.biquad(tick, rate, SynthDSP.Filter.BANDPASS, rng.randf_range(2400.0, 4600.0), 6.0)
		SynthDSP.multiply(tick, SynthDSP.env_ad(tick_len, rate, 0.0005, 0.004))
		SynthDSP.mix(out, tick, rng.randf_range(0.5, 1.1), at + SynthDSP.samples(rng.randf_range(0.004, 0.035), rate))


## Rounds every frequency to a whole number of cycles per loop.
static func _quantise(freqs: PackedFloat32Array, cycle_hz: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(freqs.size())
	for i in freqs.size():
		out[i] = maxf(1.0, roundf(freqs[i] / cycle_hz)) * cycle_hz
	return out
