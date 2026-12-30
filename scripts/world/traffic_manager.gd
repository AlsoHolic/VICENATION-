class_name TrafficManager
extends Node3D

## Pooled city traffic vehicle manager for VICE NATION.
## Spawns and recycles Sedan, Sports, Truck, Taxi, Bike, and Patrol cars along
## Solara Bay road lanes, obeying synchronized 4-way traffic signals and yielding
## to players & traffic.

const VehicleControllerScript := preload("res://scripts/vehicles/vehicle_controller.gd")

const TRAFFIC_TYPES: Array[String] = ["sedan", "sedan", "suv", "taxi", "truck", "van", "delivery", "bus", "sports", "bike", "police"]
const TRAFFIC_COLORS: Array[Color] = [
	Color("#8b9aa8"),
	Color("#2d3a46"),
	Color("#c86048"),
	Color("#ded8cc"),
	Color("#3e8f92"),
	Color("#b88e5e"),
	Color("#36454f"),
	Color("#64725d"),
]

var _active_cars: Array[VehicleController] = []
var _pool: Array[VehicleController] = []
var _target_count: int = 18
var _recycle_timer: float = 0.0
var _started: bool = false


func _ready() -> void:
	add_to_group("traffic_manager")
	if GameState and not GameState.quality_changed.is_connected(_on_quality_changed):
		GameState.quality_changed.connect(_on_quality_changed)
	_apply_quality_count(GameState.quality_preset if GameState else "Medium")


func start_traffic() -> void:
	if _started:
		return
	_started = true
	_sync_traffic_population(true)


func _process(delta: float) -> void:
	if not _started:
		return
	if GameState and (GameState.in_menu or GameState.is_paused):
		return
	_recycle_timer += delta
	if _recycle_timer >= 1.25:
		_recycle_timer = 0.0
		_sync_traffic_population(false)


func _on_quality_changed(preset_name: String) -> void:
	_apply_quality_count(preset_name)
	if _started:
		_sync_traffic_population(false)


func _apply_quality_count(preset_name: String) -> void:
	var p: Dictionary = CityData.QUALITY_PRESETS.get(preset_name, CityData.QUALITY_PRESETS["Medium"])
	_target_count = clampi(int(p.get("max_traffic", 18)), 6, 36)


func _sync_traffic_population(initial: bool) -> void:
	var p_pos := GameState.get_world_player_pos() if GameState else CityData.SPAWN_POS

	# Recycle out-of-range or destroyed AI traffic cars
	for i in range(_active_cars.size() - 1, -1, -1):
		var v := _active_cars[i]
		if not is_instance_valid(v):
			_active_cars.remove_at(i)
			continue
		if not v.is_ai_traffic or v.is_occupied:
			_active_cars.remove_at(i)
			continue
		var dist := v.global_position.distance_to(p_pos)
		if v.is_destroyed or dist > 275.0 or _active_cars.size() > _target_count:
			_release_car(v)
			_active_cars.remove_at(i)

	var attempts := 0
	var max_attempts := 80 if initial else 36
	while _active_cars.size() < _target_count and attempts < max_attempts:
		attempts += 1
		var spawn := _pick_road_spawn(p_pos, 48.0 if initial else 95.0, 225.0)
		if spawn.is_empty():
			continue
		var v := _acquire_car(spawn)
		if v != null:
			_active_cars.append(v)


func _pick_road_spawn(center: Vector3, min_d: float, max_d: float) -> Dictionary:
	var along_z := randf() < 0.52
	var sign_dir := 1.0 if randf() < 0.5 else -1.0
	var x := 0.0
	var z := 0.0
	var yaw := 0.0

	if along_z:
		var cand_x: Array[float] = []
		for rx_v in CityData.ROAD_XS:
			var rxf := float(rx_v)
			if absf(rxf - center.x) <= max_d:
				cand_x.append(rxf)
		if cand_x.is_empty():
			cand_x.append(float(CityData.ROAD_XS[randi() % CityData.ROAD_XS.size()]))
		var rx: float = cand_x[randi() % cand_x.size()]
		x = rx - CityData.LANE_OFFSET * sign_dir
		z = clampf(randf_range(center.z - max_d, center.z + max_d), -495.0, 455.0)
		for rz_c in CityData.ROAD_ZS:
			if absf(z - rz_c) < 16.0:
				return {}
		yaw = PI if sign_dir > 0.0 else 0.0
	else:
		var cand_z: Array[float] = []
		for rz_v in CityData.ROAD_ZS:
			var rzf := float(rz_v)
			if absf(rzf - center.z) <= max_d:
				cand_z.append(rzf)
		if cand_z.is_empty():
			cand_z.append(float(CityData.ROAD_ZS[randi() % CityData.ROAD_ZS.size()]))
		var rz: float = cand_z[randi() % cand_z.size()]
		z = rz + CityData.LANE_OFFSET * sign_dir
		x = clampf(randf_range(center.x - max_d, center.x + max_d), -495.0, 265.0)
		for rx_c in CityData.ROAD_XS:
			if absf(x - rx_c) < 16.0:
				return {}
		yaw = -PI * 0.5 if sign_dir > 0.0 else PI * 0.5

	var pos := Vector3(x, CityData.get_drive_height(x, z) + 0.05, z)
	var d := pos.distance_to(center)
	if d < min_d or d > max_d:
		return {}
	if pos.distance_to(CityData.SPAWN_POS) < 28.0:
		return {}

	for other in _active_cars:
		if is_instance_valid(other) and other.global_position.distance_squared_to(pos) < 18.0 * 18.0:
			return {}

	var vtype: String = TRAFFIC_TYPES[randi() % TRAFFIC_TYPES.size()]
	var col: Color = TRAFFIC_COLORS[randi() % TRAFFIC_COLORS.size()]
	if vtype == "taxi" or vtype == "police":
		col = Color.TRANSPARENT
	return {"pos": pos, "yaw": yaw, "type": vtype, "color": col}


func _acquire_car(spawn: Dictionary) -> VehicleController:
	var wanted_type := String(spawn["type"])
	var v: VehicleController = null
	# Prefer reusing a pooled node of the exact same vehicle class to avoid rebuilding meshes
	for i in range(_pool.size() - 1, -1, -1):
		if is_instance_valid(_pool[i]) and _pool[i].vehicle_type == wanted_type:
			v = _pool.pop_at(i)
			break
	if v == null and not _pool.is_empty():
		v = _pool.pop_back()
	if v != null:
		v.visible = true
		v.process_mode = Node.PROCESS_MODE_INHERIT
		v.set_physics_process(true)
	else:
		v = VehicleControllerScript.new()
		add_child(v)

	v.is_ai_traffic = true
	v.ai_chase_target = null
	v.ai_target_speed = randf_range(12.5, 19.0) if wanted_type != "bus" else randf_range(9.5, 13.0)
	v.global_position = spawn["pos"]
	v.rotation = Vector3(0.0, float(spawn["yaw"]), 0.0)
	v.reset_for_pool(wanted_type, spawn["color"])
	if GameState and (GameState.time_of_day >= 18.0 or GameState.time_of_day <= 6.2):
		v.set_lights(true)
	return v


func _release_car(v: VehicleController) -> void:
	if not is_instance_valid(v):
		return
	v.on_pool_release()
	v.visible = false
	v.process_mode = Node.PROCESS_MODE_DISABLED
	v.set_physics_process(false)
	_pool.append(v)


func get_active_count() -> int:
	return _active_cars.size()
