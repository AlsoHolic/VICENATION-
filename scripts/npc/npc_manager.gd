class_name NpcManager
extends Node3D

## Manages pooled pedestrians, district gang patrols (Los Manglares & Redline),
## and 1-5 star Wanted Police / SWAT / Cruiser / Harbor Boat pursuit units.

const NpcActorScript := preload("res://scripts/npc/npc_actor.gd")
const VehicleControllerScript := preload("res://scripts/vehicles/vehicle_controller.gd")
const BoatControllerScript := preload("res://scripts/vehicles/boat_controller.gd")

var _pedestrians: Array[NpcActor] = []
var _ped_pool: Array[NpcActor] = []
var _gang_units: Array[NpcActor] = []
var _police_units: Array[NpcActor] = []
var _police_vehicles: Array[Node3D] = []
var _ped_target: int = 28

var _started: bool = false
var _update_timer: float = 0.0
var _police_sync_timer: float = 0.0


func _ready() -> void:
	add_to_group("npc_manager")
	if GameState:
		if not GameState.quality_changed.is_connected(_on_quality_changed):
			GameState.quality_changed.connect(_on_quality_changed)
		if not GameState.wanted_changed.is_connected(_on_wanted_changed):
			GameState.wanted_changed.connect(_on_wanted_changed)
		if not GameState.combat_shot_fired.is_connected(_on_combat_shot_fired):
			GameState.combat_shot_fired.connect(_on_combat_shot_fired)
	_apply_quality_count(GameState.quality_preset if GameState else "Medium")


func start_population() -> void:
	if _started:
		return
	_started = true
	_spawn_gang_patrols()
	_sync_pedestrians(true)


func _process(delta: float) -> void:
	if not _started:
		return
	if GameState and (GameState.in_menu or GameState.is_paused):
		return

	_update_timer += delta
	if _update_timer >= 0.9:
		_update_timer = 0.0
		_sync_pedestrians(false)
		_sync_wanted_forces()

	_police_sync_timer += delta
	if _police_sync_timer >= 0.35:
		_police_sync_timer = 0.0
		_sync_police_positions_to_gamestate()


func _on_quality_changed(preset_name: String) -> void:
	_apply_quality_count(preset_name)
	if _started:
		_sync_pedestrians(false)


func _apply_quality_count(preset_name: String) -> void:
	var p: Dictionary = CityData.QUALITY_PRESETS.get(preset_name, CityData.QUALITY_PRESETS["Medium"])
	_ped_target = clampi(int(p.get("max_npcs", 28)), 8, 56)


func _on_wanted_changed(stars: int, _evading: bool) -> void:
	if stars <= 0:
		_despawn_wanted_forces()
	else:
		_sync_wanted_forces()


func _on_combat_shot_fired(origin: Vector3, _dir: Vector3, _weapon_id: String, shooter_tag: String) -> void:
	for ped in _pedestrians:
		if is_instance_valid(ped) and not ped.is_dead:
			ped.alert_gunshot(origin, shooter_tag)
	for g in _gang_units:
		if is_instance_valid(g) and not g.is_dead:
			g.alert_gunshot(origin, shooter_tag)
	for cop in _police_units:
		if is_instance_valid(cop) and not cop.is_dead:
			cop.alert_gunshot(origin, shooter_tag)


func _sync_pedestrians(initial: bool) -> void:
	var p_pos := _get_player_pos()

	for i in range(_pedestrians.size() - 1, -1, -1):
		var a := _pedestrians[i]
		if not is_instance_valid(a):
			_pedestrians.remove_at(i)
			continue
		if a.is_dead or a.global_position.distance_to(p_pos) > 155.0 or _pedestrians.size() > _ped_target:
			_release_pedestrian(a)
			_pedestrians.remove_at(i)

	var attempts := 0
	var max_attempts := 80 if initial else 44
	while _pedestrians.size() < _ped_target and attempts < max_attempts:
		attempts += 1
		var spawn := _pick_sidewalk_spawn(p_pos, 16.0 if initial else 42.0, 125.0)
		if spawn.is_empty():
			continue
		var actor := _acquire_pedestrian(spawn)
		if actor != null:
			_pedestrians.append(actor)


