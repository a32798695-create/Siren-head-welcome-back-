shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Searchlight beam: light scattered by the night haze inside the lamp's cone,
// integrated analytically along every view ray, so the beam reads as a volume
// from any viewpoint: from the side, from behind the lamp (the cabin) and from
// inside the beam looking up at the lamp. No depth or screen texture reads
// (GL Compatibility).
//
// Mesh: a closed cone with its apex at the origin opening along -Z, radius 1 at
// z = -1 (a capped polygon circumscribing that circle). The node scales it to
// (radius, radius, length), so the beam's apex, axis, length and half-angle
// all come from MODEL_MATRIX. Every view ray adds its scattered light once, at
// the wall where it enters the beam (or, with the camera inside the beam, where
// it leaves it): where the ground or anything else stands in front of that
// point the ray's light is hidden, so the cut where the cone passes into the
// ground or ends adds no edge of its own.
//
// The haze is lit with the lamp's inverse-square falloff (softened at the
// lens): the beam is brightest near the lamp, thins out with distance and has
// faded away completely well before its far end. Seen from inside the beam the
// lamp is a small bright core with a soft halo.

uniform vec3 beam_color : source_color = vec3(0.8, 0.87, 1.0);
// Overall power, 0 = off (animated by the model while the lamp warms up).
uniform float intensity : hint_range(0.0, 2.0) = 0.0;
// Haze density: the beam's brightness seen from the side.
uniform float density : hint_range(0.0, 8.0) = 0.8;
// Distance (m) over which the beam builds up in front of the lens.
uniform float lamp_softness : hint_range(0.05, 4.0) = 0.7;
// Distance (m) after which the lamp's light thins out with the inverse square
// of the distance.
uniform float falloff_distance : hint_range(5.0, 80.0) = 14.0;
// Henyey-Greenstein forward scattering mixed with isotropic haze: looking up
// the beam into the lamp is brighter than seeing it from the side.
uniform float anisotropy : hint_range(0.0, 0.9) = 0.5;
uniform float forward_mix : hint_range(0.0, 1.0) = 0.45;
// Fractions of the length between which the haze thins out to nothing (the
// beam's target sits at about 0.93 of its length).
uniform float fade_start : hint_range(0.0, 1.0) = 0.3;
uniform float fade_end : hint_range(0.0, 1.0) = 0.82;
// Slowly drifting mist: depth of the density variation.
uniform float mist_amount : hint_range(0.0, 1.0) = 0.4;
// Brightness the beam saturates towards (soft knee), so it never turns solid.
uniform float max_brightness : hint_range(0.05, 2.0) = 0.35;

varying vec3 v_world;

// Lit haze along the beam, before the far fade:
// c / ((h + softness)(h + c)) = A (1 / (h + softness) - 1 / (h + c)).
float lit(float h, float c) {
	return c / ((h + lamp_softness) * (h + c));
}

// Lit haze at h, thinning linearly to 0 between hf and he.
float haze(float h, float c, float hf, float he) {
	float f = clamp((he - h) / max(he - hf, 0.001), 0.0, 1.0);
	return lit(max(h, 0.0), c) * (h <= hf ? 1.0 : f);
}

