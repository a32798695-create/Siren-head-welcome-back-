shader_type spatial;
// Additive "volumetric" searchlight cone of the rescue helicopter
// (scripts/game/game_rescue_sequence.gd). The mesh is a unit cone: height 1
// along Y with the lamp at +0.5 and the wide end at -0.5, scaled by its node.
// Bright where the surface faces the camera (the beam's core), soft at the
// silhouette, fading towards the ground, with slow drifting mist bands. No
// screen or depth texture reads (GL Compatibility friendly).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 beam_color : source_color = vec3(0.78, 0.86, 1.0);
uniform float intensity : hint_range(0.0, 2.0) = 0.0;

varying float v_along;
varying vec3 v_local;

void vertex() {
	v_along = clamp(0.5 - VERTEX.y, 0.0, 1.0);
	v_local = VERTEX;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float core = facing * facing * facing;
	float lamp = smoothstep(0.0, 0.06, v_along);
	float reach = 1.0 - 0.8 * smoothstep(0.3, 1.0, v_along);
	float angle = atan(v_local.x, v_local.z);
	float mist = 0.72 + 0.28 * sin(v_along * 21.0 - TIME * 1.4 + sin(angle * 3.0 + TIME * 0.35) * 2.2);
	ALBEDO = beam_color * (intensity * core * lamp * reach * mist * 0.55);
}
