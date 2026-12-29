class_name WantedSystem
extends Node

## Crime tracking, 1-5 star wanted escalation, 0.5s cop line-of-sight checks,
## and out-of-sight evasion cooldown for VICE NATION.

signal wanted_escalated(stars: int, crime_type: String)
signal wanted_cleared()
signal crime_reported(crime_type: String, pos: Vector3)

const STAR_THRESHOLDS: Array[float] = [0.0, 22.0, 85.0, 175.0, 285.0, 410.0]
const MAX_HEAT: float = 520.0
const LOS_CHECK_INTERVAL: float = 0.5

var heat: float = 0.0
var stars: int = 0
var evading: bool = false
var spotted_by_cop: bool = false
var last_known_pos: Vector3 = Vector3.ZERO

var _los_timer: float = 0.0
var _spot_hold_timer: float = 0.0
var _cooldown_grace: float = 0.0
var _crime_timestamps: Dictionary = {}
var _elapsed: float = 0.0


func _ready() -> void:
	add_to_group("wanted_system")
	if GameState:
		if not GameState.player_wasted.is_connected(_on_player_wasted):
			GameState.player_wasted.connect(_on_player_wasted)
		if not GameState.game_mode_changed.is_connected(_on_game_mode_changed):
			GameState.game_mode_changed.connect(_on_game_mode_changed)
		if not GameState.wanted_changed.is_connected(_on_external_wanted_changed):
			GameState.wanted_changed.connect(_on_external_wanted_changed)


func _physics_process(delta: float) -> void:
	if GameState and (GameState.in_menu or GameState.is_paused or GameState.is_dead):
		return

	_elapsed += delta

	# Sync if another system (e.g. a mission) raised GameState.wanted_stars directly.
	if GameState and GameState.wanted_stars != stars:
		if GameState.wanted_stars == 0 and stars > 0:
			clear_wanted()
			return
		elif GameState.wanted_stars > stars:
			stars = clampi(GameState.wanted_stars, 0, 5)
			heat = maxf(heat, STAR_THRESHOLDS[stars] + 15.0)
			GameState.wanted_heat = heat
			_spot_hold_timer = 2.0
			_cooldown_grace = 2.0
			last_known_pos = _get_player_pos()

	if stars <= 0:
		if heat > 0.0:
			heat = maxf(0.0, heat - delta * 6.0)
			if GameState:
				GameState.wanted_heat = heat
		return

	if _cooldown_grace > 0.0:
		_cooldown_grace = maxf(0.0, _cooldown_grace - delta)

	_los_timer += delta
	if _los_timer >= LOS_CHECK_INTERVAL:
		_los_timer = 0.0
		_evaluate_police_los()

	if spotted_by_cop:
		_spot_hold_timer = 2.2
		last_known_pos = _get_player_pos()
		if evading:
			evading = false
			_sync_game_state()
	else:
		if _spot_hold_timer > 0.0:
			_spot_hold_timer = maxf(0.0, _spot_hold_timer - delta)
		elif _cooldown_grace <= 0.0:
			if not evading:
				evading = true
				_sync_game_state()
			var decay_rate := 2.8 + float(stars) * 2.6
			heat = maxf(0.0, heat - decay_rate * delta)
			var next_stars := _compute_stars_from_heat(heat)
			if heat <= 0.01:
				clear_wanted()
				return
			elif next_stars != stars:
				stars = next_stars
				_sync_game_state()

	if GameState:
		GameState.wanted_heat = heat


func report_crime(crime_type: String, pos: Vector3 = Vector3.ZERO) -> void:
	if GameState and (GameState.in_menu or GameState.is_dead):
		return

	var key := crime_type.strip_edges().to_lower()
	var last_t := float(_crime_timestamps.get(key, -99.0))
	var dt_since := _elapsed - last_t
	_crime_timestamps[key] = _elapsed

	var gain := 25.0
	var min_stars := 1
	match key:
		"shooting", "gunshot":
			gain = 26.0 if dt_since > 0.75 else 6.0
			min_stars = 1
		"assault", "melee":
			gain = 28.0 if dt_since > 0.5 else 10.0
			min_stars = 1
		"car_theft", "hijack":
			gain = 36.0
			min_stars = 1
		"pedestrian_hit", "vehicular_assault":
			gain = 34.0
			min_stars = 1
		"cop_hit", "cop_attack":
			gain = 65.0 if dt_since > 0.4 else 18.0
			min_stars = 2
		"cop_kill":
			gain = 95.0
			min_stars = 3
		"explosion":
			gain = 75.0
			min_stars = 2
		_:
			gain = 24.0
			min_stars = 1

	var prev_stars := stars
	heat = clampf(heat + gain, 0.0, MAX_HEAT)
	var min_heat := STAR_THRESHOLDS[clampi(min_stars, 0, 5)] + 4.0
	if heat < min_heat:
		heat = min_heat

	stars = _compute_stars_from_heat(heat)
	evading = false
	_spot_hold_timer = 2.5
	_cooldown_grace = 3.0
	last_known_pos = pos if pos != Vector3.ZERO else _get_player_pos()

	if GameState:
		GameState.wanted_heat = heat
	_sync_game_state()
	crime_reported.emit(key, last_known_pos)

	if stars > prev_stars:
		wanted_escalated.emit(stars, key)
		if GameState:
			var star_txt := "%d-Star Wanted" % stars
			var msg := "Solara PD alerted" if stars < 4 else "SWAT tactical response deployed!"
			if stars == 5:
				msg = "Full Harbor & Tactical Lockdown!"
			GameState.notify(star_txt, msg, "warning")


