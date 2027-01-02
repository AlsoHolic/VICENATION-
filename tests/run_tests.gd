extends Node

## Headless verification & automated integration test suite for VICE NATION.
## Run via: godot4 --headless --path /home/antigravity/VICENATION- res://tests/TestRunner.tscn

var _failures: Array[String] = []
var _passes: int = 0


func _ready() -> void:
	call_deferred("_run_all")


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
		print("[PASS] ", label)
	else:
		_failures.append(label)
		push_error("[FAIL] " + label)


func _run_all() -> void:
	var tree := get_tree()
	await tree.process_frame
	print("=== VICE NATION AUTOMATED TEST SUITE ===")

	# 1. Core Data & Anti-Trademark Check
	_assert(CityData != null, "CityData autoload mounted")
	_assert(GameState != null, "GameState autoload mounted")
	_assert(ProcAssets != null, "ProcAssets autoload mounted")
	_assert(ObjectPool != null, "ObjectPool autoload mounted")
	_assert(SaveSystem != null, "SaveSystem autoload mounted")
	_assert(CityData.DISTRICTS.size() == 11, "All 11 Solara Bay districts defined")
	_assert(CityData.SHOPS.size() >= 8 and CityData.get_shop("petrol_station").size() > 0, "All 8+ shops (incl. petrol station & safehouse) defined")
	_assert(CityData.VEHICLE_SPECS.has("sedan") and CityData.VEHICLE_SPECS.has("sports") and CityData.VEHICLE_SPECS.has("truck") and CityData.VEHICLE_SPECS.has("bike") and CityData.VEHICLE_SPECS.has("boat"), "All 5+ required vehicle classes defined")
	_assert(CityData.PROTAGONISTS.has("rafe") and CityData.PROTAGONISTS.has("cami"), "2 original protagonists defined")

	var forbidden := ["vice city", "rockstar", "los santos", "liberty city", "tommy vercetti", "trevor philips", "michael de santa", "cj"]
	var raw_city := JSON.stringify(CityData.DISTRICTS).to_lower() + JSON.stringify(CityData.SHOPS).to_lower() + JSON.stringify(CityData.PROTAGONISTS).to_lower()
	var clean_ip := true
	for bad in forbidden:
		if raw_city.contains(bad):
			clean_ip = false
	_assert(clean_ip, "100% original IP names (zero GTA/Rockstar terms)")

	# 2. Terrain, Bridges, Ocean, Swamps
	_assert(not is_nan(CityData.get_ground_height(0.0, 0.0)), "Downtown terrain valid (no NaN)")
	_assert(CityData.is_water(440.0, 0.0), "Eastern ocean is navigable water")
	_assert(not CityData.is_water(80.0, 580.0), "Harbor Bridge deck is dry/drivable over water")
	_assert(CityData.is_water_channel(80.0, 580.0), "Harbor Bridge spans water channel underneath")
	_assert(CityData.get_bridge_height(80.0, 580.0) > 3.5, "Harbor Bridge arches above water")
	_assert(CityData.get_district(-480.0, 470.0)["id"] == "swamps", "Mangrove Swamps district detected")
	_assert(CityData.get_district(50.0, 725.0)["id"] == "outer_cay", "Outer Cay island district detected")

	# 3. Procedural Assets & CC0 Audio WAV
	var mat := ProcAssets.get_material("road_asphalt")
	_assert(mat != null, "Asphalt PBR material generated")
	ProcAssets.set_road_wetness(1.0)
	_assert(mat.roughness < 0.25, "Wet roads reduce asphalt roughness cleanly")
	ProcAssets.set_road_wetness(0.0)
	var radio0 := ProcAssets.get_radio_stream(0)
	_assert(radio0 != null and radio0.data.size() > 1000, "CC0 Radio WAV loop 0 generated")

	# 4. Instantiate Full Main Scene & Verify All 9 Systems
	var main_packed := load("res://scenes/Main.tscn") as PackedScene
	_assert(main_packed != null, "Main.tscn loads cleanly")
	var main_node := main_packed.instantiate()
	tree.root.add_child(main_node)
	await tree.process_frame
	await tree.process_frame

	var bldg_fac := main_node.get_node_or_null("BuildingFactory")
	_assert(bldg_fac != null and int(bldg_fac.call("get_building_count")) >= 70, "BuildingFactory generated 70+ buildings")

	var interiors := main_node.get_node_or_null("InteriorsManager")
	_assert(interiors != null and not (interiors.call("get_nearest_portal", Vector3(56.0, 0.0, -30.0)) as Dictionary).is_empty(), "Interiors portal detected at Solara Threads")

	# Test interior enter & exit
	var p_node := main_node.get_node_or_null("Player") as Node3D
	_assert(p_node != null, "Player instantiated")
	_assert(bool(interiors.call("enter_shop_door", "clothing", p_node)) and GameState.in_interior, "Player can enter Clothing Shop interior")
	_assert(bool(interiors.call("exit_interior", p_node)) and not GameState.in_interior, "Player exits interior back to Solara Bay")

	# 5. Shop System, Money, Barber, Inventory, Dealership, Safehouse
	var shop_sys := main_node.get_node_or_null("ShopSystem")
	_assert(shop_sys != null, "ShopSystem active")
	GameState.reset_new_game()
	var start_cash := GameState.money
	var res1: Dictionary = shop_sys.call("buy_item", "clothing", "street")
	_assert(bool(res1.get("ok", false)) and GameState.money < start_cash and GameState.outfit_id == "street", "Clothing shop deducts money & equips outfit")
	var res2: Dictionary = shop_sys.call("buy_item", "guns", "smg")
	_assert(bool(res2.get("ok", false)) and GameState.owned_weapons.has("smg"), "Gun shop buys & unlocks SMG")
	var res3: Dictionary = shop_sys.call("buy_item", "barber", "style_swept")
	_assert(bool(res3.get("ok", false)) and GameState.hair_style == "Swept", "Barber changes player hairstyle")
	var res4: Dictionary = shop_sys.call("buy_item", "market", "medkit")
	_assert(bool(res4.get("ok", false)) and int(GameState.inventory["medkit"]) >= 2, "Market adds medkit to inventory")
	var res_poor: Dictionary = shop_sys.call("buy_item", "dealer", "sports")
	_assert(not bool(res_poor.get("ok", false)), "Car dealer enforces insufficient funds ($10.7k < $12k)")
	GameState.add_money(3000)
	var res5: Dictionary = shop_sys.call("buy_item", "dealer", "sports")
	_assert(bool(res5.get("ok", false)) and GameState.owned_vehicles.has("sports"), "Car dealer sells & spawns sports car")
	var res6: Dictionary = shop_sys.call("buy_item", "safehouse", "swap_protagonist")
	_assert(bool(res6.get("ok", false)) and GameState.protagonist_id == "cami", "Safehouse swaps protagonist Rafe -> Cami")

	# 6. Missions (10) & Side Jobs (3)
	var mission_mgr := main_node.get_node_or_null("MissionManager")
	_assert(mission_mgr != null and int(mission_mgr.call("get_mission_count")) == 10, "All 10 story missions defined")
	_assert(bool(mission_mgr.call("start_mission", 0)), "Mission 1 starts cleanly")
	mission_mgr.call("complete_mission", 500)
	_assert(GameState.missions_completed >= 1, "Mission completion awards cash & advances progress")

	var job_mgr := main_node.get_node_or_null("JobManager")
	_assert(job_mgr != null and (job_mgr.call("get_job_catalog") as Array).size() == 3, "All 3 side jobs (Delivery, Taxi, Racing) defined")
	for jt in ["delivery", "taxi", "racing"]:
		_assert(bool(job_mgr.call("start_job", jt)), "Side job starts: %s" % jt)
		job_mgr.call("cancel_job")

	# 7. Start Gameplay, Starter Vehicles, Boats, Traffic, NPCs & Wanted System
	main_node.call("_start_new_gameplay")
	await tree.process_frame
	await tree.process_frame
	_assert(tree.get_nodes_in_group("vehicles").size() >= 6, "Vehicles spawned in Solara Bay")
	_assert(tree.get_nodes_in_group("boats").size() >= 2, "Boats moored at Marina & Beach")
	_assert(not GameState.in_menu, "Gameplay started out of Main Menu cleanly")

	var wanted := main_node.get_node_or_null("WantedSystem")
	_assert(wanted != null, "WantedSystem active")
	wanted.call("report_crime", "cop_kill", Vector3(24.0, 0.0, 24.0))
	_assert(GameState.wanted_stars >= 3, "Crime escalates wanted stars (3+ stars on cop_kill)")
	wanted.call("clear_wanted")
	_assert(GameState.wanted_stars == 0, "Wanted stars clear cleanly")

	# 8. Save/Load Roundtrip
	GameState.money = 43210
	_assert(SaveSystem.save_game(), "SaveSystem saves JSON")
	GameState.money = 0
	_assert(SaveSystem.load_game() and GameState.money == 43210, "SaveSystem restores saved money & state")

	var traf := main_node.get_node_or_null("TrafficManager")
	var npcs := main_node.get_node_or_null("NpcManager")
	_assert(traf != null and int(traf.call("get_active_count")) >= 6, "TrafficManager active vehicles spawned")
	_assert(npcs != null and int(npcs.call("get_active_npc_count")) >= 10, "NpcManager pedestrians & gangs active")

	# 9. Regression Checks: Interior District/Save Coords, Garage Refusal, Instant Time Lighting & Pooled Rebuild
	GameState.sync_district_now()
	p_node.global_position = Vector3(56.0, CityData.get_drive_height(56.0, -30.0), -30.0)
	GameState.sync_district_now()
	_assert(GameState.current_district.get("id", "") == "downtown", "Downtown exterior district synced before interior entry")
	_assert(bool(interiors.call("enter_shop_door", "clothing", p_node)), "Enter clothing shop preserves exterior position")
	GameState.sync_district_now()
	_assert(GameState.current_district.get("id", "") == "downtown" and GameState.get_world_player_pos().x < 500.0, "Interior room x>=2200 does not leak Coral Beach district or coords")
	_assert(bool(interiors.call("exit_interior", p_node)) and not GameState.in_interior, "Clean exit back to exterior street")

	_assert(bool(interiors.call("enter_shop_door", "safehouse", p_node)), "Enter safehouse for save coord regression check")
	var sh_save := GameState.to_save_dict()
	var sh_arr: Array = sh_save.get("player_pos", [])
	_assert(sh_arr.size() >= 3 and float(sh_arr[0]) < 500.0, "Saving inside Safehouse persists exterior coordinates (not x>=2200)")
	_assert(bool(interiors.call("exit_interior", p_node)), "Exit safehouse after save check")

	p_node.global_position = Vector3(-480.0, CityData.get_drive_height(-480.0, 470.0), 470.0)
	GameState.sync_district_now()
	var prev_veh_ref := GameState.active_vehicle_ref
	GameState.active_vehicle_ref = null
	GameState.current_vehicle = null
	var cash_before_garage := GameState.money
	var res_no_car: Dictionary = shop_sys.call("buy_item", "garage", "repair_full")
	_assert(not bool(res_no_car.get("ok", false)) and GameState.money == cash_before_garage, "Garage refuses service without charging cash when no player car is nearby")
	GameState.active_vehicle_ref = prev_veh_ref

	var env_ctrl := main_node.get_node_or_null("EnvironmentController")
	_assert(env_ctrl != null, "EnvironmentController active")
	if env_ctrl != null:
		GameState.set_time(23.0)
		var night_col: Color = env_ctrl.sun_light.light_color
		GameState.set_time(12.0)
		var noon_energy: float = env_ctrl.sun_light.light_energy
		_assert(night_col.b > night_col.r and noon_energy > 0.9, "set_time updates sun/moon directional lighting immediately")

	for q in ["Low", "Medium", "High", "Ultra"]:
		GameState.set_quality(q)
	GameState.set_quality("Medium")
	_assert(GameState.quality_preset == "Medium", "Quality presets Low/Medium/High/Ultra switch cleanly")

	# Clean up test save
	SaveSystem.delete_save()
	main_node.queue_free()
	await tree.process_frame

	# 10. Auto-discover and run all unit suites in res://tests/unit/test_*.gd
	var unit_dir := DirAccess.open("res://tests/unit")
	if unit_dir != null:
		var files: Array[String] = []
		unit_dir.list_dir_begin()
		var fname := unit_dir.get_next()
		while not fname.is_empty():
			if not unit_dir.current_is_dir() and fname.begins_with("test_") and fname.ends_with(".gd"):
				files.append(fname)
			fname = unit_dir.get_next()
		unit_dir.list_dir_end()
		files.sort()
		for uf in files:
			var spath := "res://tests/unit/" + uf
			print("--- Unit Suite: %s ---" % spath)
			var scr := load(spath) as Script
			if scr == null:
				_assert(false, "Failed to load unit suite: " + spath)
				continue
			var inst: Object = scr.new()
			if inst is Node:
				tree.root.add_child(inst as Node)
			if inst.has_method("run_suite"):
				await inst.call("run_suite", self)
			else:
				_assert(false, "Unit suite missing run_suite(ctx): " + spath)
			if inst is Node:
				(inst as Node).queue_free()
				await tree.process_frame

	if ProcAssets and ProcAssets.has_method("stop_all_sfx"):
		ProcAssets.stop_all_sfx()
	await tree.process_frame
	await tree.process_frame

	print("=== RESULT: %d PASSED, %d FAILED ===" % [_passes, _failures.size()])
	for f in _failures:
		print("  FAILED: ", f)
	tree.quit(0 if _failures.is_empty() else 1)


func assert_true(cond: bool, label: String) -> void:
	_assert(cond, label)


func assert_eq(a: Variant, b: Variant, label: String) -> void:
	_assert(a == b, "%s (got=%s expected=%s)" % [label, str(a), str(b)])


func assert_ne(a: Variant, b: Variant, label: String) -> void:
	_assert(a != b, "%s (unexpected=%s)" % [label, str(a)])


func assert_approx(a: float, b: float, eps: float, label: String) -> void:
	_assert(absf(a - b) <= eps, "%s (got=%f expected=%f)" % [label, a, b])
