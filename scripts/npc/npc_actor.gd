class_name NpcActor
extends CharacterBody3D

## Articulated human NPC actor supporting sidewalk pedestrians, traffic crosswalks,
## panic/flee, gang squads (Los Manglares & Redline), Police & SWAT tactical AI
## (chase, cover, shoot, hit reactions), and cash drops ($15-$85).

signal npc_died(actor: NpcActor, attacker_tag: String)

enum State {
	WALK,
	FLEE,
	PATROL,
	CHASE,
	TAKE_COVER,
	SHOOT,
	HIT_REACT,
	DEAD,
}

const GRAVITY: float = 24.0
const PICKUP_LIFETIME: float = 36.0

var state: State = State.WALK
var role: String = "pedestrian"
var faction: String = "civilian"
var weapon_id: String = "fists"
var max_hp: float = 65.0
var hp: float = 65.0
var is_dead: bool = false
var is_mission_hostile: bool = false
var is_pooled: bool = false
var home_pos: Vector3 = Vector3.ZERO

var walk_speed: float = 2.0
var run_speed: float = 5.8

var rig: HumanRig
var col_shape: CollisionShape3D

# Sidewalk traversal state
var _walk_axis: String = "z"
var _walk_sign: float = 1.0
var _road_coord: float = 80.0
var _side_sign: float = 1.0
var _lane_coord: float = 89.75
var _turn_cooldown: float = 0.0

# Combat / AI timers
var _sim_time: float = 0.0
var _state_timer: float = 0.0
var _fire_timer: float = 0.0
var _burst_left: int = 0
var _hit_timer: float = 0.0
var _flash_timer: float = 0.0
var _cover_timer: float = 0.0
var _cover_cooldown: float = 0.0
var _cover_target: Vector3 = Vector3.ZERO
var _flee_origin: Vector3 = Vector3.ZERO
var _patrol_target: Vector3 = Vector3.ZERO
var _dead_timer: float = 0.0
var _provoked: bool = false
var _provoke_timer: float = 0.0
var _gang_warn_timer: float = 0.0
var _bump_cooldown: float = 0.0
var _strafe_sign: float = 1.0
var _anim_name: String = "idle"
var _anim_speed_norm: float = 0.0
var _anim_accum: float = 0.0
var _lod_phys_accum: float = 0.0
var _aim_pitch: float = 0.0
var _built: bool = false


func _ready() -> void:
	_ensure_built()
	if not is_in_group("npcs"):
		add_to_group("npcs")
	floor_max_angle = deg_to_rad(50.0)


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	collision_layer = 1
	collision_mask = 1

	col_shape = CollisionShape3D.new()
	col_shape.name = "BodyCapsule"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.76
	col_shape.shape = cap
	col_shape.position = Vector3(0.0, 0.88, 0.0)
	add_child(col_shape)

	rig = HumanRig.new()
	rig.name = "HumanRig"
	add_child(rig)


func on_pool_acquire() -> void:
	_ensure_built()
	is_dead = false
	is_mission_hostile = false
	_provoked = false
	_provoke_timer = 0.0
	_gang_warn_timer = 0.0
	_hit_timer = 0.0
	_flash_timer = 0.0
	_cover_timer = 0.0
	_cover_cooldown = 0.0
	_dead_timer = 0.0
	_turn_cooldown = 0.0
	_bump_cooldown = 0.0
	_burst_left = 0
	_strafe_sign = 1.0 if randf() < 0.5 else -1.0
	velocity = Vector3.ZERO
	if col_shape:
		col_shape.disabled = false
	_clear_damage_flash()
	if rig:
		rig.reset_pose()


func on_pool_release() -> void:
	is_dead = false
	velocity = Vector3.ZERO
	_clear_damage_flash()


