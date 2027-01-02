class_name EnvironmentController
extends Node3D

## Controls tropical HDRI-style procedural sky, ACES Filmic tonemapping,
## 24h day/night sun & moon directional shadows, 3 city ReflectionProbes,
## dynamic rain curtain & wet roads with storm lightning, and Low/Medium/High/Ultra presets.

@export var auto_find_world_materials: bool = true

var world_env: WorldEnvironment
var env: Environment
var sky: Sky
var sky_mat: ShaderMaterial
var sun_light: DirectionalLight3D
var rain_particles: GPUParticles3D
var rain_mat: StandardMaterial3D
var probes: Array[ReflectionProbe] = []

var _water_mats: Array[ShaderMaterial] = []
var _foliage_mats: Array[ShaderMaterial] = []
var _city_terrain: Node = null

var _road_wetness: float = 0.0
var _lightning_flash: float = 0.0
var _lightning_timer: float = 5.0
var _thunder_pending: float = -1.0
var _probe_refresh_accum: float = 0.0
var _probe_rr_idx: int = 0
var _probe_pending_indices: Array[int] = []
var _last_preset: String = ""
var _last_lamp_factor: float = -1.0
var _last_applied_tod: float = -999.0
var _last_applied_weather: String = ""
var _last_applied_interior: bool = false
var _last_applied_flash: float = -1.0
var _last_probe_tod: float = -999.0
var _last_probe_weather: String = ""
var _is_gles3: bool = false
var _current_rain_base_count: int = 650
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_is_gles3 = RenderingServer.get_current_rendering_method() == "gl_compatibility"
	_setup_world_environment()
	_setup_sun_light()
	_setup_reflection_probes()
	_setup_rain_particles()

	if not GameState.quality_changed.is_connected(_on_quality_changed):
		GameState.quality_changed.connect(_on_quality_changed)
	if not GameState.weather_changed.is_connected(_on_weather_changed):
		GameState.weather_changed.connect(_on_weather_changed)
	if not GameState.time_changed.is_connected(_on_time_changed):
		GameState.time_changed.connect(_on_time_changed)

	apply_quality_preset(GameState.quality_preset)
	_apply_atmosphere(0.016, true)


func _process(delta: float) -> void:
	_update_lightning(delta)
	_apply_atmosphere(delta, false)
	_update_rain(delta)
	_update_probes_periodic(delta)


func get_night_light_factor() -> float:
	return maxf(0.0, _last_lamp_factor)


func _sync_water_shader_mode(wm: ShaderMaterial) -> void:
	if not is_instance_valid(wm):
		return
	var detail := 0.0 if _last_preset == "Low" else (0.45 if _last_preset == "Medium" else (0.78 if _last_preset == "High" else 1.0))
	wm.set_shader_parameter("is_gles3", _is_gles3)
	wm.set_shader_parameter("detail_level", detail)


func register_water_material(mat: ShaderMaterial) -> void:
	if mat != null and not _water_mats.has(mat):
		_water_mats.append(mat)
		_sync_water_shader_mode(mat)


func register_foliage_material(mat: ShaderMaterial) -> void:
	if mat != null and not _foliage_mats.has(mat):
		_foliage_mats.append(mat)


func set_city_terrain(terrain: Node) -> void:
	_city_terrain = terrain


func refresh_reflection_probes() -> void:
	_probe_pending_indices.clear()
	for i in range(probes.size()):
		if is_instance_valid(probes[i]) and probes[i].visible:
			_probe_pending_indices.append(i)
	_probe_refresh_accum = 0.0


