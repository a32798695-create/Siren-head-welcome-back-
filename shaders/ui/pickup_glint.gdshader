shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Readability cue for food pickups in dark houses: a tiny camera-facing
// star that shimmers faintly, sparkles every few seconds (random phase per
// pickup, derived from its world position) and flares when the player's
// view/flashlight cone sweeps over it. Fades out with distance and when the
// camera is right on top of it. One shared material for every pickup.

uniform vec4 glint_color : source_color = vec4(1.0, 0.9, 0.72, 1.0);
uniform float intensity = 1.5;
uniform float fade_start = 8.0;
uniform float fade_end = 16.0;

varying float v_phase;
varying float v_visible;
varying float v_beam;

void vertex() {
	vec3 world_pos = MODEL_MATRIX[3].xyz;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	v_phase = fract(sin(dot(world_pos.xz + world_pos.y, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 to_obj = world_pos - CAMERA_POSITION_WORLD;
	float dist = length(to_obj);
	v_visible = (1.0 - smoothstep(fade_start, fade_end, dist)) * smoothstep(0.5, 1.4, dist);
	vec3 cam_forward = -INV_VIEW_MATRIX[2].xyz;
	v_beam = smoothstep(0.88, 0.975, dot(cam_forward, to_obj / max(dist, 0.001)));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	float core = exp(-r2 * 34.0);
	float halo = exp(-r2 * 7.0) * 0.22;
	float rays = exp(-abs(p.x) * 28.0) * exp(-abs(p.y) * 3.2) + exp(-abs(p.y) * 28.0) * exp(-abs(p.x) * 3.2);
	float cycle = fract(TIME * 0.21 + v_phase);
	float sparkle = smoothstep(0.0, 0.035, cycle) * (1.0 - smoothstep(0.035, 0.15, cycle));
	float shimmer = 0.22 + 0.08 * sin(TIME * 2.6 + v_phase * 6.2832);
	float flare = max(sparkle, v_beam);
	float shape = core + halo + rays * (0.2 + 0.8 * flare);
	float strength = (shimmer + sparkle + v_beam * 0.9) * v_visible;
	ALBEDO = glint_color.rgb * intensity;
	ALPHA = clamp(shape * strength, 0.0, 1.0);
}
