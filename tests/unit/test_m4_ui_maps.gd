extends RefCounted

## M4 unit tests: single-owner UI signals, TouchControls zones/scaling/buttons,
## HUD reticle/toast/banner rules, Minimap/FullMap canonical rendering, and Menus.


func run_suite(runner: Node) -> void:
	var prev_menu := GameState.in_menu
	var prev_paused := GameState.is_paused
	var prev_touch := GameState.touch_enabled
	var prev_interior := GameState.in_interior
	var prev_aim := GameState.is_aiming
	var prev_wpn := GameState.active_weapon
	var prev_owned := GameState.owned_weapons.duplicate()

	GameState.set_game_mode(false, false)
	GameState.touch_enabled = true
	GameState.owned_weapons = ["fists", "pistol", "smg"]
	GameState.equip_weapon("pistol")

	# 1. TouchControls: single-owner next_weapon, disjoint zones, compact layout, extra buttons, toggle sync
	var tc := TouchControls.new()
	runner.add_child(tc)
	tc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tc.size = Vector2(960, 540)
	tc._rebuild_layout()
	var wpn_sig_count := [0]
	tc.weapon_next_pressed.connect(func() -> void: wpn_sig_count[0] += 1)
	tc._on_button_pressed("next_weapon")
	runner.assert_eq(wpn_sig_count[0], 1, "M4: TouchControls emits weapon_next_pressed once")
	runner.assert_eq(GameState.active_weapon, "pistol", "M4: TouchControls does not double-cycle active_weapon directly")

	# Verify reload/heal/cam buttons exist on foot
	var on_foot_ids: Array[String] = []
	for b in tc.get_buttons():
		on_foot_ids.append(String(b["id"]))
	for req_id in ["shoot", "aim", "jump", "fight", "crouch", "run", "use", "enter_car", "next_weapon", "reload", "heal", "cam"]:
		runner.assert_true(on_foot_ids.has(req_id), "M4: TouchControls on-foot has button %s" % req_id)

	# Verify joystick and camera zones are strictly disjoint across grid
	var overlap_found := false
	for gy in range(0, 540, 27):
		for gx in range(0, 960, 48):
			var pt := Vector2(float(gx), float(gy))
			if tc._is_in_joystick_zone(pt) and tc._is_in_camera_zone(pt):
				overlap_found = true
	runner.assert_true(not overlap_found, "M4: TouchControls joystick and camera zones never overlap")

	# Verify buttons stay strictly inside compact 800x480 bounds
	tc.size = Vector2(800, 480)
	tc._rebuild_layout()
	var all_inside := true
	for b in tc.get_buttons():
		var c: Vector2 = b["center"]
		var r: float = float(b["r"])
		if c.x - r < 0.0 or c.x + r > 800.0 or c.y - r < 0.0 or c.y + r > 480.0:
			all_inside = false
	runner.assert_true(all_inside, "M4: TouchControls on-foot buttons fit inside 800x480")

	tc.sync_toggles(true, true, true)
	runner.assert_true(tc.aim_active and tc.sprint_active and tc.crouch_active, "M4: sync_toggles updates aim/sprint/crouch")

	# Vehicle buttons include lights and cam
	GameState.in_vehicle = true
	tc._rebuild_layout()
	var veh_ids: Array[String] = []
	for b in tc.get_buttons():
		veh_ids.append(String(b["id"]))
	runner.assert_true(veh_ids.has("lights") and veh_ids.has("cam") and veh_ids.has("steer_right"), "M4: TouchControls vehicle layout includes lights/cam/steer")
	GameState.in_vehicle = false
	tc.free()

	# 2. HUD: reticle gated to is_aiming, toast cap = 2, district banner suppressed indoors, mobile prompt cleaned
	var hud := GameHUD.new()
	runner.add_child(hud)
	GameState.is_aiming = false
	hud._sync_visibility()
	runner.assert_true(not hud._reticle.visible, "M4: HUD reticle hidden when not aiming")
	GameState.is_aiming = true
	hud._sync_visibility()
	runner.assert_true(hud._reticle.visible, "M4: HUD reticle visible when aiming with gun")

	hud.show_toast("T1", "body", "info")
	hud.show_toast("T2", "body", "info")
	hud.show_toast("T3", "body", "info")
	runner.assert_eq(hud._toast_vbox.get_child_count(), 2, "M4: HUD toast stack capped at 2")

	hud._initialized_district_banner = true
	GameState.in_interior = true
	hud._district_banner.visible = false
	hud._on_district_changed(CityData.get_district_by_id("downtown"))
	runner.assert_true(not hud._district_banner.visible, "M4: HUD district banner suppressed indoors")
	GameState.in_interior = false

	GameState.touch_enabled = true
	hud.set_prompt("[E] Enter Solara Fuel")
	runner.assert_true(not hud._interact_btn.text.begins_with("[E]"), "M4: HUD prompt strips [E] on touch mode")
	hud.free()

	# 3. Minimap: petrol station glyph exists & map texture valid
	var mm := MinimapWidget.new()
	runner.add_child(mm)
	runner.assert_eq(mm._shop_glyph("petrol_station"), "P", "M4: Minimap has petrol_station glyph P")
	runner.assert_true(MinimapWidget.get_world_map_texture() != null, "M4: Minimap baked world texture valid")
	mm.free()

	# 4. FullMap: single-owner job_start_requested
	var fm := FullMapOverlay.new()
	runner.add_child(fm)
	var job_sig := [""]
	fm.job_start_requested.connect(func(jt: String) -> void: job_sig[0] = jt)
	fm._start_side_job("delivery")
	runner.assert_eq(job_sig[0], "delivery", "M4: FullMap emits job_start_requested cleanly")
	fm.free()

	# 5. Menus: 6 audio sliders, camera toggle, single-owner continue/mission/job signals
	var menus := GameMenus.new()
	runner.add_child(menus)
	runner.assert_true(menus._amb_slider != null and menus._veh_slider != null and menus._ui_slider != null, "M4: Menus has Ambience/Vehicle/UI sliders")
	runner.assert_true(menus._pause_cam_btn != null, "M4: Menus has Camera Mode toggle button")
	var cont_cnt := [0]
	menus.continue_requested.connect(func() -> void: cont_cnt[0] += 1)
	menus._on_main_continue_pressed()
	runner.assert_eq(cont_cnt[0], 1, "M4: Menus continue emits signal once")
	menus.free()

	# Restore GameState
	GameState.owned_weapons = prev_owned
	GameState.equip_weapon(prev_wpn)
	GameState.is_aiming = prev_aim
	GameState.in_interior = prev_interior
	GameState.touch_enabled = prev_touch
	GameState.set_game_mode(prev_menu, prev_paused)
