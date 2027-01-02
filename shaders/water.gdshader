shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;

uniform vec4 shallow_color : source_color = vec4(0.07, 0.58, 0.64, 1.0);
uniform vec4 deep_color : source_color = vec4(0.02, 0.14, 0.29, 1.0);
uniform vec4 swamp_color : source_color = vec4(0.08, 0.20, 0.14, 1.0);
uniform vec4 foam_color : source_color = vec4(0.94, 0.97, 0.99, 1.0);

uniform vec3 sun_dir = vec3(0.55, 0.25, -0.79);
uniform vec3 sun_color = vec3(1.0, 0.88, 0.68);
uniform vec3 sky_horizon_color = vec3(0.55, 0.78, 0.90);
uniform vec3 sky_zenith_color = vec3(0.14, 0.42, 0.78);

uniform float wave_scale = 1.0;
uniform float wave_speed = 1.0;
uniform float wave_height = 0.09;
uniform float foam_distance = 2.4;
uniform float water_clarity = 0.55;
uniform float roughness : hint_range(0.01, 1.0) = 0.07;
uniform float specular_strength : hint_range(0.0, 2.5) = 0.95;
uniform bool is_gles3 = false;
uniform float detail_level : hint_range(0.0, 1.0) = 1.0;

varying vec3 v_world_pos;
varying float v_wave_crest;
varying float v_swamp_mask;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float wave_height_at(vec2 xz, float t, float amp_scale) {
	float w1 = sin(dot(xz, vec2(0.19, 0.13)) * wave_scale + t * 1.65) * 0.45;
	float w2 = sin(dot(xz, vec2(-0.11, 0.24)) * wave_scale + t * 2.15) * 0.30;
	float w3 = sin(dot(xz, vec2(0.31, -0.17)) * wave_scale + t * 2.75) * 0.17;
	float w4 = sin(dot(xz, vec2(-0.27, -0.26)) * wave_scale + t * 3.30) * 0.08;
	return (w1 + w2 + w3 + w4) * wave_height * amp_scale;
}

vec3 compute_ripple_normal(vec2 xz, float t, float amp_scale) {
	float sc = wave_height * amp_scale;
	float c1 = cos(dot(xz, vec2(0.19, 0.13)) * wave_scale + t * 1.65) * 0.45 * wave_scale * sc;
	float c2 = cos(dot(xz, vec2(-0.11, 0.24)) * wave_scale + t * 2.15) * 0.30 * wave_scale * sc;
	float c3 = cos(dot(xz, vec2(0.31, -0.17)) * wave_scale + t * 2.75) * 0.17 * wave_scale * sc;
	float c4 = cos(dot(xz, vec2(-0.27, -0.26)) * wave_scale + t * 3.30) * 0.08 * wave_scale * sc;

	float dx = c1 * 0.19 + c2 * -0.11 + c3 * 0.31 + c4 * -0.27;
	float dz = c1 * 0.13 + c2 * 0.24 + c3 * -0.17 + c4 * -0.26;

	if (detail_level > 0.35) {
		float m_eps = 0.16;
		vec2 uv1 = xz * 0.72 + vec2(t * 0.38, t * 0.24);
		float m0 = noise2d(uv1);
		float mx = noise2d(uv1 + vec2(m_eps, 0.0));
		float mz = noise2d(uv1 + vec2(0.0, m_eps));
		dx += (mx - m0) * (0.28 * amp_scale * detail_level);
		dz += (mz - m0) * (0.28 * amp_scale * detail_level);
	}
	return normalize(vec3(-dx, 1.0, -dz));
}

void vertex() {
	vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Calm bayou ripples inside Mangrove Swamps (x < -300, z > 280)
	float swamp_x = 1.0 - smoothstep(-340.0, -240.0, world_p.x);
	float swamp_z = smoothstep(260.0, 360.0, world_p.z);
	v_swamp_mask = swamp_x * swamp_z;

	float amp_scale = mix(1.0, 0.28, v_swamp_mask);
	float t = TIME * wave_speed;
	float dy = wave_height_at(world_p.xz, t, amp_scale);
	VERTEX.y += dy;

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wave_crest = clamp((dy / max(wave_height * amp_scale, 0.001)) * 0.5 + 0.5, 0.0, 1.0);
}

