class_name SynthMusic
extends RefCounted
## Music recipes: menu drone, gameplay ambient drone, the hunt layer, the
## "spotted" stinger and the rescue swell.
##
## Loops are exactly periodic: pad and drone pitches are quantised to whole
## cycles per loop, every modulation completes whole cycles, events wrap
## around the loop end and stateful filters run on wrapped buffers. Dark pads
## are rendered at half rate and interpolated up (they are low-passed far
## below the half-rate Nyquist), and repeated notes (bells, swells, hits) are
## rendered once and re-pitched by resampling, which keeps generation fast.

const RATE := 22050
const HALF_RATE := 11025

## Hunt layer tempo: one bar = 40708 samples at 22050 Hz (= 130.0 BPM, 4/4),
## so bar-length tiles repeat sample-exactly. The loop is 16 bars (29.5 s).
const CHASE_BAR := 40708
const CHASE_BARS := 16


## music_menu: slow ominous pad (D minor drifting to a Phrygian shadow) under
## distant metallic tones. 24 s loop.
static func music_menu() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x3E2A
	var loop_s: float = 24.0
	var n: int = SynthDSP.samples(loop_s, RATE)
	var nh: int = n / 2
	var root := _saw_stack(nh, HALF_RATE, _q([73.42, 73.6, 146.83], loop_s), [0.5, 0.5, 0.18])
	var minor := _saw_stack(nh, HALF_RATE, _q([110.0, 110.22, 174.61, 174.9], loop_s), [0.32, 0.32, 0.26, 0.26])
	SynthDSP.multiply(minor, SynthDSP.curve(nh, HALF_RATE, [0.0, 1.0, 10.5, 1.0, 13.5, 0.0, 21.5, 0.0, 24.0, 1.0], 1))
	var shadow := _saw_stack(nh, HALF_RATE, _q([116.54, 116.8, 155.56, 155.85], loop_s), [0.3, 0.3, 0.24, 0.24])
	SynthDSP.multiply(shadow, SynthDSP.curve(nh, HALF_RATE, [0.0, 0.0, 10.5, 0.0, 13.5, 1.0, 21.5, 1.0, 24.0, 0.0], 1))
	SynthDSP.mix(root, minor)
	SynthDSP.mix(root, shadow)
	var cutoff := PackedFloat32Array()
	cutoff.resize(nh)
	for i in nh:
		cutoff[i] = 420.0 + 520.0 * (0.5 - 0.5 * cos(TAU * i / nh))
	var pad := _filter_loop_half(root, cutoff, 0.25)
	# Sub drone (D1) with a slow swell, saturated so it reads on small speakers.
	var sub := SynthDSP.sine(nh, HALF_RATE, _q([36.71], loop_s)[0])
	for i in nh:
		sub[i] *= 0.7 + 0.3 * sin(TAU * 2.0 * i / nh)
	SynthDSP.soft_clip(sub, 1.6)
	SynthDSP.mix(pad, sub, 0.22)
	var out := _upsample2(pad)
	# Distant metallic tones, one bell re-pitched.
	var bell := _menu_bell(rng)
	var tones: PackedFloat32Array = [2.5, 1.3348, 0.5, 8.0, 0.9439, 0.38, 13.5, 1.1892, 0.42, 19.0, 1.587, 0.3]
	for k in range(0, tones.size(), 3):
		SynthDSP.mix(out, SynthDSP.resample(bell, tones[k + 1]), tones[k + 2], SynthDSP.samples(tones[k], RATE), true)
	SynthDSP.finalize(out, 0.75)
	return SynthDSP.to_stream(out, RATE, true)


