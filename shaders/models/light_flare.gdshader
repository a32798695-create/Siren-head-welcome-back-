shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

// Glare of a powerful lamp when the view lines up with its beam: a
// camera-facing glow at the lens. The node sits at the lens with -Z along the
// beam; the unit quad is turned to the camera here, pulled a little towards
// it so the lamp's own housing never cuts it, and sized to a constant angular
// size (an optical glare, not an object).

uniform vec3 flare_color : source_color = vec3(0.86, 0.92, 1.0);
// Overall power, 0 = off (animated by the model).
uniform float intensity : hint_range(0.0, 2.0) = 0.0;
// Angle from the beam axis (degrees) inside which the glare appears.
uniform float cone_degrees : hint_range(1.0, 60.0) = 18.0;
// Size across, in radians of view, at full glare.
uniform float angular_size : hint_range(0.01, 0.5) = 0.11;
uniform float min_size = 0.6;
// Metres the quad is moved towards the camera.
uniform float pull = 0.45;

varying float v_glare;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = -normalize(MODEL_MATRIX[2].xyz);
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - center;
	float dist = max(length(to_cam), 0.001);
	vec3 dir = to_cam / dist;
	float g = smoothstep(cos(radians(cone_degrees)), 1.0, dot(axis, dir));
	v_glare = g * g;
	vec3 view_center = (VIEW_MATRIX * vec4(center + dir * min(pull, dist * 0.5), 1.0)).xyz;
	float size = max(angular_size * dist, min_size) * (0.35 + 0.65 * v_glare);
	VERTEX = view_center + vec3(VERTEX.xy * size, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float glare = v_glare * intensity;
	if (glare < 0.001) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	float core = exp(-r2 * 34.0) * 3.0;
	float halo = exp(-r2 * 6.0) * 0.55;
	float streak = exp(-abs(p.y) * 30.0) * max(0.0, 1.0 - abs(p.x)) * 0.45;
	float edge = 1.0 - smoothstep(0.8, 1.0, sqrt(r2));
	ALBEDO = flare_color * (glare * (core + halo + streak) * edge);
}
