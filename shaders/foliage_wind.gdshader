shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

uniform float wind_strength : hint_range(0.0, 3.0) = 1.0;
uniform float wind_speed : hint_range(0.1, 5.0) = 1.45;
uniform vec2 wind_dir = vec2(0.86, 0.51);
uniform float canopy_height : hint_range(0.5, 20.0) = 6.5;
uniform vec4 albedo_color : source_color = vec4(0.17, 0.44, 0.16, 1.0);
uniform vec4 tip_color : source_color = vec4(0.30, 0.58, 0.21, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.62;
uniform float backlight_amount : hint_range(0.0, 1.0) = 0.38;

varying float v_tip_factor;

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float h_factor = clamp(VERTEX.y / max(canopy_height, 0.5), 0.0, 1.6);
	float radial = length(VERTEX.xz);
	float tip = clamp(radial * 0.34, 0.0, 1.2);
	float sway_weight = h_factor * (0.35 + 0.65 * tip);

	vec2 wdir = normalize(wind_dir + vec2(0.0001));
	float phase = dot(world_origin.xz, vec2(0.31, 0.47)) + TIME * wind_speed;
	float main_sway = sin(phase) * 0.68 + sin(phase * 1.97 + world_origin.x * 0.19) * 0.32;
	float leaf_flutter = sin(TIME * wind_speed * 3.6 + VERTEX.x * 2.9 + VERTEX.z * 3.3 + world_origin.z * 0.4) * 0.075 * tip;

	float disp = (main_sway * 0.24 + leaf_flutter) * wind_strength * sway_weight;
	VERTEX.x += wdir.x * disp;
	VERTEX.z += wdir.y * disp;
	VERTEX.y -= abs(disp) * 0.16;

	v_tip_factor = clamp(tip * 0.85, 0.0, 1.0);
}

void fragment() {
	vec3 base_col = mix(albedo_color.rgb, tip_color.rgb, v_tip_factor) * COLOR.rgb;
	ALBEDO = base_col;
	ROUGHNESS = roughness;
	METALLIC = 0.0;
	SPECULAR = 0.35;
	BACKLIGHT = base_col * backlight_amount;
}
