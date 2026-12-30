extends Node

## M3 HumanRig (outfits, head toggle, gestures, shared materials),
## VehicleMeshFactory (all 12 classes), VehicleController (pool reuse, indicators,
## refuel, camera profiles, lean basis), TrafficManager & NPC AI unit tests.

func run_suite(ctx: Node) -> void:
	# 1. HumanRig outfits, FP head visibility, one-shot gestures, shared materials
	var rig := HumanRig.new()
	add_child(rig)
	rig.setup_character("rafe", "exec", "Fade", Color("#1d1612"))
	rig.set_head_visible(false)
	ctx.assert_true(not (rig._attachments["Head"] as Node3D).visible, "M3: set_head_visible(false) hides Head attachment")
	rig.set_head_visible(true)
	ctx.assert_true((rig._attachments["Head"] as Node3D).visible, "M3: set_head_visible(true) restores Head attachment")
	rig.play_one_shot_action("use_phone", 0.6)
	rig.update_pose(0.05, "idle", 0.0, 0.0, "fists")
	rig.setup_character("cami", "athletic", "Bob", Color("#2a1e18"))
	var rig2 := HumanRig.new()
	add_child(rig2)
	rig2.setup_character("npc", "coastal")
	ctx.assert_true(rig._mat_sclera == rig2._mat_sclera, "M3: HumanRig shares static palette material across NPCs")
	rig.queue_free()
	rig2.queue_free()

	# 2. All 12 vehicle classes build visuals & camera profiles cleanly
	for vtype in ["sedan", "sports", "suv", "truck", "van", "delivery", "bus", "bike", "boat", "taxi", "police", "swat_suv"]:
		var vis := VehicleMeshFactory.build_vehicle_visual(vtype, Color("#3a7bd5"))
		ctx.assert_true(vis.has("root") and vis["root"] is Node3D, "M3: VehicleMeshFactory builds " + vtype)
		(vis["root"] as Node3D).queue_free()

	# 3. VehicleController pool reuse, refuel, indicator, camera profile, driver lean
	var vc := VehicleController.new()
	add_child(vc)
	vc.setup("suv", Color("#2d6f74"))
	var old_child_count := vc.get_child_count()
	vc.fuel = 20.0
	vc.refuel(55.0)
	ctx.assert_approx(vc.fuel, 75.0, 0.01, "M3: VehicleController.refuel adds fuel cleanly")
	vc.set_indicator(1)
	var prof := vc.get_camera_profile()
	ctx.assert_true(float(prof.get("dist", 0.0)) >= 6.0, "M3: VehicleController returns camera profile")
	vc.reset_for_pool("suv", Color("#c86048"))
	ctx.assert_eq(vc.get_child_count(), old_child_count, "M3: reset_for_pool reuses matching visual tree")
	vc.setup("bus", Color("#2e66a8"))
	ctx.assert_true(float(vc.get_camera_profile()["dist"]) >= 11.0, "M3: bus camera profile pulls back >= 11m")
	vc.queue_free()

	# 4. TrafficManager includes new vehicle types in TRAFFIC_TYPES
	var tm := TrafficManager.new()
	ctx.assert_true("suv" in tm.TRAFFIC_TYPES and "bus" in tm.TRAFFIC_TYPES and "van" in tm.TRAFFIC_TYPES and "delivery" in tm.TRAFFIC_TYPES, "M3: TrafficManager spawns suv/van/delivery/bus")
	tm.free()

	# 5. GameState.sim_time advances during active play
	var prev_st := GameState.sim_time
	GameState.in_menu = false
	GameState.is_paused = false
	GameState._process(0.1)
	ctx.assert_true(GameState.sim_time > prev_st, "M3: GameState.sim_time advances for unified signals")
	GameState.in_menu = true

	await get_tree().process_frame
