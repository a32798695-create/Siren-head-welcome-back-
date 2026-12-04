class_name SynthSiren
extends RefCounted
## Sound recipes for Siren Head's "voice": mechanical civil-defence sirens,
## the garbled emergency broadcast, the hunting scream and radio static.
##
## A mechanical siren is air chopped by a spinning rotor: a strongly
## odd-harmonic, slightly nasal tone whose pitch and loudness follow the motor
## speed, plus breathy "chopped air" noise. The horn rotates, so loudness and
## brightness swell periodically. Over a forest the listener mostly hears
## reflections, hence the multi-tap echo and long reverb.

const RATE := 22050
const SCREAM_RATE := 32000


## siren_wail: slow civil-defence wail (~2.5 s spin-up, plateau, spin-down),
## dual-tone chopper timbre, rotation swells, huge outdoor echo and reverb.
static func wail() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5173A1
	var nt: int = SynthDSP.samples(7.0, rate)
	var n: int = SynthDSP.samples(8.6, rate)
	var speed := _wail_motor(nt, rate)
	var freq := PackedFloat32Array()
	freq.resize(nt)
	var drive := PackedFloat32Array()
	drive.resize(nt)
	for i in nt:
		var s: float = speed[i]
		freq[i] = 92.0 + 358.0 * s
		drive[i] = 1.3 + 1.7 * s
	var tone := _dual_chopper(freq, rate, drive, 1.19, 0.8, rng)
	# Loudness follows the motor; the rotating horn adds slow swells and
	# opens the brightness when it faces the listener.
	var bright := PackedFloat32Array()
	bright.resize(nt)
	for i in nt:
		var t: float = i / rate
		var s: float = speed[i]
		var rot: float = 0.5 + 0.5 * cos(TAU * (t - 3.0) / 5.2)
		tone[i] *= pow(s, 0.6) * (0.55 + 0.45 * rot)
		bright[i] = 1300.0 + 4300.0 * rot * s
	SynthDSP.svf(tone, rate, bright, 0.15, SynthDSP.Filter.LOWPASS)
	SynthDSP.fade_out(tone, rate, 0.4)
	_horn_colour(tone, rate)
	SynthDSP.pad(tone, n - nt)
	_outdoor_space(tone, rate, 1.0)
	SynthDSP.soft_clip(tone, 1.4)
	_clean_lows(tone, rate, 120.0)
	SynthDSP.normalize(tone, 0.92)
	SynthDSP.fade_out(tone, rate, 0.25)
	return SynthDSP.to_stream(tone, RATE)


## siren_warble: fast up/down warbling alarm with spin-up and spin-down.
static func warble() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x3A8B1E
	var nt: int = SynthDSP.samples(5.3, rate)
	var n: int = SynthDSP.samples(6.4, rate)
	var freq := PackedFloat32Array()
	freq.resize(nt)
	var drive := PackedFloat32Array()
	drive.resize(nt)
	var amp := PackedFloat32Array()
	amp.resize(nt)
	var wph: float = 0.0
	for i in nt:
		var t: float = i / rate
		# Motor: quick spin-up, warble section, spin-down.
		var s: float = 1.0 - exp(-t / 0.22)
		if t > 4.4:
			s *= exp(-(t - 4.4) / 0.45)
		# Warble rate accelerates slightly, shape between sine and triangle.
		wph += TAU * (3.1 + 0.5 * minf(t / 4.0, 1.0)) / rate
		var w: float = sin(wph)
		w = w * (1.35 - 0.35 * w * w)
		freq[i] = (110.0 + 380.0 * s) * (1.0 + 0.2 * w * smoothstep(0.25, 0.7, t))
		drive[i] = 1.6 + 1.6 * s
		amp[i] = pow(s, 0.5)
	var tone := _dual_chopper(freq, rate, drive, 1.19, 0.75, rng)
	SynthDSP.multiply(tone, amp)
	SynthDSP.lowpass(tone, rate, 5200.0)
	SynthDSP.fade_out(tone, rate, 0.3)
	_horn_colour(tone, rate)
	SynthDSP.pad(tone, n - nt)
	_outdoor_space(tone, rate, 0.75)
	SynthDSP.soft_clip(tone, 1.5)
	_clean_lows(tone, rate, 130.0)
	SynthDSP.normalize(tone, 0.9)
	SynthDSP.fade_out(tone, rate, 0.2)
	return SynthDSP.to_stream(tone, RATE)


