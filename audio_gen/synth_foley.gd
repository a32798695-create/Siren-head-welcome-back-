class_name SynthFoley
extends RefCounted
## Foley recipes: the player's body (steps, breathing, heartbeat), food,
## doors, the flashlight, the helicopter push/fall/impact sequence and UI.
##
## Short crisp sounds use 32 kHz so their transients keep their bite; the
## rest use 22050 Hz like the other recipe classes.

const RATE := 22050
const CRISP_RATE := 32000


## breath_loop: heavy exhausted breathing: three ragged inhale/exhale cycles
## of formant-shaped turbulence with a strained voiced edge (3.8 s loop).
static func breath_loop() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xB2EA7
	var cycles: PackedFloat32Array = [0.5, 0.65, 0.12, 0.45, 0.7, 0.1, 0.55, 0.6, 0.15]
	var total: float = 0.0
	for c in cycles:
		total += c
	var n: int = SynthDSP.samples(total, rate)
	var out := SynthDSP.silence(n)
	var t: float = 0.0
	for k in range(0, cycles.size(), 3):
		_breath(out, rate, rng, t, cycles[k], false)
		t += cycles[k]
		_breath(out, rate, rng, t, cycles[k + 1], true)
		t += cycles[k + 1] + cycles[k + 2]
	var warm: int = SynthDSP.samples(0.05, rate)
	var ext := SynthDSP.wrap(out, warm)
	SynthDSP.biquad(ext, rate, SynthDSP.Filter.HIGHPASS, 150.0, 0.7)
	out = SynthDSP.unwrap(ext, warm)
	SynthDSP.finalize(out, 0.8)
	return SynthDSP.to_stream(out, RATE, true)


## heli_push_whoosh: the soldier's shove, clothes, and the rush of rotor
## wash at the open door.
static func heli_push_whoosh() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xF05
	var n: int = SynthDSP.samples(1.05, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.2, 0.001, 0.04, SynthDSP.Filter.LOWPASS, 350.0, 0.8), 1.0)
	SynthDSP.mix(out, _tone_burst(rate, 95.0, 58.0, 0.03, 0.2, 0.002, 0.05), 0.7)
	var cl: int = SynthDSP.samples(0.3, rate)
	var cloth := SynthDSP.white(cl, rng)
	SynthDSP.highpass(cloth, rate, 1500.0)
	var flutter := SynthDSP.random_walk(cl, rate, rng, 35.0)
	for i in cl:
		cloth[i] *= maxf(0.0, flutter[i])
	SynthDSP.multiply(cloth, SynthDSP.env_ad(cl, rate, 0.01, 0.08))
	SynthDSP.mix(out, cloth, 0.6)
	var whoosh := SynthDSP.white(n, rng)
	SynthDSP.svf(whoosh, rate, SynthDSP.curve(n, rate, [0.0, 300.0, 0.4, 1800.0, 1.0, 800.0], 2), 0.45, SynthDSP.Filter.BANDPASS)
	var env := SynthDSP.curve(n, rate, [0.0, 0.0, 0.1, 0.2, 0.4, 1.0, 1.0, 0.0], 1)
	for i in n:
		whoosh[i] *= env[i] * (0.7 + 0.3 * cos(TAU * 12.0 * i / rate))
	SynthDSP.mix(out, whoosh, 0.9)
	SynthDSP.normalize(out, 0.9)
	SynthDSP.fade_out(out, rate, 0.05)
	return SynthDSP.to_stream(out, RATE)


