shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, diffuse_lambert, specular_disabled;

// Translucent motion-blur disc for fast rotor blades. UV covers the disc as a
// unit square centred at (0.5, 0.5). The lobes follow the spinning hub.

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float blades = 4.0;
uniform float inner_radius = 0.08;
uniform vec3 color : source_color = vec3(0.04, 0.045, 0.035);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float disc = (1.0 - smoothstep(0.95, 1.0, r)) * smoothstep(inner_radius, inner_radius + 0.08, r);
	float ang = atan(p.y, p.x);
	float lobes = 0.55 + 0.45 * pow(0.5 + 0.5 * cos(ang * blades), 3.0);
	float tip = 0.6 + 0.4 * smoothstep(0.85, 0.97, r);
	ALBEDO = color;
	ALPHA = disc * lobes * tip * intensity * 0.45;
}