func setup_actor(
	new_role: String,
	spawn_pos: Vector3,
	outfit_override: String = "",
	weapon_override: String = ""
) -> void:
	_ensure_built()
	role = new_role.strip_edges().to_lower()
	is_dead = false
	is_mission_hostile = false
	_provoked = false
	_provoke_timer = 0.0
	_gang_warn_timer = 0.0
	_hit_timer = 0.0
	_flash_timer = 0.0
	_dead_timer = 0.0
	_cover_cooldown = 0.0
	_burst_left = 0
	velocity = Vector3.ZERO
	if col_shape:
		col_shape.disabled = false
	_clear_damage_flash()

	# Clean role-specific groups on pooled reuse
	for grp in ["pedestrians", "police", "gang", "gang_manglar", "gang_redline"]:
		if is_in_group(grp):
			remove_from_group(grp)
	if not is_in_group("npcs"):
		add_to_group("npcs")

	var rig_role := "npc"
	match role:
		"gang_manglar":
			faction = "gang_manglar"
			rig_role = "gang_manglar"
			max_hp = 95.0
			weapon_id = "pistol" if randf() < 0.72 else "smg"
			walk_speed = 2.0
			run_speed = 5.6
			state = State.PATROL
			add_to_group("gang")
			add_to_group("gang_manglar")
		"gang_redline":
			faction = "gang_redline"
			rig_role = "gang_redline"
			max_hp = 105.0
			weapon_id = "smg" if randf() < 0.55 else "pistol"
			walk_speed = 2.1
			run_speed = 5.8
			state = State.PATROL
			add_to_group("gang")
			add_to_group("gang_redline")
		"police":
			faction = "police"
			rig_role = "police"
			max_hp = 110.0
			weapon_id = "pistol" if randf() < 0.78 else "shotgun"
			walk_speed = 2.15
			run_speed = 6.1
			state = State.CHASE if (GameState and GameState.wanted_stars > 0) else State.PATROL
			add_to_group("police")
		"swat":
			faction = "police"
			rig_role = "swat"
			max_hp = 175.0
			weapon_id = "rifle" if randf() < 0.65 else "smg"
			walk_speed = 2.35
			run_speed = 6.45
			state = State.CHASE if (GameState and GameState.wanted_stars > 0) else State.PATROL
			add_to_group("police")
		_:
			role = "pedestrian"
			faction = "civilian"
			rig_role = "npc"
			max_hp = 60.0
			weapon_id = "fists"
			walk_speed = randf_range(1.75, 2.3)
			run_speed = randf_range(5.6, 6.4)
			state = State.WALK
			add_to_group("pedestrians")

	if not weapon_override.is_empty():
		weapon_id = weapon_override

	hp = max_hp
	var ground_y := CityData.get_drive_height(spawn_pos.x, spawn_pos.z)
	global_position = Vector3(spawn_pos.x, maxf(ground_y, CityData.WATER_Y + 0.05), spawn_pos.z)
	home_pos = global_position
	_patrol_target = global_position

	var chosen_outfit := outfit_override
	if chosen_outfit.is_empty() and role == "pedestrian":
		var presets := ["coastal", "street", "resort", "tactical"]
		chosen_outfit = presets[randi() % presets.size()]

	if rig:
		rig.setup_character(rig_role, chosen_outfit)
		rig.set_weapon_visual(weapon_id)
		rig.reset_pose()


func configure_sidewalk_walk(
	road_coord: float,
	along_axis: String,
	side_sign: float,
	dir_sign: float,
	pos_along: float
) -> void:
	_walk_axis = along_axis
	_road_coord = road_coord
	_side_sign = 1.0 if side_sign >= 0.0 else -1.0
	_walk_sign = 1.0 if dir_sign >= 0.0 else -1.0
	_lane_coord = road_coord + _side_sign * (CityData.ROAD_WIDTH * 0.5 + CityData.SIDEWALK_WIDTH * 0.5)
	var px := _lane_coord if _walk_axis == "z" else pos_along
	var pz := pos_along if _walk_axis == "z" else _lane_coord
	var gy := CityData.get_drive_height(px, pz)
	global_position = Vector3(px, gy, pz)
	var fwd := Vector3(0.0, 0.0, _walk_sign) if _walk_axis == "z" else Vector3(_walk_sign, 0.0, 0.0)
	rotation.y = atan2(-fwd.x, -fwd.z)
	state = State.WALK


func is_police() -> bool:
	return faction == "police"


func is_hostile() -> bool:
	if is_dead:
		return false
	if is_mission_hostile:
		return true
	if faction == "police":
		return (GameState and GameState.wanted_stars > 0) or _provoked
	if faction.begins_with("gang"):
		return _provoked
	return false


func provoke(target_pos: Vector3 = Vector3.ZERO) -> void:
	if is_dead or faction == "civilian":
		return
	_provoked = true
	_provoke_timer = 26.0
	if state in [State.WALK, State.PATROL]:
		state = State.CHASE
	if target_pos != Vector3.ZERO:
		_patrol_target = target_pos


