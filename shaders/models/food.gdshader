shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Food items. kind: 0 apple skin, 1 can (tin + printed label), 2 ration pouch,
// 3 food interior (apple flesh, beans in sauce, ration bar).
// Vertex colour: r = ambient occlusion, g = kind-specific gradient
// (apple: 0 green .. 1 red; can: 1 on the paper label), b = cut/bitten mask,
// a = stencil/print mask region.

uniform int kind = 0;
uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 color_a : source_color = vec3(0.45, 0.04, 0.03);
uniform vec3 color_b : source_color = vec3(0.35, 0.45, 0.08);
uniform vec3 color_c : source_color = vec3(0.92, 0.86, 0.62);
uniform vec3 print_color : source_color = vec3(0.05, 0.05, 0.05);

float box(vec2 p, vec2 c, vec2 h) {
	vec2 d = abs(p - c) - h;
	return step(max(d.x, d.y), 0.0);
}

void fragment() {
	vec2 uv = UV;
	float n = texture(fine_noise, uv * 9.0).r;
	float b = texture(blotch_noise, uv * 2.0).r;
	float ao = clamp(COLOR.r, 0.0, 1.0);
	vec3 col;
	float rough = 0.5;
	float metal = 0.0;
	if (kind == 0) {
		// Apple: red over green with streaks and pale lenticel speckles.
		float streaks = texture(fine_noise, vec2(uv.x * 14.0, uv.y * 1.5)).r;
		float red = clamp(COLOR.g + (streaks - 0.5) * 0.7 + (b - 0.5) * 0.4, 0.0, 1.0);
		col = mix(color_b, color_a, smoothstep(0.25, 0.75, red));
		float speck = smoothstep(0.83, 0.9, texture(fine_noise, uv * 31.0).r);
		col = mix(col, vec3(0.85, 0.8, 0.55), speck * 0.5);
		rough = 0.35 + 0.2 * n;
		vec3 flesh = vec3(0.93, 0.87, 0.62) * (0.85 + 0.2 * n);
		col = mix(col, flesh, COLOR.b);
		rough = mix(rough, 0.6, COLOR.b);
	} else if (kind == 1) {
		// Tin can: bare tin plate, painted label with stripes and print blocks.
		vec3 tin = vec3(0.62, 0.62, 0.6) * (0.85 + 0.25 * n);
		float label = COLOR.g;
		float v = uv.y;
		vec3 lab = color_a;
		lab = mix(lab, color_c, step(0.62, v) * step(v, 0.7));
		lab = mix(lab, color_c, step(0.2, v) * step(v, 0.24));
		float u = fract(uv.x);
		float words = box(vec2(u, v), vec2(0.25, 0.45), vec2(0.14, 0.07)) * step(0.35, fract(u * 18.0));
		float words2 = box(vec2(u, v), vec2(0.25, 0.32), vec2(0.1, 0.025)) * step(0.5, fract(u * 30.0));
		float emblem = 1.0 - smoothstep(0.06, 0.07, length(vec2((u - 0.7) * 2.2, v - 0.42)));
		lab = mix(lab, color_b, emblem);
		lab = mix(lab, print_color, max(words, words2));
		lab *= 0.8 + 0.25 * b;
		col = mix(tin, lab, label);
		metal = mix(0.9, 0.0, label);
		rough = mix(0.32 + 0.3 * n, 0.55, label);
		col = mix(col, vec3(0.3, 0.12, 0.05), smoothstep(0.7, 0.9, b) * 0.4 * (1.0 - label));
	} else if (kind == 2) {
		// Ration pouch: tan laminated film, stencil markings, scuffs.
		col = color_a * (0.85 + 0.2 * n + 0.1 * b);
		float u = uv.x;
		float v = uv.y;
		float stencil = box(vec2(u, v), vec2(0.0, 0.03), vec2(0.06, 0.012)) * step(0.3, fract(u * 40.0));
		stencil = max(stencil, box(vec2(u, v), vec2(0.0, -0.01), vec2(0.045, 0.008)) * step(0.45, fract(u * 55.0)));
		stencil = max(stencil, box(vec2(u, v), vec2(0.0, -0.035), vec2(0.03, 0.006)));
		col = mix(col, print_color, stencil * COLOR.a);
		rough = 0.55 + 0.25 * n;
		col *= 1.0 - 0.15 * smoothstep(0.7, 0.95, b);
	} else {
		// Interior food: grainy, moist.
		col = mix(color_a, color_b, smoothstep(0.3, 0.7, b));
		col *= 0.75 + 0.45 * n;
		col = mix(col, color_c, COLOR.b * 0.6);
		rough = 0.45 + 0.4 * n;
	}
	ALBEDO = col * mix(0.35, 1.0, ao);
	METALLIC = metal;
	ROUGHNESS = rough;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
}