// Integral of haze() from 0 to h.
float haze_integral(float h, float c, float hf, float he) {
	float sft = lamp_softness;
	float a_k = c / (c - sft);
	float x = clamp(h, 0.0, hf);
	float sum = a_k * (log((x + sft) / sft) - log((x + c) / c));
	if (h > hf) {
		float y = min(h, he);
		sum += a_k * ((he + sft) * log((y + sft) / (hf + sft)) - (he + c) * log((y + c) / (hf + c)))
				/ max(he - hf, 0.001);
	}
	return sum;
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 apex = MODEL_MATRIX[3].xyz;
	vec3 zs = MODEL_MATRIX[2].xyz;
	float len = max(length(zs), 0.01);
	vec3 axis = -zs / len;
	float tan_a = length(MODEL_MATRIX[0].xyz) / len;
	float k = 1.0 / (1.0 + tan_a * tan_a);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 w = normalize(v_world - cam);
	vec3 co = cam - apex;
	float dv = dot(w, axis);
	float cv = dot(co, axis);
	float qc = cv * cv - dot(co, co) * k;

	// One wall per ray: the outer side where the ray enters, or the inner side
	// where it leaves when the camera is inside the beam.
	bool inside = cv > 0.0 && cv < len && qc > 0.0;
	if (FRONT_FACING == inside) {
		discard;
	}

	// Ray against the infinite double cone: f(s) = qa s^2 + 2 qb s + qc >= 0 inside.
	float qa = dv * dv - k;
	if (abs(qa) < 1e-6) {
		qa = -1e-6;
	}
	float qb = dv * cv - dot(w, co) * k;
	float disc = qb * qb - qa * qc;
	if (disc <= 0.0) {
		discard;
	}
	float sq = sqrt(disc);
	float lo = min((-qb - sq) / qa, (-qb + sq) / qa);
	float hi = max((-qb - sq) / qa, (-qb + sq) / qa);
	float s0;
	float s1;
	if (qa < 0.0) {
		// Ray shallower than the cone: one chord, on one nappe.
		s0 = lo;
		s1 = hi;
		if (cv + 0.5 * (lo + hi) * dv < 0.0) {
			discard;
		}
	} else if (dv > 0.0) {
		// Ray steeper than the cone, heading down the beam.
		s0 = hi;
		s1 = 1e6;
		if (cv + hi * dv < 0.0) {
			discard;
		}
	} else {
		// Ray steeper than the cone, heading up the beam towards the lamp.
		s0 = -1e6;
		s1 = lo;
		if (cv + lo * dv < 0.0) {
			discard;
		}
	}
	// Clip to the lit length (0 <= h <= len) and to the camera.
	if (abs(dv) > 1e-6) {
		float t0 = -cv / dv;
		float t1 = (len - cv) / dv;
		s0 = max(s0, min(t0, t1));
		s1 = min(s1, max(t0, t1));
	} else if (cv < 0.0 || cv > len) {
		discard;
	}
	s0 = max(s0, 0.0);
	if (s1 <= s0) {
		discard;
	}

	// Scattered light along the chord (analytic integral of the lit haze).
	float c = max(falloff_distance, lamp_softness + 1.0);
	float he = max(fade_end, fade_start) * len;
	float hf = fade_start * len;
	float h0 = cv + s0 * dv;
	float h1 = cv + s1 * dv;
	float integral;
	if (abs(dv) > 1e-3) {
		integral = (haze_integral(h1, c, hf, he) - haze_integral(h0, c, hf, he)) / dv;
	} else {
		integral = (s1 - s0) * haze(0.5 * (h0 + h1), c, hf, he);
	}

	// Brighter core and soft edges (by how far the chord's middle is from the
	// axis), and drifting mist.
	float sm = 0.5 * (s0 + s1);
	vec3 pm = co + w * sm;
	float hm = max(dot(pm, axis), 0.001);
	float b = clamp(length(pm - axis * hm) / (hm * tan_a), 0.0, 1.0);
	float radial = pow(max(1.0 - b * b, 0.0), 1.5);
	vec3 pw = apex + pm;
	float drift = sin(dot(pw, vec3(0.23, 0.11, 0.17)) + TIME * 0.5) * sin(dot(pw, vec3(-0.13, 0.21, 0.07)) - TIME * 0.37);
	float bands = 0.88 + 0.12 * sin(hm * 0.45 - TIME * 1.3);
	float mist = (1.0 - mist_amount + mist_amount * (0.5 + 0.5 * drift)) * bands;

	float g = anisotropy;
	float hg = (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * dot(axis, -w), 1e-4), 1.5);
	float phase = mix(1.0, hg, forward_mix);

	float v = density * integral * radial * mist * phase;
	ALBEDO = beam_color * (max_brightness * (1.0 - exp(-v / max_brightness)) * intensity);
}