## siren_broadcast: emergency dual-tone bursts (853 + 960 Hz), a garbled
## formant "voice" with pitch jitter, reversed syllables and bit-crushing,
## radio static and distortion, all thrown over the forest by the horn.
static func broadcast() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xB40ADC
	var n: int = SynthDSP.samples(8.0, rate)
	var radio := SynthDSP.silence(n)
	# Attention signal: three dual-tone bursts, then a final blip.
	var bursts: PackedFloat32Array = [0.05, 0.6, 0.72, 1.27, 1.39, 1.94, 7.05, 7.4]
	for b in range(0, bursts.size(), 2):
		var start: int = SynthDSP.samples(bursts[b], rate)
		var length: int = SynthDSP.samples(bursts[b + 1] - bursts[b], rate)
		var tone := SynthDSP.sine(length, rate, 853.0)
		SynthDSP.mix(tone, SynthDSP.sine(length, rate, 960.0))
		SynthDSP.fade_in(tone, rate, 0.006)
		SynthDSP.fade_out(tone, rate, 0.006)
		SynthDSP.mix(radio, tone, 0.42, start)
	SynthDSP.soft_clip(radio, 2.4)
	var voice := _babble(rng, rate, 2.15, 6.85)
	SynthDSP.mix(radio, voice, 0.9)
	# Radio band (telephone-like) and a little more grit.
	SynthDSP.biquad(radio, rate, SynthDSP.Filter.HIGHPASS, 330.0, 0.8)
	SynthDSP.biquad(radio, rate, SynthDSP.Filter.LOWPASS, 3300.0, 0.9)
	SynthDSP.biquad(radio, rate, SynthDSP.Filter.PEAK, 1700.0, 1.2, 4.0)
	# Static bed: louder between the tones and around the voice.
	var hiss := SynthDSP.white(n, rng, 1.0)
	SynthDSP.biquad(hiss, rate, SynthDSP.Filter.HIGHPASS, 600.0, 0.7)
	SynthDSP.lowpass(hiss, rate, 6500.0)
	var hiss_level := SynthDSP.curve(n, rate, [0.0, 0.0, 0.05, 0.1, 2.0, 0.1, 2.15, 0.22, 6.9, 0.16, 7.0, 0.28, 7.6, 0.2, 8.0, 0.0], 1)
	SynthDSP.multiply(hiss, hiss_level)
	SynthDSP.mix(hiss, SynthDSP.crackle(n, rate, rng, 22.0, 0.55, 0.003))
	SynthDSP.mix(radio, hiss)
	SynthDSP.soft_clip(radio, 1.8)
	_outdoor_space(radio, rate, 0.6)
	_clean_lows(radio, rate, 200.0)
	SynthDSP.normalize(radio, 0.9)
	SynthDSP.fade_out(radio, rate, 0.15)
	return SynthDSP.to_stream(radio, RATE)


## siren_scream: overdriven, detuned dual sirens shrieking upward with noise.
static func scream() -> AudioStreamWAV:
	var rate: float = SCREAM_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5C2EA4
	var n: int = SynthDSP.samples(3.0, rate)
	var freq := PackedFloat32Array()
	freq.resize(n)
	var drive := PackedFloat32Array()
	drive.resize(n)
	var amp := PackedFloat32Array()
	amp.resize(n)
	var jitter := SynthDSP.random_walk(n, rate, rng, 18.0)
	for i in n:
		var t: float = i / rate
		var f: float = 230.0 + 1020.0 * (1.0 - exp(-t / 0.33))
		f += 170.0 * smoothstep(0.9, 2.3, t)
		f *= 1.0 + (0.028 * sin(TAU * 6.5 * t) + 0.012 * jitter[i]) * smoothstep(0.5, 1.2, t)
		if t > 2.3:
			f *= 1.0 - 0.5 * smoothstep(2.3, 3.0, t)
		freq[i] = f
		drive[i] = 3.5 + 2.0 * smoothstep(0.0, 0.8, t)
		amp[i] = smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(2.45, 3.0, t))
	var a := _chopper(freq, rate, drive, 0.35, rng, 0.0)
	var b_freq := freq.duplicate()
	SynthDSP.scale(b_freq, 1.059)
	SynthDSP.mix(a, _chopper(b_freq, rate, drive, 0.35, rng, 1.3), 0.85)
	var c_freq := freq.duplicate()
	SynthDSP.scale(c_freq, 1.502)
	SynthDSP.mix(a, _chopper(c_freq, rate, drive, 0.2, rng, 2.1), 0.4)
	# Rushing air: noise through a band-pass riding above the pitch.
	var air := SynthDSP.white(n, rng, 1.0)
	var air_cut := freq.duplicate()
	SynthDSP.scale(air_cut, 2.3)
	SynthDSP.svf(air, rate, air_cut, 0.55, SynthDSP.Filter.BANDPASS)
	SynthDSP.mix(a, air, 0.9)
	SynthDSP.multiply(a, amp)
	SynthDSP.highpass(a, rate, 160.0)
	SynthDSP.soft_clip(a, 2.6)
	SynthDSP.biquad(a, rate, SynthDSP.Filter.PEAK, 2600.0, 1.0, 3.0)
	SynthDSP.lowpass(a, rate, 9000.0)
	SynthDSP.reverb(a, rate, 0.55, 0.5, 0.22, 1.0, 0.012)
	_clean_lows(a, rate, 170.0)
	SynthDSP.normalize(a, 0.97)
	SynthDSP.fade_out(a, rate, 0.08)
	return SynthDSP.to_stream(a, SCREAM_RATE)