func set_min_stars(min_stars: int, pos: Vector3 = Vector3.ZERO) -> void:
	var clamped := clampi(min_stars, 0, 5)
	if clamped == 0:
		clear_wanted()
		return
	var prev_stars := stars
	stars = maxi(stars, clamped)
	heat = maxf(heat, STAR_THRESHOLDS[stars] + 15.0)
	evading = false
	_spot_hold_timer = 2.5
	_cooldown_grace = 2.5
	last_known_pos = pos if pos != Vector3.ZERO else _get_player_pos()
	if GameState:
		GameState.wanted_heat = heat
	_sync_game_state()
	if stars > prev_stars:
		wanted_escalated.emit(stars, "mission")


func add_heat(amount: float) -> void:
	if amount <= 0.0:
		return
	var prev_stars := stars
	heat = clampf(heat + amount, 0.0, MAX_HEAT)
	stars = _compute_stars_from_heat(heat)
	evading = false
	_spot_hold_timer = 2.0
	_cooldown_grace = 2.0
	if GameState:
		GameState.wanted_heat = heat
	_sync_game_state()
	if stars > prev_stars:
		wanted_escalated.emit(stars, "heat")


func clear_wanted() -> void:
	var had_stars := stars > 0 or heat > 0.0
	heat = 0.0
	stars = 0
	evading = false
	spotted_by_cop = false
	_spot_hold_timer = 0.0
	_cooldown_grace = 0.0
	if GameState:
		GameState.wanted_heat = 0.0
		GameState.set_wanted(0, false)
	if had_stars:
		wanted_cleared.emit()
		if GameState and not GameState.in_menu and not GameState.is_dead:
			GameState.notify("Heat Evaded", "Solara PD lost your trail.", "success")


func is_player_spotted() -> bool:
	return spotted_by_cop


func get_last_known_pos() -> Vector3:
	return last_known_pos


func get_wanted_stars() -> int:
	return stars


func is_evading() -> bool:
	return evading


func _evaluate_police_los() -> void:
	spotted_by_cop = false
	var tree := get_tree()
	if tree == null:
		return

	var p_pos := _get_player_pos()
	var p_eye := p_pos + Vector3(0.0, 1.3, 0.0)
	var space: PhysicsDirectSpaceState3D = null
	if is_instance_valid(GameState.player_ref) and GameState.player_ref is Node3D:
		var w3d := (GameState.player_ref as Node3D).get_world_3d()
		if w3d != null:
			space = w3d.direct_space_state
	elif get_viewport() != null and get_viewport().world_3d != null:
		space = get_viewport().world_3d.direct_space_state

	var base_exclude: Array[RID] = []
	if is_instance_valid(GameState.player_ref) and GameState.player_ref is CollisionObject3D:
		base_exclude.append((GameState.player_ref as CollisionObject3D).get_rid())
	if is_instance_valid(GameState.current_vehicle) and GameState.current_vehicle is CollisionObject3D:
		base_exclude.append((GameState.current_vehicle as CollisionObject3D).get_rid())

	var candidates: Array = []
	candidates.append_array(tree.get_nodes_in_group("police"))
	candidates.append_array(tree.get_nodes_in_group("police_vehicles"))

	for unit in candidates:
		if not is_instance_valid(unit) or not (unit is Node3D):
			continue
		var u3d := unit as Node3D
		if not u3d.visible:
			continue
		if u3d.get("is_dead") == true:
			continue
		if u3d.get("is_disabled") == true:
			continue
		var is_veh := u3d.is_in_group("police_vehicles")
		var max_dist := 92.0 if is_veh else 66.0
		var dist_sq := u3d.global_position.distance_squared_to(p_pos)
		if dist_sq > max_dist * max_dist:
			continue

		if space == null:
			if dist_sq < 42.0 * 42.0:
				spotted_by_cop = true
				return
			continue

		var eye := u3d.global_position + Vector3(0.0, 1.55 if not is_veh else 1.45, 0.0)
		var q := PhysicsRayQueryParameters3D.create(eye, p_eye)
		q.collide_with_areas = false
		var excl := base_exclude.duplicate()
		if u3d is CollisionObject3D:
			excl.append((u3d as CollisionObject3D).get_rid())
		q.exclude = excl
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			spotted_by_cop = true
			return
		var col: Variant = hit.get("collider", null)
		if col == GameState.player_ref or col == GameState.current_vehicle:
			spotted_by_cop = true
			return


func _compute_stars_from_heat(h: float) -> int:
	var out := 0
	for i in range(1, STAR_THRESHOLDS.size()):
		if h >= STAR_THRESHOLDS[i]:
			out = i
	return out


func _get_player_pos() -> Vector3:
	if GameState and is_instance_valid(GameState.player_ref):
		return GameState.player_ref.global_position
	if GameState:
		return GameState.player_pos
	return Vector3.ZERO


func _sync_game_state() -> void:
	if GameState:
		GameState.set_wanted(stars, evading)


func _on_player_wasted() -> void:
	clear_wanted()


func _on_game_mode_changed(in_menu: bool, _is_paused: bool) -> void:
	if in_menu and stars > 0:
		heat = 0.0
		stars = 0
		evading = false
		spotted_by_cop = false
		if GameState:
			GameState.wanted_heat = 0.0
			GameState.set_wanted(0, false)


func _on_external_wanted_changed(new_stars: int, new_evading: bool) -> void:
	if new_stars == 0 and stars > 0:
		heat = 0.0
		stars = 0
		evading = false
		spotted_by_cop = false
	elif new_stars > stars:
		stars = clampi(new_stars, 0, 5)
		heat = maxf(heat, STAR_THRESHOLDS[stars] + 15.0)
		evading = new_evading
