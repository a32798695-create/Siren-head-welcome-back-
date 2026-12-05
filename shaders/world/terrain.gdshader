// Forest floor + dirt road terrain (GL Compatibility friendly).
//
// Mesh data (built by WorldTerrain):
//   UV    = world XZ in metres
//   UV2   = (signed lateral offset from the road centreline, distance along the road)
//   COLOR = (moisture, trampled ground, road lateral axis x * 0.5 + 0.5, axis z * 0.5 + 0.5)
// All detail comes from three small tiling noise textures sampled at several
// scales; normals are perturbed in world space and written in view space.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D noise_detail : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_cells : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_normal : hint_normal, repeat_enable, filter_linear_mipmap;

uniform vec3 soil_color : source_color = vec3(0.125, 0.098, 0.077);
uniform vec3 needle_color : source_color = vec3(0.27, 0.18, 0.11);
uniform vec3 needle_grey : source_color = vec3(0.22, 0.2, 0.17);
uniform vec3 moss_color : source_color = vec3(0.11, 0.155, 0.068);
uniform vec3 litter_color : source_color = vec3(0.36, 0.275, 0.19);
uniform vec3 road_color : source_color = vec3(0.33, 0.285, 0.24);
uniform vec3 rut_color : source_color = vec3(0.2, 0.165, 0.135);
uniform vec3 gravel_color : source_color = vec3(0.46, 0.44, 0.41);
uniform vec3 mud_color : source_color = vec3(0.095, 0.08, 0.066);
uniform vec3 puddle_tint : source_color = vec3(0.012, 0.013, 0.016);
// Misty horizon reflected by puddles (the fog colour).
uniform vec3 sky_reflection : source_color = vec3(0.16, 0.19, 0.235);
uniform float road_half_width = 2.8;
uniform float bump_strength = 0.55;

varying vec3 v_world_normal;