## fall_wind_rush: air tearing past while falling, accelerating, with
## turbulence, low buffeting and flapping clothes.
static func fall_wind_rush() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xFA11
	var n: int = SynthDSP.samples(3.0, rate)
	var speed := PackedFloat32Array()
	speed.resize(n)
	for i in n:
		speed[i] = pow(float(i) / n, 1.5)
	var rush := SynthDSP.white(n, rng)
	var cut := PackedFloat32Array()
	cut.resize(n)
	for i in n:
		cut[i] = 350.0 + 1350.0 * speed[i]
	SynthDSP.svf(rush, rate, cut, 0.3, SynthDSP.Filter.BANDPASS)
	var turb := SynthDSP.random_walk(n, rate, rng, 14.0)
	for i in n:
		rush[i] *= (0.15 + 0.85 * speed[i]) * (0.75 + 0.25 * turb[i])
	var buffet := SynthDSP.brown(n, rng)
	SynthDSP.biquad(buffet, rate, SynthDSP.Filter.LOWPASS, 120.0, 0.7)
	var buffet_mod := SynthDSP.random_walk(n, rate, rng, 6.0)
	for i in n:
		buffet[i] *= speed[i] * (0.5 + 0.5 * buffet_mod[i])
	SynthDSP.mix(rush, buffet, 0.8)
	var flap := SynthDSP.white(n, rng)
	SynthDSP.highpass(flap, rate, 1200.0)
	var flap_gate := SynthDSP.lfo(n, rate, 18.0)
	for i in n:
		flap[i] *= maxf(0.0, flap_gate[i]) * speed[i] * 0.25
	SynthDSP.mix(rush, flap)
	SynthDSP.normalize(rush, 0.9)
	SynthDSP.fade_in(rush, rate, 0.1)
	SynthDSP.fade_out(rush, rate, 0.12)
	return SynthDSP.to_stream(rush, RATE)


## impact_thud: a body slamming into the forest floor: deep thud, crushed
## needles, a crack, and the ground's rumble.
static func impact_thud() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x1A9AC7
	var n: int = SynthDSP.samples(2.0, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _tone_burst(rate, 78.0, 38.0, 0.06, 1.4, 0.002, 0.25), 1.0)
	SynthDSP.mix(out, _tone_burst(rate, 150.0, 70.0, 0.03, 0.4, 0.001, 0.05), 0.5)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.6, 0.001, 0.09, SynthDSP.Filter.LOWPASS, 300.0, 0.8), 1.3)
	SynthDSP.mix(out, _grains(rate, rng, 0.3, 600.0, SynthDSP.Filter.BANDPASS, 2500.0, 0.7, 0.08), 0.35)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.04, 0.0003, 0.006, SynthDSP.Filter.BANDPASS, 1800.0, 2.0), 0.5, SynthDSP.samples(0.01, rate))
	var rumble := SynthDSP.brown(n, rng)
	SynthDSP.biquad(rumble, rate, SynthDSP.Filter.LOWPASS, 90.0, 0.7)
	SynthDSP.multiply(rumble, SynthDSP.env_ad(n, rate, 0.02, 0.6))
	SynthDSP.mix(out, rumble, 0.5)
	SynthDSP.reverb(out, rate, 0.5, 0.6, 0.12, 1.0, 0.01)
	SynthDSP.biquad(out, rate, SynthDSP.Filter.HIGHPASS, 24.0, 0.7)
	SynthDSP.soft_clip(out, 1.3)
	SynthDSP.normalize(out, 0.95)
	SynthDSP.fade_out(out, rate, 0.2)
	return SynthDSP.to_stream(out, RATE)


## tinnitus: high ringing (~7 kHz, slowly beating) after the impact, fading.
static func tinnitus() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x71A1
	var n: int = SynthDSP.samples(3.0, rate)
	var ring := SynthDSP.partials(n, rate, [7040.0, 7052.0, 6290.0], [1.0, 0.6, 0.25])
	var band := SynthDSP.white(n, rng)
	SynthDSP.biquad(band, rate, SynthDSP.Filter.BANDPASS, 7000.0, 25.0)
	SynthDSP.mix(ring, band, 1.2)
	SynthDSP.multiply(ring, SynthDSP.env_ad(n, rate, 0.04, 1.1))
	SynthDSP.normalize(ring, 0.6)
	SynthDSP.fade_out(ring, rate, 0.3)
	return SynthDSP.to_stream(ring, RATE)


## player_step_dirt: footstep on soil and pine needles (pitch-varied at runtime).
static func player_step_dirt() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5D127
	var n: int = SynthDSP.samples(0.3, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.12, 0.002, 0.018, SynthDSP.Filter.LOWPASS, 350.0, 0.8), 1.0)
	SynthDSP.mix(out, _tone_burst(rate, 115.0, 70.0, 0.02, 0.1, 0.002, 0.02), 0.4)
	SynthDSP.mix(out, _grains(rate, rng, 0.14, 900.0, SynthDSP.Filter.BANDPASS, 1600.0, 0.6, 0.035), 0.55, SynthDSP.samples(0.008, rate))
	SynthDSP.mix(out, _grains(rate, rng, 0.08, 500.0, SynthDSP.Filter.HIGHPASS, 3500.0, 0.7, 0.02), 0.25, SynthDSP.samples(0.02, rate))
	SynthDSP.normalize(out, 0.8)
	SynthDSP.fade_out(out, rate, 0.03)
	return SynthDSP.to_stream(out, RATE)