func alert_gunshot(shot_pos: Vector3, shooter_tag: String) -> void:
	if is_dead:
		return
	var dist_sq := global_position.distance_squared_to(shot_pos)
	if role == "pedestrian":
		if dist_sq <= 42.0 * 42.0:
			_flee_origin = shot_pos
			state = State.FLEE
			_state_timer = randf_range(7.0, 11.0)
	elif faction.begins_with("gang"):
		if shooter_tag == "player" and dist_sq <= 28.0 * 28.0:
			provoke(shot_pos)
	elif faction == "police":
		if shooter_tag == "player" and dist_sq <= 56.0 * 56.0:
			_provoked = true
			_provoke_timer = 22.0
			state = State.CHASE


func on_vehicle_hit(veh_vel: Vector3, is_player: bool) -> void:
	if is_dead or _bump_cooldown > 0.0:
		return
	_bump_cooldown = 0.65
	var spd := veh_vel.length()
	if spd < 2.5:
		return
	var hit_dir := veh_vel.normalized()
	if spd >= 8.5:
		var dmg := clampf(spd * 4.5, 25.0, 130.0)
		take_damage(dmg, hit_dir, "player" if is_player else "traffic")
		if is_player:
			var tree := get_tree()
			if tree:
				var ws := tree.get_first_node_in_group("wanted_system")
				if ws and ws.has_method("report_crime"):
					ws.call("report_crime", "cop_hit" if is_police() else "pedestrian_hit", global_position)
	else:
		if role == "pedestrian":
			_flee_origin = global_position - hit_dir * 4.0
			state = State.FLEE
			_state_timer = 7.5
		elif is_player:
			provoke(global_position)


func take_damage(amount: float, hit_dir: Vector3 = Vector3.ZERO, attacker_tag: String = "player") -> void:
	if is_dead or amount <= 0.0:
		return

	hp = maxf(0.0, hp - amount)
	_trigger_damage_flash()
	if rig:
		var local_dir := global_transform.basis.inverse() * (hit_dir if hit_dir.length_squared() > 0.001 else Vector3.BACK)
		rig.trigger_hit_react(local_dir)
	if ProcAssets:
		ProcAssets.play_sfx("hit", global_position, -3.5)

	if attacker_tag == "player":
		var tree := get_tree()
		if tree:
			var ws := tree.get_first_node_in_group("wanted_system")
			if ws and ws.has_method("report_crime"):
				if is_police():
					ws.call("report_crime", "cop_kill" if hp <= 0.0 else "cop_hit", global_position)
				else:
					ws.call("report_crime", "assault", global_position)

			if faction.begins_with("gang") or faction == "police":
				var p_pos := _get_player_pos()
				for other_var in tree.get_nodes_in_group(faction):
					if other_var == self or not is_instance_valid(other_var) or not (other_var is NpcActor):
						continue
					var other := other_var as NpcActor
					if not other.is_dead and other.global_position.distance_squared_to(global_position) <= 24.0 * 24.0:
						other.provoke(p_pos)

	if hp <= 0.0:
		_enter_dead(attacker_tag)
		return

	if hit_dir.length_squared() > 0.001:
		velocity.x += hit_dir.x * 3.4
		velocity.z += hit_dir.z * 3.4

	if role == "pedestrian":
		_flee_origin = global_position - hit_dir * 4.0
		_hit_timer = 0.24
		state = State.HIT_REACT
	else:
		_provoked = true
		_provoke_timer = 28.0
		_hit_timer = 0.24
		state = State.HIT_REACT


func _enter_dead(attacker_tag: String) -> void:
	is_dead = true
	state = State.DEAD
	_dead_timer = 12.0
	velocity = Vector3.ZERO
	_anim_name = "dead"
	_anim_speed_norm = 0.0
	if col_shape:
		col_shape.disabled = true
	if rig:
		rig.update_pose(0.03, "dead", 0.0, 0.0, weapon_id)
	_spawn_cash_pickup()
	npc_died.emit(self, attacker_tag)


