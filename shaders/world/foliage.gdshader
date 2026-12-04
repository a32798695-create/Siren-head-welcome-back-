// Ferns, grass tufts, brush and twig debris (MultiMesh undergrowth).
//   COLOR.rgb = base colour, COLOR.a = leafiness (1 = thin translucent leaf, 0 = woody)
//   UV        = (along the blade/frond 0..1, across -1..1)
// Instances shrink into the ground as they approach fade_distance, so the
// cells' visibility range never pops visibly.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

uniform sampler2D noise_detail : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform float fade_distance = 30.0;
uniform float wind_strength = 1.0;
uniform float translucency = 0.55;

varying float v_leaf;
varying float v_rand;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float grow = 1.0 - smoothstep(fade_distance * 0.7, fade_distance, distance(origin, CAMERA_POSITION_WORLD));
	float phase = origin.x * 0.37 + origin.z * 0.29;
	float bend = max(VERTEX.y, 0.0);
	VERTEX.xz += vec2(sin(TIME * 1.6 + phase), cos(TIME * 1.25 + phase * 1.3)) * bend * bend * 0.035 * wind_strength * COLOR.a;
	VERTEX *= grow;
	v_leaf = COLOR.a;
	v_rand = fract(phase * 7.13);
}

void fragment() {
	float n = texture(noise_detail, UV * vec2(1.7, 0.9) + v_rand).r;
	float vein = 1.0 - smoothstep(0.0, 0.18, abs(UV.y)) * 0.25;
	vec3 col = COLOR.rgb * (0.72 + n * 0.5) * vein;
	col *= mix(0.55, 1.0, smoothstep(0.0, 0.6, UV.x));
	ALBEDO = col;
	ROUGHNESS = mix(0.9, 0.72, v_leaf);
	SPECULAR = 0.35;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float diffuse = max((ndl + 0.4) / 1.4, 0.0);
	float back = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 3.0) * translucency * v_leaf;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (diffuse + back) / PI;
}