func apply_quality_preset(preset_name: String) -> void:
	var p: Dictionary = CityData.QUALITY_PRESETS.get(preset_name, CityData.QUALITY_PRESETS["Medium"])
	_last_preset = preset_name

	for wm in _water_mats:
		_sync_water_shader_mode(wm)

	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = float(p.get("render_scale", 0.85))
		vp.msaa_3d = int(p.get("msaa", 0)) as Viewport.MSAA
		vp.use_occlusion_culling = (preset_name != "Low")

	if sky != null:
		sky.radiance_size = Sky.RADIANCE_SIZE_128 if (preset_name == "High" or preset_name == "Ultra") else Sky.RADIANCE_SIZE_64

	var shadow_size := int(p.get("shadow_size", 2048))
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, true)

	var shadow_dist := float(p.get("shadow_dist", 90.0))
	if sun_light != null:
		sun_light.shadow_enabled = shadow_dist > 1.0
		sun_light.directional_shadow_max_distance = maxf(shadow_dist, 1.0)
		if preset_name == "High" or preset_name == "Ultra":
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		else:
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS

	if env != null:
		env.glow_enabled = bool(p.get("glow", true))

	_current_rain_base_count = maxi(120, int(p.get("rain_count", 650)))
	if rain_particles != null:
		rain_particles.amount = _current_rain_base_count

	_probe_pending_indices.clear()
	for idx in range(probes.size()):
		var probe := probes[idx]
		if not is_instance_valid(probe):
			continue
		if preset_name == "Low":
			probe.visible = false
		elif preset_name == "Ultra":
			probe.visible = true
			probe.enable_shadows = true
			probe.max_distance = 220.0
			_probe_pending_indices.append(idx)
		elif preset_name == "High":
			probe.visible = true
			probe.enable_shadows = false
			probe.max_distance = 200.0
			_probe_pending_indices.append(idx)
		else:
			# Medium keeps 2 primary district probes active with staggered bake (all 6 stay mounted)
			probe.visible = (idx <= 1)
			probe.enable_shadows = false
			probe.max_distance = 175.0
			if idx <= 1:
				_probe_pending_indices.append(idx)
	_probe_refresh_accum = 0.0
	if not _probe_pending_indices.is_empty():
		var first_idx: int = _probe_pending_indices.pop_front()
		if is_instance_valid(probes[first_idx]):
			probes[first_idx].update_mode = ReflectionProbe.UPDATE_ONCE
	_last_probe_tod = fmod(maxf(GameState.time_of_day, 0.0), 24.0)
	_last_probe_weather = GameState.weather
	_last_applied_tod = -999.0


func _setup_world_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	add_child(world_env)

	env = Environment.new()
	env.background_mode = Environment.BG_SKY

	sky = Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	sky_mat = ShaderMaterial.new()
	var sky_shader := load("res://shaders/sky_tropical.gdshader") as Shader
	if sky_shader != null:
		sky_mat.shader = sky_shader
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.50, 0.60, 0.72)
	env.ambient_light_sky_contribution = 0.56
	env.ambient_light_energy = 0.50
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# ACES Filmic tonemapping (balanced contrast without whiteout)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96
	env.tonemap_white = 5.2

	# Subtle glare bloom (no washout on bright stone/sand)
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_strength = 0.52
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.35
	env.glow_hdr_scale = 2.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	# Tropical coastal atmospheric fog
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0012
	env.fog_light_color = Color(0.60, 0.74, 0.84)
	env.fog_sun_scatter = 0.22
	env.fog_sky_affect = 0.18
	env.fog_aerial_perspective = 0.24

	world_env.environment = env


func _setup_sun_light() -> void:
	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunMoonLight"
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_max_distance = 110.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_pancake_size = 20.0
	sun_light.shadow_bias = 0.032
	sun_light.shadow_normal_bias = 1.15
	add_child(sun_light)


func _setup_reflection_probes() -> void:
	var specs: Array[Dictionary] = [
		{"name": "ProbeDowntown", "pos": Vector3(0.0, 28.0, 0.0), "size": Vector3(320.0, 140.0, 320.0)},
		{"name": "ProbeBeachMarina", "pos": Vector3(305.0, 22.0, 220.0), "size": Vector3(340.0, 90.0, 560.0)},
		{"name": "ProbeOldTown", "pos": Vector3(-220.0, 20.0, 180.0), "size": Vector3(280.0, 90.0, 280.0)},
		{"name": "ProbeSuburbs", "pos": Vector3(-260.0, 24.0, -280.0), "size": Vector3(360.0, 90.0, 360.0)},
		{"name": "ProbePort", "pos": Vector3(-60.0, 22.0, 420.0), "size": Vector3(360.0, 90.0, 260.0)},
		{"name": "ProbeOuterCay", "pos": Vector3(40.0, 20.0, 730.0), "size": Vector3(420.0, 90.0, 240.0)},
	]
	for sp in specs:
		var probe := ReflectionProbe.new()
		probe.name = String(sp["name"])
		probe.position = sp["pos"]
		probe.size = sp["size"]
		probe.box_projection = true
		probe.interior = false
		probe.enable_shadows = false
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.intensity = 0.78
		probe.max_distance = 220.0
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		add_child(probe)
		probes.append(probe)


