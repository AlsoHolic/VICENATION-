class_name VehicleController
extends CharacterBody3D

## Arcade-sim 3D vehicle physics controller for cars, taxis, police cruisers,
## sports coupes, pickup trucks, SWAT SUVs, and motorcycles in VICE NATION.
## Supports desktop input, TouchControls input, and AI traffic / police pursuit.

signal driver_entered(who: Node3D, was_traffic: bool)
signal driver_exited(who: Node3D)
signal damaged(hull_hp: float, max_hull_hp: float)
signal vehicle_exploded(veh: VehicleController)

const GRAVITY: float = 24.0
const WHEEL_STEER_MAX: float = 0.48
const SMOKE_THRESHOLD_HP: float = 45.0

@export var vehicle_type: String = "sedan"
@export var paint_color: Color = Color("#d96b52")
@export var is_ai_traffic: bool = false

var ai_chase_target: Node3D = null
var ai_waypoints: Array[Vector3] = []
var ai_waypoint_idx: int = 0
var ai_target_speed: float = 16.5

var is_watercraft: bool = false
var hull_hp: float = 100.0
var max_hull_hp: float = 100.0
var hull_max: float = 100.0
var fuel: float = 100.0
var max_fuel: float = 100.0
var fuel_cap: float = 100.0
var is_destroyed: bool = false
var is_disabled: bool = false
var has_turbo: bool = false
var turbo_level: int = 0

var driver: Node3D = null
var is_occupied: bool = false
var current_speed: float = 0.0
var speed: float = 0.0
var speed_kmh: float = 0.0
var gear: String = "N"
var lights_on: bool = false
var siren_on: bool = false
var is_drifting: bool = false

var _spec: Dictionary = {}
var _visual: Dictionary = {}
var _chassis_pivot: Node3D = null
var _col_shape: CollisionShape3D = null
var _body_mat: StandardMaterial3D = null
var _smoke_particles: GPUParticles3D = null
var _wheel_fl: Node3D = null
var _wheel_fr: Node3D = null
var _wheel_rl: Node3D = null
var _wheel_rr: Node3D = null
var _wheel_spins: Dictionary = {}
var _wheel_base_ys: Dictionary = {}
var _wheel_radius: float = 0.34
var _wheelbase: float = 2.72
var _track_width: float = 1.72
var _seat_pos: Vector3 = Vector3(-0.36, 0.56, 0.02)
var _exit_offset: Vector3 = Vector3(-1.45, 0.0, 0.0)
var _front_fork: Node3D = null

var _vel_xz: Vector3 = Vector3.ZERO
var _steer_visual: float = 0.0
var _dyn_pitch: float = 0.0
var _dyn_roll: float = 0.0
var _susp_y: float = 0.0
var _susp_vel: float = 0.0
var _prev_vy: float = 0.0

var _touch_throttle: float = 0.0
var _touch_steer: float = 0.0
var _touch_handbrake: bool = false
var _touch_timer: float = 0.0

var _ai_ext_throttle: float = 0.0
var _ai_ext_steer: float = 0.0
var _ai_ext_handbrake: bool = false
var _ai_ext_timer: float = 0.0
var _ai_stuck_timer: float = 0.0
var _ai_reverse_timer: float = 0.0
var _ai_reverse_dir: float = 1.0
var _ai_road_axis: String = "z"
var _ai_road_coord: float = 80.0
var _ai_road_sign: float = 1.0
var _ai_turn_cooldown: float = 0.0

var _siren_timer: float = 0.0
var _siren_audio_timer: float = 0.0
var _engine_audio_timer: float = 0.0
var _indicator_dir: int = 0
var _indicator_blink_t: float = 0.0
var _horn_cooldown: float = 0.0
var _entry_cooldown: float = 0.0
var _fuel_warned: bool = false
var _surf_cache_accum: float = 0.25
var _cached_surf: String = "road"
var _light_lod_accum: float = 0.2
var _vis_lod_accum: float = 0.0
var _spot_lod_on: bool = false
var _built: bool = false


func _ready() -> void:
	floor_max_angle = deg_to_rad(46.0)
	wall_min_slide_angle = deg_to_rad(14.0)
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	collision_layer = 1
	collision_mask = 1

	if not is_in_group("vehicles"):
		add_to_group("vehicles")
	if not is_in_group("drivable"):
		add_to_group("drivable")

	if not _built:
		setup(vehicle_type, paint_color)


func setup(v_type: String, col: Color = Color.TRANSPARENT) -> void:
	var cid := v_type.to_lower().strip_edges()
	if not CityData.VEHICLE_SPECS.has(cid):
		cid = "sedan"
	vehicle_type = cid
	_spec = CityData.VEHICLE_SPECS[cid]
	is_watercraft = bool(_spec.get("is_watercraft", false))

	if col.a > 0.01:
		paint_color = col
	elif cid == "taxi":
		paint_color = Color("#eab024")
	elif cid == "police":
		paint_color = Color("#16253b")
	elif cid == "swat_suv":
		paint_color = Color("#1f262e")

	max_hull_hp = float(_spec.get("hull_max", 100.0))
	hull_max = max_hull_hp
	hull_hp = max_hull_hp
	max_fuel = float(_spec.get("fuel_cap", 100.0))
	fuel_cap = max_fuel
	fuel = max_fuel
	is_destroyed = false
	is_disabled = false
	_fuel_warned = false
	_vel_xz = Vector3.ZERO
	velocity = Vector3.ZERO

	_rebuild_visual_and_collider()
	_sync_police_group()
	_snap_ai_to_road_context()
	_built = true