## siren_static_loop: radio hiss with crackle, fizz bursts and a faint
## heterodyne whistle. Exactly periodic (6 s), so the loop seam is invisible.
static func static_loop() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x57A71C
	var n: int = SynthDSP.samples(6.0, rate)
	var warm: int = SynthDSP.samples(0.1, rate)
	var hiss := SynthDSP.wrap(SynthDSP.white(n, rng, 1.0), warm)
	SynthDSP.biquad(hiss, rate, SynthDSP.Filter.HIGHPASS, 420.0, 0.7)
	SynthDSP.biquad(hiss, rate, SynthDSP.Filter.LOWPASS, 5400.0, 0.7)
	SynthDSP.biquad(hiss, rate, SynthDSP.Filter.PEAK, 2300.0, 0.9, 3.0)
	hiss = SynthDSP.unwrap(hiss, warm)
	# Slow level drift built from whole cycles of the loop length.
	for i in n:
		var u: float = TAU * i / n
		hiss[i] *= 0.3 * (0.8 + 0.12 * sin(u + 0.4) + 0.08 * sin(3.0 * u + 1.7))
	var pops := SynthDSP.wrap(SynthDSP.crackle(n, rate, rng, 16.0, 0.9, 0.003, true), warm)
	SynthDSP.biquad(pops, rate, SynthDSP.Filter.HIGHPASS, 250.0, 0.7)
	SynthDSP.mix(hiss, SynthDSP.unwrap(pops, warm))
	# Fizz bursts: short gated noise clusters.
	for k in 5:
		var length: int = SynthDSP.samples(rng.randf_range(0.04, 0.16), rate)
		var burst := SynthDSP.white(length, rng, 1.0)
		SynthDSP.highpass(burst, rate, 1800.0)
		SynthDSP.multiply(burst, SynthDSP.random_walk(length, rate, rng, 90.0))
		SynthDSP.fade_in(burst, rate, 0.004)
		SynthDSP.fade_out(burst, rate, 0.01)
		SynthDSP.mix(hiss, burst, 0.35, rng.randi_range(0, n - 1), true)
	# Faint heterodyne whistle drifting down.
	var wl: int = SynthDSP.samples(1.4, rate)
	var whistle := SynthDSP.sine_curve(SynthDSP.glide(wl, rate, 1850.0, 1620.0, 0.8), rate)
	SynthDSP.multiply(whistle, SynthDSP.env_ad(wl, rate, 0.3, 0.45))
	SynthDSP.mix(hiss, whistle, 0.025, SynthDSP.samples(2.2, rate), true)
	SynthDSP.remove_dc(hiss)
	SynthDSP.normalize(hiss, 0.7)
	return SynthDSP.to_stream(hiss, RATE, true)