func _setup_rain_particles() -> void:
	rain_particles = GPUParticles3D.new()
	rain_particles.name = "RainCurtain"
	rain_particles.emitting = false
	rain_particles.amount = _current_rain_base_count
	rain_particles.lifetime = 0.95
	rain_particles.preprocess = 0.3
	rain_particles.visibility_aabb = AABB(Vector3(-40.0, -35.0, -40.0), Vector3(80.0, 50.0, 80.0))
	rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	proc.emission_box_extents = Vector3(26.0, 3.0, 26.0)
	proc.direction = Vector3(0.14, -1.0, 0.06)
	proc.spread = 4.0
	proc.initial_velocity_min = 24.0
	proc.initial_velocity_max = 32.0
	proc.gravity = Vector3(1.5, -18.0, 0.8)
	rain_particles.process_material = proc

	var drop := QuadMesh.new()
	drop.size = Vector2(0.032, 0.95)
	rain_mat = StandardMaterial3D.new()
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.albedo_color = Color(0.78, 0.88, 0.98, 0.42)
	rain_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	rain_mat.no_depth_test = false
	drop.material = rain_mat
	rain_particles.draw_pass_1 = drop

	add_child(rain_particles)


func _apply_atmosphere(delta: float, force: bool = false) -> void:
	var tod := fmod(maxf(GameState.time_of_day, 0.0), 24.0)
	var w := GameState.weather
	var in_int := GameState.in_interior

	var target_wet := 0.0
	match w:
		"cloudy":
			target_wet = 0.15
		"rain":
			target_wet = 0.82
		"heavy_rain":
			target_wet = 0.96
		"storm":
			target_wet = 1.0
		"fog":
			target_wet = 0.24
		_:
			target_wet = 0.0

	# Ramp road wetness smoothly (only pushes material updates while actively changing)
	var wet_rate := 0.32 if target_wet > _road_wetness else 0.14
	var next_wet := move_toward(_road_wetness, target_wet, delta * wet_rate)
	var wet_changed := absf(next_wet - _road_wetness) > 0.004 or (target_wet == 0.0 and _road_wetness > 0.0)
	if wet_changed:
		_road_wetness = next_wet
		ProcAssets.set_road_wetness(_road_wetness)

	var tod_delta := absf(tod - _last_applied_tod)
	if tod_delta > 12.0:
		tod_delta = 24.0 - tod_delta
	var flash_changed := absf(_lightning_flash - _last_applied_flash) > 0.02
	var state_changed := force or wet_changed or flash_changed or w != _last_applied_weather or in_int != _last_applied_interior or tod_delta >= 0.008
	if not state_changed:
		return

	_last_applied_tod = tod
	_last_applied_weather = w
	_last_applied_interior = in_int
	_last_applied_flash = _lightning_flash

	var angle := ((tod - 6.0) / 24.0) * TAU
	var sun_dir := Vector3(cos(angle) * 0.92, sin(angle), 0.39).normalized()
	var sun_elev := sun_dir.y

	var day_w := clampf((sun_elev + 0.08) / 0.30, 0.0, 1.0)
	var sunset_w := exp(-pow((sun_elev - 0.04) / 0.16, 2.0))
	var night_w := 1.0 - clampf((sun_elev + 0.18) / 0.23, 0.0, 1.0)

	var storminess := 0.0
	var cloud_cov := 0.34
	var fog_mul := 1.0
	var wind_str := 0.95

	match w:
		"cloudy":
			cloud_cov = 0.72
			storminess = 0.22
			fog_mul = 1.18
			wind_str = 1.15
		"rain":
			cloud_cov = 0.85
			storminess = 0.65
			fog_mul = 1.55
			wind_str = 1.55
		"heavy_rain":
			cloud_cov = 0.94
			storminess = 0.86
			fog_mul = 2.05
			wind_str = 2.05
		"storm":
			cloud_cov = 0.98
			storminess = 1.0
			fog_mul = 2.25
			wind_str = 2.55
		"fog":
			cloud_cov = 0.58
			storminess = 0.25
			fog_mul = 3.40
			wind_str = 0.65
		"wind":
			cloud_cov = 0.44
			storminess = 0.12
			fog_mul = 1.05
			wind_str = 2.40
		_:
			cloud_cov = 0.34
			storminess = 0.0
			fog_mul = 1.0
			wind_str = 0.95

	# Update Sky ShaderMaterial
	if sky_mat != null:
		sky_mat.set_shader_parameter("time_of_day", tod)
		sky_mat.set_shader_parameter("cloud_coverage", cloud_cov)
		sky_mat.set_shader_parameter("sun_dir", sun_dir)
		sky_mat.set_shader_parameter("storminess", storminess)
		sky_mat.set_shader_parameter("lightning_flash", _lightning_flash)

	# Update Directional Sun / Moon Light
	var moon_dir := Vector3(-sun_dir.x * 0.82 + 0.18, maxf(-sun_dir.y, 0.22), -sun_dir.z * 0.82 - 0.12).normalized()
	var is_day := sun_elev >= -0.09
	var twilight_dir := Vector3(sun_dir.x, maxf(sun_dir.y, 0.08), sun_dir.z).normalized()
	var light_dir := twilight_dir if is_day else moon_dir

	if sun_light != null and sun_light.is_inside_tree():
		sun_light.look_at_from_position(light_dir * 45.0, Vector3.ZERO, Vector3.UP)

		var noon_col := Color(1.0, 0.96, 0.89)
		var sunset_col := Color(1.0, 0.58, 0.30)
		var moon_col := Color(0.54, 0.64, 0.82)
		var sun_col := noon_col.lerp(sunset_col, clampf(sunset_w * 0.92, 0.0, 1.0))

		var day_energy := lerpf(0.34, 0.94, day_w) * (1.0 - storminess * 0.68)
		var night_energy := lerpf(0.14, 0.24, night_w) * (1.0 - storminess * 0.45)
		var interior_mul := 0.14 if in_int else 1.0

		if is_day:
			sun_light.light_color = sun_col.lerp(Color(0.72, 0.76, 0.82), storminess * 0.72)
			sun_light.light_energy = (maxf(0.18, day_energy) + _lightning_flash * 1.1) * interior_mul
		else:
			sun_light.light_color = moon_col.lerp(Color(0.85, 0.90, 0.98), clampf(_lightning_flash, 0.0, 1.0))
			sun_light.light_energy = (night_energy + _lightning_flash * 1.4) * interior_mul

	# Update Fog & Ambient
	var p: Dictionary = CityData.QUALITY_PRESETS.get(GameState.quality_preset, CityData.QUALITY_PRESETS["Medium"])
	var base_fog := float(p.get("fog_density", 0.0014))
	var day_fog := Color(0.62, 0.76, 0.86)
	var sunset_fog := Color(0.80, 0.54, 0.40)
	var night_fog := Color(0.05, 0.09, 0.16)
	var fog_col := night_fog.lerp(day_fog, day_w).lerp(sunset_fog, sunset_w * 0.68)
	fog_col = fog_col.lerp(Color(0.28, 0.33, 0.39) * lerpf(0.32, 1.0, day_w), storminess * 0.75)

	if env != null:
		env.fog_enabled = not in_int
		env.fog_density = base_fog * fog_mul
		env.fog_light_color = fog_col
		env.ambient_light_color = Color(0.14, 0.20, 0.29).lerp(Color(0.52, 0.62, 0.72), day_w).lerp(Color(0.58, 0.44, 0.38), sunset_w * 0.40)
		var base_amb := lerpf(0.34, 0.50, day_w) * (1.0 - storminess * 0.35) + _lightning_flash * 0.32
		env.ambient_light_energy = 0.28 if in_int else base_amb

	# Sync Tropical Water & Foliage Wind Shaders + Night Streetlamps
	var sky_hor := Color(0.04, 0.08, 0.15).lerp(Color(0.52, 0.76, 0.88), day_w).lerp(Color(0.92, 0.50, 0.30), sunset_w * 0.72)
	var sky_zen := Color(0.01, 0.02, 0.05).lerp(Color(0.12, 0.36, 0.76), day_w).lerp(Color(0.16, 0.20, 0.38), sunset_w * 0.65)
	var glitter_col := Color(0.65, 0.78, 1.0).lerp(Color(0.98, 0.90, 0.76), day_w).lerp(Color(0.95, 0.56, 0.32), sunset_w * 0.75)
	var wave_h := lerpf(0.085, 0.175, storminess)
	var wave_spd := lerpf(0.95, 1.55, storminess)

	if auto_find_world_materials and _water_mats.is_empty():
		_discover_world_nodes()

	for wm in _water_mats:
		if is_instance_valid(wm):
			wm.set_shader_parameter("sun_dir", light_dir)
			wm.set_shader_parameter("sun_color", Vector3(glitter_col.r, glitter_col.g, glitter_col.b))
			wm.set_shader_parameter("sky_horizon_color", Vector3(sky_hor.r, sky_hor.g, sky_hor.b))
			wm.set_shader_parameter("sky_zenith_color", Vector3(sky_zen.r, sky_zen.g, sky_zen.b))
			wm.set_shader_parameter("wave_height", wave_h)
			wm.set_shader_parameter("wave_speed", wave_spd)

	for fm in _foliage_mats:
		if is_instance_valid(fm):
			fm.set_shader_parameter("wind_strength", wind_str)

	var lamp_factor := maxf(clampf(1.0 - smoothstep_local(-0.04, 0.18, sun_elev), 0.0, 1.0), storminess * 0.65)
	if force or absf(lamp_factor - _last_lamp_factor) >= 0.01:
		_last_lamp_factor = lamp_factor
		if _city_terrain != null and is_instance_valid(_city_terrain) and _city_terrain.has_method("set_night_lamps"):
			_city_terrain.call("set_night_lamps", _last_lamp_factor)

	# Queue reflection probe refresh only on major lighting shifts (prevents periodic mid-drive bake hitches)
	var probe_dt := absf(tod - _last_probe_tod)
	if probe_dt > 12.0:
		probe_dt = 24.0 - probe_dt
	var should_rebake := (w != _last_probe_weather) or (_last_preset != "Medium" and probe_dt >= 3.0)
	if should_rebake:
		_last_probe_tod = tod
		_last_probe_weather = w
		if _last_preset != "Low":
			_probe_pending_indices.clear()
			for i in range(probes.size()):
				if is_instance_valid(probes[i]) and probes[i].visible:
					_probe_pending_indices.append(i)
			_probe_refresh_accum = 0.0


