// Night sky: deep blue-black gradient, twinkling star field, moon disc with
// craters and halo, and faint clouds drifting across it. The moon follows the
// first DirectionalLight3D (the moon light). Cheap path for radiance passes.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.006, 0.009, 0.02);
// The horizon and everything below it have the fog colour
// (WorldAtmosphere.FOG_COLOR), so the far plane and the end of the scenery
// melt into the mist.
uniform vec3 horizon_color : source_color = vec3(0.16, 0.19, 0.235);
uniform vec3 ground_color : source_color = vec3(0.16, 0.19, 0.235);
uniform vec3 moon_color : source_color = vec3(0.92, 0.95, 1.0);
uniform vec3 halo_color : source_color = vec3(0.32, 0.4, 0.55);
uniform vec3 cloud_color : source_color = vec3(0.05, 0.06, 0.08);
uniform float moon_radius = 0.032;
uniform float moon_energy = 5.0;
uniform float halo_strength = 0.6;
uniform float star_strength = 1.0;
uniform float cloud_cover = 0.5;
uniform float cloud_speed = 0.004;
uniform sampler2D cloud_noise : hint_default_black, repeat_enable, filter_linear_mipmap;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float star_layer(vec3 dir, float scale, float threshold, float time) {
	vec3 sp = dir * scale;
	vec3 cell = floor(sp);
	vec3 rnd = hash33(cell);
	if (rnd.x < threshold) {
		return 0.0;
	}
	vec3 center = cell + 0.25 + rnd * 0.5;
	float dist = length(sp - center);
	float size = mix(0.06, 0.16, rnd.y);
	float twinkle = 0.65 + 0.35 * sin(time * (1.5 + rnd.z * 3.0) + rnd.y * 40.0);
	return smoothstep(size, 0.0, dist) * mix(0.25, 1.0, rnd.z * rnd.z) * twinkle;
}

float clouds(vec3 dir, float time) {
	vec2 uv = dir.xz / max(dir.y + 0.12, 0.05);
	vec2 drift = vec2(time * cloud_speed, time * cloud_speed * 0.35);
	float n = texture(cloud_noise, uv * 0.11 + drift).r * 0.65;
	n += texture(cloud_noise, uv * 0.29 - drift * 1.7 + vec2(0.4, 0.2)).r * 0.35;
	float horizon_fade = smoothstep(0.02, 0.25, dir.y);
	return smoothstep(1.0 - cloud_cover, 1.05 - cloud_cover * 0.5, n) * horizon_fade;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = dir.y;
	vec3 col = mix(horizon_color, zenith_color, smoothstep(-0.02, 0.62, h));
	col = mix(col, ground_color, smoothstep(0.0, -0.18, h));

	vec3 moon_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(0.4, 0.45, -0.8));
	float cos_angle = dot(dir, moon_dir);
	float angle = acos(clamp(cos_angle, -1.0, 1.0));
	// Broad glow of moonlight scattered in the haze around the moon.
	col += halo_color * (exp(-angle * 7.0) * 0.35 + exp(-angle * 2.2) * 0.08) * halo_strength;

	if (AT_CUBEMAP_PASS) {
		COLOR = col;
	} else {
		float cloud = clouds(dir, TIME);
		float stars = star_layer(dir, 210.0, 0.93, TIME) + star_layer(dir, 90.0, 0.975, TIME) * 1.6;
		stars *= smoothstep(0.03, 0.3, h) * (1.0 - cloud) * star_strength;
		col += vec3(0.75, 0.82, 1.0) * stars * 0.9;

		// Moon disc with soft limb darkening and crater blotches.
		float disc = smoothstep(moon_radius, moon_radius * 0.9, angle);
		if (disc > 0.0) {
			vec3 side = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
			vec3 up = cross(side, moon_dir);
			vec2 local = vec2(dot(dir, side), dot(dir, up)) / moon_radius;
			float craters = texture(cloud_noise, local * 0.18 + vec2(0.31, 0.17)).r;
			float limb = 1.0 - 0.35 * dot(local, local);
			vec3 moon = moon_color * moon_energy * limb * mix(0.72, 1.05, smoothstep(0.3, 0.7, craters));
			col = mix(col, moon, disc);
		}

		// Clouds: dark wisps, silver-lit where they pass in front of the moon glow.
		float lit = exp(-angle * 5.0) * 1.6 + 0.12;
		vec3 cl = cloud_color + halo_color * lit * 0.35;
		col = mix(col, cl, cloud * 0.85);
		COLOR = col;
	}
}