## music_ambient: dark gameplay drone: detuned low saws through a slowly
## moving low-pass, a creeping minor-second dissonance, metallic FM swells,
## a slow sub pulse and breathing noise. 32 s loop.
static func music_ambient() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xA4B1
	var loop_s: float = 32.0
	var n: int = SynthDSP.samples(loop_s, RATE)
	var nh: int = n / 2
	var drone := _saw_stack(nh, HALF_RATE, _q([55.0, 55.25, 82.41, 110.0, 110.3], loop_s), [0.5, 0.5, 0.32, 0.14, 0.14])
	var dissonance := _saw_stack(nh, HALF_RATE, _q([58.27, 58.5, 116.54], loop_s), [0.42, 0.42, 0.12])
	SynthDSP.multiply(dissonance, SynthDSP.curve(nh, HALF_RATE, [0.0, 0.0, 9.0, 0.0, 13.0, 1.0, 18.0, 1.0, 22.0, 0.0, 32.0, 0.0], 1))
	SynthDSP.mix(drone, dissonance)
	# Breathing noise at half rate (periodic white noise, wrapped filtering).
	var warm: int = SynthDSP.samples(0.3, HALF_RATE)
	var breath := SynthDSP.wrap(SynthDSP.white(nh, rng), warm)
	SynthDSP.biquad(breath, HALF_RATE, SynthDSP.Filter.BANDPASS, 380.0, 1.1)
	breath = SynthDSP.unwrap(breath, warm)
	for i in nh:
		breath[i] *= 0.1 * (0.45 + 0.55 * (0.5 + 0.5 * sin(TAU * i / nh + 1.0)))
	SynthDSP.mix(drone, breath)
	var cutoff := PackedFloat32Array()
	cutoff.resize(nh)
	for i in nh:
		cutoff[i] = 140.0 + 380.0 * (0.5 + 0.5 * sin(TAU * 2.0 * i / nh))
	var low := _filter_loop_half(drone, cutoff, 0.45)
	# Slow sub pulse every 2 s (added at half rate, before upsampling).
	var pulse := _sub_pulse()
	for b in 16:
		SynthDSP.mix(low, pulse, 0.55 if b % 2 == 0 else 0.42, SynthDSP.samples(b * 2.0, HALF_RATE), true)
	var out := _upsample2(low)
	# Metallic FM swells: one swell, re-pitched (A4, Bb4, E5).
	var swell := _fm_swell()
	var swells: PackedFloat32Array = [5.0, 1.0, 0.3, 15.5, 1.0595, 0.26, 24.0, 1.4983, 0.18]
	for k in range(0, swells.size(), 3):
		SynthDSP.mix(out, SynthDSP.resample(swell, swells[k + 1]), swells[k + 2], SynthDSP.samples(swells[k], RATE), true)
	SynthDSP.finalize(out, 0.75)
	return SynthDSP.to_stream(out, RATE, true)


## music_chase: tense ~130 BPM hunt layer: pulsing bass ostinato with
## minor-second stabs, low hits, ticking metal, dissonant tremolo strings
## building up, and a riser into the loop restart. 16 bars (29.5 s).
static func music_chase() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC4A5E
	var rate: float = RATE
	var n: int = CHASE_BAR * CHASE_BARS
	var out := SynthDSP.silence(n)
	var eighth: float = CHASE_BAR / 8.0
	var sixteenth: float = CHASE_BAR / 16.0
	# Bass ostinato.
	var d2 := _bass_note(73.42)
	var eb2 := _bass_note(77.78)
	var c2 := _bass_note(65.41)
	var bar_a: Array[PackedFloat32Array] = [d2, d2, d2, d2, d2, d2, eb2, d2]
	var bar_b: Array[PackedFloat32Array] = [d2, d2, d2, d2, c2, c2, eb2, eb2]
	var form: String = "AAABAAABAAABAABB"
	for bar in CHASE_BARS:
		var notes: Array[PackedFloat32Array] = bar_b if form[bar] == "B" else bar_a
		for e in 8:
			var gain: float = 1.0 if (e == 0 or e == 4) else (0.85 if e == 7 else 0.7)
			SynthDSP.mix(out, notes[e], gain * 0.75, bar * CHASE_BAR + roundi(e * eighth), true)
	# Low hits: every downbeat, syncopated pushes, denser near the end.
	var hit := _chase_hit(rng)
	for bar in CHASE_BARS:
		SynthDSP.mix(out, hit, 1.0, bar * CHASE_BAR, true)
		if bar % 4 == 3:
			SynthDSP.mix(out, hit, 0.8, bar * CHASE_BAR + roundi(5 * eighth), true)
		if bar >= 12:
			SynthDSP.mix(out, hit, 0.65, bar * CHASE_BAR + roundi(4 * eighth), true)
	# Ticking metal on the 16th grid from bar 2.
	var tick := _tick(rng, 0.012, 0.05)
	var open_tick := _tick(rng, 0.04, 0.12)
	for bar in range(2, CHASE_BARS):
		for s in 16:
			var gain: float = 0.07
			if s % 4 == 0:
				gain = 0.1
			elif s % 4 == 2:
				gain = 0.16
			var at: int = bar * CHASE_BAR + roundi(s * sixteenth)
			if bar >= 8 and s == 14:
				SynthDSP.mix(out, open_tick, 0.2, at, true)
			else:
				SynthDSP.mix(out, tick, gain * 0.55, at, true)
	# Dissonant tremolo strings: one-bar tiles repeated, then a crescendo.
	var tile_a := _string_tile([293.66, 311.13, 440.0])
	var tile_b := _string_tile([293.66, 311.13, 440.0, 587.33, 622.25])
	var strings := SynthDSP.silence(n)
	for bar in range(4, CHASE_BARS):
		SynthDSP.mix(strings, tile_b if bar >= 12 else tile_a, 1.0, bar * CHASE_BAR)
	var swell_points: PackedFloat32Array = [0.0, 0.0, 4.0, 0.0, 5.0, 0.3, 11.95, 0.7, 12.0, 0.8, 15.9, 1.0, 16.0, 0.0]
	var bar_s: float = CHASE_BAR / rate
	for k in range(0, swell_points.size(), 2):
		swell_points[k] *= bar_s
	SynthDSP.multiply(strings, SynthDSP.curve(n, rate, swell_points, 1))
	SynthDSP.mix(out, strings, 0.3)
	# Riser over the last two bars, cut by the downbeat of the loop restart.
	var rl: int = 2 * CHASE_BAR
	var riser := SynthDSP.white(rl, rng)
	SynthDSP.svf(riser, rate, SynthDSP.curve(rl, rate, [0.0, 500.0, rl / rate, 5200.0], 2), 0.6, SynthDSP.Filter.BANDPASS)
	SynthDSP.mix(riser, SynthDSP.sine_curve(SynthDSP.curve(rl, rate, [0.0, 220.0, rl / rate, 880.0], 2), rate), 0.25)
	var rise_env := SynthDSP.curve(rl, rate, [0.0, 0.0, rl / rate, 1.0], 0)
	for i in rl:
		riser[i] *= rise_env[i] * rise_env[i]
	SynthDSP.fade_out(riser, rate, 0.01)
	SynthDSP.mix(out, riser, 0.3, n - rl)
	SynthDSP.soft_clip(out, 1.3)
	SynthDSP.finalize(out, 0.88)
	return SynthDSP.to_stream(out, RATE, true)