func _physics_process(delta: float) -> void:
	if GameState and (GameState.in_menu or GameState.is_paused):
		return

	_sim_time += delta
	if _turn_cooldown > 0.0:
		_turn_cooldown = maxf(0.0, _turn_cooldown - delta)
	if _bump_cooldown > 0.0:
		_bump_cooldown = maxf(0.0, _bump_cooldown - delta)
	if _cover_cooldown > 0.0:
		_cover_cooldown = maxf(0.0, _cover_cooldown - delta)
	if _fire_timer > 0.0:
		_fire_timer = maxf(0.0, _fire_timer - delta)
	if _provoke_timer > 0.0:
		_provoke_timer = maxf(0.0, _provoke_timer - delta)
		if _provoke_timer <= 0.0 and not is_mission_hostile:
			_provoked = false

	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		if _flash_timer <= 0.0:
			_clear_damage_flash()

	if not visible:
		return

	var p_pos := _get_player_pos()
	var dist_to_player := global_position.distance_to(p_pos)

	if is_dead:
		_dead_timer -= delta
		_update_rig_lod(delta, dist_to_player, "dead", 0.0)
		return

	# Distance-LOD AI & physics step for peaceful distant pedestrians (full 60Hz in combat or <45m)
	var step_dt := delta
	var is_peaceful_walk := (state == State.WALK or state == State.PATROL) and not _provoked and not is_mission_hostile
	if is_peaceful_walk and dist_to_player > 45.0:
		var target_interval := 0.10 if dist_to_player > 95.0 else 0.05
		_lod_phys_accum += delta
		if _lod_phys_accum < target_interval:
			return
		step_dt = minf(_lod_phys_accum, 0.12)
		_lod_phys_accum = 0.0

	match state:
		State.HIT_REACT:
			_hit_timer -= step_dt
			velocity.x = lerpf(velocity.x, 0.0, clampf(step_dt * 8.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, 0.0, clampf(step_dt * 8.0, 0.0, 1.0))
			_anim_name = "hit_react"
			_anim_speed_norm = 0.0
			if _hit_timer <= 0.0:
				if role == "pedestrian":
					state = State.FLEE
					_state_timer = 8.5
				elif _should_seek_cover(p_pos):
					_begin_take_cover(p_pos)
				else:
					state = State.CHASE
		State.WALK:
			_tick_walk(step_dt, p_pos)
		State.FLEE:
			_tick_flee(step_dt)
		State.PATROL:
			_tick_patrol(step_dt, p_pos)
		State.CHASE:
			_tick_chase(step_dt, p_pos)
		State.TAKE_COVER:
			_tick_take_cover(step_dt, p_pos)
		State.SHOOT:
			_tick_shoot(step_dt, p_pos)

	_apply_movement(step_dt, dist_to_player)
	_update_rig_lod(step_dt, dist_to_player, _anim_name, _anim_speed_norm)


func _tick_walk(delta: float, p_pos: Vector3) -> void:
	if is_police() and GameState and GameState.wanted_stars > 0:
		state = State.CHASE
		return

	if _bump_cooldown <= 0.0 and global_position.distance_squared_to(p_pos) < 1.8 * 1.8:
		if GameState and GameState.in_vehicle and is_instance_valid(GameState.current_vehicle):
			var vvel: Variant = GameState.current_vehicle.get("velocity")
			if vvel is Vector3:
				on_vehicle_hit(vvel, true)
				if state != State.WALK:
					return
		elif GameState and is_instance_valid(GameState.player_ref):
			var pvel: Variant = GameState.player_ref.get("velocity")
			if pvel is Vector3 and (pvel as Vector3).length() > 6.5:
				_flee_origin = p_pos
				state = State.FLEE
				_state_timer = 6.5
				return

	var along := global_position.z if _walk_axis == "z" else global_position.x
	var stopped_at_light := false
	var cross_coords: Array[float] = CityData.ROAD_ZS if _walk_axis == "z" else CityData.ROAD_XS

	for ic in cross_coords:
		var signed_dist := (ic - along) * _walk_sign
		var dist_to_curb := signed_dist - (CityData.ROAD_WIDTH * 0.5 + 1.1)
		if dist_to_curb >= 0.0 and dist_to_curb <= 2.2:
			var rx := _road_coord if _walk_axis == "z" else ic
			var rz := ic if _walk_axis == "z" else _road_coord
			var sig := CityData.get_traffic_signal(rx, rz, GameState.sim_time if GameState != null else _sim_time)
			var my_light := String(sig["ns"]) if _walk_axis == "z" else String(sig["ew"])
			if my_light != "green":
				stopped_at_light = true
				break
		elif _turn_cooldown <= 0.0 and absf(absf(signed_dist) - 9.75) < 0.75:
			if randf() < 0.28:
				_turn_at_intersection(ic)
				break

	if stopped_at_light:
		velocity.x = 0.0
		velocity.z = 0.0
		_anim_name = "idle"
		_anim_speed_norm = 0.0
		return

	var dir := Vector3(0.0, 0.0, _walk_sign) if _walk_axis == "z" else Vector3(_walk_sign, 0.0, 0.0)
	var drift := (_lane_coord - global_position.x) if _walk_axis == "z" else (_lane_coord - global_position.z)
	var lat := Vector3(clampf(drift * 1.6, -0.8, 0.8), 0.0, 0.0) if _walk_axis == "z" else Vector3(0.0, 0.0, clampf(drift * 1.6, -0.8, 0.8))

	var probe_x := global_position.x + dir.x * 2.2
	var probe_z := global_position.z + dir.z * 2.2
	if absf(probe_x) > 545.0 or probe_z < -545.0 or probe_z > 505.0 or CityData.is_water(probe_x, probe_z):
		_walk_sign = -_walk_sign
		dir = -dir

	velocity.x = dir.x * walk_speed + lat.x
	velocity.z = dir.z * walk_speed + lat.z
	_face_direction(dir, delta, 8.0)
	_anim_name = "walk"
	_anim_speed_norm = 0.85


func _turn_at_intersection(cross_coord: float) -> void:
	_turn_cooldown = 8.0
	if _walk_axis == "z":
		_walk_axis = "x"
	else:
		_walk_axis = "z"
	_road_coord = cross_coord
	_side_sign = 1.0 if randf() < 0.5 else -1.0
	_walk_sign = 1.0 if randf() < 0.5 else -1.0
	_lane_coord = _road_coord + _side_sign * (CityData.ROAD_WIDTH * 0.5 + CityData.SIDEWALK_WIDTH * 0.5)


func _tick_flee(delta: float) -> void:
	_state_timer -= delta
	if _state_timer <= 0.0:
		state = State.WALK if role == "pedestrian" else State.PATROL
		return

	var away := Vector3(global_position.x - _flee_origin.x, 0.0, global_position.z - _flee_origin.z)
	if away.length_squared() < 0.01:
		away = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	away = away.normalized()

	var probe := global_position + away * 3.0
	if CityData.is_water(probe.x, probe.z) or is_on_wall():
		away = away.rotated(Vector3.UP, PI * 0.55)

	velocity.x = away.x * run_speed
	velocity.z = away.z * run_speed
	_face_direction(away, delta, 11.0)
	_anim_name = "sprint"
	_anim_speed_norm = 1.05


func _tick_patrol(delta: float, p_pos: Vector3) -> void:
	if is_hostile():
		state = State.CHASE
		return

	# Gang territory warning if player draws a weapon close to squad
	if faction.begins_with("gang") and GameState and not GameState.is_dead:
		var dist_sq := global_position.distance_squared_to(p_pos)
		if dist_sq < 10.0 * 10.0 and GameState.active_weapon != "fists":
			_gang_warn_timer += delta
			if _gang_warn_timer > 1.25:
				provoke(p_pos)
				return
		else:
			_gang_warn_timer = maxf(0.0, _gang_warn_timer - delta)

	var to_tgt := Vector3(_patrol_target.x - global_position.x, 0.0, _patrol_target.z - global_position.z)
	if to_tgt.length_squared() < 2.2 or _state_timer <= 0.0:
		_state_timer = randf_range(3.5, 6.5)
		var ang := randf() * TAU
		var rad := randf_range(3.0, 14.0)
		var cand := home_pos + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		if not CityData.is_water(cand.x, cand.z):
			_patrol_target = cand
		else:
			_patrol_target = home_pos
		velocity.x = 0.0
		velocity.z = 0.0
		_anim_name = "idle"
		_anim_speed_norm = 0.0
		return

	_state_timer -= delta
	var dir := to_tgt.normalized()
	velocity.x = dir.x * (walk_speed * 0.85)
	velocity.z = dir.z * (walk_speed * 0.85)
	_face_direction(dir, delta, 7.0)
	_anim_name = "walk"
	_anim_speed_norm = 0.72


func _tick_chase(delta: float, p_pos: Vector3) -> void:
	if is_police() and GameState and GameState.wanted_stars <= 0 and not _provoked and not is_mission_hostile:
		state = State.PATROL
		return
	if GameState and GameState.is_dead:
		state = State.PATROL
		return

	var target := p_pos
	var dist := global_position.distance_to(target)
	var pref_range := _get_weapon_combat_range()

	if dist <= pref_range and _has_clear_los(target):
		if _should_seek_cover(target):
			_begin_take_cover(target)
			return
		state = State.SHOOT
		_burst_left = 3 if weapon_id in ["smg", "rifle"] else 1
		return

	var to_tgt := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	var dir := to_tgt.normalized() if to_tgt.length_squared() > 0.01 else Vector3.FORWARD

	# Avoid walking straight into deep ocean/bay water when chasing
	var ahead := global_position + dir * 2.5
	if CityData.is_water(ahead.x, ahead.z) or is_on_wall():
		var left_d := dir.rotated(Vector3.UP, 0.9)
		var right_d := dir.rotated(Vector3.UP, -0.9)
		if not CityData.is_water(global_position.x + left_d.x * 2.5, global_position.z + left_d.z * 2.5):
			dir = left_d
		else:
			dir = right_d

	var move_spd := run_speed if dist > 10.0 else walk_speed * 1.8
	velocity.x = dir.x * move_spd
	velocity.z = dir.z * move_spd
	_face_direction(dir, delta, 10.0)
	_anim_name = "sprint" if move_spd > 4.6 else "walk"
	_anim_speed_norm = clampf(move_spd / run_speed, 0.4, 1.05)


func _tick_take_cover(delta: float, p_pos: Vector3) -> void:
	if is_police() and GameState and GameState.wanted_stars <= 0 and not _provoked and not is_mission_hostile:
		state = State.PATROL
		return

	var to_cov := Vector3(_cover_target.x - global_position.x, 0.0, _cover_target.z - global_position.z)
	if to_cov.length_squared() > 0.85 * 0.85:
		_cover_timer -= delta
		if _cover_timer <= -3.5:
			state = State.SHOOT
			return
		var dir := to_cov.normalized()
		velocity.x = dir.x * run_speed
		velocity.z = dir.z * run_speed
		_face_direction(dir, delta, 10.0)
		_anim_name = "sprint"
		_anim_speed_norm = 0.95
		return

	# Reached cover spot: crouch and peek after short hold
	velocity.x = 0.0
	velocity.z = 0.0
	var to_p := Vector3(p_pos.x - global_position.x, 0.0, p_pos.z - global_position.z)
	if to_p.length_squared() > 0.01:
		_face_direction(to_p.normalized(), delta, 8.0)
	_anim_name = "cover"
	_anim_speed_norm = 0.0
	_cover_timer -= delta
	if _cover_timer <= 0.0:
		_cover_cooldown = 7.5
		state = State.SHOOT
		_burst_left = 3 if weapon_id in ["smg", "rifle"] else 2


func _tick_shoot(delta: float, p_pos: Vector3) -> void:
	if is_police() and GameState and GameState.wanted_stars <= 0 and not _provoked and not is_mission_hostile:
		state = State.PATROL
		return
	if GameState and GameState.is_dead:
		state = State.PATROL
		return

	var to_p := Vector3(p_pos.x - global_position.x, 0.0, p_pos.z - global_position.z)
	var dist := to_p.length()
	var pref_range := _get_weapon_combat_range()

	if dist > pref_range * 1.2 or not _has_clear_los(p_pos):
		state = State.CHASE
		return

	var dir_xz := to_p.normalized() if dist > 0.01 else Vector3.FORWARD
	_face_direction(dir_xz, delta, 12.0)

	# Keep ideal combat spacing (subtle strafe)
	if dist < 5.5 and weapon_id != "fists":
		var back := -dir_xz * 2.2
		velocity.x = back.x
		velocity.z = back.z
		_anim_name = "aim"
		_anim_speed_norm = 0.4
	elif dist > 11.0:
		var strafe := dir_xz.rotated(Vector3.UP, PI * 0.5 * _strafe_sign) * 1.4
		velocity.x = strafe.x
		velocity.z = strafe.z
		_anim_name = "aim"
		_anim_speed_norm = 0.32
	else:
		velocity.x = 0.0
		velocity.z = 0.0
		_anim_name = "aim"
		_anim_speed_norm = 0.0

	var dy := (p_pos.y + 1.15) - (global_position.y + 1.38)
	_aim_pitch = clampf(atan2(dy, maxf(dist, 0.5)) / 0.9, -1.0, 1.0)

	if _fire_timer <= 0.0:
		_fire_at_player(p_pos)
		if _burst_left > 1:
			_burst_left -= 1
			_fire_timer = 0.14 if weapon_id in ["smg", "rifle"] else 0.38
		else:
			_burst_left = 3 if weapon_id in ["smg", "rifle"] else 1
			_fire_timer = randf_range(0.65, 1.15)
			if _should_seek_cover(p_pos):
				_begin_take_cover(p_pos)


func _fire_at_player(p_pos: Vector3) -> void:
	var target_pt := p_pos + Vector3(0.0, 1.15, 0.0)
	if weapon_id == "fists":
		if global_position.distance_to(p_pos) <= 2.2:
			_anim_name = "melee"
			if rig:
				rig.trigger_melee()
			if GameState:
				GameState.damage_player(9.0)
			if ProcAssets:
				ProcAssets.play_sfx("melee", global_position, -2.0)
		return

	_anim_name = "shoot"
	if rig:
		rig.trigger_recoil(0.85)
	var muzzle := rig.get_muzzle_world_position() if rig else (global_position + Vector3(0.0, 1.38, 0.0))
	var aim_dir := (target_pt - muzzle).normalized()
	var spread := 0.075 if role != "swat" else 0.045
	aim_dir = (aim_dir + Vector3(
		randf_range(-spread, spread),
		randf_range(-spread * 0.5, spread * 0.5),
		randf_range(-spread, spread)
	)).normalized()

	var dmg := 7.0
	match weapon_id:
		"smg":
			dmg = 5.5
		"rifle":
			dmg = 9.0
		"shotgun":
			dmg = 12.0

	if ProcAssets:
		ProcAssets.play_sfx(weapon_id, muzzle, -5.0)

	var tree := get_tree()
	var pool := tree.get_first_node_in_group("projectile_pool") if tree else null
	if pool and pool.has_method("fire_projectile"):
		pool.call("fire_projectile", muzzle, aim_dir, 105.0, dmg, faction, _get_weapon_combat_range() + 12.0)
	elif GameState and global_position.distance_to(p_pos) < 35.0 and randf() < 0.45:
		GameState.damage_player(dmg)


func _should_seek_cover(threat_pos: Vector3) -> bool:
	if _cover_cooldown > 0.0 or hp > max_hp * 0.78:
		return false
	var spot := _find_cover_spot(threat_pos)
	return spot != Vector3.ZERO


func _begin_take_cover(threat_pos: Vector3) -> void:
	var spot := _find_cover_spot(threat_pos)
	if spot == Vector3.ZERO:
		state = State.CHASE
		return
	_cover_target = spot
	_cover_timer = randf_range(1.4, 2.2)
	state = State.TAKE_COVER


func _find_cover_spot(threat_pos: Vector3) -> Vector3:
	var tree := get_tree()
	if tree == null:
		return Vector3.ZERO
	var best := Vector3.ZERO
	var best_d := 15.0 * 15.0
	for veh_var in tree.get_nodes_in_group("vehicles"):
		if not is_instance_valid(veh_var) or not (veh_var is Node3D):
			continue
		var veh := veh_var as Node3D
		if not veh.visible:
			continue
		var d_sq := global_position.distance_squared_to(veh.global_position)
		if d_sq > best_d or d_sq < 2.0:
			continue
		var away := (veh.global_position - threat_pos)
		away.y = 0.0
		if away.length_squared() < 0.2:
			continue
		var cand := veh.global_position + away.normalized() * 2.4
		if not CityData.is_water(cand.x, cand.z):
			cand.y = CityData.get_drive_height(cand.x, cand.z)
			best = cand
			best_d = d_sq
	return best


func _has_clear_los(target_pos: Vector3) -> bool:
	var w3d := get_world_3d()
	if w3d == null:
		return true
	var eye := global_position + Vector3(0.0, 1.5, 0.0)
	var tgt := target_pos + Vector3(0.0, 1.2, 0.0)
	var q := PhysicsRayQueryParameters3D.create(eye, tgt)
	q.collide_with_areas = false
	var excl: Array[RID] = [get_rid()]
	if GameState and is_instance_valid(GameState.player_ref) and GameState.player_ref is CollisionObject3D:
		excl.append((GameState.player_ref as CollisionObject3D).get_rid())
	if GameState and is_instance_valid(GameState.current_vehicle) and GameState.current_vehicle is CollisionObject3D:
		excl.append((GameState.current_vehicle as CollisionObject3D).get_rid())
	q.exclude = excl
	var hit := w3d.direct_space_state.intersect_ray(q)
	return hit.is_empty()


func _get_weapon_combat_range() -> float:
	match weapon_id:
		"fists":
			return 2.1
		"shotgun":
			return 20.0
		"smg":
			return 32.0
		"rifle":
			return 42.0
		_:
			return 28.0


func _apply_movement(delta: float, dist_to_player: float) -> void:
	# Light step / full physics when near player or fighting; cheap ground-follow when distant
	if dist_to_player <= 68.0 or state in [State.CHASE, State.SHOOT, State.TAKE_COVER, State.FLEE, State.HIT_REACT]:
		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		else:
			velocity.y = 0.0
		move_and_slide()
		var gh := CityData.get_drive_height(global_position.x, global_position.z)
		if global_position.y < gh - 0.15:
			global_position.y = gh
			velocity.y = 0.0
	else:
		var nx := global_position.x + velocity.x * delta
		var nz := global_position.z + velocity.z * delta
		if not CityData.is_point_in_building(nx, nz, 1.0):
			global_position.x = nx
			global_position.z = nz
		else:
			_walk_sign = -_walk_sign
		global_position.y = CityData.get_drive_height(global_position.x, global_position.z)


func _update_rig_lod(delta: float, dist_to_player: float, anim: String, spd_norm: float) -> void:
	if rig == null:
		return
	var interval := 0.0 if dist_to_player < 45.0 else (0.04 if dist_to_player < 90.0 else 0.09)
	_anim_accum += delta
	if _anim_accum >= interval:
		var dt_step := maxf(_anim_accum, delta)
		_anim_accum = 0.0
		rig.update_pose(dt_step, anim, spd_norm, _aim_pitch, weapon_id)


func _face_direction(dir: Vector3, delta: float, turn_rate: float) -> void:
	if dir.length_squared() < 0.0001:
		return
	var target_yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_rate, 0.0, 1.0))


