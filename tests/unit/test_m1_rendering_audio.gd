extends Node

## M1c rendering, PBR material palette, AO texture, audio bus routing, and ambience unit tests.

func run_suite(ctx: Node) -> void:
	# 1. Audio bus layout verification
	for bname in ["Master", "Music", "SFX", "Ambience", "Vehicle", "UI"]:
		var idx := AudioServer.get_bus_index(bname)
		ctx.assert_true(idx >= 0, "Audio bus exists: " + bname)

	# 2. Required PBR materials + AO + texture dimensions
	ctx.assert_eq(ProcAssets.TEX_SIZE, 256, "ProcAssets.TEX_SIZE is 256")
	var required_mats := [
		"road_asphalt", "asphalt_lot", "sidewalk", "plaza_stone", "concrete",
		"sand", "grass", "wood_boardwalk", "stucco_pastel", "stucco_warm",
		"brick_red", "marble", "tile_cream", "tile_slate", "leather_dark",
		"fabric_charcoal", "fabric_olive", "fabric_navy", "roof_tar",
		"metal_yellow", "metal_white", "glass_storefront", "glass_tower",
	]
	for mk in required_mats:
		var mat := ProcAssets.get_material(mk)
		ctx.assert_true(mat != null, "Material exists: " + mk)
		if mk in ["stucco_warm", "marble", "leather_dark", "brick_red", "concrete", "sidewalk"]:
			ctx.assert_true(mat.ao_enabled and mat.ao_texture != null, "Material has AO texture: " + mk)
			ctx.assert_true(mat.normal_enabled and mat.normal_texture != null, "Material has normal texture: " + mk)

	# 3. Road wetness propagation across road, sidewalk, concrete, plaza, boardwalk
	ProcAssets.set_road_wetness(0.0)
	var dry_r := ProcAssets.get_material("concrete").roughness
	var dry_plaza_r := ProcAssets.get_material("plaza_stone").roughness
	ProcAssets.set_road_wetness(1.0)
	ctx.assert_true(ProcAssets.get_material("concrete").roughness < dry_r, "set_road_wetness wets concrete")
	ctx.assert_true(ProcAssets.get_material("plaza_stone").roughness < dry_plaza_r, "set_road_wetness wets plaza_stone")
	ctx.assert_true(ProcAssets.get_material("wood_boardwalk").clearcoat_enabled, "set_road_wetness clearcoats wood_boardwalk")
	ProcAssets.set_road_wetness(0.0)

	# 4. Expanded SFX & looping ambient streams
	var sfx_keys := [
		"footstep_concrete", "footstep_sand", "footstep_grass", "footstep_wood", "footstep_water",
		"jump", "land", "reload", "interact", "engine_idle", "engine_rev",
		"brake", "tyre_screech", "door_open", "door_close", "indicator",
		"ui_open", "ui_close", "mission_notify", "purchase_ok",
	]
	for sk in sfx_keys:
		var wav := ProcAssets.get_sfx_stream(sk)
		ctx.assert_true(wav != null and wav.data.size() > 100, "SFX stream generated: " + sk)

	for ak in ["amb_city", "amb_wind", "amb_rain", "amb_birds", "amb_interior", "amb_shop"]:
		var awav := ProcAssets.get_ambient_stream(ak)
		ctx.assert_true(awav != null and awav.loop_mode == AudioStreamWAV.LOOP_FORWARD and awav.data.size() > 1000, "Ambient loop generated: " + ak)

	# 5. Water shader GLES3 & detail uniforms + EnvironmentController helper
	var w_shader := load("res://shaders/water.gdshader") as Shader
	ctx.assert_true(w_shader != null, "water.gdshader loads cleanly")
	var sky_shader := load("res://shaders/sky_tropical.gdshader") as Shader
	ctx.assert_true(sky_shader != null, "sky_tropical.gdshader loads cleanly")

	var env_ctrl := EnvironmentController.new()
	env_ctrl.auto_find_world_materials = false
	add_child(env_ctrl)
	await get_tree().process_frame
	var wmat := ShaderMaterial.new()
	wmat.shader = w_shader
	env_ctrl.register_water_material(wmat)
	GameState.set_time(2.0)
	var night_lamp := env_ctrl.get_night_light_factor()
	GameState.set_time(12.0)
	var noon_lamp := env_ctrl.get_night_light_factor()
	ctx.assert_true(night_lamp > 0.8 and noon_lamp < 0.2, "get_night_light_factor tracks sun elevation")
	GameState.in_interior = true
	GameState.set_time(12.0)
	ctx.assert_true(not env_ctrl.env.fog_enabled, "EnvironmentController disables outdoor fog in interior")
	GameState.in_interior = false
	GameState.set_time(16.8)
	ctx.assert_true(env_ctrl.env.fog_enabled, "EnvironmentController restores fog outdoors")
	ctx.assert_true(env_ctrl.probes.size() >= 6, "EnvironmentController creates 6 district ReflectionProbes")
	env_ctrl.queue_free()
	await get_tree().process_frame