func _rebuild_visual_and_collider() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	_visual = VehicleMeshFactory.build_vehicle_visual(vehicle_type, paint_color)
	var vis_root: Node3D = _visual["root"]
	add_child(vis_root)

	_chassis_pivot = _visual.get("chassis_pivot", vis_root)
	_body_mat = _visual.get("body_mat", null)
	_smoke_particles = _visual.get("smoke_particles", null)
	_wheel_fl = _visual.get("fl", null)
	_wheel_fr = _visual.get("fr", null)
	_wheel_rl = _visual.get("rl", null)
	_wheel_rr = _visual.get("rr", null)
	_wheel_spins = _visual.get("wheel_spins", {})
	_wheel_base_ys = _visual.get("wheel_base_ys", {})
	_wheel_radius = float(_visual.get("wheel_radius", 0.34))
	_wheelbase = float(_visual.get("wheelbase", 2.72))
	_track_width = float(_visual.get("track_width", 1.72))
	_seat_pos = _visual.get("seat_pos", Vector3(-0.36, 0.56, 0.0))
	_exit_offset = _visual.get("exit_offset", Vector3(-1.45, 0.0, 0.0))
	_front_fork = _visual.get("front_fork", null)

	_col_shape = CollisionShape3D.new()
	_col_shape.name = "VehicleCollider"
	var box := BoxShape3D.new()
	var w := float(_spec.get("width", 1.85))
	var h := float(_spec.get("height", 1.45))
	var l := float(_spec.get("length", 4.4))
	box.size = Vector3(w * 0.94, maxf(h - 0.16, 0.85), l * 0.96)
	_col_shape.shape = box
	_col_shape.position = Vector3(0.0, box.size.y * 0.5 + 0.14, 0.0)
	add_child(_col_shape)

	_apply_lights_visual()
	_apply_brakelight_visual(false)
	_apply_siren_visual(0.0)


func on_pool_acquire() -> void:
	is_destroyed = false
	is_disabled = false
	driver = null
	is_occupied = false
	ai_chase_target = null
	ai_waypoints.clear()
	ai_waypoint_idx = 0
	_vel_xz = Vector3.ZERO
	velocity = Vector3.ZERO
	current_speed = 0.0
	speed = 0.0
	speed_kmh = 0.0
	gear = "N"
	_ai_stuck_timer = 0.0
	_ai_reverse_timer = 0.0
	hull_hp = max_hull_hp
	fuel = max_fuel
	if _smoke_particles:
		_smoke_particles.emitting = false
	if _body_mat:
		_body_mat.albedo_color = paint_color
	set_lights(false)
	set_siren(false)
	_sync_police_group()


func reset_for_pool(v_type: String, col: Color = Color.TRANSPARENT) -> void:
	var cid := v_type.to_lower().strip_edges()
	if not CityData.VEHICLE_SPECS.has(cid):
		cid = "sedan"
	if not _built or cid != vehicle_type:
		setup(cid, col)
		return
	if col.a > 0.01:
		set_paint_color(col)
	elif cid == "taxi":
		set_paint_color(Color("#eab024"))
	elif cid == "police":
		set_paint_color(Color("#16253b"))
	elif cid == "swat_suv":
		set_paint_color(Color("#1f262e"))
	on_pool_acquire()
	_snap_ai_to_road_context()


func on_pool_release() -> void:
	if is_instance_valid(driver):
		exit_driver()
	is_ai_traffic = false
	ai_chase_target = null
	set_siren(false)
	set_indicator(0)
	_sync_police_group()


func _physics_process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if dt <= 0.0:
		return
	if GameState and (GameState.in_menu or GameState.is_paused):
		return

	if _entry_cooldown > 0.0:
		_entry_cooldown = maxf(0.0, _entry_cooldown - dt)
	if _horn_cooldown > 0.0:
		_horn_cooldown = maxf(0.0, _horn_cooldown - dt)
	if _touch_timer > 0.0:
		_touch_timer = maxf(0.0, _touch_timer - dt)
	if _ai_ext_timer > 0.0:
		_ai_ext_timer = maxf(0.0, _ai_ext_timer - dt)
	if _ai_turn_cooldown > 0.0:
		_ai_turn_cooldown = maxf(0.0, _ai_turn_cooldown - dt)

	var player_driving := is_instance_valid(driver) and (driver == GameState.player_ref or driver.is_in_group("player"))

	# Gather driving controls (player desktop + touch, or AI autopilot)
	var throttle := 0.0
	var steer := 0.0
	var handbrake := false

	if is_destroyed:
		throttle = 0.0
		steer = 0.0
		handbrake = true
	elif player_driving:
		var inp := _read_player_drive_input()
		throttle = inp.x
		steer = inp.y
		handbrake = bool(inp.z > 0.5)
		_handle_player_aux_inputs()
	elif is_ai_traffic or is_instance_valid(ai_chase_target) or not ai_waypoints.is_empty():
		var ai_inp := _compute_ai_input(dt)
		throttle = ai_inp.x
		steer = ai_inp.y
		handbrake = bool(ai_inp.z > 0.5)

	_simulate_vehicle(dt, throttle, steer, handbrake, player_driving)
	var dist_sq := 0.0
	if not player_driving and GameState != null:
		dist_sq = global_position.distance_squared_to(GameState.get_world_player_pos())
	if player_driving or dist_sq < 65.0 * 65.0:
		_update_visuals(dt, throttle, steer, handbrake)
	else:
		_vis_lod_accum += dt
		if _vis_lod_accum >= 0.06:
			_update_visuals(_vis_lod_accum, throttle, steer, handbrake)
			_vis_lod_accum = 0.0

	_light_lod_accum += dt
	if _light_lod_accum >= 0.25 or player_driving:
		_light_lod_accum = 0.0
		var allow_spot := lights_on and (player_driving or dist_sq <= 55.0 * 55.0)
		if allow_spot != _spot_lod_on:
			_spot_lod_on = allow_spot
			var spots: Array = _visual.get("headlight_spots", [])
			for sp in spots:
				if is_instance_valid(sp) and sp is SpotLight3D:
					(sp as SpotLight3D).visible = _spot_lod_on

	_update_siren(dt)


func _read_player_drive_input() -> Vector3:
	var kb_throttle := Input.get_axis("move_back", "move_forward")
	var kb_steer := Input.get_axis("move_left", "move_right")
	var kb_handbrake := Input.is_action_pressed("drift")

	var t_thr := _touch_throttle if _touch_timer > 0.0 else 0.0
	var t_str := _touch_steer if _touch_timer > 0.0 else 0.0
	var t_hb := _touch_handbrake if _touch_timer > 0.0 else false

	# Fallback direct read from TouchControls group if Main hasn't forwarded this tick
	if _touch_timer <= 0.0 and GameState and GameState.touch_enabled and is_inside_tree():
		var tc := get_tree().get_first_node_in_group("touch_controls")
		if tc != null:
			t_thr = float(tc.get("drive_throttle")) if tc.get("drive_throttle") != null else 0.0
			t_str = float(tc.get("drive_steer")) if tc.get("drive_steer") != null else 0.0
			t_hb = bool(tc.get("drive_handbrake")) if tc.get("drive_handbrake") != null else false

	var final_thr := clampf(kb_throttle + t_thr, -1.0, 1.0)
	var final_str := clampf(kb_steer + t_str, -1.0, 1.0)
	var final_hb := kb_handbrake or t_hb
	return Vector3(final_thr, final_str, 1.0 if final_hb else 0.0)


