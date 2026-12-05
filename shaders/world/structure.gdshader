// Weathered man-made materials in one shader so a whole house (or a cluster
// of props) is a single draw call. Built by WorldHouseBuilder / WorldProps.
//   COLOR.a  = material id: 0.05 raw wood, 0.20 painted wood, 0.35 rusty metal,
//              0.50 corrugated tin, 0.65 fabric, 0.80 brick/stone, 0.95 glossy
//   COLOR.rgb = paint / base colour (used by every id except raw wood)
//   UV       = surface coordinates in metres (U = along the board / grain)
//   UV2      = (per-part random 0..1, exposure: 0 sheltered interior .. 1 outside)
// Exposure fakes occlusion: interiors get little moonlight and ambient even
// when the renderer has no shadows (moon_occlusion is set to 0 by the world
// when real moon shadows are on).
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D noise_detail : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_cells : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_normal : hint_normal, repeat_enable, filter_linear_mipmap;
uniform vec3 wood_dark : source_color = vec3(0.07, 0.05, 0.035);
uniform vec3 wood_light : source_color = vec3(0.26, 0.19, 0.13);
uniform vec3 weathered_dark : source_color = vec3(0.075, 0.07, 0.064);
uniform vec3 weathered_light : source_color = vec3(0.24, 0.23, 0.215);
uniform vec3 rust_color : source_color = vec3(0.23, 0.1, 0.045);
uniform vec3 moss_color : source_color = vec3(0.07, 0.1, 0.04);
uniform vec3 grime_color : source_color = vec3(0.035, 0.03, 0.025);
uniform float grime_height = 0.9;
uniform float moon_occlusion = 1.0;

varying vec3 v_local;
varying float v_material;
varying float v_rand;
varying float v_exposure;

void vertex() {
	v_local = VERTEX;
	v_material = COLOR.a;
	v_rand = UV2.x;
	v_exposure = UV2.y;
}

vec3 flat_normal_map(vec2 slope) {
	return vec3(slope * 0.5 + 0.5, 1.0);
}

