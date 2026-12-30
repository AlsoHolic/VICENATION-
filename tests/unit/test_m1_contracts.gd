extends RefCounted

## Unit & contract verification tests for Milestone 1b (CityData, GameState, SaveSystem, Audio buses).


func run_suite(ctx: Object) -> void:
	# 1. Canonical CityData spatial contracts
	ctx.assert_true(CityData.BOARDWALK_RECT.size.x == 10.0 and CityData.OCEAN_PIER_RECT.size.x >= 70.0, "M1b: canonical boardwalk & ocean pier rects defined")
	ctx.assert_true(CityData.PORT_DOCK_RECTS.size() == 3, "M1b: 3 port cargo dock rects defined")
	ctx.assert_true(CityData.PARKS.size() >= 4 and CityData.PARKING_LOTS.size() >= 4, "M1b: parks & parking lots defined")
	ctx.assert_true(CityData.OUTER_CAY_ROADS.size() == 3 and CityData.SECONDARY_ROADS.size() >= 4, "M1b: Outer Cay & secondary roads defined")

	# Outer Cay road flatness (zero terrain poking above 0.84m deck)
	var cay_h := CityData.get_ground_height(0.0, 758.0)
	ctx.assert_approx(cay_h, 0.8, 0.02, "M1b: Outer Cay road corridor graded flat at y=0.80")

	# 2. Expanded Vehicles, Shops, Petrol Station, Hair Colors, Outfits
	for vt in ["sedan", "sports", "suv", "truck", "van", "delivery", "bus", "bike", "boat", "taxi", "police", "swat_suv"]:
		ctx.assert_true(CityData.VEHICLE_SPECS.has(vt) and CityData.VEHICLES.has(vt), "M1b: vehicle spec present: " + vt)

	var ps := CityData.get_shop("petrol_station")
	ctx.assert_true(not ps.is_empty() and String(ps.get("category", "")) == "petrol_station", "M1b: Solara Fuel & Mart petrol station defined")
	var layout := CityData.get_shop_layout("dealer")
	var sp: Vector3 = layout.get("interior_spawn", Vector3.ZERO)
	var ep: Vector3 = layout.get("exit_pos", Vector3.ZERO)
	ctx.assert_true(sp.distance_to(ep) >= 3.2, "M1b: shop interior spawn/exit separated >= 3.2m")

	var barber := CityData.get_shop("barber")
	var hair_items := 0
	for it in barber.get("items", []):
		if (it as Dictionary).has("hair_color"):
			hair_items += 1
	ctx.assert_eq(hair_items, 6, "M1b: barber exposes all 6 CityData.HAIR_COLORS")

	for oid in CityData.OUTFITS.keys():
		var od: Dictionary = CityData.OUTFITS[oid]
		ctx.assert_true(od.has("top_style") and od.has("bottom_style") and od.has("shoe_style"), "M1b: outfit has garment style metadata: " + String(oid))

	# 3. Building Footprint Registry & A* Road Routing & Off-road helper
	CityData.clear_building_footprints()
	CityData.register_building_footprints([
		{"id": "test_tower", "center": Vector3(0.0, 0.0, 0.0), "size": Vector3(20.0, 40.0, 20.0), "yaw": 0.0, "district": "downtown", "kind": "tower"}
	])
	ctx.assert_eq(CityData.get_building_footprints().size(), 1, "M1b: building footprints registry stores records")
	ctx.assert_true(CityData.is_point_in_building(5.0, -5.0, 0.0), "M1b: is_point_in_building hits inside tower")
	ctx.assert_true(not CityData.is_point_in_building(40.0, 40.0, 0.0), "M1b: is_point_in_building misses clear plaza")
	CityData.clear_building_footprints()

	var path := CityData.compute_road_path(Vector2(-300.0, -300.0), Vector2(260.0, 460.0))
	ctx.assert_true(path.size() >= 4, "M1b: A* road path connects NW suburbs to SE marina")
	var safe_p := CityData.get_safe_offroad_pos(80.0, -120.0, 10.5)
	ctx.assert_true(CityData.distance_to_nearest_road(safe_p.x, safe_p.z) >= 10.4, "M1b: get_safe_offroad_pos clears intersection centerline")

	# 4. GameState reset contract & armor=0 default
	GameState.armor = 75.0
	GameState.in_interior = true
	GameState.active_shop_id = "guns"
	GameState.reset_new_game()
	ctx.assert_approx(GameState.armor, 0.0, 0.01, "M1b: reset_new_game resets armor to 0.0 (no protruding chest bib)")
	ctx.assert_true(not GameState.in_interior and GameState.active_shop_id.is_empty(), "M1b: reset_new_game clears interior flags")
	ctx.assert_true(GameState.get_world_player_pos().distance_to(CityData.SPAWN_POS) < 0.1, "M1b: reset_new_game restores exterior_pos to SPAWN_POS")

	# 5. Full Save/Load Roundtrip + Corrupt JSON Guard + settings.cfg
	var old_save := SaveSystem.custom_save_path
	var old_set := SaveSystem.custom_settings_path
	SaveSystem.custom_save_path = "user://test_m1b_save.json"
	SaveSystem.custom_settings_path = "user://test_m1b_settings.cfg"

	GameState.money = 54321
	GameState.owned_weapons = ["fists", "pistol", "rifle"]
	GameState.ammo_by_weapon["rifle"] = 90
	GameState.mag_ammo_by_weapon["rifle"] = 18
	GameState.vehicle_meta = {"sports": {"turbo": true, "paint": "d96b52", "fuel": 64.0}}
	GameState.radio_station = 2
	GameState.camera_mode = "first_person"
	GameState.ambience_volume = 0.55
	GameState.vehicle_volume = 0.65
	GameState.ui_volume = 0.45
	GameState.active_mission_stage = 3
	ctx.assert_true(SaveSystem.save_game(), "M1b: SaveSystem v2 saves JSON + settings.cfg")

	GameState.money = 1
	GameState.radio_station = 0
	GameState.camera_mode = "third_person"
	GameState.vehicle_meta = {}
	GameState.mag_ammo_by_weapon["rifle"] = 0
	GameState.active_mission_stage = 0
	ctx.assert_true(SaveSystem.load_game(), "M1b: SaveSystem v2 loads JSON cleanly")
	ctx.assert_eq(GameState.money, 54321, "M1b: restored money")
	ctx.assert_eq(GameState.mag_ammo_by_weapon["rifle"], 18, "M1b: restored mag ammo")
	ctx.assert_eq(GameState.radio_station, 2, "M1b: restored radio station")
	ctx.assert_eq(GameState.camera_mode, "first_person", "M1b: restored camera_mode")
	ctx.assert_eq(GameState.active_mission_stage, 3, "M1b: restored mission stage")
	ctx.assert_true(bool(GameState.vehicle_meta.get("sports", {}).get("turbo", false)), "M1b: restored vehicle_meta turbo flag")
	ctx.assert_approx(GameState.ambience_volume, 0.55, 0.01, "M1b: restored ambience_volume")

	# Corrupt JSON recovery test
	var cf := FileAccess.open("user://test_m1b_save.json", FileAccess.WRITE)
	if cf != null:
		cf.store_string("{corrupt json!!!")
		cf.close()
	var prev_money := GameState.money
	ctx.assert_true(not SaveSystem.load_game() and GameState.money == prev_money, "M1b: corrupt save JSON rejected without mutating state")

	# Cleanup temporary save/settings files
	SaveSystem.delete_save()
	var abs_set := ProjectSettings.globalize_path("user://test_m1b_settings.cfg")
	if FileAccess.file_exists("user://test_m1b_settings.cfg"):
		DirAccess.remove_absolute(abs_set)
	SaveSystem.custom_save_path = old_save
	SaveSystem.custom_settings_path = old_set
	GameState.reset_new_game()