func _handle_player_aux_inputs() -> void:
	if Input.is_action_just_pressed("lights"):
		toggle_lights()
	if Input.is_action_just_pressed("horn"):
		if vehicle_type in ["police", "swat_suv"]:
			toggle_siren()
		honk_horn()


func set_touch_drive(throttle: float, steer: float, handbrake: bool) -> void:
	_touch_throttle = clampf(throttle, -1.0, 1.0)
	_touch_steer = clampf(steer, -1.0, 1.0)
	_touch_handbrake = handbrake
	_touch_timer = 0.16


func set_ai_input(throttle: float, steer: float, handbrake: bool = false) -> void:
	_ai_ext_throttle = clampf(throttle, -1.0, 1.0)
	_ai_ext_steer = clampf(steer, -1.0, 1.0)
	_ai_ext_handbrake = handbrake
	_ai_ext_timer = 0.18


func _simulate_vehicle(dt: float, throttle: float, steer: float, handbrake: bool, player_driving: bool) -> void:
	var fwd := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var right := Vector3(fwd.z * -1.0, 0.0, fwd.x).normalized() # Wait: check cross(fwd, UP)
	# Verify: fwd = (0,0,-1) -> right = fwd.cross(UP) = (0,0,-1) x (0,1,0) = (1,0,0) = +X!
	right = fwd.cross(Vector3.UP).normalized()

	var turbo_mult := 1.18 if (turbo_level > 0 or has_turbo) else 1.0
	var max_spd := float(_spec.get("max_speed", 32.0)) * turbo_mult
	var accel := float(_spec.get("accel", 16.0)) * turbo_mult
	var brake_pwr := float(_spec.get("brake", 26.0))
	var base_grip := float(_spec.get("grip", 0.92))

	# Surface and weather grip multipliers (cached for AI traffic)
	_surf_cache_accum += dt
	if player_driving or _surf_cache_accum >= 0.25:
		_surf_cache_accum = 0.0
		_cached_surf = CityData.get_surface_type(global_position.x, global_position.z)
	var surf := _cached_surf
	var surf_grip := 1.0
	var surf_drag := 0.55
	match surf:
		"road", "bridge":
			surf_grip = 1.0
			surf_drag = 0.45
		"sidewalk", "concrete":
			surf_grip = 0.95
			surf_drag = 0.55
		"grass":
			surf_grip = 0.78
			surf_drag = 1.05
		"sand":
			surf_grip = 0.65
			surf_drag = 1.65
		"swamp":
			surf_grip = 0.48
			surf_drag = 2.60
		"water":
			surf_grip = 0.36
			surf_drag = 4.20

	var weather_grip := 1.0
	if GameState:
		match GameState.weather:
			"rain":
				weather_grip = 0.76
			"heavy_rain", "storm":
				weather_grip = 0.64

	# Water flooding check (drives off pier/beach into deep ocean)
	var ground_h := CityData.get_drive_height(global_position.x, global_position.z)
	var submerged := CityData.is_water(global_position.x, global_position.z) and global_position.y < CityData.WATER_Y - 0.35
	if submerged and not is_destroyed:
		surf_drag = 6.5
		max_spd = minf(max_spd, 4.5)
		if player_driving and not _vel_xz.is_zero_approx():
			take_damage(dt * 18.0)

	# Fuel consumption (player driving)
	var effective_throttle := throttle
	if player_driving and fuel <= 0.0:
		max_spd = minf(max_spd, 4.2)
		accel *= 0.30
		if not _fuel_warned:
			_fuel_warned = true
			GameState.notify("Low Fuel", "Tank empty! Visit Bayline Customs to refuel & repair.", "warning")

	var fwd_spd := _vel_xz.dot(fwd)
	var lat_spd := _vel_xz.dot(right)

	# Engine & Braking longitudinal dynamics
	if handbrake:
		# Handbrake slows vehicle while allowing lateral slide
		fwd_spd = move_toward(fwd_spd, 0.0, brake_pwr * 0.65 * dt)
	elif effective_throttle > 0.05:
		if fwd_spd < -1.2:
			fwd_spd = move_toward(fwd_spd, 0.0, brake_pwr * dt)
		else:
			var speed_ratio := clampf(fwd_spd / maxf(max_spd, 1.0), 0.0, 1.0)
			var torque_curve := 1.0 - 0.55 * speed_ratio * speed_ratio
			fwd_spd = minf(max_spd, fwd_spd + effective_throttle * accel * torque_curve * dt)
			if player_driving and fuel > 0.0:
				fuel = maxf(0.0, fuel - absf(effective_throttle) * (0.28 + absf(fwd_spd) * 0.015) * dt)
	elif effective_throttle < -0.05:
		if fwd_spd > 1.2:
			fwd_spd = move_toward(fwd_spd, 0.0, brake_pwr * dt)
		else:
			var rev_max := max_spd * 0.42
			fwd_spd = maxf(-rev_max, fwd_spd + effective_throttle * accel * 0.72 * dt)
			if player_driving and fuel > 0.0:
				fuel = maxf(0.0, fuel - absf(effective_throttle) * 0.22 * dt)
	else:
		# Natural rolling drag
		fwd_spd = move_toward(fwd_spd, 0.0, (1.4 + surf_drag * 1.35) * dt)

	# Steering yaw rate
	var abs_spd := absf(fwd_spd)
	var steer_dir := 1.0 if fwd_spd >= -0.4 else -1.0
	var speed_steer_factor := clampf(abs_spd / 4.5, 0.0, 1.0) * lerpf(1.0, 0.52, clampf(abs_spd / maxf(max_spd, 1.0), 0.0, 1.0))
	var base_turn_rate := 2.65 if vehicle_type == "bike" else (2.35 if vehicle_type == "sports" else 2.05)
	if handbrake and abs_spd > 5.0:
		base_turn_rate *= 1.36
	var yaw_delta := -steer * steer_dir * base_turn_rate * speed_steer_factor * dt
	rotation.y += yaw_delta

	# Recompute fwd/right after yaw change and decay lateral velocity
	var new_fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	var new_right := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))

	is_drifting = handbrake and abs_spd > 6.5
	var lat_grip := base_grip * surf_grip * weather_grip
	if is_drifting:
		lat_grip *= 0.26
	var lat_decay := exp(-lat_grip * 10.5 * dt)
	lat_spd *= lat_decay
	# Slight drift kick-out when handbrake turning
	if is_drifting and absf(steer) > 0.1:
		lat_spd -= steer * clampf(abs_spd * 0.12, 0.0, 3.2) * dt * 6.0

	_vel_xz = new_fwd * fwd_spd + new_right * lat_spd

	# Gravity & Vertical Floor Tracking
	var vy := velocity.y
	if not is_on_floor():
		vy -= GRAVITY * dt
	else:
		vy = minf(vy, -0.5)

	var pre_vel := _vel_xz
	velocity = Vector3(_vel_xz.x, vy, _vel_xz.z)
	move_and_slide()

	# Keep above deterministic drive height when no static floor collider caught it
	var post_ground := CityData.get_drive_height(global_position.x, global_position.z)
	if global_position.y < post_ground:
		global_position.y = post_ground
		if velocity.y < 0.0:
			velocity.y = 0.0

	# Clamp to playable Solara Bay world bounds
	var lim := CityData.WORLD_HALF + 70.0
	if absf(global_position.x) > lim or absf(global_position.z) > lim:
		global_position.x = clampf(global_position.x, -lim, lim)
		global_position.z = clampf(global_position.z, -lim, lim)
		_vel_xz *= 0.5

	# Collision response against buildings, walls, traffic, NPCs
	_process_collisions(pre_vel, player_driving)

	# Re-project velocity after slide/collision response
	_vel_xz = Vector3(velocity.x, 0.0, velocity.z)
	current_speed = _vel_xz.dot(new_fwd)
	speed = current_speed
	speed_kmh = absf(current_speed) * 3.6
	_update_gear_label()

	# 4-Corner Ground Alignment (smooth pitch & roll, zero flipping)
	_align_to_ground_corners(dt, new_fwd, new_right)

	# Suspension vertical bounce from sudden landing/bumps
	var dv_y := velocity.y - _prev_vy
	_prev_vy = velocity.y
	if absf(dv_y) > 2.2:
		_susp_vel -= clampf(dv_y * 0.065, -0.45, 0.45)
	_susp_vel += (-_susp_y * 95.0 - _susp_vel * 11.0) * dt
	_susp_y = clampf(_susp_y + _susp_vel * dt, -0.11, 0.11)

	# Keep seated driver synced
	if is_instance_valid(driver):
		driver.global_position = get_seat_global_transform().origin


