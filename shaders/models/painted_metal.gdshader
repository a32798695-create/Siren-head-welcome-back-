shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Painted, rusting, scratched metal (sirens, pole, brackets, helmets, tins).
// UV is in metres. Vertex colour masks:
//   r = ambient occlusion, g = interior throat (dark bare metal),
//   b = edge wear (more rust and chipped paint near rims and edges).

uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metal_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 paint_color : source_color = vec3(0.03, 0.03, 0.032);
uniform vec3 rust_dark : source_color = vec3(0.2, 0.08, 0.035);
uniform vec3 rust_light : source_color = vec3(0.5, 0.24, 0.1);
uniform vec3 bare_metal : source_color = vec3(0.5, 0.48, 0.45);
uniform vec3 throat_color : source_color = vec3(0.09, 0.085, 0.08);
uniform float rust_amount : hint_range(0.0, 1.0) = 0.45;
uniform float scratch_amount : hint_range(0.0, 1.0) = 0.5;
uniform float paint_roughness : hint_range(0.0, 1.0) = 0.55;
uniform float paint_metallic : hint_range(0.0, 1.0) = 0.25;
uniform float tile = 1.0;

void fragment() {
	vec2 uv = UV * tile;
	float b1 = texture(blotch_noise, uv * 0.6).r;
	float f1 = texture(fine_noise, uv * 2.3).r;
	float streaks = texture(fine_noise, uv * vec2(9.0, 0.6) + vec2(0.37)).r;
	float edge = COLOR.b;
	float interior = COLOR.g;
	float rust = smoothstep(1.0 - rust_amount * 0.7, 1.05 - rust_amount * 0.45, b1 * 0.7 + f1 * 0.45 + edge * 0.35);
	rust = max(rust, smoothstep(0.62, 0.8, streaks) * rust_amount * 0.7 * b1);
	float scr = texture(fine_noise, uv * vec2(14.0, 1.1) + vec2(0.1, 0.6)).r;
	float scratch = smoothstep(0.8, 0.9, scr) * scratch_amount * (1.0 - rust) * (0.5 + edge);
	vec3 paint = paint_color * (0.8 + 0.4 * f1);
	vec3 col = mix(paint, mix(rust_dark, rust_light, f1), rust);
	col = mix(col, bare_metal, scratch);
	col = mix(col, throat_color * (0.7 + 0.5 * f1), interior);
	float ao = clamp(COLOR.r, 0.0, 1.0);
	ALBEDO = col * mix(0.25, 1.0, ao);
	METALLIC = mix(mix(paint_metallic, 0.0, rust), 1.0, max(scratch, interior * 0.8));
	ROUGHNESS = mix(mix(paint_roughness, 0.95, rust), 0.35, max(scratch, interior * 0.4));
	NORMAL_MAP = texture(metal_normal, uv * 1.5).rgb;
	NORMAL_MAP_DEPTH = 0.5 + rust * 1.0;
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;
}
