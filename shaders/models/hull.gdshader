shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Military helicopter skin: olive drab paint with panel lines, rivet rows,
// grime and soot streaks. With quilt > 0 it becomes the padded, quilted
// insulation lining of the cabin.
// UV is in metres along the surface. Vertex colour: r = ambient occlusion,
// g = soot (near exhausts), b = edge wear.

uniform sampler2D fine_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D blotch_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metal_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 paint : source_color = vec3(0.2, 0.22, 0.13);
uniform vec3 grime_color : source_color = vec3(0.06, 0.06, 0.045);
uniform vec3 worn_metal : source_color = vec3(0.42, 0.42, 0.4);
uniform vec2 panel_size = vec2(1.15, 0.85);
uniform float line_width = 0.012;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.5;
uniform float quilt = 0.0;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.62;

void fragment() {
	vec2 uv = UV;
	vec2 g = abs(fract(uv / panel_size + 0.5) - 0.5) * panel_size;
	float line = 1.0 - smoothstep(line_width * 0.5, line_width * 1.6, min(g.x, g.y));
	vec2 rv = abs(fract(uv / 0.1 + 0.5) - 0.5) * 0.1;
	float rivets = 1.0 - smoothstep(0.004, 0.008, length(vec2(abs(g.x - 0.035), rv.y)));
	rivets = max(rivets, 1.0 - smoothstep(0.004, 0.008, length(vec2(rv.x, abs(g.y - 0.035)))));
	float f1 = texture(fine_noise, uv * 1.7).r;
	float streak = texture(fine_noise, vec2(uv.x * 6.0, uv.y * 0.35)).r;
	float b1 = texture(blotch_noise, uv * 0.35).r;
	float grime = clamp(smoothstep(0.45, 0.85, b1 * 0.6 + streak * 0.6) * grime_amount + COLOR.g, 0.0, 1.0);
	vec3 col = paint * (0.85 + 0.3 * f1);
	// Faded, sun-bleached panels alternate slightly.
	vec2 cell = floor(uv / panel_size);
	float panel_var = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	col *= 0.9 + 0.2 * panel_var;
	float wear = smoothstep(0.75, 0.9, f1 + COLOR.b * 0.4) * (1.0 - quilt);
	col = mix(col, worn_metal, wear * 0.6);
	// Quilted insulation pads (diamond stitching).
	vec2 q = uv * 4.0;
	vec2 qd = abs(fract(vec2(q.x + q.y, q.x - q.y) * 0.5) - 0.5);
	float stitch = 1.0 - smoothstep(0.02, 0.06, min(qd.x, qd.y));
	col = mix(col, col * (1.0 - 0.45 * stitch), quilt);
	col = mix(col, grime_color, grime * 0.7);
	col *= 1.0 - 0.55 * line * (1.0 - quilt);
	col = mix(col, col * 1.25 + vec3(0.02), rivets * 0.6 * (1.0 - quilt));
	float ao = clamp(COLOR.r, 0.0, 1.0);
	ALBEDO = col * mix(0.3, 1.0, ao);
	METALLIC = mix(0.15, 0.0, quilt) + wear * 0.5;
	ROUGHNESS = clamp(roughness_base + grime * 0.25 - wear * 0.25 + quilt * 0.3, 0.0, 1.0);
	NORMAL_MAP = texture(metal_normal, uv * 2.0).rgb;
	NORMAL_MAP_DEPTH = 0.35 + quilt * 0.6;
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;
}