func _process_collisions(pre_vel: Vector3, player_driving: bool) -> void:
	var count := get_slide_collision_count()
	if count <= 0:
		return

	var best_impact := 0.0
	var hit_pos := global_position
	for i in range(count):
		var col := get_slide_collision(i)
		if col == null:
			continue
		var normal := col.get_normal()
		if normal.y > 0.72:
			continue

		var collider := col.get_collider()
		var impact_spd := absf(pre_vel.dot(normal))

		# NPC pedestrian / gang / cop hit
		if collider != null and collider.has_method("on_vehicle_hit"):
			collider.call("on_vehicle_hit", pre_vel, player_driving)
			continue

		if impact_spd > best_impact:
			best_impact = impact_spd
			hit_pos = col.get_position()

		# Reciprocal vehicle-to-vehicle impact
		if collider is VehicleController and impact_spd > 4.2:
			var other := collider as VehicleController
			var mass_ratio := clampf(float(_spec.get("mass", 1450.0)) / maxf(float(other._spec.get("mass", 1450.0)), 300.0), 0.4, 2.2)
			other.take_damage((impact_spd - 3.8) * 1.8 * mass_ratio, hit_pos, self)
			other._vel_xz += -normal * clampf(impact_spd * 0.45 * mass_ratio, 1.5, 14.0)

	if best_impact > 4.8:
		var armor_factor := 0.50 if vehicle_type in ["truck", "swat_suv"] else 1.0
		var dmg := (best_impact - 4.2) * 2.1 * armor_factor
		take_damage(dmg, hit_pos, null)
		if ProcAssets and best_impact > 6.0:
			ProcAssets.play_sfx("hit", hit_pos, clampf((best_impact - 14.0) * 0.4, -10.0, 2.0))


func _align_to_ground_corners(dt: float, fwd: Vector3, right: Vector3) -> void:
	var hx := maxf(_track_width * 0.5, 0.35)
	var hz := maxf(_wheelbase * 0.5, 0.65)
	var p := global_position

	var h_fl := _sample_surface_y(p - right * hx + fwd * hz, p.y)
	var h_fr := _sample_surface_y(p + right * hx + fwd * hz, p.y)
	var h_rl := _sample_surface_y(p - right * hx - fwd * hz, p.y)
	var h_rr := _sample_surface_y(p + right * hx - fwd * hz, p.y)

	var h_front := (h_fl + h_fr) * 0.5
	var h_rear := (h_rl + h_rr) * 0.5
	var h_left := (h_fl + h_rl) * 0.5
	var h_right := (h_fr + h_rr) * 0.5

	var target_pitch := clampf(atan2(h_front - h_rear, maxf(_wheelbase, 1.0)), -0.40, 0.40)
	var target_roll := clampf(-atan2(h_left - h_right, maxf(_track_width, 0.5)), -0.36, 0.36)

	var align_alpha := 1.0 - exp(-12.0 * dt)
	rotation.x = lerpf(rotation.x, target_pitch, align_alpha)
	rotation.z = lerpf(rotation.z, target_roll, align_alpha)


func _sample_surface_y(world_pt: Vector3, ref_y: float) -> float:
	if is_inside_tree():
		var w3d := get_world_3d()
		if w3d != null:
			var space := w3d.direct_space_state
			var from := Vector3(world_pt.x, ref_y + 1.35, world_pt.z)
			var to := Vector3(world_pt.x, ref_y - 1.85, world_pt.z)
			var q := PhysicsRayQueryParameters3D.create(from, to)
			q.collide_with_areas = false
			var excl: Array[RID] = [get_rid()]
			if is_instance_valid(driver) and driver is CollisionObject3D:
				excl.append((driver as CollisionObject3D).get_rid())
			q.exclude = excl
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var n: Vector3 = hit.get("normal", Vector3.UP)
				if n.y > 0.45:
					return float((hit.get("position", world_pt) as Vector3).y)
	return CityData.get_drive_height(world_pt.x, world_pt.z)


