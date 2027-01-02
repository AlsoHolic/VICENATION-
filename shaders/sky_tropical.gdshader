shader_type sky;

uniform float time_of_day : hint_range(0.0, 24.0) = 16.8;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.35;
uniform vec3 sun_dir = vec3(0.55, 0.25, -0.79);
uniform float storminess : hint_range(0.0, 1.0) = 0.0;
uniform float lightning_flash : hint_range(0.0, 2.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
	p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm_clouds(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		v += amp * noise2d(p);
		p = rot * p * 2.05 + vec2(13.7, 7.3);
		amp *= 0.5;
	}
	return v;
}

float star_layer(vec3 dir, float scale, float threshold) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	vec3 local = fract(p);
	vec3 rnd = hash33(cell);
	if (rnd.x < threshold) {
		return 0.0;
	}
	vec3 star_pos = 0.2 + 0.6 * rnd;
	float dist = length(local - star_pos);
	float brightness = smoothstep(0.18, 0.015, dist);
	float twinkle = 0.68 + 0.32 * sin(TIME * (1.8 + rnd.y * 4.2) + rnd.z * 6.28318);
	return brightness * twinkle * smoothstep(threshold, 1.0, rnd.x);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sdir = normalize(sun_dir + vec3(0.00001));
	float sun_elev = sdir.y;

	// Time-of-day solar phase weights derived from elevation & time_of_day
	float tod_sunset = exp(-pow((time_of_day - 18.0) / 1.8, 2.0)) + exp(-pow((time_of_day - 6.0) / 1.6, 2.0));
	float elev_sunset = exp(-pow((sun_elev - 0.035) / 0.16, 2.0));
	float sunset_w = clamp(max(elev_sunset, tod_sunset * 0.65), 0.0, 1.0);
	float day_w = smoothstep(-0.08, 0.24, sun_elev);
	float night_w = 1.0 - smoothstep(-0.18, 0.05, sun_elev);

	// Rayleigh vertical sky gradient
	float h = clamp(dir.y, 0.0, 1.0);
	float horizon_curve = pow(1.0 - h, 2.8);
	float low_band = pow(1.0 - h, 7.5);

	vec3 day_zenith = vec3(0.08, 0.30, 0.72);
	vec3 day_horizon = vec3(0.42, 0.68, 0.84);

	vec3 sunset_zenith = vec3(0.11, 0.17, 0.38);
	vec3 sunset_horizon = vec3(0.86, 0.44, 0.28);
	vec3 sunset_gold = vec3(0.95, 0.64, 0.36);

	vec3 night_zenith = vec3(0.007, 0.015, 0.042);
	vec3 night_horizon = vec3(0.025, 0.056, 0.115);

	vec3 zenith = mix(night_zenith, day_zenith, day_w);
	zenith = mix(zenith, sunset_zenith, sunset_w * 0.74);

	vec3 horizon = mix(night_horizon, day_horizon, day_w);
	horizon = mix(horizon, sunset_horizon, sunset_w * 0.72);

	vec3 sky_col = mix(zenith, horizon, horizon_curve);

	// Directional sunset azimuth scatter along horizon
	vec2 dir_xz = normalize(dir.xz + vec2(0.0001));
	vec2 sun_xz = normalize(sdir.xz + vec2(0.0001));
	float az_align = max(dot(dir_xz, sun_xz), 0.0);
	sky_col += sunset_gold * pow(az_align, 3.0) * low_band * sunset_w * 0.52;

	// Mie forward sun scatter & halo
	float sun_dot = clamp(dot(dir, sdir), 0.0, 1.0);
	vec3 sun_tint = mix(vec3(1.0, 0.58, 0.30), vec3(1.0, 0.96, 0.88), smoothstep(-0.02, 0.35, sun_elev));
	float sun_vis = smoothstep(-0.06, 0.04, sun_elev) * (1.0 - storminess * 0.85);
	sky_col += sun_tint * (pow(sun_dot, 14.0) * 0.24 + pow(sun_dot, 110.0) * 0.85) * sun_vis;

	// Sun disk above horizon
	float horizon_clip = smoothstep(-0.02, 0.015, dir.y);
	float sun_disk = smoothstep(0.99935, 0.99972, sun_dot) * horizon_clip;
	sky_col += sun_tint * sun_disk * 5.8 * sun_vis;

	// Stormy atmospheric tint before clouds
	vec3 storm_zenith = vec3(0.11, 0.14, 0.19) * mix(0.25, 1.0, day_w);
	vec3 storm_horizon = vec3(0.22, 0.26, 0.32) * mix(0.25, 1.0, day_w);
	vec3 storm_sky = mix(storm_zenith, storm_horizon, horizon_curve);
	sky_col = mix(sky_col, storm_sky, storminess * 0.72);

	// Twinkling stars & crescent moon at night
	if (night_w > 0.01 && dir.y > 0.0) {
		float star_fade = night_w * smoothstep(0.02, 0.25, dir.y) * (1.0 - storminess * 0.95);
		float s1 = star_layer(dir, 185.0, 0.945);
		float s2 = star_layer(dir, 310.0, 0.962) * 0.65;
		vec3 star_tint = mix(vec3(0.78, 0.88, 1.0), vec3(1.0, 0.92, 0.82), hash13(floor(dir * 185.0)));
		sky_col += star_tint * (s1 + s2) * star_fade * 1.65;

		// Crescent moon positioned smoothly opposite the sun
		vec3 mdir = normalize(vec3(-sdir.x * 0.82 + 0.18, max(-sdir.y, 0.22), -sdir.z * 0.82 - 0.12));
		float moon_dot = dot(dir, mdir);
		if (moon_dot > 0.5) {
			vec3 mup = abs(mdir.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			vec3 mu = normalize(cross(mup, mdir));
			vec3 mv = cross(mdir, mu);
			vec2 mp = vec2(dot(dir, mu), dot(dir, mv));

			float moon_outer = smoothstep(0.029, 0.0272, length(mp));
			float moon_cut = smoothstep(0.0265, 0.0247, length(mp - vec2(0.0115, 0.005)));
			float crescent = clamp(moon_outer - moon_cut, 0.0, 1.0);
			float moon_tex = 0.82 + 0.18 * noise2d(mp * 140.0);

			vec3 moon_col = vec3(0.92, 0.95, 1.0);
			float moon_halo = pow(max(moon_dot, 0.0), 56.0) * 0.16;
			sky_col += moon_col * (crescent * moon_tex * 2.2 + moon_halo) * night_w * horizon_clip * (1.0 - storminess * 0.9);
		}
	}

	// Drifting tropical coastal clouds (optimized 3-octave FBM + cheap directional self-shade)
	float eff_cov = clamp(mix(cloud_coverage, 0.92, storminess), 0.0, 1.0);
	if (dir.y > 0.008 && eff_cov > 0.02) {
		vec2 cuv = dir.xz / (dir.y + 0.19);
		vec2 drift = vec2(TIME * 0.0085, TIME * 0.0042);
		float n_base = fbm_clouds(cuv * 0.36 + drift);
		float n_detail = noise2d(cuv * 1.15 - drift * 1.35 + vec2(4.2, 9.1));
		float n_cloud = mix(n_base, n_detail, 0.24);

		float thresh_low = mix(0.76, 0.24, eff_cov);
		float thresh_high = thresh_low + 0.24;
		float cloud_mask = smoothstep(thresh_low, thresh_high, n_cloud);
		cloud_mask *= smoothstep(0.008, 0.14, dir.y);

		// Fast single-octave sun-lit top vs shadowed underside
		vec2 sun_off = normalize(sdir.xz + vec2(0.0001)) * 0.09;
		float n_lit = noise2d((cuv + sun_off) * 0.36 + drift);
		float self_shade = clamp(0.58 + (n_base - n_lit) * 2.4 + (1.0 - cloud_mask) * 0.15, 0.18, 1.0);

		vec3 cloud_lit = mix(vec3(0.14, 0.18, 0.28), vec3(1.04, 1.01, 0.97), day_w);
		cloud_lit = mix(cloud_lit, vec3(1.18, 0.62, 0.34), sunset_w * 0.85);
		vec3 cloud_dark = mix(vec3(0.04, 0.06, 0.11), vec3(0.46, 0.56, 0.68), day_w);
		cloud_dark = mix(cloud_dark, vec3(0.36, 0.24, 0.34), sunset_w * 0.80);

		// Darken storm clouds & add internal lightning glow
		cloud_lit = mix(cloud_lit, vec3(0.32, 0.36, 0.42) * mix(0.25, 1.0, day_w), storminess * 0.78);
		cloud_dark = mix(cloud_dark, vec3(0.11, 0.13, 0.17) * mix(0.3, 1.0, day_w), storminess * 0.85);

		vec3 cloud_col = mix(cloud_dark, cloud_lit, self_shade);
		cloud_col += vec3(0.75, 0.86, 1.0) * lightning_flash * (0.45 + 0.55 * n_detail);

		sky_col = mix(sky_col, cloud_col, cloud_mask * mix(0.88, 0.96, storminess));
	}

	// Lower hemisphere ocean-bounce gradient for cubemap reflections
	if (dir.y < 0.0) {
		vec3 bounce_deep = mix(vec3(0.01, 0.02, 0.04), vec3(0.05, 0.18, 0.28), day_w);
		bounce_deep = mix(bounce_deep, vec3(0.14, 0.11, 0.16), sunset_w * 0.5);
		sky_col = mix(sky_col, bounce_deep, smoothstep(0.0, -0.45, dir.y));
	}

	COLOR = max(sky_col, vec3(0.0));
}
