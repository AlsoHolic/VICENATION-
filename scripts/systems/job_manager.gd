class_name JobManager
extends Node3D

## Manages 3 repeatable Solara Bay side jobs:
## - "delivery": timed multi-drop parcel run from Coral Market / Commercial Port ($350-$650/drop)
## - "taxi": pickup NPC passenger -> random district drop-off ($280 + speed bonus)
## - "racing": 5-checkpoint coastal street sprint along Coral Beach & Coastal Highway with AI rival ($1,500 1st place)

signal job_started(job_type: String, job_data: Dictionary)
signal job_updated(job_data: Dictionary)
signal job_completed(job_type: String, reward: int)
signal job_failed(job_type: String, reason: String)
signal job_cancelled(job_type: String)

const HumanRigScript := preload("res://scripts/player/human_rig.gd")

const DELIVERY_DROPS: Array[Vector3] = [
	Vector3(80.0, 0.0, 20.0),       # Downtown Ave
	Vector3(-120.0, 0.0, 180.0),    # Old Town
	Vector3(-220.0, 0.0, -120.0),   # Palms Suburbs
	Vector3(240.0, 0.0, 480.0),     # Bayview Marina
	Vector3(280.0, 0.0, 180.0),     # Sunset Boardwalk approach
	Vector3(-120.0, 0.0, -120.0),   # North Downtown
]

const TAXI_POINTS: Array[Vector3] = [
	Vector3(20.0, 0.0, 80.0),       # Downtown Plaza
	Vector3(280.0, 0.0, 210.0),     # Boardwalk Curb
	Vector3(240.0, 0.0, 480.0),     # Bayview Marina
	Vector3(-120.0, 0.0, 180.0),    # Old Town
	Vector3(-240.0, 0.0, -120.0),   # Palms Suburbs
	Vector3(-40.0, 0.0, 480.0),     # Commercial Port
	Vector3(280.0, 0.0, -220.0),    # Coastal Highway
]

const RACE_GRID: Vector3 = Vector3(280.0, 0.0, 280.0)
const RACE_CHECKPOINTS: Array[Vector3] = [
	Vector3(280.0, 0.0, 120.0),     # CP 1: Coral Beach Ave
	Vector3(280.0, 0.0, -80.0),     # CP 2: Coastal Highway South
	Vector3(280.0, 0.0, -280.0),    # CP 3: Coastal Highway North
	Vector3(140.0, 0.0, -320.0),    # CP 4: Palms Boulevard Turn
	Vector3(80.0, 0.0, -120.0),     # CP 5: Downtown Finish Arch
]

var _active: bool = false
var _job_type: String = ""
var _stage: int = 0
var _step: int = 0
var _total_steps: int = 1
var _timer: float = -1.0
var _max_timer: float = 45.0
var _earned_total: int = 0
var _objective_text: String = ""
var _marker_pos: Vector3 = Vector3.ZERO
var _anim_t: float = 0.0

var _route: Array[Vector3] = []
var _taxi_pickup: Vector3 = Vector3.ZERO
var _taxi_dropoff: Vector3 = Vector3.ZERO

var _rival_car: Node3D = null
var _rival_wheels: Array = []
var _rival_wp_idx: int = 0
var _rival_finished: bool = false
var _rival_speed: float = 34.5

var _passenger_node: Node3D = null
var _parcel_prop: Node3D = null
var _marker_root: Node3D
var _marker_ring: MeshInstance3D
var _marker_beam: MeshInstance3D


func _ready() -> void:
	add_to_group("job_manager")
	_build_marker()
	if GameState and not GameState.player_wasted.is_connected(_on_player_wasted):
		GameState.player_wasted.connect(_on_player_wasted)


func _process(delta: float) -> void:
	_anim_t += delta
	if _marker_root.visible:
		_marker_ring.rotate_y(delta * 1.8)

	if not _active:
		return
	if GameState and (GameState.in_menu or GameState.is_paused or GameState.is_dead):
		return

	if _timer > 0.0:
		_timer = maxf(0.0, _timer - delta)
		if _timer <= 0.0:
			_fail_job("Time ran out!")
			return

	match _job_type:
		"delivery":
			_update_delivery()
		"taxi":
			_update_taxi()
		"racing":
			_update_racing(delta)

	_sync_job_state()