func _update_visuals(dt: float, throttle: float, steer: float, handbrake: bool) -> void:
	_steer_visual = lerpf(_steer_visual, steer, 1.0 - exp(-14.0 * dt))

	# Front wheel steer & rolling spin
	if vehicle_type == "bike":
		if is_instance_valid(_front_fork):
			_front_fork.rotation.y = -_steer_visual * 0.42
	else:
		if is_instance_valid(_wheel_fl):
			_wheel_fl.rotation.y = -_steer_visual * WHEEL_STEER_MAX
		if is_instance_valid(_wheel_fr):
			_wheel_fr.rotation.y = -_steer_visual * WHEEL_STEER_MAX

	var spin_delta := -current_speed * dt / maxf(_wheel_radius, 0.15)
	for k in _wheel_spins.keys():
		var sp: Node3D = _wheel_spins[k]
		if is_instance_valid(sp):
			sp.rotate_x(spin_delta)

	# Suspension pitch/roll/lean on chassis pivot
	if is_instance_valid(_chassis_pivot):
		var spd_norm := clampf(absf(current_speed) / 26.0, 0.0, 1.0)
		var target_dyn_pitch := 0.0
		if throttle > 0.1 and current_speed >= -0.5:
			target_dyn_pitch = 0.035 * throttle
		elif throttle < -0.1 and current_speed > 1.5:
			target_dyn_pitch = -0.048
		elif handbrake and absf(current_speed) > 3.0:
			target_dyn_pitch = -0.038

		var target_dyn_roll := 0.0
		if vehicle_type == "bike":
			# Motorcycles lean INTO the turn
			target_dyn_roll = -_steer_visual * 0.48 * spd_norm
		else:
			# 4-wheel cars roll OUTWARD slightly in fast turns
			target_dyn_roll = _steer_visual * 0.065 * spd_norm

		var alpha := 1.0 - exp(-10.0 * dt)
		_dyn_pitch = lerpf(_dyn_pitch, target_dyn_pitch, alpha)
		_dyn_roll = lerpf(_dyn_roll, target_dyn_roll, alpha)
		_chassis_pivot.position.y = _susp_y
		_chassis_pivot.rotation = Vector3(_dyn_pitch, 0.0, _dyn_roll)

	# Brake / reverse tail light glow
	var braking := (throttle < -0.08 and current_speed > 0.5) or (current_speed < -0.4) or (handbrake and absf(current_speed) > 1.0)
	_apply_brakelight_visual(braking)

	# Turn indicators blink & tick sound
	if _indicator_dir != 0:
		var prev_on := int(floor(_indicator_blink_t * 2.2)) % 2 == 0
		_indicator_blink_t += dt
		var now_on := int(floor(_indicator_blink_t * 2.2)) % 2 == 0
		_update_indicator_visual(now_on)
		if prev_on != now_on and is_occupied and ProcAssets:
			ProcAssets.play_sfx("indicator", global_position, -10.0)

	# Subtle engine / tyre feedback for player-driven vehicles
	if is_occupied and driver == GameState.player_ref and ProcAssets:
		_engine_audio_timer -= dt
		if _engine_audio_timer <= 0.0:
			if handbrake and absf(current_speed) > 6.5:
				ProcAssets.play_sfx("tyre_screech", global_position, -9.0)
				_engine_audio_timer = 0.36
			elif throttle > 0.25 and absf(current_speed) > 3.0:
				ProcAssets.play_sfx("engine_rev", global_position, -14.0)
				_engine_audio_timer = 0.45
			else:
				ProcAssets.play_sfx("engine_idle", global_position, -18.0)
				_engine_audio_timer = 0.50


func _update_gear_label() -> void:
	if is_destroyed:
		gear = "N"
		return
	if current_speed < -0.5:
		gear = "R"
	elif speed_kmh < 2.0:
		gear = "N"
	elif speed_kmh < 22.0:
		gear = "1"
	elif speed_kmh < 46.0:
		gear = "2"
	elif speed_kmh < 76.0:
		gear = "3"
	elif speed_kmh < 108.0:
		gear = "4"
	else:
		gear = "5"


func _compute_ai_input(dt: float) -> Vector3:
	# External AI driver (e.g. TrafficManager) takes precedence if updated recently
	if _ai_ext_timer > 0.0:
		return Vector3(_ai_ext_throttle, _ai_ext_steer, 1.0 if _ai_ext_handbrake else 0.0)

	# Recovery reverse if pinned against obstacle
	if _ai_reverse_timer > 0.0:
		_ai_reverse_timer = maxf(0.0, _ai_reverse_timer - dt)
		return Vector3(-0.75, _ai_reverse_dir, 0.0)

	if absf(current_speed) < 1.2:
		_ai_stuck_timer += dt
		if _ai_stuck_timer > 1.6:
			_ai_stuck_timer = 0.0
			_ai_reverse_timer = 0.95
			_ai_reverse_dir = -1.0 if randf() < 0.5 else 1.0
			return Vector3(-0.75, _ai_reverse_dir, 0.0)
	else:
		_ai_stuck_timer = 0.0

	var fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))

	# 1. Police / Chase autopilot toward ai_chase_target
	if is_instance_valid(ai_chase_target):
		if vehicle_type in ["police", "swat_suv"]:
			if not siren_on:
				set_siren(true)
			if not lights_on:
				set_lights(true)

		var target_pos := ai_chase_target.global_position
		var to_target := target_pos - global_position
		to_target.y = 0.0
		var dist := to_target.length()
		var dir := to_target / maxf(dist, 0.001)
		var cross_y := fwd.cross(dir).y
		# cross_y < 0 means target is to our RIGHT (steer > 0); cross_y > 0 means LEFT (steer < 0)
		var steer := clampf(-cross_y * 2.2, -1.0, 1.0)
		var dot_f := fwd.dot(dir)
		var throttle := 0.92
		if dist < 5.2 and dot_f > 0.5:
			throttle = 0.15
		elif dot_f < -0.25 and dist < 24.0:
			throttle = 0.55
		return Vector3(throttle, steer, 0.0)

	# 2. Waypoint follower if ai_waypoints assigned
	if not ai_waypoints.is_empty():
		var wp := ai_waypoints[ai_waypoint_idx % ai_waypoints.size()]
		var delta_wp := wp - global_position
		delta_wp.y = 0.0
		if delta_wp.length() < 9.0:
			ai_waypoint_idx = (ai_waypoint_idx + 1) % ai_waypoints.size()
			wp = ai_waypoints[ai_waypoint_idx]
			delta_wp = wp - global_position
			delta_wp.y = 0.0
		var wdir := delta_wp.normalized()
		var steer_w := clampf(-fwd.cross(wdir).y * 2.0, -1.0, 1.0)
		var thr_w := 0.72 if absf(current_speed) < ai_target_speed else 0.15
		return Vector3(thr_w, steer_w, 0.0)

	# 3. Autonomous Solara Bay road grid traffic cruising with signal & headway check
	return _compute_grid_traffic_input()