void fragment() {
	vec2 uv = UV;
	float rnd = v_rand;
	float exposure = v_exposure;
	vec3 paint = COLOR.rgb;
	vec3 col;
	float rough = 0.85;
	float metal = 0.0;
	float spec = 0.4;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	float nmap_depth = 1.0;

	if (v_material < 0.42) {
		// Wood (raw, painted, or the base under rusty metal ids handled below).
		// Every board (one mesh part) has its own tone and grain offset. The
		// grain runs along U with soft growth lines across it, plus the odd
		// knot and a crack on some boards; contrast and relief stay low so
		// planks read as planks under a flashlight at arm's length.
		vec2 g = vec2(uv.x * 0.16, uv.y * 1.5) + rnd * vec2(17.3, 5.1);
		float grain = texture(noise_detail, g).r;
		float fine = texture(noise_detail, vec2(uv.x * 0.5, uv.y * 4.0) + rnd * 3.1).r;
		float warp = texture(noise_detail, vec2(uv.x * 0.07, uv.y * 0.45) + rnd * 9.7).r;
		float ring_phase = uv.y * 28.0 + warp * 5.0 + rnd * 11.0;
		float ring_fade = 1.0 - smoothstep(0.25, 0.6, fwidth(ring_phase));
		float rings = smoothstep(0.55, 1.0, sin(ring_phase * 6.2831) * 0.5 + 0.5) * ring_fade;
		float knots = smoothstep(0.88, 0.94, texture(noise_cells, uv * vec2(0.55, 2.2) + rnd * 7.0).r);
		float tone = grain * 0.65 + fine * 0.35;
		vec3 fresh = mix(wood_dark, wood_light, 0.3 + tone * 0.45);
		vec3 grey = mix(weathered_dark, weathered_light, 0.25 + tone * 0.5);
		col = mix(fresh, grey, clamp(exposure * 0.75 + rnd * 0.25, 0.0, 1.0));
		col *= (0.8 + fract(rnd * 13.37) * 0.3) * (1.0 - rings * 0.13);
		col = mix(col, wood_dark * 0.6, knots * 0.8);
		float crack_n = texture(noise_detail, vec2(uv.x * 0.21, uv.y * 2.6) + rnd * 5.3).r;
		float crack = (1.0 - smoothstep(0.0, 0.012, abs(crack_n - 0.5))) * step(0.6, fract(rnd * 5.71));
		col *= 1.0 - crack * 0.4;
		rough = 0.9;
		spec = 0.22;
		nmap = texture(noise_normal, g * vec2(1.5, 1.0)).rgb;
		nmap_depth = 0.28;
		if (v_material > 0.12 && v_material < 0.28) {
			// Sampled in house space so flaking patches run across neighbouring
			// boards instead of changing board by board.
			vec2 wp = vec2(v_local.x + v_local.z, v_local.y);
			float peel = texture(noise_detail, wp * 0.33).r + texture(noise_cells, wp * 1.2).r * 0.25;
			// Paint survives indoors; outside it is chalky and has flaked off
			// in patches.
			float keep = smoothstep(0.36, 0.46, peel + 0.22 - exposure * 0.18);
			vec3 paint_col = mix(paint, paint * vec3(0.74, 0.75, 0.78), exposure * 0.7);
			col = mix(col, paint_col * (0.86 + fine * 0.2), keep);
			rough = mix(rough, 0.7, keep);
		} else if (v_material >= 0.28) {
			float rust_n = texture(noise_detail, uv * 0.8 + rnd * 2.0).r * 0.6 + texture(noise_cells, uv * 2.1).r * 0.4;
			float rust = smoothstep(0.4, 0.62, rust_n + 0.15);
			vec3 rusty = rust_color * (0.55 + fine * 0.8);
			col = mix(paint * (0.75 + grain * 0.4), rusty, rust);
			metal = mix(0.55, 0.05, rust);
			rough = mix(0.5, 0.92, rust);
			spec = 0.5;
		}
	} else if (v_material < 0.58) {
		// Corrugated tin roofing: ribs along U, rust runs downhill along V.
		float rib = sin(uv.x * 6.2831 / 0.076);
		float streaks = texture(noise_detail, vec2(uv.x * 3.0, uv.y * 0.18) + rnd).r;
		float rust_n = texture(noise_detail, uv * 0.55 + rnd * 3.0).r * 0.5 + streaks * 0.5;
		float rust = smoothstep(0.38, 0.6, rust_n + 0.1);
		col = mix(paint * 0.9, rust_color * (0.6 + streaks * 0.7), rust);
		col *= 0.85 + rib * 0.08;
		metal = mix(0.6, 0.1, rust);
		rough = mix(0.45, 0.9, rust);
		spec = 0.5;
		nmap = flat_normal_map(vec2(cos(uv.x * 6.2831 / 0.076) * 0.55, 0.0));
		nmap_depth = 1.0;
	} else if (v_material < 0.72) {
		// Fabric: ticking stripes, mildew and stains.
		float n = texture(noise_detail, uv * 1.4 + rnd).r;
		float stripes = smoothstep(0.35, 0.5, abs(fract(uv.y * 9.0) - 0.5));
		col = paint * (0.8 + stripes * 0.25) * (0.75 + n * 0.4);
		float stain = smoothstep(0.55, 0.75, texture(noise_cells, uv * 0.8 + rnd * 5.0).r * 0.5 + n * 0.6);
		col = mix(col, vec3(0.09, 0.075, 0.05), stain * 0.7);
		rough = 0.95;
		spec = 0.2;
	} else if (v_material < 0.88) {
		// Bricks / fieldstone.
		vec2 b = uv / vec2(0.23, 0.075);
		float row = floor(b.y);
		b.x += mod(row, 2.0) * 0.5;
		vec2 cell = floor(b);
		vec2 f = fract(b);
		float mortar = 1.0 - smoothstep(0.035, 0.08, min(min(f.x, 1.0 - f.x) * 0.23, min(f.y, 1.0 - f.y) * 0.075) * 13.0);
		float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
		float n = texture(noise_detail, uv * 2.3).r;
		col = paint * (0.65 + h * 0.5) * (0.8 + n * 0.35);
		col = mix(col, vec3(0.12, 0.115, 0.105) * (0.7 + n * 0.5), mortar);
		col = mix(col, vec3(0.02), smoothstep(0.6, 0.85, texture(noise_detail, uv * 0.6 + 0.4).r) * 0.5);
		rough = 0.92;
		nmap = flat_normal_map(vec2(0.0, 0.0));
		nmap_depth = 0.0;
	} else {
		// Glossy: glass shards, porcelain insulators, rubber.
		col = paint;
		rough = 0.18;
		spec = 0.65;
	}

	// Exterior weathering: water streaks, dark grime and moss near the ground.
	float streak = texture(noise_detail, vec2((v_local.x + v_local.z) * 0.8, v_local.y * 0.06) + rnd * 0.1).r;
	col *= mix(1.0, 0.82 + streak * 0.26, exposure * 0.6);
	if (grime_height > 0.0) {
		float low = 1.0 - smoothstep(0.0, grime_height, v_local.y + (streak - 0.5) * 0.4);
		col = mix(col, grime_color, low * 0.55);
		float moss = low * exposure * smoothstep(0.45, 0.65, texture(noise_cells, uv * 1.7 + rnd).r);
		col = mix(col, moss_color, moss * 0.8);
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	NORMAL_MAP = nmap;
	NORMAL_MAP_DEPTH = nmap_depth;
	AO = mix(0.3, 1.0, exposure);
	AO_LIGHT_AFFECT = 0.0;
}

void light() {
	float occlusion = LIGHT_IS_DIRECTIONAL ? mix(1.0, v_exposure, moon_occlusion) : 1.0;
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * ndl * occlusion * (1.0 - METALLIC * 0.8) / PI;
	vec3 half_vec = normalize(LIGHT + VIEW);
	float shininess = exp2(11.0 * (1.0 - ROUGHNESS) + 1.0);
	float highlight = pow(max(dot(NORMAL, half_vec), 0.0), shininess) * (shininess + 2.0) / 8.0;
	vec3 spec_color = mix(vec3(SPECULAR_AMOUNT), ALBEDO, METALLIC);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * highlight * ndl * occlusion * spec_color / PI;
}
