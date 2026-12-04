class_name SynthDSP
extends RefCounted
## Procedural audio DSP toolkit shared by every Synth* sound recipe.
##
## All functions work on whole mono buffers (`PackedFloat32Array`, which
## GDScript passes by reference), so the per-sample work happens inside tight,
## statically typed loops instead of per-sample function-call chains.
## Functions that return a buffer allocate a new one; functions returning
## `void` process their first argument in place.
## Units: times in seconds, frequencies in Hz, `rate` = sample rate in Hz.
## Every function is thread-safe (no shared state) so recipes can run on
## `WorkerThreadPool` tasks in parallel.

## Biquad / state-variable filter responses.
enum Filter { LOWPASS, HIGHPASS, BANDPASS, NOTCH, PEAK, LOW_SHELF, HIGH_SHELF }

## Vowel formants for the formant filter bank, 6 values per vowel:
## F1, F2, F3 (Hz) and their relative gains. Order: a, e, i, o, u.
const VOWEL_TABLE: PackedFloat32Array = [
	800.0, 1150.0, 2900.0, 1.0, 0.50, 0.25,
	450.0, 1750.0, 2600.0, 1.0, 0.45, 0.30,
	300.0, 2250.0, 3000.0, 1.0, 0.35, 0.30,
	450.0, 820.0, 2800.0, 1.0, 0.55, 0.15,
	330.0, 700.0, 2500.0, 1.0, 0.30, 0.10,
]
const VOWEL_COUNT := 5

## Freeverb comb/allpass tunings at 44.1 kHz (scaled to the working rate).
const _COMB_TUNING: PackedInt32Array = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
const _ALLPASS_TUNING: PackedInt32Array = [556, 441, 341, 225]

## Samples processed between coefficient updates of time-varying filters.
const _CONTROL_BLOCK := 16


# --- Buffers -----------------------------------------------------------------

## Number of samples covering `seconds` at `rate`.
static func samples(seconds: float, rate: float) -> int:
	return maxi(0, roundi(seconds * rate))


