extends Node3D

## Root coordinator for VICE NATION — Solara Bay (Godot 4.8 Mobile Renderer).
## Wires world terrain, buildings, interiors, player, starter vehicles & boats,
## pooled traffic & NPCs, wanted chases, combat, shops, 10 missions, 3 side jobs,
## radio, HUD, minimap, full map, touch controls, menus, and CLI screenshot harness.

const VehicleControllerScript := preload("res://scripts/vehicles/vehicle_controller.gd")
const BoatControllerScript := preload("res://scripts/vehicles/boat_controller.gd")
const GameHUDScript := preload("res://scripts/ui/hud.gd")
const FullMapScript := preload("res://scripts/ui/full_map.gd")
const TouchControlsScript := preload("res://scripts/ui/touch_controls.gd")
const GameMenusScript := preload("res://scripts/ui/menus.gd")

@onready var menu_camera: Camera3D = $MenuCamera
@onready var env_ctrl: EnvironmentController = $EnvironmentController
@onready var chunk_streamer: ChunkStreamer = $ChunkStreamer
@onready var city_terrain: CityTerrain = $CityTerrain
@onready var building_factory: BuildingFactory = $BuildingFactory
@onready var interiors_mgr: InteriorsManager = $InteriorsManager
@onready var starter_vehicles: Node3D = $StarterVehicles
@onready var player: CharacterBody3D = $Player
@onready var projectile_pool: ProjectilePool = $ProjectilePool
@onready var traffic_mgr: TrafficManager = $TrafficManager
@onready var npc_mgr: NpcManager = $NpcManager
@onready var wanted_sys: WantedSystem = $WantedSystem
@onready var shop_sys: ShopSystem = $ShopSystem
@onready var mission_mgr: MissionManager = $MissionManager
@onready var job_mgr: JobManager = $JobManager
@onready var radio_sys: RadioSystem = $RadioSystem

var hud: GameHUD
var touch_controls: TouchControls
var full_map: FullMapOverlay
var menus: GameMenus

var _menu_orbit_t: float = 0.0
var _sim_started: bool = false
var _shot_dir: String = ""
var _shot_step: int = 0
var _shot_timer: float = 0.0
var _shot_active: bool = false


func _ready() -> void:
	# Note: Do not pause SceneTree so world background keeps animating cleanly on menu;
	# individual gameplay scripts check GameState.in_menu / GameState.is_paused.
	chunk_streamer.set_target(player)
	city_terrain.build_world(chunk_streamer)
	building_factory.build_world(chunk_streamer)
	env_ctrl.set_city_terrain(city_terrain)
	var wm := city_terrain.get_water_material()
	if wm != null:
		env_ctrl.register_water_material(wm)
	for fm in city_terrain.get_foliage_materials():
		env_ctrl.register_foliage_material(fm)
	chunk_streamer.force_update(player.global_position)

	_spawn_starter_vehicles()
	_build_ui_layers()
	_connect_signals()

	if GameState:
		GameState.set_game_mode(true, false)
		if menu_camera:
			menu_camera.make_current()

	_parse_cli_args()