## player_step_wood: footstep on old floorboards: hollow knock and a small creak.
static func player_step_wood() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x30D
	var n: int = SynthDSP.samples(0.3, rate)
	var out := _modal(rate, rng, [175.0, 410.0, 760.0, 1240.0], [0.06, 0.04, 0.03, 0.02], [1.0, 0.6, 0.35, 0.2], 0.3)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.03, 0.0005, 0.006, SynthDSP.Filter.LOWPASS, 2000.0, 0.7), 0.5)
	var cl: int = SynthDSP.samples(0.14, rate)
	var creak := SynthDSP.impulse_train(SynthDSP.curve(cl, rate, [0.0, 180.0, 0.14, 135.0], 0), rate, rng, 0.3, 0.5)
	SynthDSP.biquad(creak, rate, SynthDSP.Filter.BANDPASS, 900.0, 8.0)
	SynthDSP.multiply(creak, SynthDSP.curve(cl, rate, [0.0, 0.0, 0.04, 1.0, 0.14, 0.0], 1))
	SynthDSP.normalize(creak, 1.0)
	SynthDSP.mix(out, creak, 0.15, SynthDSP.samples(0.03, rate))
	SynthDSP.normalize(out, 0.8)
	SynthDSP.fade_out(out, rate, 0.03)
	return SynthDSP.to_stream(out, RATE)


## apple_bite: crisp crunch with a juicy edge.
static func apple_bite() -> AudioStreamWAV:
	var rate: float = CRISP_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xA991E
	var n: int = SynthDSP.samples(0.4, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.03, 0.0002, 0.004, SynthDSP.Filter.HIGHPASS, 1800.0, 0.7), 1.0)
	var crunch := _grains(rate, rng, 0.22, 1600.0, SynthDSP.Filter.HIGHPASS, 1500.0, 0.7, 0.06)
	SynthDSP.biquad(crunch, rate, SynthDSP.Filter.PEAK, 3200.0, 1.5, 6.0)
	SynthDSP.mix(out, crunch, 0.9, SynthDSP.samples(0.004, rate))
	var jl: int = SynthDSP.samples(0.25, rate)
	var juice := SynthDSP.white(jl, rng)
	SynthDSP.biquad(juice, rate, SynthDSP.Filter.BANDPASS, 2600.0, 3.0)
	var wet := SynthDSP.random_walk(jl, rate, rng, 60.0)
	for i in jl:
		juice[i] *= maxf(0.0, wet[i])
	SynthDSP.multiply(juice, SynthDSP.env_ad(jl, rate, 0.01, 0.1))
	SynthDSP.mix(out, juice, 0.3, SynthDSP.samples(0.03, rate))
	SynthDSP.normalize(out, 0.85)
	SynthDSP.fade_out(out, rate, 0.04)
	return SynthDSP.to_stream(out, CRISP_RATE)


## chew: three muffled chews (crunch grains, wet squelch, jaw thump).
static func chew() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC4E3
	var n: int = SynthDSP.samples(1.0, rate)
	var out := SynthDSP.silence(n)
	for at in PackedFloat32Array([0.0, 0.34, 0.66]):
		var start: int = SynthDSP.samples(at, rate)
		var g: float = rng.randf_range(0.8, 1.0)
		SynthDSP.mix(out, _grains(rate, rng, 0.2, 700.0, SynthDSP.Filter.LOWPASS, 2500.0, 0.7, 0.07), 0.7 * g, start)
		var sl: int = SynthDSP.samples(0.2, rate)
		var squelch := SynthDSP.formant(SynthDSP.white(sl, rng), rate, SynthDSP.curve(sl, rate, [0.0, 3.0, 0.2, 4.0], 0), 0.8)
		SynthDSP.multiply(squelch, SynthDSP.env_ad(sl, rate, 0.02, 0.05))
		SynthDSP.mix(out, squelch, 0.5 * g, start + SynthDSP.samples(0.03, rate))
		SynthDSP.mix(out, _tone_burst(rate, 95.0, 75.0, 0.02, 0.12, 0.002, 0.03), 0.45 * g, start)
	SynthDSP.lowpass(out, rate, 3500.0)
	SynthDSP.normalize(out, 0.75)
	SynthDSP.fade_out(out, rate, 0.05)
	return SynthDSP.to_stream(out, RATE)


