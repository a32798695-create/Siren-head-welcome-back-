shader_type canvas_item;

// Distressed horror typography (titles, end screens).
//
// UITitleText draws every glyph in three passes that differ by vertex colour:
// a soft dark glow (dark colour, low alpha), a dark outline and a white fill.
// The fill is re-coloured with a rust gradient and stains; all passes are
// eroded by the same noise so holes, scratches and pits line up, with the
// outline eroded less so damaged spots read as dark pits rather than gaps.
// A rare horizontal jitter and an irregular brightness flicker make the title
// feel like a failing projection. No screen or depth texture is read.

uniform vec4 color_top : source_color = vec4(0.82, 0.19, 0.09, 1.0);
uniform vec4 color_bottom : source_color = vec4(0.42, 0.05, 0.03, 1.0);
// Height of one line of text in local pixels (normalises every pattern).
uniform float text_height = 100.0;
uniform float erosion : hint_range(0.0, 1.0) = 0.36;
uniform float scratches : hint_range(0.0, 1.0) = 0.55;
uniform float flicker : hint_range(0.0, 1.0) = 0.3;
uniform float jitter : hint_range(0.0, 12.0) = 3.0;
uniform float seed = 0.0;

varying vec2 v_pos;
varying float v_light;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p = p * 2.03 + vec2(17.1, 9.3);
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	v_pos = VERTEX;
	// Rare glitch frames shove horizontal bands of the text sideways.
	float frame = floor(TIME * 14.0);
	float glitch = step(0.962, hash12(vec2(frame, seed + 3.7)));
	float band = floor(VERTEX.y / max(text_height * 0.23, 1.0));
	VERTEX.x += (hash12(vec2(band, frame + seed)) - 0.5) * 2.0 * jitter * glitch;
	// Irregular dips like a starving bulb, plus a faint mains hum.
	float slow = floor(TIME * 8.0);
	float dip = step(0.91, hash12(vec2(slow, seed + 11.0))) * (0.4 + 0.6 * hash12(vec2(slow, seed + 5.0)));
	v_light = 1.0 - flicker * dip - 0.035 * flicker * sin(TIME * 47.0);
}

void fragment() {
	vec4 src = COLOR;
	vec2 p = v_pos / max(text_height, 1.0);
	float is_fill = step(0.5, max(src.r, max(src.g, src.b)));

	// Erosion: big corroded blotches broken up by fine grit.
	float blotch = fbm(p * 3.1 + seed);
	float grit = value_noise(p * 42.0 + seed * 1.7);
	float wear = blotch * 0.82 + grit * 0.28;
	float eaten = 1.0 - smoothstep(erosion - 0.035, erosion + 0.035, wear);

	// Scratches: thin slanted hairlines in a few random lanes, broken up.
	float sx = (p.x + p.y * 0.3) * 24.0;
	float lane = floor(sx);
	float lane_on = step(1.0 - scratches * 0.24, hash12(vec2(lane, seed + 1.3)));
	float lane_break = step(0.42, value_noise(vec2(lane * 5.0, p.y * 4.0 + seed)));
	float hairline = 1.0 - smoothstep(0.0, 0.07, abs(fract(sx) - 0.5));
	float scratch = lane_on * lane_break * hairline;

	// One or two long horizontal cracks across the word.
	float cy = p.y * 9.0 + value_noise(vec2(p.x * 3.0, seed)) * 0.8;
	float crack_on = step(0.86, hash12(vec2(floor(cy), seed + 7.0)));
	float crack = crack_on * (1.0 - smoothstep(0.0, 0.05, abs(fract(cy) - 0.5))) * step(0.35, value_noise(vec2(p.x * 6.0, floor(cy))));

	float damage = clamp(eaten + scratch + crack, 0.0, 1.0);
	float alpha = src.a * (1.0 - damage * mix(0.5, 1.0, is_fill));

	// Rust gradient with darker stains and a few lighter worn edges.
	float g = clamp(v_pos.y / max(text_height, 1.0), 0.0, 1.0);
	vec3 rust = mix(color_top.rgb, color_bottom.rgb, g);
	float stain = fbm(p * 6.5 + seed + 21.0);
	rust *= 0.58 + 0.75 * stain;
	rust += vec3(0.16, 0.06, 0.03) * smoothstep(0.7, 0.85, grit) * (1.0 - g);
	vec3 col = mix(src.rgb, rust, is_fill);

	COLOR = vec4(col * v_light, alpha);
}