## death_static: violent, stuttering static burst with siren squeals and a
## mains buzz that collapses into a dying hiss.
static func death_static() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xDEAD57
	var n: int = SynthDSP.samples(2.5, rate)
	var noise := SynthDSP.white(n, rng, 1.0)
	SynthDSP.highpass(noise, rate, 180.0)
	# Stutter gate: random segments of 15..70 ms at random levels.
	var gate := PackedFloat32Array()
	gate.resize(n)
	var i: int = 0
	var level: float = 1.0
	while i < n:
		var seg: int = SynthDSP.samples(rng.randf_range(0.015, 0.07), rate)
		var roll: float = rng.randf()
		level = 1.0 if roll < 0.45 else (0.55 if roll < 0.7 else (0.12 if roll < 0.9 else 0.0))
		for k in seg:
			if i >= n:
				break
			gate[i] = level
			i += 1
	SynthDSP.lowpass(gate, rate, 400.0)
	SynthDSP.multiply(noise, gate)
	var buzz := SynthDSP.square(SynthDSP.constant(n, 55.0), rate, 0.35)
	SynthDSP.multiply(buzz, gate)
	SynthDSP.mix(noise, buzz, 0.35)
	# Siren squeals torn out of the static.
	var squeals: PackedFloat32Array = [0.08, 0.32, 1800.0, 3300.0, 0.62, 0.25, 2900.0, 1500.0, 1.15, 0.4, 1400.0, 3600.0]
	for s in range(0, squeals.size(), 4):
		var length: int = SynthDSP.samples(squeals[s + 1], rate)
		var sq := SynthDSP.sine_curve(SynthDSP.curve(length, rate, [0.0, squeals[s + 2], squeals[s + 1], squeals[s + 3]], 2), rate)
		SynthDSP.soft_clip(sq, 5.0)
		SynthDSP.fade_in(sq, rate, 0.01)
		SynthDSP.fade_out(sq, rate, 0.03)
		SynthDSP.mix(noise, sq, 0.55, SynthDSP.samples(squeals[s], rate))
	SynthDSP.bitcrush(noise, 5.0, 2)
	SynthDSP.hard_clip(noise, 0.85)
	_clean_lows(noise, rate, 40.0)
	# Collapse into a dying hiss after ~1.95 s.
	var env := SynthDSP.curve(n, rate, [0.0, 1.0, 1.9, 1.0, 1.98, 0.22, 2.5, 0.0], 0)
	SynthDSP.multiply(noise, env)
	SynthDSP.normalize(noise, 0.95)
	SynthDSP.fade_out(noise, rate, 0.05)
	return SynthDSP.to_stream(noise, RATE)


# --- Building blocks ---------------------------------------------------------------