## swallow: wet click and a throaty gulp.
static func swallow() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x6017
	var n: int = SynthDSP.samples(0.5, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.04, 0.0005, 0.008, SynthDSP.Filter.BANDPASS, 1500.0, 4.0), 0.6, SynthDSP.samples(0.03, rate))
	SynthDSP.mix(out, _tone_burst(rate, 320.0, 120.0, 0.03, 0.18, 0.004, 0.06), 0.9, SynthDSP.samples(0.06, rate))
	var gl: int = SynthDSP.samples(0.16, rate)
	var gulp := SynthDSP.formant(SynthDSP.white(gl, rng), rate, SynthDSP.constant(gl, 3.0), 0.75, 1.5)
	SynthDSP.multiply(gulp, SynthDSP.env_ad(gl, rate, 0.01, 0.04))
	SynthDSP.mix(out, gulp, 0.5, SynthDSP.samples(0.07, rate))
	SynthDSP.mix(out, _tone_burst(rate, 75.0, 60.0, 0.02, 0.15, 0.003, 0.05), 0.5, SynthDSP.samples(0.1, rate))
	SynthDSP.lowpass(out, rate, 2500.0)
	SynthDSP.normalize(out, 0.7)
	SynthDSP.fade_out(out, rate, 0.05)
	return SynthDSP.to_stream(out, RATE)


## can_open: tin can pull-tab: lever click with metal ring, gas pop, tearing crinkle.
static func can_open() -> AudioStreamWAV:
	var rate: float = CRISP_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xCA9
	var n: int = SynthDSP.samples(0.6, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.02, 0.0002, 0.002, SynthDSP.Filter.HIGHPASS, 2500.0, 0.7), 0.7)
	SynthDSP.mix(out, _modal(rate, rng, [2450.0, 3920.0, 5710.0], [0.03, 0.02, 0.015], [1.0, 0.7, 0.45], 0.12), 0.35)
	var pop_at: int = SynthDSP.samples(0.12, rate)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.2, 0.002, 0.06, SynthDSP.Filter.HIGHPASS, 2500.0, 0.7), 0.8, pop_at)
	SynthDSP.mix(out, _tone_burst(rate, 230.0, 180.0, 0.01, 0.05, 0.001, 0.015), 0.45, pop_at)
	SynthDSP.mix(out, _modal(rate, rng, [3100.0, 4700.0], [0.04, 0.025], [0.6, 0.4], 0.12), 0.2, pop_at)
	var tear := _grains(rate, rng, 0.27, 400.0, SynthDSP.Filter.HIGHPASS, 3000.0, 0.7, 0.12)
	SynthDSP.mix(out, tear, 0.3, SynthDSP.samples(0.15, rate))
	SynthDSP.normalize(out, 0.85)
	SynthDSP.fade_out(out, rate, 0.04)
	return SynthDSP.to_stream(out, CRISP_RATE)


## wrapper_rustle: ration wrapper torn open: crinkle bursts and a ripping tear.
static func wrapper_rustle() -> AudioStreamWAV:
	var rate: float = CRISP_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x3A99
	var n: int = SynthDSP.samples(0.8, rate)
	var out := SynthDSP.silence(n)
	var density: PackedFloat32Array = [200.0, 1400.0, 2500.0, 1800.0, 900.0, 1600.0, 700.0, 300.0]
	var seg: int = n / density.size()
	for s in density.size():
		var grains := SynthDSP.crackle(seg + SynthDSP.samples(0.01, rate), rate, rng, density[s], 1.0, 0.0015)
		SynthDSP.mix(out, grains, 0.6, s * seg)
	SynthDSP.biquad(out, rate, SynthDSP.Filter.HIGHPASS, 1200.0, 0.7)
	SynthDSP.biquad(out, rate, SynthDSP.Filter.PEAK, 4500.0, 1.2, 4.0)
	var tl: int = SynthDSP.samples(0.33, rate)
	var tear := SynthDSP.white(tl, rng)
	var zip := SynthDSP.random_walk(tl, rate, rng, 70.0)
	for i in tl:
		var z: float = maxf(0.0, zip[i])
		tear[i] *= z * z
	SynthDSP.biquad(tear, rate, SynthDSP.Filter.BANDPASS, 3000.0, 0.8)
	SynthDSP.multiply(tear, SynthDSP.curve(tl, rate, [0.0, 0.0, 0.03, 1.0, 0.25, 0.8, 0.33, 0.0], 1))
	SynthDSP.mix(out, tear, 1.6, SynthDSP.samples(0.12, rate))
	SynthDSP.fade_in(out, rate, 0.005)
	SynthDSP.normalize(out, 0.8)
	SynthDSP.fade_out(out, rate, 0.06)
	return SynthDSP.to_stream(out, CRISP_RATE)


