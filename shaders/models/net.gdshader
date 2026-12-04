shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

// Cargo net / webbing: a grid of straps with open holes (alpha scissor).
// UV in metres.

uniform vec3 strap_color : source_color = vec3(0.32, 0.05, 0.04);
uniform vec2 cell_size = vec2(0.16, 0.16);
uniform float strap_width = 0.022;
uniform float diagonal = 0.0;
uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;

void fragment() {
	vec2 uv = UV;
	if (diagonal > 0.0) {
		uv = vec2(uv.x + uv.y, uv.x - uv.y) * 0.7071;
	}
	vec2 g = abs(fract(uv / cell_size + 0.5) - 0.5) * cell_size;
	float strap = 1.0 - smoothstep(strap_width * 0.45, strap_width * 0.55, min(g.x, g.y));
	float knot = 1.0 - smoothstep(strap_width * 0.7, strap_width * 1.1, length(g));
	float n = texture(fine_noise, UV * 6.0).r;
	ALBEDO = strap_color * (0.7 + 0.6 * n) * mix(0.6, 1.0, clamp(COLOR.r, 0.0, 1.0));
	ROUGHNESS = 0.9;
	ALPHA = max(strap, knot);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