## stinger: dissonant horror hit when Siren Head is spotted: sub boom,
## metallic FM clang, screeching string cluster and a low brass cluster.
static func stinger() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5719
	var n: int = SynthDSP.samples(3.6, rate)
	var out := SynthDSP.silence(n)
	var bl: int = SynthDSP.samples(2.5, rate)
	var boom := SynthDSP.sine_curve(SynthDSP.glide(bl, rate, 72.0, 30.0, 0.15), rate)
	SynthDSP.multiply(boom, SynthDSP.env_ad(bl, rate, 0.003, 0.7))
	SynthDSP.soft_clip(boom, 2.0)
	SynthDSP.mix(out, boom, 1.0)
	var tl: int = SynthDSP.samples(0.5, rate)
	var thud := SynthDSP.white(tl, rng)
	SynthDSP.biquad(thud, rate, SynthDSP.Filter.LOWPASS, 500.0, 0.8)
	SynthDSP.multiply(thud, SynthDSP.env_ad(tl, rate, 0.001, 0.07))
	SynthDSP.mix(out, thud, 0.9)
	var cl: int = SynthDSP.samples(3.0, rate)
	var clang := SynthDSP.fm(SynthDSP.constant(cl, 196.0), rate, 1.4, SynthDSP.curve(cl, rate, [0.0, 7.0, 1.2, 0.6, 3.0, 0.3], 0))
	SynthDSP.multiply(clang, SynthDSP.env_ad(cl, rate, 0.002, 1.3))
	SynthDSP.mix(out, clang, 0.45)
	var sl: int = SynthDSP.samples(3.4, rate)
	var screech := SynthDSP.silence(sl)
	for f in PackedFloat32Array([1046.5, 1108.73, 1174.66, 1479.98]):
		SynthDSP.mix(screech, SynthDSP.saw(SynthDSP.curve(sl, rate, [0.0, f, 2.5, f * 1.04], 1), rate, rng.randf()), 0.25)
	for i in sl:
		screech[i] *= 0.5 + 0.5 * sin(TAU * 13.0 * i / rate)
	SynthDSP.biquad(screech, rate, SynthDSP.Filter.BANDPASS, 2400.0, 0.7)
	SynthDSP.multiply(screech, SynthDSP.env_ad(sl, rate, 0.015, 1.3))
	SynthDSP.mix(out, screech, 0.6)
	var brass := SynthDSP.silence(sl)
	for f in PackedFloat32Array([65.41, 69.3, 92.5]):
		SynthDSP.mix(brass, SynthDSP.saw(SynthDSP.constant(sl, f), rate, rng.randf()), 0.33)
	SynthDSP.biquad(brass, rate, SynthDSP.Filter.LOWPASS, 700.0, 1.2)
	SynthDSP.multiply(brass, SynthDSP.env_ad(sl, rate, 0.03, 1.2))
	SynthDSP.mix(out, brass, 0.5)
	SynthDSP.reverb(out, rate, 0.82, 0.45, 0.35, 1.0, 0.02)
	SynthDSP.biquad(out, rate, SynthDSP.Filter.HIGHPASS, 24.0, 0.7)
	SynthDSP.normalize(out, 0.95)
	SynthDSP.fade_out(out, rate, 0.3)
	return SynthDSP.to_stream(out, RATE)