## pickup: hand grabbing an item: short fabric rustle and a soft thump.
static func pickup() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x91C
	var n: int = SynthDSP.samples(0.3, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.25, 0.01, 0.05, SynthDSP.Filter.BANDPASS, 1400.0, 0.8), 0.8)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.1, 0.002, 0.02, SynthDSP.Filter.LOWPASS, 250.0, 0.8), 0.9, SynthDSP.samples(0.04, rate))
	SynthDSP.mix(out, _tone_burst(rate, 130.0, 90.0, 0.02, 0.1, 0.002, 0.03), 0.35, SynthDSP.samples(0.04, rate))
	SynthDSP.normalize(out, 0.75)
	SynthDSP.fade_out(out, rate, 0.03)
	return SynthDSP.to_stream(out, RATE)


## door_open: latch click, then a long creaking hinge swing.
static func door_open() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xD002
	var n: int = SynthDSP.samples(1.45, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _latch(rate, rng), 0.8)
	var cl: int = SynthDSP.samples(1.13, rate)
	var creak := SynthDSP.impulse_train(SynthDSP.curve(cl, rate, [0.0, 95.0, 0.35, 140.0, 0.75, 115.0, 1.13, 70.0], 1), rate, rng, 0.3, 0.5)
	var body := SynthDSP.silence(cl)
	var freqs: PackedFloat32Array = [420.0, 980.0, 2200.0]
	var qs: PackedFloat32Array = [5.0, 7.0, 9.0]
	for r in freqs.size():
		var band := creak.duplicate()
		SynthDSP.biquad(band, rate, SynthDSP.Filter.BANDPASS, freqs[r], qs[r])
		SynthDSP.mix(body, band, 1.0 / (1.0 + 0.4 * r))
	SynthDSP.normalize(body, 1.0)
	SynthDSP.multiply(body, SynthDSP.curve(cl, rate, [0.0, 0.0, 0.08, 0.9, 0.5, 0.6, 0.8, 1.0, 1.13, 0.0], 1))
	SynthDSP.mix(out, body, 0.8, SynthDSP.samples(0.12, rate))
	SynthDSP.reverb(out, rate, 0.45, 0.5, 0.15, 1.0, 0.005)
	SynthDSP.normalize(out, 0.85)
	SynthDSP.fade_out(out, rate, 0.06)
	return SynthDSP.to_stream(out, RATE)


## door_close: short creak, wooden slam and the latch catching.
static func door_close() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xD0C1
	var n: int = SynthDSP.samples(0.85, rate)
	var out := SynthDSP.silence(n)
	var cl: int = SynthDSP.samples(0.18, rate)
	var creak := SynthDSP.impulse_train(SynthDSP.curve(cl, rate, [0.0, 120.0, 0.18, 90.0], 0), rate, rng, 0.3, 0.5)
	SynthDSP.biquad(creak, rate, SynthDSP.Filter.BANDPASS, 760.0, 6.0)
	SynthDSP.multiply(creak, SynthDSP.curve(cl, rate, [0.0, 0.0, 0.03, 1.0, 0.18, 0.0], 1))
	SynthDSP.normalize(creak, 1.0)
	SynthDSP.mix(out, creak, 0.3)
	var slam_at: int = SynthDSP.samples(0.2, rate)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.25, 0.001, 0.035, SynthDSP.Filter.LOWPASS, 600.0, 0.8), 1.0, slam_at)
	SynthDSP.mix(out, _modal(rate, rng, [118.0, 254.0, 517.0], [0.12, 0.08, 0.05], [1.0, 0.7, 0.4], 0.5), 0.8, slam_at)
	SynthDSP.mix(out, _tone_burst(rate, 80.0, 62.0, 0.03, 0.3, 0.002, 0.08), 0.5, slam_at)
	SynthDSP.mix(out, _latch(rate, rng), 0.5, SynthDSP.samples(0.225, rate))
	SynthDSP.reverb(out, rate, 0.5, 0.5, 0.2, 1.0, 0.005)
	SynthDSP.normalize(out, 0.9)
	SynthDSP.fade_out(out, rate, 0.08)
	return SynthDSP.to_stream(out, RATE)