func _process(delta: float) -> void:
	if GameState and not GameState.in_menu and not GameState.is_paused:
		GameState.sim_time += delta
	if building_factory and GameState:
		building_factory.set_sim_time(GameState.sim_time)

	if GameState and GameState.in_menu and menu_camera and menu_camera.is_inside_tree():
		_menu_orbit_t += delta
		var ang := _menu_orbit_t * 0.14
		var cam_pos := Vector3(cos(ang) * 145.0 + 40.0, 44.0 + sin(ang * 0.7) * 8.0, sin(ang) * 145.0 + 20.0)
		menu_camera.look_at_from_position(cam_pos, Vector3(45.0, 12.0, 20.0), Vector3.UP)

	if _shot_active:
		_tick_screenshot_harness(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not GameState or GameState.in_menu or GameState.is_paused:
		return

	if event.is_action_pressed("map"):
		if full_map:
			full_map.toggle()
		get_viewport().set_input_as_handled()
		return

	# Quick debug/preview hotkeys: F5 Save, F9 Load, F6 +2h Time, F7 Cycle Weather
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_F5:
				SaveSystem.save_game()
			elif ke.keycode == KEY_F9:
				_load_and_resume()
			elif ke.keycode == KEY_F6:
				GameState.set_time(GameState.time_of_day + 2.0)
				GameState.notify("Time", "%.1fh" % GameState.time_of_day, "info")
			elif ke.keycode == KEY_F7:
				var ws := ["clear", "cloudy", "rain", "heavy_rain", "fog", "storm", "wind"]
				var idx := (ws.find(GameState.weather) + 1) % ws.size()
				GameState.set_weather(ws[idx])
				GameState.notify("Weather", ws[idx].capitalize(), "info")


func _spawn_starter_vehicles() -> void:
	var lineup := [
		{"type": "sedan", "x": 34.0, "z": 16.0, "yaw": 0.0, "col": Color("#7c8f9e")},
		{"type": "sports", "x": 45.0, "z": 16.0, "yaw": -0.25, "col": Color("#d96b52")},
		{"type": "truck", "x": -22.0, "z": 48.0, "yaw": PI * 0.5, "col": Color("#4ba3a6")},
		{"type": "bike", "x": 18.0, "z": 38.0, "yaw": 0.4, "col": Color("#e0a458")},
		{"type": "taxi", "x": 76.0, "z": 36.0, "yaw": 0.0, "col": Color.TRANSPARENT},
		{"type": "police", "x": -116.0, "z": 20.0, "yaw": 0.0, "col": Color.TRANSPARENT},
	]
	for item in lineup:
		_spawn_vehicle(String(item["type"]), Vector3(float(item["x"]), 0.0, float(item["z"])), float(item["yaw"]), item["col"])

	# Two moored boats: Bayview Marina & Coral Beach surf
	_spawn_vehicle("boat", Vector3(244.0, CityData.WATER_Y, 540.0), PI, Color("#f0ece4"))
	_spawn_vehicle("boat", Vector3(384.0, CityData.WATER_Y, 120.0), -PI * 0.5, Color("#e0a458"))


func _spawn_vehicle(vtype: String, pos: Vector3, yaw: float, col: Color) -> Node3D:
	var cid := vtype.to_lower().strip_edges()
	if cid == "boat":
		var boat := BoatControllerScript.new()
		boat.position = Vector3(pos.x, CityData.WATER_Y, pos.z)
		boat.rotation.y = yaw
		starter_vehicles.add_child(boat)
		boat.setup("boat", col)
		return boat

	var veh := VehicleControllerScript.new()
	var gy := CityData.get_drive_height(pos.x, pos.z)
	veh.position = Vector3(pos.x, gy + 0.06, pos.z)
	veh.rotation.y = yaw
	starter_vehicles.add_child(veh)
	veh.setup(cid, col)
	if GameState and not is_instance_valid(GameState.active_vehicle_ref) and cid == "sedan":
		GameState.active_vehicle_ref = veh
	return veh


func _build_ui_layers() -> void:
	hud = GameHUDScript.new()
	hud.name = "GameHUD"
	add_child(hud)

	var touch_layer := CanvasLayer.new()
	touch_layer.name = "TouchLayer"
	touch_layer.layer = 12
	touch_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(touch_layer)

	touch_controls = TouchControlsScript.new()
	touch_controls.name = "TouchControls"
	touch_layer.add_child(touch_controls)

	var map_layer := CanvasLayer.new()
	map_layer.name = "MapLayer"
	map_layer.layer = 15
	map_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(map_layer)

	full_map = FullMapScript.new()
	full_map.name = "FullMapOverlay"
	full_map.set_job_manager(job_mgr)
	map_layer.add_child(full_map)

	menus = GameMenusScript.new()
	menus.name = "GameMenus"
	menus.set_systems(shop_sys, mission_mgr, job_mgr)
	add_child(menus)


func _connect_signals() -> void:
	GameState.vehicle_spawn_requested.connect(func(vtype: String, pos: Vector3, yaw: float, col: Color) -> void:
		var spawned := _spawn_vehicle(vtype, pos, yaw, col)
		GameState.active_vehicle_ref = spawned
	)

	hud.map_requested.connect(func() -> void:
		if full_map:
			full_map.toggle()
	)
	hud.inventory_requested.connect(func() -> void:
		if menus:
			menus.toggle_inventory()
	)
	hud.jobs_requested.connect(func() -> void:
		if menus:
			menus.toggle_jobs()
	)
	hud.swap_requested.connect(func() -> void:
		if GameState:
			var next_id := GameState.swap_protagonist()
			var pname := String(CityData.PROTAGONISTS.get(next_id, {}).get("name", next_id))
			GameState.notify("Switched Protagonist", "Now playing as %s" % pname, "info")
	)
	hud.pause_requested.connect(func() -> void:
		if menus:
			menus.toggle_pause()
	)
	hud.interact_requested.connect(func() -> void:
		if player:
			player.trigger_interact()
	)

	full_map.opened.connect(func() -> void:
		hud.set_map_open(true)
		if touch_controls:
			touch_controls.set_modal_blocked(true)
	)
	full_map.closed.connect(func() -> void:
		hud.set_map_open(false)
		if touch_controls:
			touch_controls.set_modal_blocked(menus.is_any_modal_open())
	)
	full_map.job_start_requested.connect(func(jtype: String) -> void:
		job_mgr.start_job(jtype)
	)
	full_map.job_cancel_requested.connect(func() -> void:
		job_mgr.cancel_job()
	)

	menus.play_requested.connect(_start_new_gameplay)
	menus.continue_requested.connect(_load_and_resume)
	menus.quit_to_menu_requested.connect(func() -> void:
		if menu_camera:
			menu_camera.make_current()
	)
	menus.mission_selected.connect(func(idx: int) -> void:
		mission_mgr.start_mission(idx)
	)
	menus.job_selected.connect(func(jtype: String) -> void:
		job_mgr.start_job(jtype)
	)

	# Wire TouchControls to Player & Vehicle/Radio
	touch_controls.jump_pressed.connect(func() -> void:
		if player:
			player.trigger_jump()
	)
	touch_controls.crouch_pressed.connect(func() -> void:
		if player:
			player.trigger_crouch()
	)
	touch_controls.interact_pressed.connect(func() -> void:
		if player:
			player.trigger_interact()
	)
	touch_controls.melee_pressed.connect(func() -> void:
		if player:
			player.trigger_melee()
	)
	touch_controls.aim_toggled.connect(func(active: bool) -> void:
		if player:
			player.trigger_aim(active)
	)
	touch_controls.shoot_changed.connect(func(held: bool) -> void:
		if player:
			player.trigger_shoot(held)
	)
	touch_controls.sprint_toggled.connect(func(active: bool) -> void:
		if player:
			player.trigger_sprint(active)
	)
	touch_controls.enter_vehicle_pressed.connect(func() -> void:
		if player and player.has_method("_try_toggle_vehicle"):
			player.call("_try_toggle_vehicle")
	)
	touch_controls.exit_vehicle_pressed.connect(func() -> void:
		if player:
			player.exit_vehicle()
	)
	touch_controls.weapon_next_pressed.connect(func() -> void:
		if GameState:
			GameState.cycle_weapon()
	)
	touch_controls.radio_pressed.connect(func() -> void:
		if radio_sys:
			radio_sys.cycle_station()
	)
	touch_controls.horn_pressed.connect(func() -> void:
		if GameState and is_instance_valid(GameState.current_vehicle):
			if GameState.current_vehicle.has_method("honk_horn"):
				GameState.current_vehicle.call("honk_horn")
	)


func _start_new_gameplay() -> void:
	_begin_simulation()
	if not mission_mgr.is_mission_active():
		mission_mgr.start_mission(0)
	GameState.notify("Welcome to Solara Bay", "Explore 11 districts, shops, vehicles & 10 missions!", "info")


func _load_and_resume() -> void:
	if SaveSystem.load_game():
		if is_instance_valid(player):
			player.respawn(GameState.player_pos)
			player.rotation.y = GameState.player_yaw
		_begin_simulation()
		GameState.notify("Save Loaded", "Welcome back to Solara Bay", "success")
	else:
		_start_new_gameplay()


func _begin_simulation() -> void:
	if GameState:
		GameState.set_game_mode(false, false)
	if player:
		player.activate_camera()
	if not _sim_started:
		_sim_started = true
		traffic_mgr.start_traffic()
		npc_mgr.start_population()
	if env_ctrl:
		env_ctrl.refresh_reflection_probes()


func _parse_cli_args() -> void:
	var all_args: Array[String] = []
	all_args.append_array(OS.get_cmdline_user_args())
	all_args.append_array(OS.get_cmdline_args())
	for arg in all_args:
		if arg.begins_with("--smoke-shot="):
			_shot_dir = arg.trim_prefix("--smoke-shot=")
			_shot_active = true
			_shot_step = 0
			_shot_timer = 0.0
			DirAccess.make_dir_recursive_absolute(_shot_dir)
			print("SMOKE_HARNESS_ENABLED dir=", _shot_dir)
			break


func _tick_screenshot_harness(_delta: float) -> void:
	_shot_timer += 1.0
	match _shot_step:
		0:
			if _shot_timer >= 2.0:
				_save_shot("01_main_menu.png")
				_shot_step = 1
				_shot_timer = 0.0
				menus.close_modal()
				_start_new_gameplay()
		1:
			if _shot_timer >= 2.0:
				_save_shot("02_downtown_player.png")
				_shot_step = 2
				_shot_timer = 0.0
				GameState.set_time(18.0)
				GameState.set_weather("rain")
				var veh := _find_vehicle_by_type("sports")
				if veh != null:
					player.enter_vehicle(veh)
					veh.set_lights(true)
		2:
			if _shot_timer >= 2.0:
				_save_shot("03_sunset_rain_driving.png")
				_shot_step = 3
				_shot_timer = 0.0
				player.exit_vehicle()
				GameState.set_time(15.2)
				GameState.set_weather("clear")
				player.global_position = Vector3(336.0, CityData.get_drive_height(336.0, 210.0), 210.0)
				player.rotation.y = -PI * 0.5
				GameState.sync_district_now()
		3:
			if _shot_timer >= 2.0:
				_save_shot("04_beach_boardwalk.png")
				_shot_step = 4
				_shot_timer = 0.0
				interiors_mgr.enter_shop_door("dealer", player)
		4:
			if _shot_timer >= 2.0:
				_save_shot("05_shop_interior.png")
				_shot_step = 5
				_shot_timer = 0.0
				interiors_mgr.exit_interior(player)
				GameState.touch_enabled = true
				GameState.emit_settings()
				player.global_position = Vector3(24.0, CityData.get_drive_height(24.0, 24.0), 24.0)
				player.rotation.y = 0.0
				GameState.sync_district_now()
				player.trigger_aim(true)
		5:
			if _shot_timer >= 2.0:
				_save_shot("06_touch_aim_downtown.png")
				_shot_step = 6
				_shot_timer = 0.0
				player.trigger_aim(false)
				full_map.open()
		6:
			if _shot_timer >= 2.0:
				_save_shot("07_full_map.png")
				_shot_active = false
				print("SMOKE_SCREENSHOTS_COMPLETE dir=", _shot_dir)
				get_tree().quit(0)


func _find_vehicle_by_type(vtype: String) -> Node:
	for v in get_tree().get_nodes_in_group("vehicles"):
		if is_instance_valid(v) and String(v.get("vehicle_type")) == vtype:
			return v
	return null


func _save_shot(filename: String) -> void:
	var tex := get_viewport().get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img != null:
		var path := _shot_dir.path_join(filename)
		var err := img.save_png(path)
		print("SAVED_SHOT: ", path, " err=", err, " size=", img.get_width(), "x", img.get_height())