func get_job_catalog() -> Array[Dictionary]:
	return [
		{
			"type": "delivery",
			"title": "Solara Parcel Run",
			"desc": "Timed 3-drop parcel route from Coral Market / Port ($350-$650 per drop)",
		},
		{
			"type": "taxi",
			"title": "Solara Cab Dispatch",
			"desc": "Pick up roadside passenger and rush to district destination ($280 + speed bonus)",
		},
		{
			"type": "racing",
			"title": "Coastal Highway Sprint",
			"desc": "5-checkpoint street race along Coral Beach & Highway vs AI rival ($1,500 1st place)",
		},
	]


func is_job_active() -> bool:
	return _active


func get_active_job_type() -> String:
	return _job_type if _active else ""


func get_active_marker() -> Vector3:
	return _marker_pos if _active else Vector3.ZERO


func start_job(job_type: String) -> bool:
	var jtype := job_type.strip_edges().to_lower()
	if not jtype in ["delivery", "taxi", "racing"]:
		return false

	_cleanup_job()
	_active = true
	_job_type = jtype
	_stage = 0
	_step = 0
	_earned_total = 0
	_rival_finished = false

	match jtype:
		"delivery":
			_setup_delivery()
		"taxi":
			_setup_taxi()
		"racing":
			_setup_racing()

	_update_marker_visuals(Color("#4ba3a6") if jtype == "delivery" else (Color("#e0a458") if jtype == "taxi" else Color("#d96b52")))
	var data := _build_job_dict()
	GameState.active_job_info = data
	GameState.job_changed.emit(data)
	job_started.emit(jtype, data)
	GameState.notify("%s Started" % data["title"], _objective_text, "info")
	ProcAssets.play_sfx("enter")
	return true


func cancel_job() -> void:
	if not _active:
		return
	var prev_type := _job_type
	_cleanup_job()
	_active = false
	_job_type = ""
	_timer = -1.0
	_objective_text = ""
	_marker_pos = Vector3.ZERO
	_update_marker_visuals(Color.WHITE)
	GameState.active_job_info = {}
	GameState.job_changed.emit({})
	job_cancelled.emit(prev_type)


func _setup_delivery() -> void:
	var depot_port := Vector3(-40.0, CityData.get_drive_height(-40.0, 472.0), 472.0)
	var depot_market := Vector3(288.0, CityData.get_drive_height(288.0, 180.0), 180.0)
	var p_pos := _get_player_pos()
	var start_depot := depot_market if p_pos.distance_to(depot_market) <= p_pos.distance_to(depot_port) else depot_port

	var pool := DELIVERY_DROPS.duplicate()
	pool.shuffle()
	_route.clear()
	_route.append(start_depot)
	for i in range(3):
		var d: Vector3 = pool[i]
		_route.append(Vector3(d.x, CityData.get_drive_height(d.x, d.z), d.z))

	_stage = 0 # 0: collect parcels at Market/Port depot, 1..3: drop parcels
	_step = 0
	_total_steps = 3
	_max_timer = 55.0
	_timer = 55.0
	_marker_pos = _route[0]
	_spawn_parcel_prop(_marker_pos)
	var depot_name := "Coral Market" if start_depot == depot_market else "Commercial Port"
	_objective_text = "Pick up parcels at %s" % depot_name


func _update_delivery() -> void:
	var p_pos := _get_player_pos()
	if p_pos.distance_to(_marker_pos) > 7.5:
		return

	if _stage == 0:
		_stage = 1
		_step = 1
		_max_timer = 50.0
		_timer = 50.0
		_marker_pos = _route[1]
		_spawn_parcel_prop(_marker_pos)
		var dname := String(CityData.get_district(_marker_pos.x, _marker_pos.z).get("name", "Solara Bay"))
		_objective_text = "Deliver parcel 1/3 to %s" % dname
		_update_marker_visuals(Color("#4ba3a6"))
		ProcAssets.play_sfx("pickup")
		GameState.notify("Parcels Loaded", "Deliver 3 drops across Solara Bay!", "info")
	else:
		var time_ratio := clampf(_timer / maxf(_max_timer, 1.0), 0.0, 1.0)
		var drop_pay := clampi(int(round(350.0 + time_ratio * 300.0)), 350, 650)
		_earned_total += drop_pay
		GameState.add_money(drop_pay)
		ProcAssets.play_sfx("cash")

		if _step >= _total_steps:
			_finish_job(_earned_total, "All 3 parcels delivered! Total earned: $%d" % _earned_total)
		else:
			_step += 1
			_max_timer = 50.0
			_timer = 50.0
			_marker_pos = _route[_step]
			_spawn_parcel_prop(_marker_pos)
			var dname := String(CityData.get_district(_marker_pos.x, _marker_pos.z).get("name", "Solara Bay"))
			_objective_text = "Deliver parcel %d/3 to %s (+$%d earned)" % [_step, dname, drop_pay]
			_update_marker_visuals(Color("#4ba3a6"))
			GameState.notify("Drop Complete", "+$%d paid! Next drop: %s" % [drop_pay, dname], "success")


