// Shared body of the conifer shaders (tree_near / tree_far).
//
// One material draws a whole tree (one draw call per MultiMesh): vertices with
// COLOR.a = 1 are needle layers, COLOR.a = 0 are bark (trunk, branches, logs).
//   COLOR.r = baked ambient occlusion (0 dark .. 1 open)
//   COLOR.g = needle-tip factor (needles) / lichen amount (bark)
//   COLOR.b = per-whorl random (needles) / dead-wood amount (bark)
//   UV      = bark: (around in metres, up in metres); needles: (around, outward in metres)
//   INSTANCE_CUSTOM (MultiMesh) = (tint random, sway phase random, -, -)

uniform sampler2D noise_detail : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_cells : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_normal : hint_normal, repeat_enable, filter_linear_mipmap;

uniform vec3 bark_dark : source_color = vec3(0.05, 0.039, 0.032);
uniform vec3 bark_light : source_color = vec3(0.19, 0.155, 0.128);
uniform vec3 dead_dark : source_color = vec3(0.09, 0.085, 0.08);
uniform vec3 dead_light : source_color = vec3(0.3, 0.29, 0.27);
uniform vec3 lichen_color : source_color = vec3(0.3, 0.33, 0.27);
uniform vec3 moss_color : source_color = vec3(0.075, 0.105, 0.045);
uniform vec3 needle_dark : source_color = vec3(0.02, 0.038, 0.024);
uniform vec3 needle_light : source_color = vec3(0.075, 0.115, 0.06);
uniform vec3 needle_dry : source_color = vec3(0.13, 0.1, 0.06);
uniform float wind_strength = 1.0;
uniform float sway_height = 22.0;
uniform float translucency = 0.7;

varying float v_needle;
varying float v_ao;
varying float v_tip;
varying float v_rand;
varying float v_tint;
varying float v_height;

void vertex() {
	v_needle = step(0.5, COLOR.a);
	v_ao = COLOR.r;
	v_tip = COLOR.g;
	v_rand = COLOR.b;
	v_tint = INSTANCE_CUSTOM.x;
	v_height = VERTEX.y;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = INSTANCE_CUSTOM.y * 6.2831 + origin.x * 0.031 + origin.z * 0.027;
	float h = max(VERTEX.y, 0.0) / sway_height;
	float sway = (sin(TIME * 0.55 + phase) * 0.6 + sin(TIME * 1.37 + phase * 1.9) * 0.25) * h * h * 0.32 * wind_strength;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.4;
	VERTEX.y += sin(TIME * 2.1 + phase + VERTEX.x * 2.0) * 0.05 * v_tip * v_needle * wind_strength;
}

void fragment() {
	if (v_needle > 0.5) {
		float strands = texture(noise_detail, vec2(UV.x * 3.1, UV.y * 0.55) + v_rand).r;
		float clumps = texture(noise_cells, UV * vec2(1.3, 0.9) + v_rand * 0.37).r;
		float n = texture(noise_detail, UV * 0.37 + vec2(0.5) + v_tint).r;
#ifdef NEEDLE_FRINGE
		if (v_tip > 0.72 && strands * 0.7 + clumps * 0.3 < (v_tip - 0.72) * 1.9) {
			discard;
		}
#endif
		float tone = smoothstep(0.25, 0.75, strands * 0.6 + clumps * 0.4);
		vec3 col = mix(needle_dark, needle_light, tone);
		col = mix(col, needle_dry, smoothstep(0.62, 0.8, n) * 0.4 * (1.0 - v_tip));
		col *= mix(0.4, 1.05, v_ao) * (0.82 + v_tint * 0.36);
		col = mix(col, col * 1.4, v_tip * 0.45);
		ALBEDO = col;
		ROUGHNESS = 0.8;
		SPECULAR = 0.3;
		NORMAL_MAP = texture(noise_normal, UV * vec2(2.0, 0.6)).rgb;
		NORMAL_MAP_DEPTH = 0.6;
	} else {
		vec2 buv = UV;
		float furrows = texture(noise_detail, vec2(buv.x * 1.7, buv.y * 0.11)).r;
		float plates = texture(noise_cells, vec2(buv.x * 1.2, buv.y * 0.3)).r;
		float fine = texture(noise_detail, buv * vec2(4.0, 1.3)).r;
		float ridge = smoothstep(0.38, 0.62, furrows * 0.7 + plates * 0.3);
		vec3 bark = mix(bark_dark, bark_light, ridge * 0.85 + fine * 0.15);
		vec3 dead = mix(dead_dark, dead_light, ridge * 0.7 + fine * 0.3);
		bark = mix(bark, dead, v_rand);
		float lichen_n = texture(noise_detail, buv * vec2(0.6, 0.3) + vec2(0.37, 0.71)).r;
		float lichen = smoothstep(0.6, 0.7, lichen_n + plates * 0.1) * v_tip;
		bark = mix(bark, lichen_color * (0.7 + fine * 0.5), lichen * 0.75);
		float base = 1.0 - smoothstep(0.2, 2.2, v_height + (fine - 0.5) * 0.8);
		bark = mix(bark, moss_color * (0.8 + fine * 0.4), base * smoothstep(0.35, 0.6, plates) * 0.85);
		bark *= mix(0.5, 1.0, v_ao) * (0.86 + v_tint * 0.28);
		ALBEDO = bark;
		ROUGHNESS = 0.88;
		SPECULAR = 0.3;
		NORMAL_MAP = texture(noise_normal, vec2(buv.x * 1.7, buv.y * 0.11)).rgb;
		NORMAL_MAP_DEPTH = 1.4;
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = mix(0.12, 0.5, v_needle);
	float diffuse = max((ndl + wrap) / (1.0 + wrap), 0.0);
	float back = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 4.0) * translucency * v_needle;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (diffuse + back) / PI;
	vec3 half_vec = normalize(LIGHT + VIEW);
	float spec = pow(max(dot(NORMAL, half_vec), 0.0), 20.0) * 0.06 * max(ndl, 0.0);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * spec;
}