void fragment() {
	float t = TIME * wave_speed;
	float amp_scale = mix(1.0, 0.38, v_swamp_mask);
	vec3 world_n = compute_ripple_normal(v_world_pos.xz, t, amp_scale);
	if (!FRONT_FACING) {
		world_n = -world_n;
	}
	vec3 view_n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	NORMAL = view_n;

	// Reconstruct water depth cleanly across both Vulkan [0,1] and GLES3/WebGL2 [-1,1] NDC
	float raw_depth = texture(depth_texture, SCREEN_UV).r;
	float water_depth = 14.0;
	if (!is_gles3 && raw_depth > 0.0001) {
		vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
		upos.xyz /= upos.w;
		water_depth = max(0.0, (-VERTEX.z) - (-upos.z));
	} else if (is_gles3 && raw_depth < 0.9999) {
		vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth * 2.0 - 1.0, 1.0);
		upos.xyz /= max(abs(upos.w), 0.0001) * sign(upos.w + 0.000001);
		water_depth = max(0.0, (-VERTEX.z) - (-upos.z));
	}
	// Guard against Reverse-Z/software-rasterizer zero depth on open ocean planes
	if (water_depth < 0.04) {
		water_depth = 8.0;
	}

	float depth_t = 1.0 - exp(-water_depth * water_clarity);
	vec3 shallow_col = mix(shallow_color.rgb, swamp_color.rgb, v_swamp_mask * 0.85);
	vec3 deep_col = mix(deep_color.rgb, swamp_color.rgb * 0.55, v_swamp_mask * 0.75);
	vec3 body_col = mix(shallow_col, deep_col, depth_t);

	// Fresnel tropical turquoise-to-navy-to-sky reflection
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = clamp(0.04 + 0.96 * pow(1.0 - ndotv, 4.2), 0.0, 1.0);

	vec3 view_refl = reflect(-VIEW, NORMAL);
	vec3 world_refl = normalize((INV_VIEW_MATRIX * vec4(view_refl, 0.0)).xyz);
	vec3 sky_refl = mix(sky_horizon_color, sky_zenith_color, clamp(world_refl.y * 1.4, 0.0, 1.0));
	vec3 water_col = mix(body_col, sky_refl, fresnel * 0.62);

	// Shoreline lacy foam & surf bands (restrained so shallow shelves stay turquoise)
	float foam_n1 = noise2d(v_world_pos.xz * 0.75 + vec2(t * 0.18, -t * 0.12));
	float foam_n2 = noise2d(v_world_pos.xz * 1.85 - vec2(t * 0.25, t * 0.21));
	float foam_tex = foam_n1 * 0.6 + foam_n2 * 0.4;

	float eff_foam_d = min(foam_distance, 1.25);
	float shore_band = 1.0 - smoothstep(0.08, eff_foam_d, water_depth);
	float surf_line = smoothstep(0.68, 0.96, sin(water_depth * 5.2 - t * 2.4 + foam_tex * 2.4) * 0.5 + 0.5);
	surf_line *= (1.0 - smoothstep(0.30, eff_foam_d * 1.35, water_depth)) * (1.0 - v_swamp_mask * 0.8);

	float shore_foam = shore_band * smoothstep(0.36, 0.74, foam_tex + shore_band * 0.32) * 0.58;
	float crest_foam = smoothstep(0.86, 0.99, v_wave_crest) * smoothstep(0.50, 0.80, foam_tex) * 0.16 * (1.0 - v_swamp_mask);
	float foam = clamp(shore_foam + surf_line * 0.30 + crest_foam, 0.0, 0.72);

	// Specular sun glitter across micro-ripples
	vec3 sdir_w = normalize(sun_dir + vec3(0.0001));
	vec3 sdir_v = normalize((VIEW_MATRIX * vec4(sdir_w, 0.0)).xyz);
	vec3 half_v = normalize(sdir_v + VIEW);
	float sun_above = smoothstep(-0.04, 0.12, sdir_w.y);
	float ndoth = max(dot(NORMAL, half_v), 0.0);
	float sun_broad = pow(ndoth, 84.0) * 0.36;
	float sun_glitter = pow(ndoth, 460.0) * 2.6;
	vec3 glitter = sun_color * (sun_broad + sun_glitter) * specular_strength * sun_above * (1.0 - foam * 0.85);

	ALBEDO = mix(water_col, foam_color.rgb, foam);
	METALLIC = mix(0.14, 0.0, foam);
	ROUGHNESS = mix(roughness, 0.58, foam);
	SPECULAR = 0.78;
	EMISSION = glitter;
	ALPHA = clamp(mix(0.76, 0.96, depth_t) + foam * 0.24 + fresnel * 0.14, 0.74, 0.98);
}