func _trigger_damage_flash() -> void:
	_flash_timer = 0.15
	if rig != null and rig.has_method("set_damage_flash"):
		rig.set_damage_flash(true)


func _clear_damage_flash() -> void:
	if rig != null and rig.has_method("set_damage_flash"):
		rig.set_damage_flash(false)


func _spawn_cash_pickup() -> void:
	var amount := randi_range(15, 85)
	var parent_node := get_parent()
	if parent_node == null:
		return
	var pickup := _CashPickup.new()
	pickup.amount = amount
	pickup.global_position = Vector3(global_position.x, CityData.get_drive_height(global_position.x, global_position.z) + 0.35, global_position.z)
	parent_node.add_child(pickup)


func _get_player_pos() -> Vector3:
	if GameState:
		return GameState.get_world_player_pos()
	return Vector3.ZERO


class _CashPickup extends Node3D:
	var amount: int = 25
	var _age: float = 0.0
	var _mesh: MeshInstance3D

	func _ready() -> void:
		var box := BoxMesh.new()
		box.size = Vector3(0.36, 0.14, 0.22)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#3eb867")
		mat.emission_enabled = true
		mat.emission = Color("#2e9e56")
		mat.emission_energy_multiplier = 1.15
		mat.roughness = 0.35
		_mesh = MeshInstance3D.new()
		_mesh.mesh = box
		_mesh.material_override = mat
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh)

	func _process(delta: float) -> void:
		if GameState and (GameState.in_menu or GameState.is_paused):
			return
		_age += delta
		if _age >= PICKUP_LIFETIME:
			queue_free()
			return
		rotate_y(delta * 2.4)
		if _mesh:
			_mesh.position.y = sin(_age * 3.8) * 0.08
		if GameState and not GameState.is_dead:
			var p_pos := GameState.player_ref.global_position if is_instance_valid(GameState.player_ref) else GameState.player_pos
			if global_position.distance_squared_to(p_pos) <= 2.3 * 2.3:
				GameState.add_money(amount)
				if ProcAssets:
					ProcAssets.play_sfx("cash", global_position, -1.0)
				if GameState:
					GameState.notify("+$%d" % amount, "Picked up street cash", "success")
				queue_free()