func _snap_ai_to_road_context() -> void:
	var p := global_position
	var best_x := CityData.ROAD_XS[0]
	var dx := 9999.0
	for rx in CityData.ROAD_XS:
		if absf(p.x - rx) < dx:
			dx = absf(p.x - rx)
			best_x = rx
	var best_z := CityData.ROAD_ZS[0]
	var dz := 9999.0
	for rz in CityData.ROAD_ZS:
		if absf(p.z - rz) < dz:
			dz = absf(p.z - rz)
			best_z = rz
	var fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	if absf(fwd.z) >= absf(fwd.x):
		_ai_road_axis = "z"
		_ai_road_coord = best_x
		_ai_road_sign = 1.0 if fwd.z >= 0.0 else -1.0
	else:
		_ai_road_axis = "x"
		_ai_road_coord = best_z
		_ai_road_sign = 1.0 if fwd.x >= 0.0 else -1.0


func _compute_grid_traffic_input() -> Vector3:
	var p := global_position
	var fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	var lane_off := CityData.LANE_OFFSET

	# Check traffic light ahead and boundary turnarounds (unified GameState.sim_time clock)
	var stop_for_light := false
	var sim_t := GameState.sim_time if GameState != null else float(Time.get_ticks_msec()) * 0.001
	if _ai_road_axis == "z":
		for rz in CityData.ROAD_ZS:
			var ahead := (rz - p.z) * _ai_road_sign
			if ahead > 9.0 and ahead < 23.0:
				var sig := CityData.get_traffic_signal(_ai_road_coord, rz, sim_t)
				var light := String(sig["ns"])
				if light == "red" or (light == "yellow" and ahead > 11.5):
					stop_for_light = true
				elif light == "green" and _ai_turn_cooldown <= 0.0 and ahead < 10.5 and randf() < 0.25:
					_ai_road_axis = "x"
					_ai_road_coord = rz
					_ai_road_sign = 1.0 if randf() < 0.5 else -1.0
					_ai_turn_cooldown = 4.5
				break
		if p.z > 465.0:
			_ai_road_sign = -1.0
		elif p.z < -505.0:
			_ai_road_sign = 1.0
	else:
		for rx in CityData.ROAD_XS:
			var ahead := (rx - p.x) * _ai_road_sign
			if ahead > 9.0 and ahead < 23.0:
				var sig := CityData.get_traffic_signal(rx, _ai_road_coord, sim_t)
				var light := String(sig["ew"])
				if light == "red" or (light == "yellow" and ahead > 11.5):
					stop_for_light = true
				elif light == "green" and _ai_turn_cooldown <= 0.0 and ahead < 10.5 and randf() < 0.25:
					_ai_road_axis = "z"
					_ai_road_coord = rx
					_ai_road_sign = 1.0 if randf() < 0.5 else -1.0
					_ai_turn_cooldown = 4.5
				break
		if p.x > 268.0:
			_ai_road_sign = -1.0
		elif p.x < -505.0:
			_ai_road_sign = 1.0

	# Right-hand lane aim point 18m ahead
	var aim_pos := p
	if _ai_road_axis == "z":
		var lane_x := _ai_road_coord - lane_off * _ai_road_sign
		aim_pos = Vector3(lane_x, p.y, p.z + _ai_road_sign * 18.0)
	else:
		var lane_z := _ai_road_coord + lane_off * _ai_road_sign
		aim_pos = Vector3(p.x + _ai_road_sign * 18.0, p.y, lane_z)

	var to_aim := (aim_pos - p)
	to_aim.y = 0.0
	var aim_dir := to_aim.normalized()
	var steer := clampf(-fwd.cross(aim_dir).y * 2.1, -1.0, 1.0)

	# Headway check behind other vehicles, player, or crossing pedestrians
	var blocked_ahead := false
	if is_inside_tree():
		for v in get_tree().get_nodes_in_group("vehicles"):
			if v == self or not is_instance_valid(v) or not (v is Node3D):
				continue
			var dvec := (v as Node3D).global_position - p
			dvec.y = 0.0
			var dist_sq := dvec.length_squared()
			if dist_sq < 144.0 and dvec.normalized().dot(fwd) > 0.78:
				blocked_ahead = true
				break
		if not blocked_ahead and GameState and is_instance_valid(GameState.player_ref):
			var dp := GameState.player_ref.global_position - p
			dp.y = 0.0
			if dp.length_squared() < 100.0 and dp.normalized().dot(fwd) > 0.82:
				blocked_ahead = true
		if not blocked_ahead:
			for n_var in get_tree().get_nodes_in_group("npcs"):
				if not is_instance_valid(n_var) or not (n_var is Node3D):
					continue
				var dn := (n_var as Node3D).global_position - p
				dn.y = 0.0
				if dn.length_squared() < 90.0 and dn.normalized().dot(fwd) > 0.84:
					blocked_ahead = true
					break

	if stop_for_light or blocked_ahead:
		return Vector3(-0.6 if current_speed > 2.5 else 0.0, steer * 0.4, current_speed > 4.0)

	var thr := 0.62 if absf(current_speed) < ai_target_speed else 0.12
	return Vector3(thr, steer, 0.0)