func _setup_taxi() -> void:
	var p_pos := _get_player_pos()
	var candidates := TAXI_POINTS.duplicate()
	candidates.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(p_pos) < b.distance_squared_to(p_pos)
	)
	var pick: Vector3 = candidates[mini(1, candidates.size() - 1)]
	if candidates[0].distance_to(p_pos) >= 25.0:
		pick = candidates[0]
	_taxi_pickup = Vector3(pick.x, CityData.get_drive_height(pick.x, pick.z), pick.z)

	var drop_cands: Array[Vector3] = []
	for pt in TAXI_POINTS:
		if pt.distance_to(_taxi_pickup) >= 220.0:
			drop_cands.append(pt)
	var drop_raw: Vector3 = drop_cands[randi() % drop_cands.size()] if not drop_cands.is_empty() else candidates[candidates.size() - 1]
	_taxi_dropoff = Vector3(drop_raw.x, CityData.get_drive_height(drop_raw.x, drop_raw.z), drop_raw.z)

	_stage = 0
	_step = 0
	_total_steps = 2
	_max_timer = 65.0
	_timer = 65.0
	_marker_pos = _taxi_pickup
	_spawn_taxi_passenger(_taxi_pickup + Vector3(2.2, 0.0, 0.0))
	var dist_name := String(CityData.get_district(_taxi_pickup.x, _taxi_pickup.z).get("name", "Roadside"))
	_objective_text = "Pick up passenger at %s (Drive up in vehicle)" % dist_name


func _update_taxi() -> void:
	var p_pos := _get_player_pos()
	if _stage == 0:
		if p_pos.distance_to(_marker_pos) <= 8.5:
			if not GameState.in_vehicle:
				_objective_text = "Enter a vehicle to pick up the passenger!"
				return
			_stage = 1
			_step = 1
			_despawn_passenger()
			_max_timer = 75.0
			_timer = 75.0
			_marker_pos = _taxi_dropoff
			var dest_name := String(CityData.get_district(_taxi_dropoff.x, _taxi_dropoff.z).get("name", "Destination"))
			_objective_text = "Drive passenger to %s" % dest_name
			_update_marker_visuals(Color("#e0a458"))
			ProcAssets.play_sfx("door")
			GameState.notify("Passenger Boarded", "Destination: %s — drive fast for a speed bonus!" % dest_name, "info")
	elif _stage == 1:
		if p_pos.distance_to(_marker_pos) <= 9.0:
			var speed_bonus := int(round(clampf(_timer, 0.0, _max_timer) * 4.5))
			var cab_bonus := 70 if _is_driving_taxi() else 0
			var total_pay := 280 + speed_bonus + cab_bonus
			GameState.add_money(total_pay)
			ProcAssets.play_sfx("cash")
			_finish_job(total_pay, "Fare complete! $280 + $%d bonus" % (speed_bonus + cab_bonus))


func _setup_racing() -> void:
	var p_pos := _get_player_pos()
	_step = 0
	_total_steps = RACE_CHECKPOINTS.size()
	_rival_wp_idx = 0
	_rival_finished = false
	_spawn_rival_car(Vector3(RACE_GRID.x + 3.2, CityData.get_drive_height(RACE_GRID.x + 3.2, RACE_GRID.z), RACE_GRID.z))

	if p_pos.distance_to(RACE_GRID) <= 28.0:
		_stage = 1
		_timer = 110.0
		_max_timer = 110.0
		var cp0 := RACE_CHECKPOINTS[0]
		_marker_pos = Vector3(cp0.x, CityData.get_drive_height(cp0.x, cp0.z), cp0.z)
		_objective_text = "Coastal Sprint GO! Checkpoint 1/5"
	else:
		_stage = 0
		_timer = -1.0
		_marker_pos = Vector3(RACE_GRID.x, CityData.get_drive_height(RACE_GRID.x, RACE_GRID.z), RACE_GRID.z)
		_objective_text = "Drive to Coastal Race Grid (280, 280) to start!"


