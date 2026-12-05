shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Searchlight beam: light scattered by the night haze inside the lamp's cone,
// integrated analytically along every view ray, so the beam reads as a volume
// from any viewpoint: from the side, from behind the lamp (the cabin) and from
// inside the beam looking up at the lamp. No depth or screen texture reads
// (GL Compatibility).
//
// Mesh: an open cone with its apex at the origin opening along -Z, radius 1 at
// z = -1 (a polygon circumscribing that circle). The node scales it to
// (radius, radius, length), so the beam's apex, axis, length and half-angle
// all come from MODEL_MATRIX. Both walls are drawn: seen from outside the cone
// each wall adds half of its ray's scattered light; from inside, the one wall
// a ray leaves through adds all of it.

uniform vec3 beam_color : source_color = vec3(0.8, 0.87, 1.0);
// Overall power, 0 = off (animated by the model while the lamp warms up).
uniform float intensity : hint_range(0.0, 2.0) = 0.0;
// Haze density: the beam's brightness seen from the side.
uniform float density : hint_range(0.0, 8.0) = 1.5;
// Distance (m) over which the beam builds up in front of the lens.
uniform float lamp_softness : hint_range(0.05, 4.0) = 0.7;
// Henyey-Greenstein forward scattering mixed with isotropic haze: looking up
// the beam into the lamp is much brighter than seeing it from the side.
uniform float anisotropy : hint_range(0.0, 0.9) = 0.6;
uniform float forward_mix : hint_range(0.0, 1.0) = 0.45;
// Fraction of the length where the fade towards the far end starts.
uniform float fade_start : hint_range(0.0, 1.0) = 0.45;
// Slowly drifting mist: depth of the density variation.
uniform float mist_amount : hint_range(0.0, 1.0) = 0.4;
uniform float max_brightness : hint_range(0.1, 4.0) = 1.4;

varying vec3 v_world;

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

	// Ray against the infinite double cone: f(s) = qa s^2 + 2 qb s + qc >= 0 inside.
	float qa = dv * dv - k;
	if (abs(qa) < 1e-6) {
		qa = -1e-6;
	}
	float qb = dv * cv - dot(w, co) * k;
	float qc = cv * cv - dot(co, co) * k;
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

	// Scattered light along the chord with density 1 / (h + softness): the
	// beam keeps an even brightness along its length when seen from the side.
	float h0 = cv + s0 * dv;
	float h1 = cv + s1 * dv;
	float integral;
	if (abs(dv) > 1e-4) {
		integral = log((h1 + lamp_softness) / (h0 + lamp_softness)) / dv;
	} else {
		integral = (s1 - s0) / (cv + lamp_softness);
	}

	// Brighter core, far fade and drifting mist, taken at the chord's middle.
	float sm = 0.5 * (s0 + s1);
	vec3 pm = co + w * sm;
	float hm = max(dot(pm, axis), 0.001);
	float b = clamp(length(pm - axis * hm) / (hm * tan_a), 0.0, 1.0);
	float radial = 1.0 - 0.55 * b * b;
	float fade = 1.0 - smoothstep(fade_start, 1.0, hm / len);
	vec3 pw = apex + pm;
	float drift = sin(dot(pw, vec3(0.23, 0.11, 0.17)) + TIME * 0.5) * sin(dot(pw, vec3(-0.13, 0.21, 0.07)) - TIME * 0.37);
	float bands = 0.88 + 0.12 * sin(hm * 0.45 - TIME * 1.3);
	float mist = (1.0 - mist_amount + mist_amount * (0.5 + 0.5 * drift)) * bands;

	float g = anisotropy;
	float hg = (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * dot(axis, -w), 1e-4), 1.5);
	float phase = mix(1.0, hg, forward_mix);

	bool inside = cv > 0.0 && cv < len && qc > 0.0;
	float weight = inside ? 1.0 : 0.5;
	float v = density * integral * radial * fade * mist * phase * weight * intensity;
	ALBEDO = beam_color * min(v, max_brightness);
}
