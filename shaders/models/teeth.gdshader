shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Off-white, slightly glossy teeth with dark gum-like roots.
// Vertex colour: r = ambient occlusion, g = position along the tooth (0 root, 1 tip).

uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 enamel : source_color = vec3(0.84, 0.79, 0.66);
uniform vec3 stain : source_color = vec3(0.52, 0.42, 0.28);
uniform vec3 root_color : source_color = vec3(0.22, 0.11, 0.07);

void fragment() {
	float along = COLOR.g;
	float n = texture(fine_noise, UV * 3.0).r;
	vec3 col = mix(root_color, enamel, smoothstep(0.08, 0.5, along));
	col = mix(col, stain, smoothstep(0.45, 0.8, n) * 0.6 * (1.0 - along * 0.6));
	ALBEDO = col * mix(0.35, 1.0, clamp(COLOR.r, 0.0, 1.0));
	ROUGHNESS = mix(0.65, 0.25, along);
	SPECULAR = 0.6;
	AO = COLOR.r;
	AO_LIGHT_AFFECT = 0.4;
}