func _update_racing(delta: float) -> void:
	var p_pos := _get_player_pos()
	if _stage == 0:
		if p_pos.distance_to(_marker_pos) <= 15.0:
			_stage = 1
			_step = 0
			_timer = 110.0
			_max_timer = 110.0
			var cp0 := RACE_CHECKPOINTS[0]
			_marker_pos = Vector3(cp0.x, CityData.get_drive_height(cp0.x, cp0.z), cp0.z)
			_objective_text = "Coastal Sprint GO! Checkpoint 1/5"
			_update_marker_visuals(Color("#d96b52"))
			ProcAssets.play_sfx("horn")
			GameState.notify("RACE STARTED!", "Beat the rival Dorado GT across 5 checkpoints for $1,500!", "info")
		return

	# Advance AI rival car along the 5-checkpoint route
	_update_rival_car(delta)

	if p_pos.distance_to(_marker_pos) <= 13.0:
		_step += 1
		ProcAssets.play_sfx("pickup")
		if _step >= RACE_CHECKPOINTS.size():
			if not _rival_finished:
				GameState.add_money(1500)
				ProcAssets.play_sfx("cash")
				_finish_job(1500, "1ST PLACE! Coastal Sprint won — +$1,500!")
			else:
				GameState.add_money(450)
				ProcAssets.play_sfx("cash")
				_finish_job(450, "2nd Place Finish — +$450 consolation prize")
			return
		var nxt := RACE_CHECKPOINTS[_step]
		_marker_pos = Vector3(nxt.x, CityData.get_drive_height(nxt.x, nxt.z), nxt.z)
		_objective_text = "Coastal Sprint: Checkpoint %d/%d" % [_step + 1, RACE_CHECKPOINTS.size()]
		_update_marker_visuals(Color("#d96b52"))


func _update_rival_car(delta: float) -> void:
	if not is_instance_valid(_rival_car) or _rival_finished:
		return
	var target_raw := RACE_CHECKPOINTS[_rival_wp_idx]
	var target := Vector3(target_raw.x, CityData.get_drive_height(target_raw.x, target_raw.z), target_raw.z)
	var to_t := target - _rival_car.global_position
	to_t.y = 0.0
	var dist := to_t.length()
	if dist <= 5.5:
		_rival_wp_idx += 1
		if _rival_wp_idx >= RACE_CHECKPOINTS.size():
			_rival_finished = true
			return
	else:
		var dir := to_t / dist
		_rival_car.global_position += dir * _rival_speed * delta
		_rival_car.global_position.y = CityData.get_drive_height(_rival_car.global_position.x, _rival_car.global_position.z)
		var yaw := atan2(-dir.x, -dir.z)
		_rival_car.rotation.y = lerp_angle(_rival_car.rotation.y, yaw, clampf(delta * 6.5, 0.0, 1.0))
		for wp in _rival_wheels:
			if is_instance_valid(wp):
				(wp as Node3D).rotate_x(-_rival_speed * delta * 2.2)


func _finish_job(reward: int, summary: String) -> void:
	var jtype := _job_type
	_cleanup_job()
	_active = false
	_job_type = ""
	_timer = -1.0
	_objective_text = ""
	_marker_pos = Vector3.ZERO
	_update_marker_visuals(Color.WHITE)
	GameState.active_job_info = {}
	GameState.job_changed.emit({})
	job_completed.emit(jtype, reward)
	GameState.notify("%s Complete" % jtype.capitalize(), summary, "success")


func _fail_job(reason: String) -> void:
	var jtype := _job_type
	_cleanup_job()
	_active = false
	_job_type = ""
	_timer = -1.0
	_objective_text = ""
	_marker_pos = Vector3.ZERO
	_update_marker_visuals(Color.WHITE)
	GameState.active_job_info = {}
	GameState.job_changed.emit({})
	job_failed.emit(jtype, reason)
	GameState.notify("%s Failed" % jtype.capitalize(), reason, "warning")


func _on_player_wasted() -> void:
	if _active:
		_fail_job("Player incapacitated!")


func _spawn_parcel_prop(pos: Vector3) -> void:
	if is_instance_valid(_parcel_prop):
		_parcel_prop.queue_free()
	var root := Node3D.new()
	var box_inst := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.55, 0.7)
	box_inst.mesh = bm
	box_inst.position = Vector3(0.0, 0.3, 0.0)
	box_inst.material_override = ProcAssets.make_sign_material("PARCEL", Color("#4ba3a6"), Color("#19232c"), 1.5)
	root.add_child(box_inst)
	add_child(root)
	root.global_position = pos
	_parcel_prop = root


