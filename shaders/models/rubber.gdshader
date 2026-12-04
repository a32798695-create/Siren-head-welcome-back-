shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Rubber, leather and plastic (cables, boots, gloves, straps).
// UV in metres; vertex colour r = ambient occlusion.

uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metal_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.02, 0.02, 0.022);
uniform vec3 dirt_color : source_color = vec3(0.16, 0.13, 0.1);
uniform float dirt_amount : hint_range(0.0, 1.0) = 0.3;
uniform float base_roughness : hint_range(0.0, 1.0) = 0.6;
uniform vec2 detail_scale = vec2(2.0, 6.0);

void fragment() {
	float n = texture(fine_noise, UV * detail_scale).r;
	float b = texture(blotch_noise, UV * 0.4).r;
	float dirt = smoothstep(0.55, 0.85, b + (n - 0.5) * 0.4) * dirt_amount;
	vec3 col = base_color * (0.8 + 0.5 * n);
	col = mix(col, dirt_color, dirt);
	float ao = clamp(COLOR.r, 0.0, 1.0);
	ALBEDO = col * mix(0.35, 1.0, ao);
	ROUGHNESS = clamp(base_roughness + 0.2 * (n - 0.5) + dirt * 0.3, 0.0, 1.0);
	SPECULAR = 0.45;
	NORMAL_MAP = texture(metal_normal, UV * detail_scale * 0.5).rgb;
	NORMAL_MAP_DEPTH = 0.4;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
}
