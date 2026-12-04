// Boulders and stones: object-space triplanar noise (texture stays glued to
// each instance), dark wet granite with lichen flecks and moss on top faces.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D noise_detail : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_cells : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_normal : hint_normal, repeat_enable, filter_linear_mipmap;
uniform vec3 rock_dark : source_color = vec3(0.07, 0.07, 0.072);
uniform vec3 rock_light : source_color = vec3(0.24, 0.235, 0.225);
uniform vec3 lichen_color : source_color = vec3(0.33, 0.35, 0.28);
uniform vec3 moss_color : source_color = vec3(0.07, 0.1, 0.04);
uniform float moss_amount = 0.55;

varying vec3 v_obj;
varying vec3 v_obj_n;
varying vec3 v_world_n;

void vertex() {
	v_obj = VERTEX;
	v_obj_n = NORMAL;
	v_world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float tri(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.yz).r * w.x + texture(tex, p.xz).r * w.y + texture(tex, p.xy).r * w.z;
}

void fragment() {
	vec3 w = pow(abs(v_obj_n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float n = tri(noise_detail, v_obj * 0.45, w);
	float c = tri(noise_cells, v_obj * 0.9 + 0.3, w);
	vec3 col = mix(rock_dark, rock_light, smoothstep(0.25, 0.8, n * 0.7 + c * 0.3));
	float lichen = smoothstep(0.74, 0.8, c) * 0.8;
	col = mix(col, lichen_color, lichen);
	float moss = smoothstep(0.45, 0.85, v_world_n.y + (n - 0.5) * 0.6) * moss_amount;
	col = mix(col, moss_color * (0.7 + n * 0.6), moss);
	ALBEDO = col;
	ROUGHNESS = mix(0.72, 0.9, moss);
	SPECULAR = 0.4;
	vec3 nm = texture(noise_normal, v_obj.xz * 0.6).rgb * w.y + texture(noise_normal, v_obj.xy * 0.6).rgb * w.z + texture(noise_normal, v_obj.yz * 0.6).rgb * w.x;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.2;
}