func _spawn_taxi_passenger(pos: Vector3) -> void:
	_despawn_passenger()
	var root := Node3D.new()
	var rig: Node3D = HumanRigScript.new()
	root.add_child(rig)
	rig.call("setup_character", "npc", "resort", "", null)
	rig.call("update_pose", 0.016, "idle", 0.0, 0.0, "fists")
	add_child(root)
	root.global_position = pos
	_passenger_node = root


func _despawn_passenger() -> void:
	if is_instance_valid(_passenger_node):
		_passenger_node.queue_free()
	_passenger_node = null


func _spawn_rival_car(pos: Vector3) -> void:
	if is_instance_valid(_rival_car):
		_rival_car.queue_free()
	_rival_wheels.clear()
	var root := Node3D.new()
	root.name = "RaceRivalCar"
	var vis: Dictionary = VehicleMeshFactory.build_vehicle_visual("sports", Color("#2474b5"))
	var vis_root: Node3D = vis.get("root") as Node3D
	if vis_root != null:
		root.add_child(vis_root)
	var spins: Dictionary = vis.get("wheel_spins", {})
	for key in spins.keys():
		var sp: Node3D = spins[key] as Node3D
		if sp != null:
			_rival_wheels.append(sp)
	add_child(root)
	root.global_position = pos
	_rival_car = root


func _is_driving_taxi() -> bool:
	if not GameState.in_vehicle or not is_instance_valid(GameState.current_vehicle):
		return false
	return String(GameState.current_vehicle.get("vehicle_type")).to_lower() == "taxi"


func _get_player_pos() -> Vector3:
	if GameState and is_instance_valid(GameState.player_ref):
		return GameState.player_ref.global_position
	return GameState.player_pos


func _build_marker() -> void:
	_marker_root = Node3D.new()
	_marker_root.name = "JobMarker"
	add_child(_marker_root)

	var r_mat := StandardMaterial3D.new()
	r_mat.albedo_color = Color("#4ba3a6")
	r_mat.emission_enabled = true
	r_mat.emission = Color("#4ba3a6")
	r_mat.emission_energy_multiplier = 2.4

	var torus := TorusMesh.new()
	torus.inner_radius = 2.4
	torus.outer_radius = 2.95
	_marker_ring = MeshInstance3D.new()
	_marker_ring.mesh = torus
	_marker_ring.material_override = r_mat
	_marker_ring.position = Vector3(0.0, 0.24, 0.0)
	_marker_root.add_child(_marker_ring)

	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.29, 0.64, 0.65, 0.24)
	b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	b_mat.emission_enabled = true
	b_mat.emission = Color("#4ba3a6")
	b_mat.emission_energy_multiplier = 1.5
	b_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.4
	cyl.bottom_radius = 1.5
	cyl.height = 24.0
	_marker_beam = MeshInstance3D.new()
	_marker_beam.mesh = cyl
	_marker_beam.material_override = b_mat
	_marker_beam.position = Vector3(0.0, 12.0, 0.0)
	_marker_root.add_child(_marker_beam)
	_marker_root.visible = false


func _update_marker_visuals(col: Color) -> void:
	_marker_root.visible = _active
	if not _active:
		return
	_marker_root.global_position = _marker_pos
	var rm := _marker_ring.material_override as StandardMaterial3D
	if rm:
		rm.albedo_color = col
		rm.emission = col
	var bm := _marker_beam.material_override as StandardMaterial3D
	if bm:
		bm.albedo_color = Color(col.r, col.g, col.b, 0.25)
		bm.emission = col


func _build_job_dict() -> Dictionary:
	var title := "Solara Parcel Run"
	if _job_type == "taxi":
		title = "Solara Cab Dispatch"
	elif _job_type == "racing":
		title = "Coastal Highway Sprint"
	return {
		"active": true,
		"type": _job_type,
		"title": title,
		"objective": _objective_text,
		"marker": _marker_pos,
		"marker_pos": _marker_pos,
		"target_pos": _marker_pos,
		"has_target": true,
		"timer": _timer,
		"step": _step,
		"total_steps": _total_steps,
		"earned": _earned_total,
	}


func _sync_job_state() -> void:
	var data := _build_job_dict()
	GameState.active_job_info = data
	GameState.job_changed.emit(data)
	job_updated.emit(data)


func _cleanup_job() -> void:
	_despawn_passenger()
	if is_instance_valid(_parcel_prop):
		_parcel_prop.queue_free()
	_parcel_prop = null
	if is_instance_valid(_rival_car):
		_rival_car.queue_free()
	_rival_car = null
	_rival_wheels.clear()