## flashlight_click: press and spring-release of a plastic switch.
static func flashlight_click() -> AudioStreamWAV:
	var rate: float = CRISP_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xF1A5
	var n: int = SynthDSP.samples(0.12, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _click(rate, rng, 3600.0), 1.0)
	SynthDSP.mix(out, _click(rate, rng, 4400.0), 0.55, SynthDSP.samples(0.03, rate))
	SynthDSP.normalize(out, 0.8)
	SynthDSP.fade_out(out, rate, 0.01)
	return SynthDSP.to_stream(out, CRISP_RATE)


## heartbeat: one lub-dub, deep and saturated so it reads on phone speakers.
static func heartbeat() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4EA27
	var n: int = SynthDSP.samples(0.9, rate)
	var out := SynthDSP.silence(n)
	SynthDSP.mix(out, _tone_burst(rate, 62.0, 42.0, 0.04, 0.4, 0.004, 0.07), 1.0)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.15, 0.002, 0.03, SynthDSP.Filter.LOWPASS, 160.0, 0.8), 0.8)
	var dub_at: int = SynthDSP.samples(0.27, rate)
	SynthDSP.mix(out, _tone_burst(rate, 72.0, 50.0, 0.03, 0.35, 0.003, 0.05), 0.7, dub_at)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.12, 0.002, 0.025, SynthDSP.Filter.LOWPASS, 180.0, 0.8), 0.5, dub_at)
	SynthDSP.soft_clip(out, 2.2)
	SynthDSP.lowpass(out, rate, 400.0)
	SynthDSP.biquad(out, rate, SynthDSP.Filter.HIGHPASS, 25.0, 0.7)
	SynthDSP.normalize(out, 0.9)
	SynthDSP.fade_out(out, rate, 0.05)
	return SynthDSP.to_stream(out, RATE)


## ui_click: short, dark menu tick.
static func ui_click() -> AudioStreamWAV:
	var rate: float = CRISP_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x0C11
	var n: int = SynthDSP.samples(0.08, rate)
	var out := SynthDSP.sine(n, rate, 1650.0)
	SynthDSP.multiply(out, SynthDSP.env_ad(n, rate, 0.0008, 0.01))
	var octave := SynthDSP.sine(n, rate, 3300.0)
	SynthDSP.multiply(octave, SynthDSP.env_ad(n, rate, 0.0005, 0.006))
	SynthDSP.mix(out, octave, 0.25)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.01, 0.0002, 0.0015, SynthDSP.Filter.HIGHPASS, 4000.0, 0.7), 0.3)
	SynthDSP.normalize(out, 0.6)
	SynthDSP.fade_out(out, rate, 0.01)
	return SynthDSP.to_stream(out, CRISP_RATE)


# --- Building blocks ---------------------------------------------------------------

## White noise through one biquad under an attack/decay envelope.
static func _noise_burst(rate: float, rng: RandomNumberGenerator, length_s: float, attack: float, decay: float, type: SynthDSP.Filter, freq: float, q: float) -> PackedFloat32Array:
	var n: int = SynthDSP.samples(length_s, rate)
	var burst := SynthDSP.white(n, rng)
	SynthDSP.biquad(burst, rate, type, freq, q)
	SynthDSP.multiply(burst, SynthDSP.env_ad(n, rate, attack, decay))
	return burst