## A zero-filled buffer of `n` samples.
static func silence(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	return out


## A buffer of `n` samples all equal to `value` (constant control curve).
static func constant(n: int, value: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	out.fill(value)
	return out


## Appends `extra` zero samples (room for echo/reverb tails).
static func pad(buf: PackedFloat32Array, extra: int) -> void:
	buf.resize(buf.size() + maxi(0, extra))


## Adds `src * gain` into `dst` starting at sample `offset`.
## With `wrap` the write position wraps around the end of `dst`, which places
## an event inside a loop so that its tail continues at the loop start.
static func mix(dst: PackedFloat32Array, src: PackedFloat32Array, gain: float = 1.0, offset: int = 0, wrap: bool = false) -> void:
	var n_dst: int = dst.size()
	var n_src: int = src.size()
	if n_dst == 0:
		return
	if wrap:
		var j: int = posmod(offset, n_dst)
		for i in n_src:
			dst[j] += src[i] * gain
			j += 1
			if j == n_dst:
				j = 0
		return
	var start: int = maxi(0, -offset)
	var end: int = mini(n_src, n_dst - offset)
	for i in range(start, end):
		dst[i + offset] += src[i] * gain


## Multiplies `dst` by `mod` sample by sample (envelopes, ring modulation).
static func multiply(dst: PackedFloat32Array, mod: PackedFloat32Array) -> void:
	var n: int = mini(dst.size(), mod.size())
	for i in n:
		dst[i] *= mod[i]
	for i in range(n, dst.size()):
		dst[i] = 0.0


## Multiplies the whole buffer by `gain`.
static func scale(buf: PackedFloat32Array, gain: float) -> void:
	for i in buf.size():
		buf[i] *= gain


## Maps a -1..1 control curve to `lo..hi` in place (lo at -1, hi at +1).
static func remap(buf: PackedFloat32Array, lo: float, hi: float) -> void:
	var mid: float = 0.5 * (lo + hi)
	var half: float = 0.5 * (hi - lo)
	for i in buf.size():
		buf[i] = mid + half * buf[i]


# --- Oscillators ---------------------------------------------------------------

## Sine wave at a constant frequency. `phase` in radians.
static func sine(n: int, rate: float, freq: float, phase: float = 0.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var ph: float = phase
	var inc: float = TAU * freq / rate
	for i in n:
		out[i] = sin(ph)
		ph += inc
	return out


## Sine wave following a per-sample frequency curve (glides, vibrato, FM).
static func sine_curve(freq: PackedFloat32Array, rate: float, phase: float = 0.0) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var ph: float = phase
	var k: float = TAU / rate
	for i in n:
		out[i] = sin(ph)
		ph += k * freq[i]
	return out


## Band-limited (polyBLEP) sawtooth following a per-sample frequency curve.
## `phase` is 0..1.
static func saw(freq: PackedFloat32Array, rate: float, phase: float = 0.0) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var p: float = phase
	var inv: float = 1.0 / rate
	for i in n:
		var dt: float = freq[i] * inv
		p += dt
		if p >= 1.0:
			p -= 1.0
		var v: float = p + p - 1.0
		if p < dt:
			var t: float = p / dt
			v -= t + t - t * t - 1.0
		elif p > 1.0 - dt:
			var t: float = (p - 1.0) / dt
			v -= t * t + t + t + 1.0
		out[i] = v
	return out


## Band-limited (polyBLEP) pulse/square wave; `width` is the duty cycle 0..1.
static func square(freq: PackedFloat32Array, rate: float, width: float = 0.5, phase: float = 0.0) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var p: float = phase
	var inv: float = 1.0 / rate
	for i in n:
		var dt: float = freq[i] * inv
		p += dt
		if p >= 1.0:
			p -= 1.0
		var v: float = 1.0 if p < width else -1.0
		# Rising edge at p = 0.
		if p < dt:
			var t: float = p / dt
			v += t + t - t * t - 1.0
		elif p > 1.0 - dt:
			var t: float = (p - 1.0) / dt
			v += t * t + t + t + 1.0
		# Falling edge at p = width.
		var q: float = p - width
		if q < 0.0:
			q += 1.0
		if q < dt:
			var t: float = q / dt
			v -= t + t - t * t - 1.0
		elif q > 1.0 - dt:
			var t: float = (q - 1.0) / dt
			v -= t * t + t + t + 1.0
		out[i] = v
	return out


## Triangle wave (naive; its 1/n^2 harmonics alias very little).
static func triangle(freq: PackedFloat32Array, rate: float, phase: float = 0.0) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var p: float = phase
	var inv: float = 1.0 / rate
	for i in n:
		p += freq[i] * inv
		if p >= 1.0:
			p -= 1.0
		out[i] = 4.0 * absf(p - 0.5) - 1.0
	return out


## Band-limited additive tone: harmonic h (1-based) has amplitude amps[h - 1].
## Harmonics above 0.45 * rate are dropped per sample, so sweeps never alias.
## Uses the Chebyshev sine recurrence (one sin + one cos per sample).
static func additive(freq: PackedFloat32Array, rate: float, amps: PackedFloat32Array, phase: float = 0.0) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var nh: int = amps.size()
	var ph: float = phase
	var k: float = TAU / rate
	var limit: float = 0.45 * rate
	var a0: float = amps[0]
	for i in n:
		var f: float = freq[i]
		ph += k * f
		var s1: float = sin(ph)
		var c2: float = 2.0 * cos(ph)
		var prev: float = 0.0
		var cur: float = s1
		var acc: float = a0 * s1
		var fh: float = f
		var h: int = 1
		while h < nh:
			fh += f
			if fh > limit:
				break
			var nxt: float = c2 * cur - prev
			prev = cur
			cur = nxt
			acc += amps[h] * nxt
			h += 1
		out[i] = acc
	return out


## Sum of sine partials (`freqs` Hz with `amps`) sharing a slow frequency
## wobble f * (1 + depth * sin(TAU * wobble_cycles * i / n)). When every
## partial completes whole cycles over n samples (and wobble_cycles is a
## whole number) the result is exactly periodic: a seamless loop.
static func partials(n: int, rate: float, freqs: PackedFloat32Array, amps: PackedFloat32Array, depth: float = 0.0, wobble_cycles: float = 1.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var count: int = freqs.size()
	var phases := PackedFloat64Array()
	phases.resize(count)
	var incs := PackedFloat64Array()
	incs.resize(count)
	for p in count:
		incs[p] = TAU * freqs[p] / rate
	var wob_k: float = TAU * wobble_cycles / n
	for i in n:
		var w: float = 1.0 + depth * sin(wob_k * i)
		var acc: float = 0.0
		for p in count:
			var ph: float = phases[p] + incs[p] * w
			phases[p] = ph
			acc += amps[p] * sin(ph)
		out[i] = acc
	return out


## Plays a buffer back `ratio` times faster (linear interpolation): ratio 2
## is one octave up and half as long. Renders one note once and reuses it at
## several pitches (bells, swells) instead of re-synthesising it.
static func resample(buf: PackedFloat32Array, ratio: float) -> PackedFloat32Array:
	var n_src: int = buf.size()
	var n: int = maxi(0, int((n_src - 1) / maxf(ratio, 0.001)))
	var out := PackedFloat32Array()
	out.resize(n)
	var pos: float = 0.0
	for i in n:
		var ip: int = int(pos)
		var a: float = buf[ip]
		out[i] = a + (buf[ip + 1] - a) * (pos - ip)
		pos += ratio
	return out


## Two-operator FM: the carrier follows `freq`, the modulator runs at
## `freq * ratio`, `index` is the per-sample modulation depth (radians).
## `feedback` adds modulator self-feedback for harsher, metallic spectra.
static func fm(freq: PackedFloat32Array, rate: float, ratio: float, index: PackedFloat32Array, feedback: float = 0.0) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var pc: float = 0.0
	var pm: float = 0.0
	var last: float = 0.0
	var k: float = TAU / rate
	for i in n:
		var f: float = freq[i]
		var m: float = sin(pm + feedback * last)
		last = m
		out[i] = sin(pc + index[i] * m)
		pc += k * f
		pm += k * f * ratio
	return out


# --- Noise ---------------------------------------------------------------------

## Uniform white noise in -amp..amp.
static func white(n: int, rng: RandomNumberGenerator, amp: float = 1.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var a2: float = amp * 2.0
	for i in n:
		out[i] = (rng.randf() - 0.5) * a2
	return out


## Pink (-3 dB/octave) noise (Paul Kellet's economy filter), roughly -1..1.
static func pink(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var b0: float = 0.0
	var b1: float = 0.0
	var b2: float = 0.0
	for i in n:
		var w: float = rng.randf() * 2.0 - 1.0
		b0 = 0.99765 * b0 + w * 0.0990460
		b1 = 0.96300 * b1 + w * 0.2965164
		b2 = 0.57000 * b2 + w * 1.0526913
		out[i] = (b0 + b1 + b2 + w * 0.1848) * 0.16
	return out


## Brown (-6 dB/octave) noise from a leaky integrator, roughly -1..1.
static func brown(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var y: float = 0.0
	for i in n:
		y = (y + (rng.randf() * 2.0 - 1.0) * 0.02) * 0.9985
		out[i] = y * 3.2
	return out


## Sparse random impulses (`density` per second, Poisson spaced) with
## random sign and amplitude in amp_min..amp_max. Only touches event samples.
static func dust(n: int, rate: float, rng: RandomNumberGenerator, density: float, amp_min: float = 0.2, amp_max: float = 1.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	if density <= 0.0:
		return out
	var mean_gap: float = rate / density
	var i: int = int(-log(1.0 - rng.randf()) * mean_gap)
	while i < n:
		var a: float = rng.randf_range(amp_min, amp_max)
		out[i] = a if rng.randf() < 0.5 else -a
		i += 1 + int(-log(1.0 - rng.randf()) * mean_gap)
	return out


## Friction / stick-slip excitation: an impulse train following `freq`
## (impulses per second) with random period `jitter` (0..1) and amplitude
## variation `amp_jitter` (0..1). Run it through resonant filters for creaks,
## groans and rattles.
static func impulse_train(freq: PackedFloat32Array, rate: float, rng: RandomNumberGenerator, jitter: float = 0.3, amp_jitter: float = 0.5) -> PackedFloat32Array:
	var n: int = freq.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var p: float = rng.randf()
	var inv: float = 1.0 / rate
	var stretch: float = 1.0
	for i in n:
		p += freq[i] * inv * stretch
		if p >= 1.0:
			p -= 1.0
			out[i] = 1.0 - amp_jitter * rng.randf()
			stretch = 1.0 / (1.0 + jitter * (rng.randf() * 2.0 - 1.0))
	return out


## Radio/vinyl crackle: Poisson-spaced pops, each a short exponentially
## decaying noise burst (0.2..`max_len` seconds). `wrap` lets pops near the
## end continue at the start (for loops).
static func crackle(n: int, rate: float, rng: RandomNumberGenerator, density: float, amp: float = 1.0, max_len: float = 0.004, wrap: bool = false) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	if density <= 0.0 or n == 0:
		return out
	var mean_gap: float = rate / density
	var t: int = int(-log(1.0 - rng.randf()) * mean_gap)
	while t < n:
		var a: float = amp * pow(rng.randf(), 2.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		var length: int = maxi(2, int(rng.randf_range(0.0002, max_len) * rate))
		var decay: float = exp(-5.0 / length)
		var g: float = a
		var j: int = t
		for k in length:
			if j >= n:
				if not wrap:
					break
				j -= n
			out[j] += g * (rng.randf() * 2.0 - 1.0)
			g *= decay
			j += 1
		t += 1 + int(-log(1.0 - rng.randf()) * mean_gap)
	return out


# --- Envelopes and control curves ------------------------------------------------

## Piecewise curve through breakpoints given as a flat [t0, v0, t1, v1, ...]
## list (seconds, ascending). The value holds before the first and after the
## last point. shape: 0 = linear, 1 = smoothstep, 2 = exponential (values > 0).
static func curve(n: int, rate: float, points: PackedFloat32Array, shape: int = 0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var count: int = points.size() >> 1
	if count == 0 or n == 0:
		return out
	var v0: float = points[1]
	var t0: float = points[0]
	var i: int = 0
	var lead: int = clampi(int(t0 * rate), 0, n)
	while i < lead:
		out[i] = v0
		i += 1
	for p in range(1, count):
		var t1: float = points[2 * p]
		var v1: float = points[2 * p + 1]
		var seg_end: int = clampi(int(t1 * rate), 0, n)
		var base: float = t0 * rate
		var span: float = maxf(1.0, (t1 - t0) * rate)
		if shape == 2:
			var lv0: float = log(maxf(v0, 1e-6))
			var lv1: float = log(maxf(v1, 1e-6))
			while i < seg_end:
				var u: float = clampf((float(i) - base) / span, 0.0, 1.0)
				out[i] = exp(lv0 + (lv1 - lv0) * u)
				i += 1
		elif shape == 1:
			while i < seg_end:
				var u: float = clampf((float(i) - base) / span, 0.0, 1.0)
				out[i] = v0 + (v1 - v0) * u * u * (3.0 - 2.0 * u)
				i += 1
		else:
			while i < seg_end:
				var u: float = clampf((float(i) - base) / span, 0.0, 1.0)
				out[i] = v0 + (v1 - v0) * u
				i += 1
		t0 = t1
		v0 = v1
	while i < n:
		out[i] = v0
		i += 1
	return out


## Attack/decay envelope: sine-shaped rise over `attack`, then exponential
## decay with time constant `decay` (seconds to fall to 1/e). The last few
## milliseconds taper to exactly zero so truncated events never click.
static func env_ad(n: int, rate: float, attack: float, decay: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var a_n: int = mini(n, maxi(1, int(attack * rate)))
	var half_pi_over: float = (PI * 0.5) / a_n
	for i in a_n:
		out[i] = sin(i * half_pi_over)
	var k: float = exp(-1.0 / maxf(1.0, decay * rate))
	var v: float = 1.0
	for i in range(a_n, n):
		out[i] = v
		v *= k
	fade_out(out, rate, minf(0.02, (n - a_n) / rate * 0.25))
	return out


## ADSR envelope: linear attack, exponential decay to `sustain`, held until
## `release_at`, then exponential release (time constant `release` / 4).
static func env_adsr(n: int, rate: float, attack: float, decay: float, sustain: float, release_at: float, release: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var a_n: int = mini(n, maxi(1, int(attack * rate)))
	var r_at: int = clampi(int(release_at * rate), a_n, n)
	for i in a_n:
		out[i] = float(i) / a_n
	var kd: float = exp(-1.0 / maxf(1.0, decay * rate * 0.25))
	var v: float = 1.0
	for i in range(a_n, r_at):
		out[i] = v
		v = sustain + (v - sustain) * kd
	var kr: float = exp(-1.0 / maxf(1.0, release * rate * 0.25))
	for i in range(r_at, n):
		out[i] = v
		v *= kr
	return out


## Exponential glide from `from` to `to` with time constant `tau` (pitch
## drops, motor spin-up/-down).
static func glide(n: int, rate: float, from: float, to: float, tau: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var k: float = exp(-1.0 / maxf(1.0, tau * rate))
	var d: float = from - to
	for i in n:
		out[i] = to + d
		d *= k
	return out


## Low-frequency oscillator in -1..1. shape: 0 = sine, 1 = triangle.
## `phase` is 0..1 of a cycle.
static func lfo(n: int, rate: float, freq: float, phase: float = 0.0, shape: int = 0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var inc: float = freq / rate
	var p: float = phase
	if shape == 1:
		for i in n:
			out[i] = 1.0 - 4.0 * absf(fposmod(p, 1.0) - 0.5)
			p += inc
	else:
		for i in n:
			out[i] = sin(TAU * p)
			p += inc
	return out


## Smooth random walk in -1..1: new random targets `change_hz` times per
## second joined with smoothstep. With `periodic` the curve ends exactly where
## it starts, so it can modulate a seamless loop.
static func random_walk(n: int, rate: float, rng: RandomNumberGenerator, change_hz: float, periodic: bool = false) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	if n == 0:
		return out
	var seg_len: float = maxf(2.0, rate / maxf(change_hz, 0.001))
	var segments: int = maxi(1, ceili(n / seg_len))
	if periodic:
		seg_len = float(n) / segments
	var points := PackedFloat32Array()
	points.resize(segments + 2)
	for s in points.size():
		points[s] = rng.randf() * 2.0 - 1.0
	if periodic:
		points[segments] = points[0]
	var inv_seg: float = 1.0 / seg_len
	for i in n:
		var pos: float = i * inv_seg
		var s: int = int(pos)
		var u: float = pos - s
		var a: float = points[s]
		out[i] = a + (points[s + 1] - a) * u * u * (3.0 - 2.0 * u)
	return out


# --- Filters ---------------------------------------------------------------------

## One-pole low-pass (6 dB/octave).
static func lowpass(buf: PackedFloat32Array, rate: float, cutoff: float) -> void:
	var a: float = 1.0 - exp(-TAU * cutoff / rate)
	var y: float = 0.0
	for i in buf.size():
		y += a * (buf[i] - y)
		buf[i] = y


## One-pole high-pass (6 dB/octave).
static func highpass(buf: PackedFloat32Array, rate: float, cutoff: float) -> void:
	var a: float = 1.0 - exp(-TAU * cutoff / rate)
	var y: float = 0.0
	for i in buf.size():
		var x: float = buf[i]
		y += a * (x - y)
		buf[i] = x - y


## RBJ-cookbook biquad (transposed direct form II). `gain_db` is used by the
## PEAK and shelf responses; BANDPASS has 0 dB peak gain.
static func biquad(buf: PackedFloat32Array, rate: float, type: Filter, freq: float, q: float = 0.7071, gain_db: float = 0.0) -> void:
	var w0: float = TAU * clampf(freq, 1.0, rate * 0.49) / rate
	var cw: float = cos(w0)
	var sw: float = sin(w0)
	var alpha: float = sw / (2.0 * maxf(q, 0.01))
	var amp: float = pow(10.0, gain_db / 40.0)
	var sq: float = 2.0 * sqrt(amp) * alpha
	var b0: float = 1.0
	var b1: float = 0.0
	var b2: float = 0.0
	var a0: float = 1.0 + alpha
	var a1: float = -2.0 * cw
	var a2: float = 1.0 - alpha
	match type:
		Filter.LOWPASS:
			b0 = (1.0 - cw) * 0.5
			b1 = 1.0 - cw
			b2 = b0
		Filter.HIGHPASS:
			b0 = (1.0 + cw) * 0.5
			b1 = -(1.0 + cw)
			b2 = b0
		Filter.BANDPASS:
			b0 = alpha
			b2 = -alpha
		Filter.NOTCH:
			b1 = -2.0 * cw
			b2 = 1.0
		Filter.PEAK:
			b0 = 1.0 + alpha * amp
			b1 = -2.0 * cw
			b2 = 1.0 - alpha * amp
			a0 = 1.0 + alpha / amp
			a2 = 1.0 - alpha / amp
		Filter.LOW_SHELF:
			b0 = amp * ((amp + 1.0) - (amp - 1.0) * cw + sq)
			b1 = 2.0 * amp * ((amp - 1.0) - (amp + 1.0) * cw)
			b2 = amp * ((amp + 1.0) - (amp - 1.0) * cw - sq)
			a0 = (amp + 1.0) + (amp - 1.0) * cw + sq
			a1 = -2.0 * ((amp - 1.0) + (amp + 1.0) * cw)
			a2 = (amp + 1.0) + (amp - 1.0) * cw - sq
		Filter.HIGH_SHELF:
			b0 = amp * ((amp + 1.0) + (amp - 1.0) * cw + sq)
			b1 = -2.0 * amp * ((amp - 1.0) + (amp + 1.0) * cw)
			b2 = amp * ((amp + 1.0) + (amp - 1.0) * cw - sq)
			a0 = (amp + 1.0) - (amp - 1.0) * cw + sq
			a1 = 2.0 * ((amp - 1.0) - (amp + 1.0) * cw)
			a2 = (amp + 1.0) - (amp - 1.0) * cw - sq
	var inv: float = 1.0 / a0
	b0 *= inv
	b1 *= inv
	b2 *= inv
	a1 *= inv
	a2 *= inv
	var z1: float = 0.0
	var z2: float = 0.0
	for i in buf.size():
		var x: float = buf[i]
		var y: float = b0 * x + z1
		z1 = b1 * x - a1 * y + z2
		z2 = b2 * x - a2 * y
		buf[i] = y


## Time-varying state-variable filter (Zavalishin TPT topology, stable under
## fast modulation). `cutoff` holds one frequency per sample; `resonance` is
## 0..0.98. mode: Filter.LOWPASS, HIGHPASS, BANDPASS (unity peak) or NOTCH.
static func svf(buf: PackedFloat32Array, rate: float, cutoff: PackedFloat32Array, resonance: float, mode: Filter = Filter.LOWPASS) -> void:
	var n: int = mini(buf.size(), cutoff.size())
	var k: float = 2.0 - 2.0 * clampf(resonance, 0.0, 0.98)
	# Output = cx * input + cb * band + cl * low, which covers every mode
	# without branching inside the sample loop.
	var cx: float = 0.0
	var cb: float = 0.0
	var cl: float = 1.0
	match mode:
		Filter.HIGHPASS:
			cx = 1.0
			cb = -k
			cl = -1.0
		Filter.BANDPASS:
			cb = k
			cl = 0.0
		Filter.NOTCH:
			cx = 1.0
			cb = -k
			cl = 0.0
	var ic1: float = 0.0
	var ic2: float = 0.0
	var a1: float = 0.0
	var a2: float = 0.0
	var a3: float = 0.0
	var nyq_lim: float = rate * 0.45
	var pi_over_rate: float = PI / rate
	var countdown: int = 0
	for i in n:
		if countdown == 0:
			countdown = _CONTROL_BLOCK
			var g: float = tan(clampf(cutoff[i], 10.0, nyq_lim) * pi_over_rate)
			a1 = 1.0 / (1.0 + g * (g + k))
			a2 = g * a1
			a3 = g * a2
		countdown -= 1
		var x: float = buf[i]
		var v3: float = x - ic2
		var v1: float = a1 * ic1 + a2 * v3
		var v2: float = ic2 + a2 * ic1 + a3 * v3
		ic1 = v1 + v1 - ic1
		ic2 = v2 + v2 - ic2
		buf[i] = cx * x + cb * v1 + cl * v2


## Feedback comb filter with a damped (low-passed) feedback path.
## `damp` 0..1: 0 = bright, 1 = dark. Produces resonant/metallic colour.
static func comb(buf: PackedFloat32Array, delay: int, feedback: float, damp: float = 0.2) -> void:
	var d: int = maxi(1, delay)
	var line := PackedFloat32Array()
	line.resize(d)
	var idx: int = 0
	var store: float = 0.0
	var d1: float = 1.0 - damp
	for i in buf.size():
		var o: float = line[idx]
		store = o * d1 + store * damp
		line[idx] = buf[i] + store * feedback
		idx += 1
		if idx == d:
			idx = 0
		buf[i] = buf[i] + o


## Schroeder allpass (diffuses transients without colouring the spectrum).
static func allpass(buf: PackedFloat32Array, delay: int, gain: float = 0.5) -> void:
	var d: int = maxi(1, delay)
	var line := PackedFloat32Array()
	line.resize(d)
	var idx: int = 0
	for i in buf.size():
		var x: float = buf[i]
		var b: float = line[idx]
		line[idx] = x + b * gain
		buf[i] = b - x * gain
		idx += 1
		if idx == d:
			idx = 0


## Vowel-formant filter bank: three parallel resonant band-passes whose
## centre frequencies glide through VOWEL_TABLE following `vowel` (one value
## per sample, 0..VOWEL_COUNT-1, fractional values interpolate between
## vowels). `shift` scales all formants (voice size). Returns a new buffer.
static func formant(buf: PackedFloat32Array, rate: float, vowel: PackedFloat32Array, shift: float = 1.0, sharpness: float = 1.0) -> PackedFloat32Array:
	var n: int = mini(buf.size(), vowel.size())
	var out := PackedFloat32Array()
	out.resize(buf.size())
	var s1a: float = 0.0
	var s1b: float = 0.0
	var s2a: float = 0.0
	var s2b: float = 0.0
	var s3a: float = 0.0
	var s3b: float = 0.0
	var c1: Vector4 = Vector4.ZERO
	var c2: Vector4 = Vector4.ZERO
	var c3: Vector4 = Vector4.ZERO
	var gains: Vector3 = Vector3.ZERO
	var pi_over_rate: float = PI / rate
	var lim: float = rate * 0.45
	var countdown: int = 0
	for i in n:
		if countdown == 0:
			countdown = _CONTROL_BLOCK
			var vpos: float = clampf(vowel[i], 0.0, VOWEL_COUNT - 1.0)
			var va: int = mini(int(vpos), VOWEL_COUNT - 2)
			var u: float = vpos - va
			var ba: int = va * 6
			var bb: int = ba + 6
			var f1: float = lerpf(VOWEL_TABLE[ba], VOWEL_TABLE[bb], u) * shift
			var f2: float = lerpf(VOWEL_TABLE[ba + 1], VOWEL_TABLE[bb + 1], u) * shift
			var f3: float = lerpf(VOWEL_TABLE[ba + 2], VOWEL_TABLE[bb + 2], u) * shift
			gains = Vector3(lerpf(VOWEL_TABLE[ba + 3], VOWEL_TABLE[bb + 3], u), lerpf(VOWEL_TABLE[ba + 4], VOWEL_TABLE[bb + 4], u), lerpf(VOWEL_TABLE[ba + 5], VOWEL_TABLE[bb + 5], u))
			c1 = _svf_coeffs(minf(f1, lim), 80.0 / sharpness, pi_over_rate)
			c2 = _svf_coeffs(minf(f2, lim), 100.0 / sharpness, pi_over_rate)
			c3 = _svf_coeffs(minf(f3, lim), 130.0 / sharpness, pi_over_rate)
		countdown -= 1
		var x: float = buf[i]
		# Formant 1
		var v3: float = x - s1b
		var v1: float = c1.x * s1a + c1.y * v3
		var v2: float = s1b + c1.y * s1a + c1.z * v3
		s1a = v1 + v1 - s1a
		s1b = v2 + v2 - s1b
		var acc: float = gains.x * c1.w * v1
		# Formant 2
		v3 = x - s2b
		v1 = c2.x * s2a + c2.y * v3
		v2 = s2b + c2.y * s2a + c2.z * v3
		s2a = v1 + v1 - s2a
		s2b = v2 + v2 - s2b
		acc += gains.y * c2.w * v1
		# Formant 3
		v3 = x - s3b
		v1 = c3.x * s3a + c3.y * v3
		v2 = s3b + c3.y * s3a + c3.z * v3
		s3a = v1 + v1 - s3a
		s3b = v2 + v2 - s3b
		out[i] = acc + gains.z * c3.w * v1
	return out


## TPT band-pass coefficients (a1, a2, a3, k) for centre `freq` and bandwidth `bw` Hz.
static func _svf_coeffs(freq: float, bw: float, pi_over_rate: float) -> Vector4:
	var g: float = tan(freq * pi_over_rate)
	var k: float = clampf(bw / maxf(freq, 1.0), 0.02, 2.0)
	var a1: float = 1.0 / (1.0 + g * (g + k))
	var a2: float = g * a1
	return Vector4(a1, a2, g * a2, k)


# --- Non-linear --------------------------------------------------------------------

## tanh saturation normalised so that +-1 still maps to +-1.
static func soft_clip(buf: PackedFloat32Array, drive: float = 2.0) -> void:
	var norm: float = 1.0 / tanh(drive)
	for i in buf.size():
		buf[i] = tanh(buf[i] * drive) * norm


## Hard clipping at +-limit.
static func hard_clip(buf: PackedFloat32Array, limit: float = 1.0) -> void:
	for i in buf.size():
		buf[i] = clampf(buf[i], -limit, limit)


## Bit-depth reduction to `bits` (fractional allowed) plus sample-and-hold
## decimation by `hold` samples: lo-fi radio/digital grit.
static func bitcrush(buf: PackedFloat32Array, bits: float, hold: int = 1) -> void:
	var levels: float = pow(2.0, bits - 1.0)
	var inv: float = 1.0 / levels
	var held: float = 0.0
	var h: int = maxi(1, hold)
	for i in buf.size():
		if i % h == 0:
			held = roundf(buf[i] * levels) * inv
		buf[i] = held


# --- Time-based effects ---------------------------------------------------------

## Feedback echo with a low-pass in the loop (each repeat gets darker).
## The buffer should already contain room for the tail (see pad()).
static func echo(buf: PackedFloat32Array, rate: float, time: float, feedback: float, damp_hz: float, wet: float, dry: float = 1.0) -> void:
	var d: int = maxi(1, int(time * rate))
	var line := PackedFloat32Array()
	line.resize(d)
	var idx: int = 0
	var lp: float = 0.0
	var a: float = 1.0 - exp(-TAU * damp_hz / rate)
	for i in buf.size():
		var x: float = buf[i]
		var delayed: float = line[idx]
		lp += a * (delayed - lp)
		line[idx] = x + lp * feedback
		idx += 1
		if idx == d:
			idx = 0
		buf[i] = x * dry + lp * wet


## Outdoor multi-tap echo: discrete reflections at `times` (ascending) with `gains`.
## Taps come from a low-passed copy (`damp_hz`); taps in the second half of
## the list read a twice-filtered copy so far reflections sound duller.
## All taps are summed in one fused pass.
static func multitap(buf: PackedFloat32Array, rate: float, times: PackedFloat32Array, gains: PackedFloat32Array, damp_hz: float) -> void:
	var n: int = buf.size()
	var count: int = mini(times.size(), gains.size())
	var near := buf.duplicate()
	lowpass(near, rate, damp_hz)
	var far := near.duplicate()
	lowpass(far, rate, damp_hz * 0.6)
	highpass(far, rate, 120.0)
	var half: int = count / 2
	var delays := PackedInt32Array()
	delays.resize(count)
	for t in count:
		delays[t] = maxi(1, int(times[t] * rate))
	for i in n:
		var acc: float = buf[i]
		for t in count:
			var j: int = i - delays[t]
			if j < 0:
				break
			acc += (near[j] if t < half else far[j]) * gains[t]
		buf[i] = acc


## Compact mono Freeverb (8 damped combs + 4 allpasses) in one fused loop.
## The network runs at 1/`decimation` of the sample rate (reverb tails are
## dark, so nothing audible is lost: 2 keeps ~5 kHz of air at 22 kHz, 3 suits
## distant, heavily damped spaces) and is interpolated back up.
## `room` 0..1 sets the decay, `damp` 0..1 the high-frequency damping,
## `predelay` is in seconds. Pad the buffer first if the tail must ring out.
static func reverb(buf: PackedFloat32Array, rate: float, room: float = 0.8, damp: float = 0.4, wet: float = 0.3, dry: float = 1.0, predelay: float = 0.0, decimation: int = 2) -> void:
	var n: int = buf.size()
	var dec: int = clampi(decimation, 1, 4)
	if n < dec * 2:
		return
	var low_n: int = (n + dec - 1) / dec
	var src := PackedFloat32Array()
	src.resize(low_n)
	var in_gain: float = 0.015 / dec
	for j in low_n:
		var base: int = j * dec
		var acc_in: float = 0.0
		for k in dec:
			acc_in += buf[mini(base + k, n - 1)]
		src[j] = acc_in * in_gain
	var w := PackedFloat32Array()
	w.resize(low_n + 1)
	var scale_t: float = rate / dec / 44100.0
	var l0: int = maxi(8, int(_COMB_TUNING[0] * scale_t))
	var l1: int = maxi(8, int(_COMB_TUNING[1] * scale_t))
	var l2: int = maxi(8, int(_COMB_TUNING[2] * scale_t))
	var l3: int = maxi(8, int(_COMB_TUNING[3] * scale_t))
	var l4: int = maxi(8, int(_COMB_TUNING[4] * scale_t))
	var l5: int = maxi(8, int(_COMB_TUNING[5] * scale_t))
	var l6: int = maxi(8, int(_COMB_TUNING[6] * scale_t))
	var l7: int = maxi(8, int(_COMB_TUNING[7] * scale_t))
	var m0: int = maxi(4, int(_ALLPASS_TUNING[0] * scale_t))
	var m1: int = maxi(4, int(_ALLPASS_TUNING[1] * scale_t))
	var m2: int = maxi(4, int(_ALLPASS_TUNING[2] * scale_t))
	var m3: int = maxi(4, int(_ALLPASS_TUNING[3] * scale_t))
	var c0 := silence(l0)
	var c1 := silence(l1)
	var c2 := silence(l2)
	var c3 := silence(l3)
	var c4 := silence(l4)
	var c5 := silence(l5)
	var c6 := silence(l6)
	var c7 := silence(l7)
	var ap0 := silence(m0)
	var ap1 := silence(m1)
	var ap2 := silence(m2)
	var ap3 := silence(m3)
	var i0: int = 0
	var i1: int = 0
	var i2: int = 0
	var i3: int = 0
	var i4: int = 0
	var i5: int = 0
	var i6: int = 0
	var i7: int = 0
	var j0: int = 0
	var j1: int = 0
	var j2: int = 0
	var j3: int = 0
	var f0: float = 0.0
	var f1: float = 0.0
	var f2: float = 0.0
	var f3: float = 0.0
	var f4: float = 0.0
	var f5: float = 0.0
	var f6: float = 0.0
	var f7: float = 0.0
	var fb: float = 0.7 + 0.28 * clampf(room, 0.0, 1.0)
	var dmp: float = 0.4 * clampf(damp, 0.0, 1.0)
	var dm1: float = 1.0 - dmp
	var pre: int = maxi(0, int(predelay * rate / dec))
	for j in low_n:
		var x: float = 0.0
		if j >= pre:
			x = src[j - pre]
		var o: float = c0[i0]
		f0 += (o - f0) * dm1
		c0[i0] = x + f0 * fb
		var acc: float = o
		o = c1[i1]
		f1 += (o - f1) * dm1
		c1[i1] = x + f1 * fb
		acc += o
		o = c2[i2]
		f2 += (o - f2) * dm1
		c2[i2] = x + f2 * fb
		acc += o
		o = c3[i3]
		f3 += (o - f3) * dm1
		c3[i3] = x + f3 * fb
		acc += o
		o = c4[i4]
		f4 += (o - f4) * dm1
		c4[i4] = x + f4 * fb
		acc += o
		o = c5[i5]
		f5 += (o - f5) * dm1
		c5[i5] = x + f5 * fb
		acc += o
		o = c6[i6]
		f6 += (o - f6) * dm1
		c6[i6] = x + f6 * fb
		acc += o
		o = c7[i7]
		f7 += (o - f7) * dm1
		c7[i7] = x + f7 * fb
		acc += o
		i0 += 1
		if i0 == l0:
			i0 = 0
		i1 += 1
		if i1 == l1:
			i1 = 0
		i2 += 1
		if i2 == l2:
			i2 = 0
		i3 += 1
		if i3 == l3:
			i3 = 0
		i4 += 1
		if i4 == l4:
			i4 = 0
		i5 += 1
		if i5 == l5:
			i5 = 0
		i6 += 1
		if i6 == l6:
			i6 = 0
		i7 += 1
		if i7 == l7:
			i7 = 0
		# Series allpass diffusion.
		var b: float = ap0[j0]
		ap0[j0] = acc + b * 0.5
		acc = b - acc
		b = ap1[j1]
		ap1[j1] = acc + b * 0.5
		acc = b - acc
		b = ap2[j2]
		ap2[j2] = acc + b * 0.5
		acc = b - acc
		b = ap3[j3]
		ap3[j3] = acc + b * 0.5
		acc = b - acc
		j0 += 1
		if j0 == m0:
			j0 = 0
		j1 += 1
		if j1 == m1:
			j1 = 0
		j2 += 1
		if j2 == m2:
			j2 = 0
		j3 += 1
		if j3 == m3:
			j3 = 0
		w[j] = acc
	w[low_n] = w[low_n - 1]
	# Interpolate the wet signal back to full rate and mix.
	var wet_g: float = wet * 3.0
	var inv_dec: float = 1.0 / dec
	for j in low_n:
		var base: int = j * dec
		var w0: float = w[j]
		var step: float = (w[j + 1] - w0) * inv_dec
		for k in dec:
			var idx: int = base + k
			if idx >= n:
				break
			buf[idx] = buf[idx] * dry + (w0 + step * k) * wet_g


## Chorus/detune: `voices` copies read through slowly modulated delays
## (base 12 ms +- `depth` seconds at `speed` Hz, spread phases).
static func chorus(buf: PackedFloat32Array, rate: float, voices: int = 2, depth: float = 0.003, speed: float = 0.35, mix_amount: float = 0.5) -> void:
	var n: int = buf.size()
	var src := buf.duplicate()
	var base: float = 0.012 * rate
	var dep: float = depth * rate
	var wet_g: float = mix_amount / maxi(1, voices)
	var dry_g: float = 1.0 - mix_amount * 0.5
	for i in n:
		buf[i] = src[i] * dry_g
	for v in voices:
		var phase: float = float(v) / voices
		var inc: float = TAU * speed * (1.0 + 0.13 * v) / rate
		var ph: float = phase * TAU
		for i in n:
			var pos: float = float(i) - (base + dep * sin(ph))
			ph += inc
			if pos < 0.0:
				continue
			var ip: int = int(pos)
			var fr: float = pos - ip
			var s0: float = src[ip]
			var s1: float = src[mini(ip + 1, n - 1)]
			buf[i] += (s0 + (s1 - s0) * fr) * wet_g


## Doppler / moving-source rendering: reads `buf` through a variable delay of
## distance/343 m/s and applies 1/distance gain relative to `ref_distance`.
## `distance` holds metres per output sample. Returns a new buffer.
static func doppler(buf: PackedFloat32Array, rate: float, distance: PackedFloat32Array, ref_distance: float = 10.0) -> PackedFloat32Array:
	var n: int = distance.size()
	var src_n: int = buf.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var k: float = rate / 343.0
	for i in n:
		var d: float = maxf(distance[i], 0.5)
		var pos: float = float(i) - d * k
		if pos < 0.0 or pos >= src_n - 1:
			continue
		var ip: int = int(pos)
		var fr: float = pos - ip
		var s0: float = buf[ip]
		out[i] = (s0 + (buf[ip + 1] - s0) * fr) * minf(1.0, ref_distance / d)
	return out


# --- Analysis, levels and loops ------------------------------------------------

## Peak absolute sample value.
static func peak(buf: PackedFloat32Array) -> float:
	var p: float = 0.0
	for i in buf.size():
		var a: float = absf(buf[i])
		if a > p:
			p = a
	return p


## Root-mean-square level.
static func rms(buf: PackedFloat32Array) -> float:
	if buf.is_empty():
		return 0.0
	var acc: float = 0.0
	for i in buf.size():
		acc += buf[i] * buf[i]
	return sqrt(acc / buf.size())


## Scales the buffer so its peak equals `target` (silent buffers untouched).
static func normalize(buf: PackedFloat32Array, target: float = 0.9) -> void:
	var p: float = peak(buf)
	if p > 1e-9:
		scale(buf, target / p)


## Final level pass in two sweeps: optional DC (mean) removal plus
## normalisation of the peak to `target`. Cheaper than remove_dc() followed
## by normalize(); the DC removal keeps loops periodic.
static func finalize(buf: PackedFloat32Array, target: float, dc: bool = true) -> void:
	var n: int = buf.size()
	if n == 0:
		return
	var acc: float = 0.0
	var lo: float = 0.0
	var hi: float = 0.0
	for i in n:
		var v: float = buf[i]
		acc += v
		if v > hi:
			hi = v
		elif v < lo:
			lo = v
	var mean: float = acc / n if dc else 0.0
	var p: float = maxf(hi - mean, mean - lo)
	if p < 1e-9:
		return
	var g: float = target / p
	for i in n:
		buf[i] = (buf[i] - mean) * g


## Removes the DC offset (mean). Keeps loops periodic, unlike a high-pass.
static func remove_dc(buf: PackedFloat32Array) -> void:
	if buf.is_empty():
		return
	var acc: float = 0.0
	for i in buf.size():
		acc += buf[i]
	var mean: float = acc / buf.size()
	for i in buf.size():
		buf[i] -= mean


## Raised-cosine fade-in over `seconds`.
static func fade_in(buf: PackedFloat32Array, rate: float, seconds: float) -> void:
	var m: int = mini(buf.size(), maxi(1, int(seconds * rate)))
	for i in m:
		buf[i] *= 0.5 - 0.5 * cos(PI * float(i) / m)


## Raised-cosine fade-out over the last `seconds`; the final sample is zero.
static func fade_out(buf: PackedFloat32Array, rate: float, seconds: float) -> void:
	var n: int = buf.size()
	var m: int = mini(n, maxi(1, int(seconds * rate)))
	for i in m:
		buf[n - 1 - i] *= 0.5 - 0.5 * cos(PI * float(i) / m)


## Seamless loop by crossfading: `buf` holds loop_len + xfade samples; the
## overhang after loop_len is blended into the head, so sample loop_len-1
## flows into sample 0 exactly as it did in the source. Equal-power curves
## suit uncorrelated material (noise beds); linear suits correlated tones.
static func loop_crossfade(buf: PackedFloat32Array, loop_len: int, xfade: int, equal_power: bool = true) -> PackedFloat32Array:
	var out := buf.slice(0, loop_len)
	var x: int = mini(xfade, buf.size() - loop_len)
	if x <= 0:
		return out
	for i in x:
		var u: float = (float(i) + 0.5) / x
		var w_in: float = u
		var w_out: float = 1.0 - u
		if equal_power:
			w_in = sin(u * PI * 0.5)
			w_out = cos(u * PI * 0.5)
		out[i] = buf[i] * w_in + buf[loop_len + i] * w_out
	return out


## Folds everything after loop_len back onto the head (wrapping as often as
## needed): event tails and reverb that ring past the loop end continue at
## its start, exactly as they would when the loop repeats.
static func loop_fold(buf: PackedFloat32Array, loop_len: int) -> PackedFloat32Array:
	var out := buf.slice(0, loop_len)
	var j: int = 0
	for i in range(loop_len, buf.size()):
		out[j] += buf[i]
		j += 1
		if j == loop_len:
			j = 0
	return out


## Returns the last `warm` samples of a loop followed by the whole loop.
## Process the result with any filters/effects, then call unwrap(): the
## stateful processors start "warm", so the processed loop is periodic and
## its seam is click-free (reverb tails also wrap around this way).
static func wrap(buf: PackedFloat32Array, warm: int) -> PackedFloat32Array:
	var n: int = buf.size()
	var w: int = mini(warm, n)
	var out := buf.slice(n - w)
	out.append_array(buf)
	return out


## Drops the `warm` lead-in samples added by wrap().
static func unwrap(buf: PackedFloat32Array, warm: int) -> PackedFloat32Array:
	return buf.slice(warm)


# --- Output --------------------------------------------------------------------

## Converts a float buffer into a 16-bit mono AudioStreamWAV. The float data
## is wrapped in an in-memory IEEE-float WAV and converted natively by
## AudioStreamWAV.load_from_buffer (much faster than per-sample encoding).
## Loops use LOOP_FORWARD over the whole buffer.
static func to_stream(buf: PackedFloat32Array, rate: int, loop: bool = false) -> AudioStreamWAV:
	var data := buf.to_byte_array()
	var wav := PackedByteArray()
	wav.resize(44)
	wav.encode_u32(0, 0x46464952) # "RIFF"
	wav.encode_u32(4, 36 + data.size())
	wav.encode_u32(8, 0x45564157) # "WAVE"
	wav.encode_u32(12, 0x20746d66) # "fmt "
	wav.encode_u32(16, 16)
	wav.encode_u16(20, 3) # WAVE_FORMAT_IEEE_FLOAT
	wav.encode_u16(22, 1)
	wav.encode_u32(24, rate)
	wav.encode_u32(28, rate * 4)
	wav.encode_u16(32, 4)
	wav.encode_u16(34, 32)
	wav.encode_u32(36, 0x61746164) # "data"
	wav.encode_u32(40, data.size())
	wav.append_array(data)
	var stream := AudioStreamWAV.load_from_buffer(wav, {
		"compress/mode": 0,
		"edit/trim": false,
		"edit/normalize": false,
		"edit/loop_mode": 1,
		"force/mono": true,
		"force/8_bit": false,
		"force/max_rate": false,
	})
	if stream == null:
		return null
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = buf.size()
	else:
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return stream
