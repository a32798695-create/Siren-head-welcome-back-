// One sheet of animated ground fog. Sheets are flat grids that follow the
// camera in grid steps; the vertex shader drapes them over the terrain using
// the world height texture, so every layer hugs the hills at a fixed height.
// Lit (moon, porch lights, the flashlight) with a soft forward-scattering
// phase so beams glow in the mist. No depth/screen textures are used.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled, specular_disabled;

uniform sampler2D height_map : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D house_mask : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_noise : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform vec4 height_rect = vec4(-257.0, -257.0, 514.0, 514.0);
uniform vec4 mask_rect = vec4(-256.0, -256.0, 512.0, 512.0);
uniform vec3 fog_albedo : source_color = vec3(0.6, 0.66, 0.75);
uniform float layer_offset = 0.6;
uniform float layer_alpha = 0.3;
uniform float edge_radius = 64.0;
uniform float noise_scale = 0.028;
uniform float seed_offset = 0.0;
uniform vec2 wind = vec2(0.55, 0.22);
uniform int detail = 1;
uniform float forward_scatter = 1.6;
// Moon- and skylight scattered inside the mist: keeps it faintly visible
// against the dark forest floor even where no light reaches it directly.
uniform float self_light = 0.045;

varying vec3 v_world;
varying float v_valley;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 hv = textureLod(height_map, (w.xz - height_rect.xy) / height_rect.zw, 0.0).rg;
	w.y = hv.r + layer_offset;
	v_valley = hv.g;
	v_world = w;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec2 p = v_world.xz;
	vec2 drift = wind * TIME;
	float n = texture(fog_noise, (p + drift) * noise_scale + seed_offset).r;
	if (detail >= 1) {
		n = n * 0.62 + texture(fog_noise, (p - drift * 0.55) * noise_scale * 2.3 + seed_offset * 1.7 + 0.31).r * 0.38;
	}
	if (detail >= 2) {
		vec2 warp = vec2(texture(fog_noise, (p + drift * 1.4) * noise_scale * 0.7 + 0.53).r - 0.5, 0.0);
		n += (texture(fog_noise, (p + warp * 18.0 + drift * 1.8) * noise_scale * 5.3 + 0.17).r - 0.5) * 0.2;
	}
	if (detail >= 3) {
		n *= 0.88 + 0.12 * sin(TIME * 0.27 + p.x * 0.043 + p.y * 0.031 + seed_offset * 9.0);
	}
	float density = smoothstep(0.3, 0.8, n) * mix(0.5, 1.4, v_valley);
	density *= texture(house_mask, (p - mask_rect.xy) / mask_rect.zw).r;

	vec3 to_cam = CAMERA_POSITION_WORLD - v_world;
	float dist = length(to_cam);
	float near_fade = smoothstep(1.2, 6.5, dist);
	float edge_fade = 1.0 - smoothstep(edge_radius * 0.5, edge_radius, length(to_cam.xz));
	float facing = clamp(abs(to_cam.y) / max(dist, 0.001) * 5.0, 0.0, 1.0);
	// Sheets seen edge-on (especially those above eye height) fade out so they
	// never read as a flat ceiling.
	float above = step(CAMERA_POSITION_WORLD.y, v_world.y);
	ALPHA = clamp(density * layer_alpha * near_fade * edge_fade * mix(mix(0.4, 0.12, above), 1.0, facing), 0.0, 1.0);
	ALBEDO = fog_albedo;
	EMISSION = fog_albedo * self_light;
}

void light() {
	float forward = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 5.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.3 + forward * forward_scatter) / PI;
}