## victory: rescue/relief swell: a warm D major (add 9) pad opening up with
## a rising bell arpeggio in a lush space.
static func victory() -> AudioStreamWAV:
	var rate: float = RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x71C7
	var n: int = SynthDSP.samples(5.4, rate)
	var pad := _saw_stack(n, rate, [146.83, 147.2, 220.0, 220.5, 293.66, 294.2, 369.99, 370.6, 659.26, 660.1], [0.3, 0.3, 0.26, 0.26, 0.22, 0.22, 0.18, 0.18, 0.08, 0.08])
	SynthDSP.svf(pad, rate, SynthDSP.curve(n, rate, [0.0, 380.0, 2.6, 2600.0, 5.4, 1800.0], 2), 0.2, SynthDSP.Filter.LOWPASS)
	SynthDSP.multiply(pad, SynthDSP.curve(n, rate, [0.0, 0.0, 2.0, 1.0, 3.6, 0.9, 5.3, 0.0], 1))
	SynthDSP.chorus(pad, rate, 2, 0.003, 0.3, 0.4)
	var bl: int = SynthDSP.samples(2.6, rate)
	var bell := SynthDSP.fm(SynthDSP.constant(bl, 440.0), rate, 2.0, SynthDSP.curve(bl, rate, [0.0, 2.2, 1.0, 0.4], 0))
	SynthDSP.multiply(bell, SynthDSP.env_ad(bl, rate, 0.004, 0.9))
	var arp: PackedFloat32Array = [1.1, 1.0, 1.45, 1.3348, 1.8, 1.6818, 2.15, 2.0]
	for k in range(0, arp.size(), 2):
		SynthDSP.mix(pad, SynthDSP.resample(bell, arp[k + 1]), 0.3, SynthDSP.samples(arp[k], rate))
	SynthDSP.reverb(pad, rate, 0.86, 0.4, 0.4, 0.8, 0.02)
	SynthDSP.normalize(pad, 0.85)
	SynthDSP.fade_out(pad, rate, 0.4)
	SynthDSP.fade_in(pad, rate, 0.01)
	return SynthDSP.to_stream(pad, RATE)


# --- Building blocks ---------------------------------------------------------------

## Sum of naive sawtooth voices (frequencies in Hz, amplitudes per voice).
## Used for dark, heavily low-passed pads where a naive saw's tiny aliasing
## is inaudible; one fused loop keeps it cheap.
static func _saw_stack(n: int, rate: float, freqs: PackedFloat32Array, amps: PackedFloat32Array) -> PackedFloat32Array:
	var count: int = freqs.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := PackedFloat64Array()
	ph.resize(count)
	var inc := PackedFloat64Array()
	inc.resize(count)
	for v in count:
		inc[v] = freqs[v] / rate
		ph[v] = fposmod(v * 0.371, 1.0)
	for i in n:
		var acc: float = 0.0
		for v in count:
			var p: float = ph[v] + inc[v]
			if p >= 1.0:
				p -= 1.0
			ph[v] = p
			acc += amps[v] * (p + p - 1.0)
		out[i] = acc
	return out