func enter_driver(p: Node3D) -> bool:
	if not can_enter() or not is_instance_valid(p) or _entry_cooldown > 0.0:
		return false
	if driver == p:
		return false

	_entry_cooldown = 0.30
	var was_traffic := is_ai_traffic
	driver = p
	is_occupied = true
	is_ai_traffic = false
	ai_chase_target = null
	_ai_ext_timer = 0.0
	_sync_police_group()

	if p is CollisionObject3D:
		add_collision_exception_with(p as CollisionObject3D)

	var is_player := (GameState != null and p == GameState.player_ref) or p.is_in_group("player")
	if is_player and GameState != null:
		GameState.enter_vehicle_state(self)
		if ProcAssets:
			ProcAssets.play_sfx("door_open", global_position, -2.0)
		if GameState.time_of_day >= 18.2 or GameState.time_of_day < 6.0:
			set_lights(true)
		if was_traffic:
			_report_car_theft()

	driver_entered.emit(p, was_traffic)
	return true


func exit_driver() -> Node3D:
	if not is_instance_valid(driver):
		driver = null
		is_occupied = false
		return null

	_entry_cooldown = 0.30
	var prev := driver
	var exit_pos := get_exit_global_position()
	driver = null
	is_occupied = false
	_touch_throttle = 0.0
	_touch_steer = 0.0
	_touch_handbrake = false
	_touch_timer = 0.0

	if prev is CollisionObject3D:
		remove_collision_exception_with(prev as CollisionObject3D)

	prev.global_position = exit_pos
	var is_player := (GameState != null and prev == GameState.player_ref) or prev.is_in_group("player")
	if is_player and GameState != null and GameState.current_vehicle == self:
		GameState.exit_vehicle_state()
		if ProcAssets:
			ProcAssets.play_sfx("door_close", global_position, -2.0)

	driver_exited.emit(prev)
	return prev


func can_enter() -> bool:
	return not is_destroyed and not is_disabled and not is_instance_valid(driver)


func get_seat_global_transform() -> Transform3D:
	var lean_basis := get_driver_lean_basis()
	var local_seat := Transform3D(lean_basis, _seat_pos)
	return global_transform * local_seat


func get_driver_lean_basis() -> Basis:
	if vehicle_type == "bike":
		return Basis(Vector3.FORWARD, _dyn_roll * 0.65)
	return Basis.IDENTITY


func get_camera_profile() -> Dictionary:
	match vehicle_type:
		"bus":
			return {"dist": 12.2, "height": 3.4, "fov": 68.0}
		"delivery":
			return {"dist": 9.4, "height": 2.9, "fov": 66.0}
		"truck", "swat_suv", "van", "suv":
			return {"dist": 7.6, "height": 2.35, "fov": 65.0}
		"bike":
			return {"dist": 5.2, "height": 1.65, "fov": 68.0}
		"sports":
			return {"dist": 6.4, "height": 1.85, "fov": 68.0}
		_:
			return {"dist": 6.8, "height": 2.05, "fov": 65.0}


func set_indicator(dir: int) -> void:
	_indicator_dir = clampi(dir, -1, 1)
	if _indicator_dir == 0:
		_update_indicator_visual(false)


func _update_indicator_visual(blink_on: bool) -> void:
	var lm: StandardMaterial3D = _visual.get("ind_l_mat", null)
	var rm: StandardMaterial3D = _visual.get("ind_r_mat", null)
	if lm != null:
		var lon := blink_on and (_indicator_dir < 0)
		lm.emission_enabled = lon
		lm.emission_energy_multiplier = 2.6 if lon else 0.0
	if rm != null:
		var ron := blink_on and (_indicator_dir > 0)
		rm.emission_enabled = ron
		rm.emission_energy_multiplier = 2.6 if ron else 0.0


func refuel(amount: float) -> float:
	if amount <= 0.0:
		return fuel
	fuel = clampf(fuel + amount, 0.0, max_fuel)
	_fuel_warned = false
	return fuel


func get_exit_global_position() -> Vector3:
	var candidates: Array[Vector3] = [
		_exit_offset,
		Vector3(-_exit_offset.x, _exit_offset.y, _exit_offset.z),
		Vector3(0.0, 0.2, 2.8),
	]
	for off in candidates:
		var world_p: Vector3 = global_transform * off
		world_p.y = CityData.get_drive_height(world_p.x, world_p.z) + 0.12
		if not is_inside_tree():
			return world_p
		var w3d := get_world_3d()
		if w3d == null:
			return world_p
		var space := w3d.direct_space_state
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0.0, 1.0, 0.0), world_p + Vector3(0.0, 1.0, 0.0))
		q.collide_with_areas = false
		q.exclude = [get_rid()]
		if space.intersect_ray(q).is_empty():
			return world_p
	var fallback := global_transform * _exit_offset
	fallback.y = CityData.get_drive_height(fallback.x, fallback.z) + 0.2
	return fallback


func toggle_lights() -> void:
	set_lights(not lights_on)


func set_lights(on: bool) -> void:
	lights_on = on
	_apply_lights_visual()


func _apply_lights_visual() -> void:
	var hl_mat: StandardMaterial3D = _visual.get("headlight_mat", null)
	if hl_mat != null:
		hl_mat.emission_enabled = lights_on
		hl_mat.emission_energy_multiplier = 2.6 if lights_on else 0.0
	var is_player_drv := is_instance_valid(driver) and (driver == GameState.player_ref or driver.is_in_group("player"))
	var near_player := is_player_drv or (GameState != null and is_inside_tree() and global_position.distance_squared_to(GameState.get_world_player_pos()) <= 55.0 * 55.0)
	_spot_lod_on = lights_on and near_player
	var spots: Array = _visual.get("headlight_spots", [])
	for sp in spots:
		if is_instance_valid(sp) and sp is SpotLight3D:
			(sp as SpotLight3D).visible = _spot_lod_on


func _apply_brakelight_visual(braking: bool) -> void:
	var bl_mat: StandardMaterial3D = _visual.get("brakelight_mat", null)
	if bl_mat != null:
		bl_mat.emission_enabled = true
		bl_mat.emission_energy_multiplier = 2.8 if braking else (0.75 if lights_on else 0.25)


func toggle_siren() -> void:
	set_siren(not siren_on)


func set_siren(on: bool) -> void:
	siren_on = on
	if not on:
		_apply_siren_visual(0.0)


