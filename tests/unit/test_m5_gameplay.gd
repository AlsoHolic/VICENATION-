extends RefCounted

## M5 unit tests: petrol station refueling, anti-exploit guards, witness checks,
## safe offroad missions/jobs, world mission portals, magazine reload, and Ambience beds.


func run_suite(runner: Node) -> void:
	var prev_menu := GameState.in_menu
	var prev_paused := GameState.is_paused
	var prev_money := GameState.money
	var prev_int := GameState.in_interior
	var prev_ext := GameState.exterior_pos
	var prev_owned_v := GameState.owned_vehicles.duplicate()
	var prev_owned_w := GameState.owned_weapons.duplicate()
	var prev_wpn := GameState.active_weapon
	var prev_mag: Dictionary = GameState.mag_ammo_by_weapon.duplicate(true)
	var prev_ammo: Dictionary = GameState.ammo_by_weapon.duplicate(true)

	GameState.set_game_mode(false, false)
	GameState.money = 10000

	# 1. ShopSystem petrol station + anti-exploit checks
	var ss := ShopSystem.new()
	runner.add_child(ss)
	var prev_av := GameState.active_vehicle_ref
	var prev_cv := GameState.current_vehicle
	var mock_veh := VehicleController.new()
	mock_veh.vehicle_type = "sedan"
	mock_veh.fuel_cap = 100.0
	mock_veh.fuel = 40.0
	mock_veh.has_turbo = false
	runner.add_child(mock_veh)
	mock_veh.fuel_cap = 100.0
	mock_veh.fuel = 40.0
	mock_veh.has_turbo = false
	GameState.current_vehicle = mock_veh
	GameState.active_vehicle_ref = mock_veh

	var ref_res: Dictionary = ss.buy_item("petrol_station", "refuel_full")
	runner.assert_true(bool(ref_res.get("ok", false)), "M5: Petrol station refuels low vehicle")
	runner.assert_approx(mock_veh.fuel, 100.0, 0.1, "M5: Petrol station fills tank to 100%")

	var cash_before_full := GameState.money
	var full_res: Dictionary = ss.buy_item("petrol_station", "refuel_full")
	runner.assert_true(not bool(full_res.get("ok", false)) and GameState.money == cash_before_full, "M5: Petrol station refuses full tank without charging")

	var drink_res: Dictionary = ss.buy_item("petrol_station", "energy_drink")
	runner.assert_true(bool(drink_res.get("ok", false)), "M5: Petrol station sells energy drink")

	# Dealer duplicate ownership re-delivery is free
	GameState.owned_vehicles = ["sedan"]
	var cash_before_dup := GameState.money
	var dup_res: Dictionary = ss.buy_item("dealer", "sedan")
	runner.assert_true(bool(dup_res.get("ok", false)) and GameState.money == cash_before_dup, "M5: Dealer delivers already-owned vehicle for free")

	# Gun shop charges discounted ammo fee when firearm already owned
	GameState.owned_weapons = ["fists", "rifle"]
	var cash_before_gun := GameState.money
	var gun_res: Dictionary = ss.buy_item("guns", "rifle")
	runner.assert_true(bool(gun_res.get("ok", false)) and (cash_before_gun - GameState.money) <= 220, "M5: Gun shop discounts ammo purchase for owned weapon")

	# Garage refuses duplicate turbo without charging
	mock_veh.has_turbo = true
	var cash_before_turbo := GameState.money
	var turbo_res: Dictionary = ss.buy_item("garage", "turbo_tune")
	runner.assert_true(not bool(turbo_res.get("ok", false)) and GameState.money == cash_before_turbo, "M5: Garage blocks duplicate turbo install")

	GameState.current_vehicle = prev_cv
	GameState.active_vehicle_ref = prev_av
	mock_veh.free()
	ss.free()

	# 2. WantedSystem uses exterior world pos when indoors
	var ws := WantedSystem.new()
	runner.add_child(ws)
	GameState.in_interior = true
	GameState.exterior_pos = Vector3(40.0, 0.0, 40.0)
	var wp := ws._get_player_pos()
	runner.assert_true(wp.x < 100.0, "M5: WantedSystem resolves exterior coords while indoors")
	ws.free()
	GameState.in_interior = false

	# 3. MissionManager safe offroad coords & portal positions
	var mm := MissionManager.new()
	runner.add_child(mm)
	var all_portals_ok := true
	for i in range(10):
		var p := mm.get_portal_pos(i)
		if is_nan(p.x) or is_nan(p.z):
			all_portals_ok = false
	runner.assert_true(all_portals_ok, "M5: MissionManager defines valid world portals for all 10 missions")
	var m8_pos := mm.get_portal_pos(7)
	runner.assert_true(CityData.distance_to_nearest_road(m8_pos.x, m8_pos.z) >= 8.0, "M5: M8 portal sits safely off road centerline")
	var m10_pos := mm.get_portal_pos(9)
	runner.assert_true(CityData.distance_to_nearest_road(m10_pos.x, m10_pos.z) >= 8.0, "M5: M10 portal sits safely off road centerline")
	runner.assert_true(not mm._is_player_in_sports_car(), "M5: M6 sports car check rejects on-foot player")
	mm.free()

	# 4. ProjectilePool witness ignores mission enemies
	var pp := ProjectilePool.new()
	runner.add_child(pp)
	var enemy_dummy := Node3D.new()
	enemy_dummy.add_to_group("npcs")
	enemy_dummy.add_to_group("mission_enemies")
	enemy_dummy.set_meta("mission_enemy", true)
	runner.add_child(enemy_dummy)
	enemy_dummy.global_position = Vector3(10.0, 0.0, 10.0)
	runner.assert_true(not pp._has_gunshot_witness(Vector3(10.0, 0.0, 10.0), runner.get_tree()), "M5: Mission enemy does not count as civilian gunshot witness")
	enemy_dummy.free()
	pp.free()

	# 5. Player magazine reload fills mag from reserve
	var player_scene := load("res://scenes/player/Player.tscn") as PackedScene
	runner.assert_true(player_scene != null, "M5: Player.tscn loads cleanly")
	if player_scene != null:
		var p := player_scene.instantiate()
		runner.add_child(p)
		GameState.owned_weapons = ["fists", "pistol"]
		GameState.equip_weapon("pistol")
		GameState.ammo_by_weapon["pistol"] = 36
		GameState.mag_ammo_by_weapon["pistol"] = 3
		p.call("_try_reload")
		runner.assert_eq(int(GameState.mag_ammo_by_weapon["pistol"]), 12, "M5: Reload tops up pistol magazine from reserve")
		p.free()

	# Restore GameState
	GameState.money = prev_money
	GameState.in_interior = prev_int
	GameState.exterior_pos = prev_ext
	GameState.owned_vehicles = prev_owned_v
	GameState.owned_weapons = prev_owned_w
	GameState.equip_weapon(prev_wpn)
	GameState.mag_ammo_by_weapon = prev_mag
	GameState.ammo_by_weapon = prev_ammo
	GameState.set_game_mode(prev_menu, prev_paused)