## Quantises frequencies to whole cycles per loop of `loop_s` seconds.
static func _q(freqs: PackedFloat32Array, loop_s: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(freqs.size())
	for i in freqs.size():
		out[i] = roundf(freqs[i] * loop_s) / loop_s
	return out


## Low-passes a periodic half-rate buffer with a periodic cutoff curve,
## warm-started from the loop end so the result stays seamless.
static func _filter_loop_half(buf: PackedFloat32Array, cutoff: PackedFloat32Array, resonance: float) -> PackedFloat32Array:
	var warm: int = SynthDSP.samples(0.25, HALF_RATE)
	var ext := SynthDSP.wrap(buf, warm)
	var ext_cut := SynthDSP.wrap(cutoff, warm)
	SynthDSP.svf(ext, HALF_RATE, ext_cut, resonance, SynthDSP.Filter.LOWPASS)
	return SynthDSP.unwrap(ext, warm)


## Doubles the sample rate of a periodic buffer by linear interpolation
## (wrapping at the end) followed by a gentle low-pass against imaging.
static func _upsample2(buf: PackedFloat32Array) -> PackedFloat32Array:
	var nh: int = buf.size()
	var out := PackedFloat32Array()
	out.resize(nh * 2)
	for j in nh:
		var a: float = buf[j]
		var b: float = buf[j + 1] if j + 1 < nh else buf[0]
		out[j + j] = a
		out[j + j + 1] = 0.5 * (a + b)
	var warm: int = 512
	var ext := SynthDSP.wrap(out, warm)
	SynthDSP.lowpass(ext, RATE, 4000.0)
	return SynthDSP.unwrap(ext, warm)


## A distant metallic bell at 440 Hz (inharmonic FM) in a huge dark space.
static func _menu_bell(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var rate: float = RATE
	var n: int = SynthDSP.samples(6.5, rate)
	var nb: int = SynthDSP.samples(4.0, rate)
	var freq := SynthDSP.constant(nb, 440.0)
	var bell := SynthDSP.fm(freq, rate, 3.5, SynthDSP.curve(nb, rate, [0.0, 3.5, 1.5, 0.4, 4.0, 0.2], 0))
	SynthDSP.multiply(bell, SynthDSP.env_ad(nb, rate, 0.003, 1.6))
	var second := SynthDSP.fm(freq, rate, 1.41, SynthDSP.curve(nb, rate, [0.0, 2.0, 1.0, 0.3], 0))
	SynthDSP.multiply(second, SynthDSP.env_ad(nb, rate, 0.002, 0.8))
	SynthDSP.mix(bell, second, 0.5)
	SynthDSP.mix(bell, SynthDSP.white(nb, rng, 0.002))
	SynthDSP.pad(bell, n - nb)
	SynthDSP.biquad(bell, rate, SynthDSP.Filter.HIGHPASS, 250.0, 0.7)
	SynthDSP.multitap(bell, rate, [0.31, 0.58], [0.25, 0.14], 2500.0)
	SynthDSP.reverb(bell, rate, 0.92, 0.35, 0.8, 0.4, 0.04)
	SynthDSP.lowpass(bell, rate, 5000.0)
	SynthDSP.normalize(bell, 1.0)
	SynthDSP.fade_out(bell, rate, 0.3)
	return bell


## A slow metallic FM swell at 440 Hz with its reverb tail.
static func _fm_swell() -> PackedFloat32Array:
	var rate: float = RATE
	var n: int = SynthDSP.samples(9.0, rate)
	var ns: int = SynthDSP.samples(7.0, rate)
	var vib := SynthDSP.lfo(ns, rate, 4.5)
	for i in ns:
		vib[i] = 440.0 * (1.0 + 0.004 * vib[i])
	var swell := SynthDSP.fm(vib, rate, 1.414, SynthDSP.curve(ns, rate, [0.0, 0.0, 2.5, 3.2, 5.0, 1.0, 7.0, 0.2], 1))
	SynthDSP.multiply(swell, SynthDSP.curve(ns, rate, [0.0, 0.0, 2.8, 1.0, 4.5, 0.6, 7.0, 0.0], 1))
	SynthDSP.pad(swell, n - ns)
	SynthDSP.reverb(swell, rate, 0.9, 0.45, 0.7, 0.5, 0.03)
	SynthDSP.lowpass(swell, rate, 4000.0)
	SynthDSP.normalize(swell, 1.0)
	SynthDSP.fade_out(swell, rate, 0.5)
	return swell


## One sub pulse (55 Hz + octave) at half rate, saturated for small speakers.
static func _sub_pulse() -> PackedFloat32Array:
	var rate: float = HALF_RATE
	var n: int = SynthDSP.samples(1.4, rate)
	var pulse := SynthDSP.sine(n, rate, 55.0)
	SynthDSP.mix(pulse, SynthDSP.sine(n, rate, 110.0), 0.35)
	SynthDSP.multiply(pulse, SynthDSP.env_ad(n, rate, 0.03, 0.35))
	SynthDSP.soft_clip(pulse, 1.5)
	return pulse


## One staccato bass note: saw + narrow pulse through a resonant low-pass.
static func _bass_note(freq: float) -> PackedFloat32Array:
	var rate: float = RATE
	var n: int = SynthDSP.samples(0.24, rate)
	var f := SynthDSP.constant(n, freq)
	var note := SynthDSP.saw(f, rate)
	SynthDSP.mix(note, SynthDSP.square(f, rate, 0.3), 0.5)
	SynthDSP.biquad(note, rate, SynthDSP.Filter.LOWPASS, 520.0, 2.5)
	SynthDSP.multiply(note, SynthDSP.env_ad(n, rate, 0.003, 0.11))
	SynthDSP.soft_clip(note, 2.2)
	return note


## Low hit for the hunt layer: saturated sub drop, noise thud and a dark
## metallic clank with a short room.
static func _chase_hit(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var rate: float = RATE
	var n: int = SynthDSP.samples(1.3, rate)
	var hit := SynthDSP.sine_curve(SynthDSP.glide(n, rate, 110.0, 42.0, 0.06), rate)
	SynthDSP.multiply(hit, SynthDSP.env_ad(n, rate, 0.002, 0.32))
	SynthDSP.soft_clip(hit, 2.0)
	var tl: int = SynthDSP.samples(0.35, rate)
	var thud := SynthDSP.white(tl, rng)
	SynthDSP.biquad(thud, rate, SynthDSP.Filter.LOWPASS, 600.0, 0.8)
	SynthDSP.multiply(thud, SynthDSP.env_ad(tl, rate, 0.001, 0.05))
	SynthDSP.mix(hit, thud, 1.2)
	var cl: int = SynthDSP.samples(0.6, rate)
	var clank := SynthDSP.fm(SynthDSP.constant(cl, 185.0), rate, 2.71, SynthDSP.curve(cl, rate, [0.0, 4.0, 0.3, 0.5], 0))
	SynthDSP.multiply(clank, SynthDSP.env_ad(cl, rate, 0.001, 0.18))
	SynthDSP.mix(hit, clank, 0.25)
	SynthDSP.reverb(hit, rate, 0.6, 0.5, 0.22, 1.0, 0.01)
	SynthDSP.biquad(hit, rate, SynthDSP.Filter.HIGHPASS, 28.0, 0.7)
	SynthDSP.normalize(hit, 1.0)
	return hit


## Metallic tick (hi-hat-like) with decay `decay` and length `length_s`.
static func _tick(rng: RandomNumberGenerator, decay: float, length_s: float) -> PackedFloat32Array:
	var rate: float = RATE
	var n: int = SynthDSP.samples(length_s, rate)
	var tick := SynthDSP.white(n, rng)
	SynthDSP.highpass(tick, rate, 6500.0)
	SynthDSP.highpass(tick, rate, 6500.0)
	SynthDSP.biquad(tick, rate, SynthDSP.Filter.PEAK, 8200.0, 3.0, 6.0)
	SynthDSP.multiply(tick, SynthDSP.env_ad(n, rate, 0.0005, decay))
	SynthDSP.normalize(tick, 1.0)
	return tick


## One bar of tremolo strings (detuned saw pairs, 16th-note tremolo),
## periodic over the bar so consecutive tiles join seamlessly.
static func _string_tile(notes: PackedFloat32Array) -> PackedFloat32Array:
	var rate: float = RATE
	var n: int = CHASE_BAR
	var bar_hz: float = rate / n
	var tile := SynthDSP.silence(n)
	for f in notes:
		for detune in PackedFloat32Array([0.9977, 1.0023]):
			var fq: float = maxf(1.0, roundf(f * detune / bar_hz)) * bar_hz
			SynthDSP.mix(tile, SynthDSP.saw(SynthDSP.constant(n, fq), rate, fposmod(f * 0.013, 1.0)), 0.5 / notes.size())
	for i in n:
		tile[i] *= 0.35 + 0.65 * (0.5 + 0.5 * cos(TAU * 16.0 * i / n))
	var warm: int = 1024
	var ext := SynthDSP.wrap(tile, warm)
	SynthDSP.biquad(ext, rate, SynthDSP.Filter.HIGHPASS, 250.0, 0.7)
	SynthDSP.biquad(ext, rate, SynthDSP.Filter.LOWPASS, 3200.0, 0.7)
	return SynthDSP.unwrap(ext, warm)