void vertex() {
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float strokes(vec2 p, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	vec2 q = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	float n = texture(noise_detail, q * vec2(2.6, 0.21)).r;
	return smoothstep(0.66, 0.74, n);
}

void fragment() {
	vec2 p = UV;
	float lat = UV2.x;
	float along = UV2.y;
	float moist = COLOR.r;
	float trampled = COLOR.g;
	vec2 axis = COLOR.ba * 2.0 - 1.0;

	float m1 = texture(noise_detail, p * 0.019).r;
	float m2 = texture(noise_detail, p * 0.113 + vec2(0.31, 0.77)).r;
	float m3 = texture(noise_detail, p * 0.47 + vec2(0.53, 0.11)).r;
	float c1 = texture(noise_cells, p * 0.37).r;
	float c2 = texture(noise_cells, p * 1.9 + vec2(0.2, 0.6)).r;

	// --- Forest floor: soil, needle mats, grey litter, moss, specks --------------
	vec3 floor_col = mix(soil_color, needle_color, smoothstep(0.32, 0.68, m2 * 0.65 + m3 * 0.5));
	floor_col = mix(floor_col, needle_grey, smoothstep(0.5, 0.8, m1) * 0.55);
	float needle_lines = max(strokes(p, 0.4), strokes(p + 3.7, 2.1));
	floor_col = mix(floor_col, litter_color * (0.75 + m3 * 0.5), needle_lines * 0.45);
	float moss = smoothstep(0.58, 0.78, m1 * 0.55 + moist * 0.55 + m2 * 0.25 - trampled * 0.6);
	moss *= 0.6 + 0.4 * smoothstep(0.3, 0.6, c1);
	floor_col = mix(floor_col, moss_color * (0.75 + m3 * 0.5), moss);
	float specks = smoothstep(0.80, 0.88, c2) * (1.0 - moss);
	floor_col = mix(floor_col, litter_color * 1.25, specks * 0.55);
	floor_col = mix(floor_col, soil_color * (0.9 + m3 * 0.3), trampled * 0.55 * (1.0 - moss));
	floor_col *= mix(1.0, 0.72, moist * 0.6);
	float rough = mix(0.93, 0.78, moss) - moist * 0.08;

	// --- Road: compacted dirt, ruts, crown debris, gravel, ditches, puddles -----
	float d = abs(lat);
	float edge_noise = (m2 - 0.5) * 0.9 + (m3 - 0.5) * 0.35;
	float road_mask = 1.0 - smoothstep(road_half_width - 0.35, road_half_width + 0.45, d + edge_noise);
	float rut_dist = abs(d - 0.88) + (m3 - 0.5) * 0.06;
	float rut = (1.0 - smoothstep(0.1, 0.34, rut_dist)) * road_mask;
	float crown_strip = (1.0 - smoothstep(0.22, 0.5, d + (m3 - 0.5) * 0.2)) * road_mask;
	vec3 road_col = road_color * (0.82 + m3 * 0.32 + m2 * 0.12);
	road_col = mix(road_col, rut_color, rut * 0.75);
	road_col = mix(road_col, mix(needle_color, moss_color, m2), crown_strip * 0.45 * smoothstep(0.35, 0.65, c1));
	float gravel = smoothstep(0.7, 0.8, c2) * (1.0 - rut * 0.75);
	road_col = mix(road_col, gravel_color * (0.65 + m3 * 0.6), gravel * 0.6);
	float shoulder = smoothstep(road_half_width - 0.6, road_half_width + 0.9, d) * (1.0 - smoothstep(road_half_width + 0.9, road_half_width + 2.0, d));
	vec3 base_col = mix(floor_col, road_col, road_mask);
	base_col = mix(base_col, mix(soil_color, gravel_color, gravel * 0.5), shoulder * 0.35);
	float ditch = smoothstep(road_half_width + 0.7, road_half_width + 1.6, d) * (1.0 - smoothstep(road_half_width + 3.0, road_half_width + 4.4, d));
	base_col = mix(base_col, mix(mud_color, moss_color, m2 * 0.7), ditch * 0.65);
	rough = mix(rough, mix(0.86, 0.7, rut), road_mask);
	rough = mix(rough, 0.62, ditch * 0.6);

	float puddle_n = texture(noise_detail, vec2(along * 0.043, lat * 0.11) + vec2(0.37, 0.13)).r;
	float puddle_field = puddle_n + rut * 0.2 + ditch * 0.16 - crown_strip * 0.25 - (1.0 - max(road_mask, ditch)) * 0.6;
	float puddle = smoothstep(0.76, 0.79, puddle_field);
	float wet = smoothstep(0.64, 0.76, puddle_field);
	base_col = mix(base_col, base_col * 0.55, wet);
	base_col = mix(base_col, puddle_tint, puddle);
	rough = mix(rough, 0.35, wet);
	rough = mix(rough, 0.1, puddle * puddle);

	// --- Normal: noise bumps + rut walls, flattened by water ------------------------
	vec3 nm1 = texture(noise_normal, p * 0.47).rgb * 2.0 - 1.0;
	vec3 nm2 = texture(noise_normal, p * 0.113 + vec2(0.5)).rgb * 2.0 - 1.0;
	vec2 slope = (nm1.xy * 0.6 + nm2.xy * 0.4) * bump_strength * (1.0 - road_mask * 0.45);
	float rut_side = sign(lat) * sign(d - 0.88);
	float rut_wall = (1.0 - smoothstep(0.05, 0.34, rut_dist)) * smoothstep(0.0, 0.1, rut_dist) * road_mask;
	vec3 wn = v_world_normal + vec3(slope.x, 0.0, slope.y) + vec3(axis.x, 0.0, axis.y) * rut_side * rut_wall * 0.35;
	wn = normalize(mix(wn, v_world_normal, smoothstep(0.0, 0.5, puddle)));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	ALBEDO = base_col;
	ROUGHNESS = rough;
	SPECULAR = mix(0.35, 0.7, wet);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	EMISSION = sky_reflection * fresnel * puddle * 0.8;
}
