shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

// Dark tinted, slightly dirty cockpit glass. Reflective at grazing angles.

uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(0.035, 0.05, 0.045);
uniform float base_alpha : hint_range(0.0, 1.0) = 0.55;

void fragment() {
	float dirt = texture(blotch_noise, UV * 0.8).r;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = tint + vec3(0.05) * smoothstep(0.6, 0.9, dirt);
	ROUGHNESS = mix(0.04, 0.35, smoothstep(0.55, 0.9, dirt));
	SPECULAR = 0.9;
	ALPHA = clamp(mix(base_alpha, 0.95, fres) + dirt * 0.08, 0.0, 1.0);
}