func _update_rain(_delta: float) -> void:
	if rain_particles == null:
		return
	var w := GameState.weather
	var raining := (w == "rain" or w == "heavy_rain" or w == "storm") and not GameState.in_interior
	rain_particles.emitting = raining

	if raining:
		var wpos := GameState.get_world_player_pos()
		var anchor := Vector3(wpos.x, wpos.y + 15.0, wpos.z)
		var vp := get_viewport()
		var cam := vp.get_camera_3d() if vp != null else null
		if cam != null and is_instance_valid(cam):
			var fwd := -cam.global_transform.basis.z
			fwd.y = 0.0
			if fwd.length_squared() > 0.001:
				fwd = fwd.normalized()
			anchor = cam.global_position + fwd * 8.0 + Vector3(0.0, 14.0, 0.0)
		rain_particles.global_position = anchor

		if rain_mat != null:
			var alpha := 0.36 if w == "rain" else (0.54 if w == "heavy_rain" else 0.66)
			rain_mat.albedo_color = Color(0.78, 0.88, 0.98, alpha)


func _update_lightning(delta: float) -> void:
	if _lightning_flash > 0.0:
		_lightning_flash = maxf(0.0, _lightning_flash - delta * 4.8)

	if _thunder_pending > 0.0:
		_thunder_pending -= delta
		if _thunder_pending <= 0.0:
			_thunder_pending = -1.0
			if not GameState.in_menu:
				ProcAssets.play_sfx("thunder", Vector3.ZERO, -3.0)

	if GameState.weather == "storm":
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			_lightning_flash = _rng.randf_range(1.1, 1.85)
			_lightning_timer = _rng.randf_range(3.6, 8.8)
			_thunder_pending = _rng.randf_range(0.25, 0.65)
	else:
		_lightning_timer = 4.5


