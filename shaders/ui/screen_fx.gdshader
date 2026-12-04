shader_type canvas_item;

// Full-screen horror overlay drawn on a ColorRect above the 3D view.
// It never samples the screen texture (no framebuffer copy on phones): every
// effect is an alpha-blended layer computed from the fragment position.
//   vignette      dark corners
//   grain         fine animated film grain
//   static_amount radio interference: speckles, tearing bands, rolling bar
//   red_pulse     pulsing blood-red edges (low health / starving)
//   warm_pulse    soft warm glow from the edges (eating)
//   darkness      uniform black (impact flashes, fades)

uniform float vignette : hint_range(0.0, 1.0) = 0.5;
uniform float grain : hint_range(0.0, 1.0) = 0.06;
uniform float static_amount : hint_range(0.0, 1.0) = 0.0;
uniform float red_pulse : hint_range(0.0, 1.0) = 0.0;
uniform float warm_pulse : hint_range(0.0, 1.0) = 0.0;
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform vec4 red_tint : source_color = vec4(0.5, 0.015, 0.01, 1.0);
uniform vec4 warm_tint : source_color = vec4(1.0, 0.58, 0.22, 1.0);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Straight-alpha "over" compositing of a layer onto the accumulated result.
vec4 over(vec4 dst, vec3 rgb, float a) {
	float out_a = a + dst.a * (1.0 - a);
	vec3 out_rgb = (rgb * a + dst.rgb * dst.a * (1.0 - a)) / max(out_a, 0.0001);
	return vec4(out_rgb, out_a);
}

void fragment() {
	vec2 uv = UV;
	vec2 px = FRAGCOORD.xy;
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 c = (uv - 0.5) * vec2(res.x / res.y, 1.0);
	float d = length(c);
	vec4 acc = vec4(0.0);

	acc = over(acc, vec3(0.0), smoothstep(0.42, 1.3, d) * vignette);

	if (red_pulse > 0.001) {
		float beat = 0.62 + 0.38 * sin(TIME * 5.2);
		float edge = smoothstep(0.2, 1.05, d);
		acc = over(acc, red_tint.rgb, red_pulse * edge * beat * 0.9);
	}
	if (warm_pulse > 0.001) {
		acc = over(acc, warm_tint.rgb, warm_pulse * smoothstep(0.05, 1.1, d) * 0.55);
	}

	float t = floor(TIME * 24.0);
	float n = hash12(floor(px * 0.75) + vec2(t * 17.0, t * 29.0));
	acc = over(acc, vec3(step(0.5, n)), grain * abs(n - 0.5) * 1.6);

	if (static_amount > 0.001) {
		float s = static_amount;
		float speck = hash12(floor(px * 0.5) + vec2(t * 13.0, t * 7.0));
		float row = floor(uv.y * 140.0);
		float tear = step(0.9 - 0.25 * s, hash12(vec2(row, t)));
		float roll = 1.0 - smoothstep(0.0, 0.06, abs(fract(uv.y + TIME * 0.37) - 0.5));
		vec3 static_rgb = vec3(mix(0.08, 0.92, speck)) * vec3(0.92, 0.95, 1.0);
		float static_a = s * (0.22 + 0.55 * tear) * (0.35 + 0.65 * speck);
		acc = over(acc, static_rgb, clamp(static_a, 0.0, 0.95));
		acc = over(acc, vec3(0.0), roll * s * 0.35);
	}

	acc = over(acc, vec3(0.0), darkness);
	COLOR = acc;
}
