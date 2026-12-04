shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Dried, mummified flesh (Siren Head) and, with other colours, weathered skin.
// UV is in metres (u around the limb, v along it).
// Vertex colour masks baked by the mesh builders:
//   r = cavity / ambient occlusion (0 = deep crevice), g = tone mottling,
//   b = dusty patch mask, a = keratin (claws and nails).

uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D cell_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 crevice_color : source_color = vec3(0.075, 0.038, 0.026);
uniform vec3 dark_color : source_color = vec3(0.239, 0.141, 0.094);
uniform vec3 mid_color : source_color = vec3(0.431, 0.263, 0.176);
uniform vec3 dust_color : source_color = vec3(0.54, 0.43, 0.34);
uniform vec3 rust_color : source_color = vec3(0.47, 0.22, 0.12);
uniform vec3 keratin_color : source_color = vec3(0.05, 0.04, 0.035);
uniform float detail_scale = 1.0;
uniform float fibre_across = 7.0;
uniform float fibre_along = 1.6;
uniform float crack_strength : hint_range(0.0, 1.0) = 0.35;
uniform float rust_strength : hint_range(0.0, 1.0) = 0.35;
uniform float dust_strength : hint_range(0.0, 1.0) = 0.6;
uniform float normal_depth : hint_range(0.0, 3.0) = 1.1;
uniform float base_roughness : hint_range(0.0, 1.0) = 0.9;
uniform vec3 rim_color : source_color = vec3(0.3, 0.36, 0.48);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.05;

void fragment() {
	float cavity = clamp(COLOR.r, 0.0, 1.0);
	float tone = COLOR.g;
	float dusty = COLOR.b;
	float keratin = COLOR.a;
	vec2 uv = UV * detail_scale;
	float fibres = texture(fine_noise, vec2(uv.x * fibre_across, uv.y * fibre_along)).r;
	float grain = texture(fine_noise, uv * 3.7 + vec2(0.31, 0.77)).r;
	float blotch = texture(blotch_noise, uv * 0.45).r;
	float cells = texture(cell_noise, uv * 2.2).r;

	float t = clamp(tone * 0.8 + (blotch - 0.5) * 0.7, 0.0, 1.0);
	vec3 col = mix(dark_color, mid_color, smoothstep(0.15, 0.85, t));
	float rust = smoothstep(0.55, 0.85, blotch * 0.6 + fibres * 0.5) * (1.0 - dusty);
	col = mix(col, rust_color, rust * rust_strength);
	float dust = smoothstep(0.58, 0.82, dusty + (grain - 0.5) * 0.5);
	col = mix(col, dust_color, dust * dust_strength);
	col *= 0.72 + 0.5 * fibres;
	float crack = 1.0 - smoothstep(0.02, 0.16, cells);
	col *= 1.0 - crack_strength * crack;
	col = mix(crevice_color, col, smoothstep(0.0, 0.85, cavity));
	col = mix(col, keratin_color * (0.7 + 0.6 * grain), keratin);
	ALBEDO = col;

	float waxy = smoothstep(0.6, 0.8, blotch) * (1.0 - dust) * cavity;
	ROUGHNESS = mix(mix(base_roughness, base_roughness - 0.4, waxy), 0.28, keratin);
	SPECULAR = mix(0.32, 0.55, keratin);
	NORMAL_MAP = texture(detail_normal, vec2(uv.x * fibre_across * 0.35, uv.y * fibre_along * 0.5)).rgb;
	NORMAL_MAP_DEPTH = normal_depth * (1.0 - 0.6 * keratin);
	AO = mix(1.0, cavity, 0.8);
	AO_LIGHT_AFFECT = 0.35;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = rim_color * fres * rim_strength;
}