func _update_probes_periodic(delta: float) -> void:
	if _last_preset == "Low" or _probe_pending_indices.is_empty():
		return
	_probe_refresh_accum += delta
	if _probe_refresh_accum >= 1.25:
		_probe_refresh_accum = 0.0
		var idx: int = _probe_pending_indices.pop_front()
		if idx >= 0 and idx < probes.size():
			var p := probes[idx]
			if is_instance_valid(p) and p.visible:
				p.update_mode = ReflectionProbe.UPDATE_ONCE


func _discover_world_nodes() -> void:
	var root := get_parent()
	if root == null:
		return
	for child in root.get_children():
		if child.has_method("get_water_material"):
			_city_terrain = child
			var wm: ShaderMaterial = child.call("get_water_material")
			register_water_material(wm)
		if child.has_method("get_foliage_materials"):
			var fms: Array = child.call("get_foliage_materials")
			for fm in fms:
				if fm is ShaderMaterial:
					register_foliage_material(fm)


func _on_quality_changed(preset_name: String) -> void:
	apply_quality_preset(preset_name)


func _on_weather_changed(_weather_name: String) -> void:
	_apply_atmosphere(0.016, true)


func _on_time_changed(_hour: float) -> void:
	_apply_atmosphere(0.0, false)


static func smoothstep_local(edge0: float, edge1: float, x: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0 if x < edge0 else 1.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