## Sine gliding exponentially from f_from to f_to under an AD envelope.
static func _tone_burst(rate: float, f_from: float, f_to: float, glide_tau: float, length_s: float, attack: float, decay: float) -> PackedFloat32Array:
	var n: int = SynthDSP.samples(length_s, rate)
	var tone := SynthDSP.sine_curve(SynthDSP.glide(n, rate, f_from, f_to, glide_tau), rate)
	SynthDSP.multiply(tone, SynthDSP.env_ad(n, rate, attack, decay))
	return tone


## Struck object: decaying modes (Hz, decay s, gain) plus a tiny noise strike.
static func _modal(rate: float, rng: RandomNumberGenerator, freqs: PackedFloat32Array, decays: PackedFloat32Array, gains: PackedFloat32Array, length_s: float) -> PackedFloat32Array:
	var n: int = SynthDSP.samples(length_s, rate)
	var out := SynthDSP.silence(n)
	for m in freqs.size():
		var mode := SynthDSP.sine(n, rate, freqs[m], rng.randf() * TAU)
		SynthDSP.multiply(mode, SynthDSP.env_ad(n, rate, 0.0005, decays[m]))
		SynthDSP.mix(out, mode, gains[m])
	var strike := SynthDSP.white(mini(n, SynthDSP.samples(0.004, rate)), rng, 0.3)
	SynthDSP.mix(out, strike)
	return out


## Granular crunch: crackle grains through one filter under a decay envelope.
static func _grains(rate: float, rng: RandomNumberGenerator, length_s: float, density: float, type: SynthDSP.Filter, freq: float, q: float, decay: float) -> PackedFloat32Array:
	var n: int = SynthDSP.samples(length_s, rate)
	var grains := SynthDSP.crackle(n, rate, rng, density, 1.0, 0.004)
	SynthDSP.biquad(grains, rate, type, freq, q)
	SynthDSP.multiply(grains, SynthDSP.env_ad(n, rate, 0.002, decay))
	return grains


## Metal latch click: sharp noise tick plus two short metallic modes.
static func _latch(rate: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _noise_burst(rate, rng, 0.06, 0.0003, 0.002, SynthDSP.Filter.HIGHPASS, 2000.0, 0.7)
	SynthDSP.mix(out, _modal(rate, rng, [1800.0, 3100.0], [0.02, 0.012], [1.0, 0.6], 0.06), 0.5)
	return out


## Plastic switch click resonating at `freq`.
static func _click(rate: float, rng: RandomNumberGenerator, freq: float) -> PackedFloat32Array:
	var out := _noise_burst(rate, rng, 0.02, 0.0001, 0.0007, SynthDSP.Filter.HIGHPASS, 2000.0, 0.7)
	SynthDSP.mix(out, _noise_burst(rate, rng, 0.02, 0.0002, 0.004, SynthDSP.Filter.BANDPASS, freq, 8.0), 2.5)
	return out


## One breath event at `start` seconds lasting `dur`: formant-filtered
## turbulence (inhale "hee", exhale "haa"); exhales carry a strained voice.
static func _breath(out: PackedFloat32Array, rate: float, rng: RandomNumberGenerator, start: float, dur: float, exhale: bool) -> void:
	var n: int = SynthDSP.samples(dur, rate)
	var src := SynthDSP.white(n, rng, 0.8)
	SynthDSP.mix(src, SynthDSP.pink(n, rng), 0.6)
	if exhale:
		var voice := SynthDSP.saw(SynthDSP.curve(n, rate, [0.0, 112.0, dur, 98.0], 0), rate)
		SynthDSP.mix(src, voice, 0.12)
	var vowel_points: PackedFloat32Array = [0.0, 2.0, dur, 1.2]
	var env_points: PackedFloat32Array = [0.0, 0.0, dur * 0.7, 0.75, dur, 0.0]
	if exhale:
		vowel_points = PackedFloat32Array([0.0, 0.2, dur, 3.0])
		env_points = PackedFloat32Array([0.0, 0.0, 0.06, 1.0, dur * 0.55, 0.7, dur, 0.0])
	var shaped := SynthDSP.formant(src, rate, SynthDSP.curve(n, rate, vowel_points, 1), 1.0, 0.7)
	SynthDSP.mix(shaped, src, 0.08)
	var env := SynthDSP.curve(n, rate, env_points, 1)
	SynthDSP.multiply(shaped, env)
	SynthDSP.mix(out, shaped, rng.randf_range(0.85, 1.0), SynthDSP.samples(start, rate), true)