func _pick_sidewalk_spawn(center: Vector3, min_d: float, max_d: float) -> Dictionary:
	var along_z := randf() < 0.5
	var side_sign := 1.0 if randf() < 0.5 else -1.0
	var dir_sign := 1.0 if randf() < 0.5 else -1.0
	var road_c := 0.0
	var pos_along := 0.0

	if along_z:
		var cand_x: Array[float] = []
		for rx_v in CityData.ROAD_XS:
			var rxf := float(rx_v)
			if absf(rxf - center.x) <= max_d:
				cand_x.append(rxf)
		if cand_x.is_empty():
			cand_x.append(float(CityData.ROAD_XS[randi() % CityData.ROAD_XS.size()]))
		road_c = cand_x[randi() % cand_x.size()]
		pos_along = clampf(center.z + randf_range(-max_d, max_d), -490.0, 450.0)
	else:
		var cand_z: Array[float] = []
		for rz_v in CityData.ROAD_ZS:
			var rzf := float(rz_v)
			if absf(rzf - center.z) <= max_d:
				cand_z.append(rzf)
		if cand_z.is_empty():
			cand_z.append(float(CityData.ROAD_ZS[randi() % CityData.ROAD_ZS.size()]))
		road_c = cand_z[randi() % cand_z.size()]
		pos_along = clampf(center.x + randf_range(-max_d, max_d), -490.0, 260.0)

	var lane_c := road_c + side_sign * (CityData.ROAD_WIDTH * 0.5 + CityData.SIDEWALK_WIDTH * 0.5)
	var wx := lane_c if along_z else pos_along
	var wz := pos_along if along_z else lane_c
	if CityData.is_water(wx, wz):
		return {}
	var pos := Vector3(wx, CityData.get_drive_height(wx, wz), wz)
	var d := pos.distance_to(center)
	if d < min_d or d > max_d:
		return {}
	return {
		"road_c": road_c,
		"axis": "z" if along_z else "x",
		"side_sign": side_sign,
		"dir_sign": dir_sign,
		"pos_along": pos_along,
		"pos": pos,
	}


func _acquire_pedestrian(spawn: Dictionary) -> NpcActor:
	var actor: NpcActor
	if not _ped_pool.is_empty():
		actor = _ped_pool.pop_back()
		actor.visible = true
		actor.process_mode = Node.PROCESS_MODE_INHERIT
		actor.set_physics_process(true)
	else:
		actor = NpcActorScript.new()
		actor.is_pooled = true
		add_child(actor)

	actor.on_pool_acquire()
	actor.setup_actor("pedestrian", spawn["pos"])
	actor.configure_sidewalk_walk(
		float(spawn["road_c"]),
		String(spawn["axis"]),
		float(spawn["side_sign"]),
		float(spawn["dir_sign"]),
		float(spawn["pos_along"])
	)
	return actor


func _release_pedestrian(actor: NpcActor) -> void:
	if not is_instance_valid(actor):
		return
	actor.on_pool_release()
	actor.visible = false
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	actor.set_physics_process(false)
	_ped_pool.append(actor)


func _spawn_gang_patrols() -> void:
	# Los Manglares in Old Town & Mangrove Swamps; Redline in Commercial Port
	var spots := [
		{"pos": Vector3(-165.0, 0.0, 175.0), "role": "gang_manglar"},
		{"pos": Vector3(-185.0, 0.0, 195.0), "role": "gang_manglar"},
		{"pos": Vector3(-365.0, 0.0, 390.0), "role": "gang_manglar"},
		{"pos": Vector3(-385.0, 0.0, 412.0), "role": "gang_manglar"},
		{"pos": Vector3(-35.0, 0.0, 390.0), "role": "gang_redline"},
		{"pos": Vector3(-60.0, 0.0, 415.0), "role": "gang_redline"},
		{"pos": Vector3(15.0, 0.0, 405.0), "role": "gang_redline"},
	]
	for s in spots:
		var raw: Vector3 = s["pos"]
		var gy := CityData.get_drive_height(raw.x, raw.z)
		var actor := NpcActorScript.new()
		add_child(actor)
		actor.setup_actor(String(s["role"]), Vector3(raw.x, gy, raw.z))
		_gang_units.append(actor)