func _update_siren(dt: float) -> void:
	if not siren_on or is_destroyed:
		return
	_siren_timer += dt * 7.5
	_apply_siren_visual(_siren_timer)
	_siren_audio_timer -= dt
	if _siren_audio_timer <= 0.0:
		_siren_audio_timer = 1.18
		if ProcAssets:
			ProcAssets.play_sfx("siren", global_position, -4.0)


func _apply_siren_visual(phase: float) -> void:
	var sl: Node3D = _visual.get("siren_l", null)
	var sr: Node3D = _visual.get("siren_r", null)
	var sl_mat: StandardMaterial3D = _visual.get("siren_l_mat", null)
	var sr_mat: StandardMaterial3D = _visual.get("siren_r_mat", null)

	var left_on := siren_on and (sin(phase) >= 0.0)
	var right_on := siren_on and (sin(phase) < 0.0)

	if sl_mat != null:
		sl_mat.emission_enabled = left_on
		sl_mat.emission_energy_multiplier = 3.2 if left_on else 0.0
	if sr_mat != null:
		sr_mat.emission_enabled = right_on
		sr_mat.emission_energy_multiplier = 3.2 if right_on else 0.0

	if is_instance_valid(sl):
		for c in sl.get_children():
			if c is OmniLight3D:
				(c as OmniLight3D).visible = left_on
	if is_instance_valid(sr):
		for c in sr.get_children():
			if c is OmniLight3D:
				(c as OmniLight3D).visible = right_on


func honk_horn() -> void:
	if _horn_cooldown > 0.0 or is_destroyed:
		return
	_horn_cooldown = 0.42
	if ProcAssets:
		ProcAssets.play_sfx("horn", global_position, 0.0)


func apply_damage(amount: float, hit_pos: Vector3 = Vector3.ZERO) -> void:
	take_damage(amount, hit_pos, null)


func take_damage(amount: float, hit_pos: Vector3 = Vector3.ZERO, _attacker: Variant = null) -> void:
	if is_destroyed or amount <= 0.0:
		return
	hull_hp = maxf(0.0, hull_hp - amount)
	damaged.emit(hull_hp, max_hull_hp)

	if hull_hp < SMOKE_THRESHOLD_HP and is_instance_valid(_smoke_particles):
		_smoke_particles.emitting = true

	if hull_hp <= 0.0:
		_explode(hit_pos)


func _explode(hit_pos: Vector3 = Vector3.ZERO) -> void:
	if is_destroyed:
		return
	is_destroyed = true
	is_disabled = true
	is_ai_traffic = false
	ai_chase_target = null
	set_siren(false)
	set_lights(false)
	_vel_xz = Vector3.ZERO
	velocity = Vector3.ZERO
	current_speed = 0.0
	speed = 0.0
	speed_kmh = 0.0
	gear = "N"
	_sync_police_group()

	if is_instance_valid(_smoke_particles):
		_smoke_particles.emitting = true

	if _body_mat != null:
		_body_mat.albedo_color = Color("#1e1a18")
		_body_mat.metallic = 0.08
		_body_mat.roughness = 0.94
		_body_mat.clearcoat_enabled = false

	var exp_pos := global_position + Vector3(0.0, 0.8, 0.0) if hit_pos == Vector3.ZERO else hit_pos
	var pool := get_tree().get_first_node_in_group("projectile_pool") if is_inside_tree() else null
	if pool != null and pool.has_method("spawn_explosion"):
		pool.call("spawn_explosion", exp_pos, 7.0, 55.0, "world")
	elif ProcAssets:
		ProcAssets.play_sfx("explosion", exp_pos, 2.0)

	if is_instance_valid(driver):
		var was_player := (GameState != null and driver == GameState.player_ref) or driver.is_in_group("player")
		exit_driver()
		if was_player and GameState != null:
			GameState.damage_player(38.0)
			GameState.notify("Vehicle Wrecked", "Hull destroyed — bail out!", "danger")

	if is_inside_tree():
		var ws := get_tree().get_first_node_in_group("wanted_system")
		if ws != null and ws.has_method("report_crime"):
			ws.call("report_crime", "explosion", global_position)

	vehicle_exploded.emit(self)


func repair_full() -> void:
	hull_hp = max_hull_hp
	hull_max = max_hull_hp
	fuel = max_fuel
	fuel_cap = max_fuel
	is_destroyed = false
	is_disabled = false
	_fuel_warned = false
	if is_instance_valid(_smoke_particles):
		_smoke_particles.emitting = false
	if _body_mat != null:
		_body_mat.albedo_color = paint_color
		_body_mat.metallic = 0.22 if vehicle_type == "swat_suv" else 0.48
		_body_mat.roughness = 0.66 if vehicle_type == "swat_suv" else 0.18
		_body_mat.clearcoat_enabled = (vehicle_type != "swat_suv")
	_sync_police_group()


func install_turbo() -> void:
	set_turbo(true)


func apply_turbo_upgrade() -> void:
	set_turbo(true)


func set_turbo(enabled: bool) -> void:
	has_turbo = enabled
	turbo_level = 1 if enabled else 0


func set_paint_color(col: Color) -> void:
	paint_color = col
	if _body_mat != null and not is_destroyed:
		_body_mat.albedo_color = col


func get_telemetry() -> Dictionary:
	return {
		"vehicle_type": vehicle_type,
		"vehicle_name": String(_spec.get("name", vehicle_type.capitalize())),
		"speed_mps": current_speed,
		"speed_kmh": speed_kmh,
		"gear": gear,
		"fuel": fuel,
		"max_fuel": max_fuel,
		"hull_hp": hull_hp,
		"max_hull_hp": max_hull_hp,
		"lights_on": lights_on,
		"siren_on": siren_on,
		"is_drifting": is_drifting,
		"has_turbo": has_turbo,
	}


func _sync_police_group() -> void:
	var should_be_cop := (vehicle_type in ["police", "swat_suv"]) and not is_destroyed and not is_occupied and (is_ai_traffic or is_instance_valid(ai_chase_target))
	if should_be_cop:
		if not is_in_group("police_vehicles"):
			add_to_group("police_vehicles")
	else:
		if is_in_group("police_vehicles"):
			remove_from_group("police_vehicles")


func _report_car_theft() -> void:
	if not is_inside_tree():
		return
	var ws := get_tree().get_first_node_in_group("wanted_system")
	if ws != null and ws.has_method("report_crime"):
		ws.call("report_crime", "car_theft", global_position)