## Motor speed 0..1 for the wail: exponential spin-up to 2.5 s, plateau with
## a slight load wobble until 4.4 s, exponential spin-down afterwards.
static func _wail_motor(n: int, rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var rise_norm: float = 1.0 / (1.0 - exp(-2.5 / 0.85))
	for i in n:
		var t: float = i / rate
		var s: float
		if t < 2.5:
			s = (1.0 - exp(-t / 0.85)) * rise_norm
		elif t < 4.4:
			s = 1.0 + 0.008 * sin(TAU * 0.9 * (t - 2.5))
		else:
			s = exp(-(t - 4.4) / 1.5)
		out[i] = s
	return out


## One mechanical-chopper siren voice following `freq`. `drive` (per sample)
## sets how square/odd-harmonic the tone is; `air` adds noise gated by the
## rotor ports (the breathy edge of a real siren).
static func _chopper(freq: PackedFloat32Array, rate: float, drive: PackedFloat32Array, air: float, rng: RandomNumberGenerator, phase: float) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var ph: float = phase
	var k: float = TAU / rate
	for i in n:
		ph += k * freq[i]
		var s: float = sin(ph)
		# s + 0.22 * sin(3 ph), using sin(3x) = 3 sin x - 4 sin^3 x.
		var shaped: float = s * (1.66 - 0.88 * s * s)
		var v: float = tanh(drive[i] * shaped)
		out[i] = v + 0.06 * s * s + air * maxf(s, 0.0) * (rng.randf() - 0.5)
	return out


## Two chopper rings (pitch ratio `ratio`) mixed: the classic dual-tone
## civil-defence chord. `second` is the level of the upper ring.
static func _dual_chopper(freq: PackedFloat32Array, rate: float, drive: PackedFloat32Array, ratio: float, second: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var low := _chopper(freq, rate, drive, 0.1, rng, 0.0)
	var upper_freq := freq.duplicate()
	SynthDSP.scale(upper_freq, ratio)
	SynthDSP.mix(low, _chopper(upper_freq, rate, drive, 0.08, rng, 1.1), second)
	return low


## Removes rumble and intermodulation mud below `cutoff` (12 dB/octave,
## applied twice for a steep 24 dB/octave slope).
static func _clean_lows(buf: PackedFloat32Array, rate: float, cutoff: float) -> void:
	SynthDSP.biquad(buf, rate, SynthDSP.Filter.HIGHPASS, cutoff, 0.6)
	SynthDSP.biquad(buf, rate, SynthDSP.Filter.HIGHPASS, cutoff, 0.6)


## Horn colouring: no rumble, a nasal mid peak, softened top end.
static func _horn_colour(buf: PackedFloat32Array, rate: float) -> void:
	SynthDSP.biquad(buf, rate, SynthDSP.Filter.HIGHPASS, 140.0, 0.7)
	SynthDSP.biquad(buf, rate, SynthDSP.Filter.PEAK, 1500.0, 1.4, 5.0)
	SynthDSP.biquad(buf, rate, SynthDSP.Filter.HIGH_SHELF, 4200.0, 0.7, -5.0)


## Distant outdoor space: discrete reflections off the tree lines plus a long
## diffuse tail. `size` 0..1 scales the wetness.
static func _outdoor_space(buf: PackedFloat32Array, rate: float, size: float) -> void:
	SynthDSP.multitap(buf, rate,
		[0.27, 0.46, 0.71, 1.02, 1.44, 1.97],
		[0.45 * size, 0.36 * size, 0.28 * size, 0.2 * size, 0.14 * size, 0.09 * size],
		2600.0)
	SynthDSP.reverb(buf, rate, 0.86 + 0.06 * size, 0.55, 0.3 + 0.15 * size, 0.85, 0.03)


## Garbled radio "voice" between `start` and `end` seconds: formant-filtered
## glottal pulses with intonation and jitter, consonant bursts, about 40 %
## of the syllables reversed, ring-modulated, bit-crushed and distorted.
static func _babble(rng: RandomNumberGenerator, rate: float, start: float, end: float) -> PackedFloat32Array:
	var n: int = SynthDSP.samples(end + 0.3, rate)
	var voice := SynthDSP.silence(n)
	var t: float = start
	while t < end - 0.1:
		var dur: float = rng.randf_range(0.09, 0.26)
		var length: int = SynthDSP.samples(dur, rate)
		var f0: float = 112.0 * (1.0 + 0.16 * sin(t * 1.7)) * rng.randf_range(0.9, 1.15)
		var pitch := SynthDSP.random_walk(length, rate, rng, 28.0)
		for i in length:
			pitch[i] = f0 * (1.0 + 0.035 * pitch[i]) * (1.0 - 0.12 * float(i) / length)
		var src := SynthDSP.saw(pitch, rate)
		SynthDSP.mix(src, SynthDSP.white(length, rng, 0.35))
		var vowel := SynthDSP.curve(length, rate, [0.0, rng.randf_range(0.0, 4.0), dur, rng.randf_range(0.0, 4.0)], 1)
		var syl := SynthDSP.formant(src, rate, vowel, rng.randf_range(0.92, 1.12), 1.2)
		var env := SynthDSP.curve(length, rate, [0.0, 0.0, 0.02, 1.0, dur - 0.045, 0.8, dur, 0.0], 1)
		SynthDSP.multiply(syl, env)
		if rng.randf() < 0.42:
			syl.reverse()
		var at: int = SynthDSP.samples(t, rate)
		SynthDSP.mix(voice, syl, 1.0, at)
		# Consonant: hissy burst at some syllable onsets.
		if rng.randf() < 0.35:
			var cl: int = SynthDSP.samples(rng.randf_range(0.02, 0.045), rate)
			var cons := SynthDSP.white(cl, rng, 0.6)
			SynthDSP.biquad(cons, rate, SynthDSP.Filter.HIGHPASS, 2600.0, 0.8)
			SynthDSP.multiply(cons, SynthDSP.env_ad(cl, rate, 0.004, 0.012))
			SynthDSP.mix(voice, cons, 1.0, at)
		t += dur + (rng.randf_range(0.18, 0.32) if rng.randf() < 0.18 else rng.randf_range(0.015, 0.07))
	SynthDSP.normalize(voice, 0.8)
	# Garbling: ring modulation, bit-crush with sample-and-hold, overdrive.
	var ring := SynthDSP.sine(n, rate, 71.0)
	for i in n:
		voice[i] *= 0.72 + 0.28 * ring[i]
	SynthDSP.bitcrush(voice, 5.5, 2)
	SynthDSP.soft_clip(voice, 3.0)
	return voice