func _sync_wanted_forces() -> void:
	if not GameState:
		return
	var stars := GameState.wanted_stars
	if stars <= 0:
		return

	var p_pos := _get_player_pos()
	var target_cops := mini(8, 1 + stars * 2) if stars < 4 else (7 if stars == 4 else 9)
	var target_cars := 0 if stars < 2 else (1 if stars == 2 else (2 if stars <= 4 else 3))

	# Prune dead/far police actors
	for i in range(_police_units.size() - 1, -1, -1):
		var c := _police_units[i]
		if not is_instance_valid(c) or c.is_dead or c.global_position.distance_to(p_pos) > 160.0:
			if is_instance_valid(c) and c.global_position.distance_to(p_pos) > 160.0:
				c.queue_free()
			_police_units.remove_at(i)

	# Spawn missing foot / SWAT units
	var tries := 0
	while _police_units.size() < target_cops and tries < 12:
		tries += 1
		var ang := randf() * TAU
		var dist := randf_range(28.0, 52.0)
		var sx := clampf(p_pos.x + cos(ang) * dist, -CityData.WORLD_HALF + 20.0, CityData.COAST_X - 5.0)
		var sz := clampf(p_pos.z + sin(ang) * dist, -CityData.WORLD_HALF + 20.0, CityData.WORLD_HALF - 20.0)
		if CityData.is_water(sx, sz):
			continue
		var unit_role := "swat" if (stars >= 4 and randf() < 0.55) else "police"
		var cop := NpcActorScript.new()
		add_child(cop)
		cop.setup_actor(unit_role, Vector3(sx, CityData.get_drive_height(sx, sz), sz))
		cop.provoke(p_pos)
		_police_units.append(cop)

	# Prune destroyed/far police vehicles
	for i in range(_police_vehicles.size() - 1, -1, -1):
		var pv := _police_vehicles[i]
		if not is_instance_valid(pv) or pv.get("is_destroyed") == true or pv.global_position.distance_to(p_pos) > 220.0:
			if is_instance_valid(pv) and pv.global_position.distance_to(p_pos) > 220.0 and not pv.get("is_occupied"):
				pv.queue_free()
			_police_vehicles.remove_at(i)
		elif is_instance_valid(GameState.player_ref):
			pv.set("ai_chase_target", GameState.player_ref)

	# Spawn pursuit cruisers / SWAT SUVs
	var v_tries := 0
	while _police_vehicles.size() < target_cars and v_tries < 10:
		v_tries += 1
		var spawn := _pick_pursuit_road_spot(p_pos)
		if spawn.is_empty():
			continue
		var pv := VehicleControllerScript.new()
		var vtype := "swat_suv" if (stars >= 4 and _police_vehicles.size() % 2 == 1) else "police"
		pv.position = spawn["pos"]
		pv.rotation.y = float(spawn["yaw"])
		add_child(pv)
		pv.setup(vtype)
		pv.ai_chase_target = GameState.player_ref if is_instance_valid(GameState.player_ref) else null
		pv.set_lights(true)
		pv.set_siren(true)
		_police_vehicles.append(pv)

	# 5-star Harbor Police Boat near coastline/bay
	if stars >= 5 and _count_police_boats() == 0 and (CityData.is_water(p_pos.x, p_pos.z) or p_pos.x > 250.0 or p_pos.z > 440.0):
		var bx := clampf(p_pos.x + 65.0, 390.0, 620.0) if p_pos.z < 520.0 else clampf(p_pos.x + 40.0, -300.0, 380.0)
		var bz := clampf(p_pos.z, -200.0, 480.0) if p_pos.z < 520.0 else 585.0
		var boat := BoatControllerScript.new()
		boat.is_police_boat = true
		boat.position = Vector3(bx, CityData.WATER_Y, bz)
		add_child(boat)
		boat.setup("boat", Color("#16253b"))
		boat.ai_chase_target = GameState.player_ref
		boat.toggle_lights()
		_police_vehicles.append(boat)


func _count_police_boats() -> int:
	var n := 0
	for pv in _police_vehicles:
		if is_instance_valid(pv) and pv is BoatController:
			n += 1
	return n


func _pick_pursuit_road_spot(center: Vector3) -> Dictionary:
	var rx: float = CityData.ROAD_XS[randi() % CityData.ROAD_XS.size()]
	var rz: float = CityData.ROAD_ZS[randi() % CityData.ROAD_ZS.size()]
	var use_x := randf() < 0.5
	var pos := Vector3.ZERO
	var yaw := 0.0
	if use_x:
		var z_off := clampf(center.z + (75.0 if randf() < 0.5 else -75.0), -480.0, 450.0)
		pos = Vector3(rx + 4.0, CityData.get_drive_height(rx + 4.0, z_off), z_off)
		yaw = 0.0 if z_off > center.z else PI
	else:
		var x_off := clampf(center.x + (75.0 if randf() < 0.5 else -75.0), -480.0, 260.0)
		pos = Vector3(x_off, CityData.get_drive_height(x_off, rz + 4.0), rz + 4.0)
		yaw = PI * 0.5 if x_off > center.x else -PI * 0.5
	if pos.distance_to(center) < 35.0:
		return {}
	return {"pos": pos, "yaw": yaw}


func _despawn_wanted_forces() -> void:
	for c in _police_units:
		if is_instance_valid(c):
			c.queue_free()
	_police_units.clear()
	for pv in _police_vehicles:
		if is_instance_valid(pv) and not pv.get("is_occupied"):
			pv.queue_free()
	_police_vehicles.clear()
	if GameState:
		GameState.police_positions.clear()


func _sync_police_positions_to_gamestate() -> void:
	if not GameState:
		return
	var arr: Array[Vector3] = []
	for c in _police_units:
		if is_instance_valid(c) and not c.is_dead:
			arr.append(c.global_position)
	for pv in _police_vehicles:
		if is_instance_valid(pv) and not pv.get("is_destroyed"):
			arr.append(pv.global_position)
	GameState.police_positions = arr


func _get_player_pos() -> Vector3:
	if GameState and is_instance_valid(GameState.player_ref):
		return GameState.player_ref.global_position
	if GameState:
		return GameState.player_pos
	return CityData.SPAWN_POS


func get_active_npc_count() -> int:
	return _pedestrians.size() + _gang_units.size() + _police_units.size()
