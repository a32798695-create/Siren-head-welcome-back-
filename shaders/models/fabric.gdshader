shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Woven fabric: canvas, fatigues (woodland camo when camo > 0), jacket
// sleeves, vests and balaclavas. UV in metres; vertex colour r = ambient
// occlusion / fold shadow, g = wear/dirt.

uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloth_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.24, 0.22, 0.15);
uniform vec3 camo_green : source_color = vec3(0.17, 0.2, 0.11);
uniform vec3 camo_brown : source_color = vec3(0.25, 0.18, 0.11);
uniform vec3 camo_black : source_color = vec3(0.045, 0.045, 0.04);
uniform vec3 dirt_color : source_color = vec3(0.13, 0.11, 0.08);
uniform float camo = 0.0;
uniform float camo_scale = 2.2;
uniform float weave_scale = 180.0;
uniform float dirt_amount : hint_range(0.0, 1.0) = 0.35;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.88;

void fragment() {
	vec2 uv = UV;
	vec3 col = base_color;
	if (camo > 0.0) {
		float n1 = texture(blotch_noise, uv * camo_scale * 0.5).r;
		float n2 = texture(blotch_noise, uv * camo_scale * 0.5 + vec2(0.43, 0.17)).r;
		float n3 = texture(blotch_noise, uv * camo_scale * 0.9 + vec2(0.71, 0.53)).r;
		col = mix(col, camo_green, step(0.52, n1));
		col = mix(col, camo_brown, step(0.56, n2));
		col = mix(col, camo_black, step(0.66, n3));
	}
	float weave = 0.5 + 0.25 * (sin(uv.x * weave_scale) + sin(uv.y * weave_scale));
	float f1 = texture(fine_noise, uv * 2.5).r;
	col *= 0.85 + 0.15 * weave + 0.2 * (f1 - 0.5);
	float dirt = smoothstep(0.5, 0.85, texture(blotch_noise, uv * 0.7 + vec2(0.2)).r + COLOR.g * 0.5) * dirt_amount;
	col = mix(col, dirt_color, dirt);
	float ao = clamp(COLOR.r, 0.0, 1.0);
	ALBEDO = col * mix(0.3, 1.0, ao);
	ROUGHNESS = roughness_base;
	SPECULAR = 0.25;
	NORMAL_MAP = texture(cloth_normal, uv * 1.6).rgb;
	NORMAL_MAP_DEPTH = 0.9;
	AO = ao;
	AO_LIGHT_AFFECT = 0.45;
}
