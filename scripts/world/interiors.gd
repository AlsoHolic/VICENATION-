class_name InteriorsManager
extends Node3D

## Builds physically enterable storefront portals across Solara Bay for all 9 shop
## categories (including Solara Fuel & Mart petrol station) + the Paloma Loft Safehouse,
## plus richly furnished 3D interior rooms using CityData.get_shop_layout() and
## crisp ProcAssets PBR materials.

signal entered_interior(shop_id: String)
signal exited_interior(shop_id: String)

const HumanRigScript := preload("res://scripts/player/human_rig.gd")
const INTERIOR_BASE_X: float = 2200.0
const INTERIOR_STEP_X: float = 90.0

var _portals: Array[Dictionary] = []
var _active_shop_id: String = ""
var _return_pos: Vector3 = CityData.SPAWN_POS
var _return_yaw: float = 0.0
var _anim_t: float = 0.0
var _turntable_nodes: Array[Node3D] = []
var _portal_rings: Array[MeshInstance3D] = []
var _built: bool = false


func _ready() -> void:
	add_to_group("interiors_manager")
	if not _built:
		build_interiors()


func build_interiors() -> void:
	if _built:
		return
	_built = true
	for idx in range(CityData.SHOPS.size()):
		var shop: Dictionary = CityData.SHOPS[idx]
		var sid := String(shop["id"])
		var sx := float(shop["x"])
		var sz := float(shop["z"])
		var yaw := float(shop["yaw"])
		var accent: Color = shop.get("color", Color("#e0a458"))
		var ground_y := CityData.get_drive_height(sx, sz)
		var door_pos := Vector3(sx, ground_y, sz)

		_build_street_portal(shop, door_pos, yaw, accent)

		var room_origin := Vector3(INTERIOR_BASE_X + float(idx) * INTERIOR_STEP_X, 0.0, 0.0)
		var layout := CityData.get_shop_layout(sid)
		var room_size: Vector3 = layout.get("room_size", Vector3(16.0, 5.2, 14.0))
		var room_root := _build_furnished_room(shop, room_origin, accent, layout)

		var interior_spawn: Vector3 = layout.get("interior_spawn", room_origin + Vector3(0.0, 0.08, room_size.z * 0.5 - 3.6))
		var exit_pos: Vector3 = layout.get("exit_pos", room_origin + Vector3(0.0, 0.08, room_size.z * 0.5 - 0.35))
		var counter_pos := room_origin + Vector3(0.0, 0.08, -1.8)

		_portals.append({
			"shop_id": sid,
			"name": String(shop["name"]),
			"door_pos": door_pos,
			"door_yaw": yaw,
			"interior_spawn": interior_spawn,
			"exit_pos": exit_pos,
			"counter_pos": counter_pos,
			"room_root": room_root,
		})


func get_portal_count() -> int:
	return _portals.size()


func get_portal_info(shop_id: String) -> Dictionary:
	return _get_portal_by_id(shop_id)


func _process(delta: float) -> void:
	_anim_t += delta
	for ring in _portal_rings:
		if is_instance_valid(ring):
			ring.rotate_y(delta * 1.4)
	for tt in _turntable_nodes:
		if is_instance_valid(tt):
			tt.rotate_y(delta * 0.45)

	if GameState and GameState.in_interior and is_instance_valid(GameState.player_ref):
		var p := GameState.player_ref
		var info := _get_portal_by_id(_active_shop_id)
		if not info.is_empty():
			var exit_pos: Vector3 = info["exit_pos"]
			var counter_pos: Vector3 = info["counter_pos"]
			if p.global_position.distance_to(exit_pos) <= 2.4:
				GameState.set_prompt("[E] Exit %s to Solara Bay" % String(info["name"]), "interact")
			elif p.global_position.distance_to(counter_pos) <= 4.0:
				var verb := "Open Safehouse Menu" if _active_shop_id == "safehouse" else ("Refuel & Convenience Mart" if _active_shop_id == "petrol_station" else "Browse %s" % String(info["name"]))
				GameState.set_prompt("[E] %s" % verb, "interact")


func get_nearest_portal(pos: Vector3, max_dist: float = 4.4) -> Dictionary:
	var best: Dictionary = {}
	var best_d := max_dist
	for p in _portals:
		var dp: Vector3 = p["door_pos"]
		var d := Vector2(pos.x - dp.x, pos.z - dp.z).length()
		if d < best_d:
			best_d = d
			best = p
	return best


func enter_shop_door(shop_id: String, player: Node3D) -> bool:
	var info := _get_portal_by_id(shop_id.strip_edges().to_lower())
	if info.is_empty() or not is_instance_valid(player):
		return false

	_return_pos = player.global_position
	_return_yaw = player.rotation.y
	# Push return position outward toward the street so exit doesn't overlap doorway wall
	var fwd := Vector3(sin(float(info["door_yaw"])), 0.0, cos(float(info["door_yaw"])))
	var safe_street := Vector3(info["door_pos"]) + fwd * 1.8
	if not CityData.is_water(safe_street.x, safe_street.z):
		_return_pos = Vector3(safe_street.x, CityData.get_drive_height(safe_street.x, safe_street.z) + 0.08, safe_street.z)

	var room_root: Node3D = info["room_root"]
	if is_instance_valid(room_root):
		room_root.process_mode = Node.PROCESS_MODE_INHERIT
		room_root.visible = true

	_active_shop_id = String(info["shop_id"])
	if GameState:
		GameState.exterior_pos = _return_pos
		GameState.exterior_yaw = _return_yaw
	player.global_position = info["interior_spawn"]
	player.rotation.y = 0.0
	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO

	if GameState:
		GameState.in_interior = true
		GameState.active_shop_id = _active_shop_id
		GameState.sync_district_now()
		GameState.notify(String(info["name"]), "Walk to counter to shop, or exit behind you", "info")

	if ProcAssets:
		ProcAssets.play_sfx("door_open", player.global_position, 0.0)
	entered_interior.emit(_active_shop_id)
	return true


func exit_interior(player: Node3D) -> bool:
	if not GameState or not GameState.in_interior:
		return false
	var prev_id := _active_shop_id
	var info := _get_portal_by_id(prev_id)
	if not info.is_empty():
		var room_root: Node3D = info["room_root"]
		if is_instance_valid(room_root):
			room_root.visible = false
			room_root.process_mode = Node.PROCESS_MODE_DISABLED

	_active_shop_id = ""
	if is_instance_valid(player):
		player.global_position = _return_pos
		player.rotation.y = _return_yaw
		if player is CharacterBody3D:
			(player as CharacterBody3D).velocity = Vector3.ZERO

	GameState.in_interior = false
	GameState.active_shop_id = ""
	GameState.player_pos = _return_pos
	GameState.player_yaw = _return_yaw
	GameState.sync_district_now()
	GameState.set_prompt("", "")
	if ProcAssets:
		ProcAssets.play_sfx("door_close", _return_pos, 0.0)
	exited_interior.emit(prev_id)
	return true


func interact_or_exit(player: Node3D) -> bool:
	if not GameState or not GameState.in_interior or not is_instance_valid(player):
		return false
	var info := _get_portal_by_id(_active_shop_id)
	if info.is_empty():
		return exit_interior(player)

	var exit_pos: Vector3 = info["exit_pos"]
	if player.global_position.distance_to(exit_pos) <= 2.6:
		return exit_interior(player)

	var counter_pos: Vector3 = info["counter_pos"]
	if player.global_position.distance_to(counter_pos) <= 5.8 or player.global_position.z < 3.0:
		GameState.open_shop(_active_shop_id)
		return true

	return exit_interior(player)


func _get_portal_by_id(shop_id: String) -> Dictionary:
	for p in _portals:
		if String(p["shop_id"]) == shop_id:
			return p
	return {}


func _build_street_portal(shop: Dictionary, pos: Vector3, yaw: float, accent: Color) -> void:
	var root := Node3D.new()
	root.name = "Portal_%s" % String(shop["id"])
	root.position = pos
	root.rotation.y = yaw
	add_child(root)

	# Glowing storefront threshold ring on pavement directly outside real storefront door
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.0
	torus.outer_radius = 1.22
	torus.rings = 20
	torus.ring_segments = 10
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.08, 0.65)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = accent
	rmat.emission_enabled = true
	rmat.emission = accent
	rmat.emission_energy_multiplier = 2.0
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	_portal_rings.append(ring)

	# Subtle warm doorway welcome pool light (actual building shell & signage built in BuildingFactory)
	var glow := OmniLight3D.new()
	glow.position = Vector3(0.0, 2.75, 0.9)
	glow.light_color = accent
	glow.light_energy = 1.15
	glow.omni_range = 7.0
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = 38.0
	glow.distance_fade_length = 18.0
	root.add_child(glow)


func _build_furnished_room(shop: Dictionary, origin: Vector3, accent: Color, layout: Dictionary) -> Node3D:
	var sid := String(shop["id"])
	var room := Node3D.new()
	room.name = "Interior_%s" % sid
	room.position = origin
	room.visible = false
	room.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(room)

	var rsz: Vector3 = layout.get("room_size", Vector3(16.0, 5.2, 14.0))
	var w := rsz.x
	var h := rsz.y
	var d := rsz.z

	var floor_key := "wood_boardwalk" if sid in ["clothing", "safehouse", "barber"] else ("tile_slate" if sid in ["guns", "garage"] else ("marble" if sid == "dealer" else "tile_cream"))
	var wall_key := "stucco_warm" if sid in ["food", "safehouse", "clothing", "market"] else ("brick_red" if sid == "guns" else ("metal_white" if sid == "petrol_station" else ("concrete" if sid == "garage" else "pastel_cream")))
	var floor_mat := ProcAssets.get_material(floor_key)
	var wall_mat := ProcAssets.get_material(wall_key)
	var ceil_mat := ProcAssets.get_material("pastel_cream")
	var trim_mat := ProcAssets.get_material("dark_metal")
	var wood_mat := ProcAssets.get_material("wood_boardwalk")
	var marble_mat := ProcAssets.get_material("marble")
	var leather_mat := ProcAssets.get_material("leather_dark")
	var metal_mat := ProcAssets.get_material("corrugated_metal")
	var glass_mat := ProcAssets.get_material("glass_storefront")

	var body := StaticBody3D.new()
	room.add_child(body)
	_add_room_box(room, body, Vector3(0.0, -0.2, 0.0), Vector3(w, 0.4, d), floor_mat)
	_add_room_box(room, body, Vector3(0.0, h + 0.2, 0.0), Vector3(w, 0.4, d), ceil_mat)
	_add_room_box(room, body, Vector3(0.0, h * 0.5, -d * 0.5), Vector3(w, h, 0.4), wall_mat)
	_add_room_box(room, body, Vector3(-w * 0.5, h * 0.5, 0.0), Vector3(0.4, h, d), wall_mat)
	_add_room_box(room, body, Vector3(w * 0.5, h * 0.5, 0.0), Vector3(0.4, h, d), wall_mat)

	# South (+Z) entry wall with glazed sidelights framing exit door
	if sid == "dealer":
		_add_room_box(room, body, Vector3(0.0, h * 0.5, d * 0.5), Vector3(w, h, 0.28), glass_mat)
		for px in [-w * 0.35, -2.0, 2.0, w * 0.35]:
			_add_room_box(room, body, Vector3(px, h * 0.5, d * 0.5 - 0.14), Vector3(0.24, h, 0.24), trim_mat)
	else:
		_add_room_box(room, body, Vector3(0.0, h * 0.5, d * 0.5), Vector3(w, h, 0.4), wall_mat)
		for sx in [-3.4, 3.4]:
			_add_room_box(room, body, Vector3(sx, 1.9, d * 0.5 - 0.24), Vector3(3.2, 2.4, 0.08), glass_mat)
			_add_room_box(room, body, Vector3(sx, 0.6, d * 0.5 - 0.24), Vector3(3.3, 0.14, 0.14), trim_mat)

	# Baseboards & crown molding around perimeter
	_add_room_box(room, body, Vector3(0.0, 0.10, -d * 0.5 + 0.22), Vector3(w, 0.20, 0.08), trim_mat)
	_add_room_box(room, body, Vector3(-w * 0.5 + 0.22, 0.10, 0.0), Vector3(0.08, 0.20, d), trim_mat)
	_add_room_box(room, body, Vector3(w * 0.5 - 0.22, 0.10, 0.0), Vector3(0.08, 0.20, d), trim_mat)

	# Glass exit door on south (+Z) wall with properly proportioned header sign
	_add_decor_box(room, Vector3(0.0, 1.25, d * 0.5 - 0.22), Vector3(2.1, 2.5, 0.12), ProcAssets.get_material("glass_storefront"))
	_add_sign_board(room, Vector3(0.0, 2.68, d * 0.5 - 0.20), 2.2, 0.42, ProcAssets.make_sign_material("EXIT TO STREET", Color("#4ba3a6"), Color("#121b24"), 1.65), -1.0)
	# Floor welcome mat separating exit trigger visually
	_add_decor_box(room, Vector3(0.0, 0.02, d * 0.5 - 1.0), Vector3(2.6, 0.04, 1.3), ProcAssets.get_material("fabric_charcoal"))

	# Balanced multi-point ceiling lighting (no flat darkness or blowout)
	var lx_list := [-w * 0.28, w * 0.28] if w < 18.0 else [-w * 0.32, 0.0, w * 0.32]
	var lz_list := [-d * 0.22, d * 0.18]
	for lx in lx_list:
		for lz in lz_list:
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(lx, h - 0.55, lz)
			lamp.light_color = Color("#fff2dc") if sid != "guns" else Color("#dce8f5")
			lamp.light_energy = 1.65 if sid != "dealer" else 2.2
			lamp.omni_range = maxf(w, d) * 0.95
			room.add_child(lamp)
			var lmat := StandardMaterial3D.new()
			lmat.albedo_color = Color.WHITE
			lmat.emission_enabled = true
			lmat.emission = lamp.light_color
			lmat.emission_energy_multiplier = 2.0
			_add_decor_box(room, Vector3(lx, h - 0.07, lz), Vector3(1.5, 0.10, 0.42), lmat)

	# Backwall neon brand sign
	_add_sign_board(room, Vector3(0.0, h - 1.2, -d * 0.5 + 0.26), minf(w * 0.48, 6.4), 1.05, ProcAssets.make_sign_material(String(shop["name"]).to_upper(), accent, Color("#0c1218"), 2.1), 1.0)

	# Main checkout / interaction counter & shopkeeper NPC
	if sid != "safehouse":
		var cz := -d * 0.22 if sid != "dealer" else -d * 0.32
		_add_room_box(room, body, Vector3(0.0, 0.55, cz), Vector3(4.8, 1.1, 0.96), trim_mat)
		_add_room_box(room, body, Vector3(0.0, 1.12, cz), Vector3(5.0, 0.08, 1.10), marble_mat if sid in ["clothing", "dealer", "barber"] else wood_mat)
		# Cash register / terminal on counter
		_add_decor_box(room, Vector3(1.3, 1.32, cz), Vector3(0.48, 0.32, 0.38), trim_mat)
		_add_decor_box(room, Vector3(1.3, 1.44, cz - 0.10), Vector3(0.36, 0.22, 0.06), ProcAssets.make_sign_material("PAY", Color("#4ba3a6"), Color("#101820"), 1.0))

		var keeper := HumanRigScript.new()
		keeper.position = Vector3(0.0, 0.0, cz - 0.95)
		room.add_child(keeper)
		keeper.setup_character("shopkeeper", "resort" if sid == "clothing" else ("exec" if sid == "dealer" else "coastal"), "Fade", Color("#2a1e18"))
		keeper.update_pose(0.02, "idle", 0.0, 0.0, "fists")

	# Detailed shop-specific 3D furnishings
	match sid:
		"clothing":
			# Rug + clothing racks with hanging garments + mannequins + fitting rooms + mirror
			_add_decor_box(room, Vector3(0.0, 0.015, 1.4), Vector3(5.6, 0.03, 4.2), ProcAssets.get_material("fabric_navy"))
			var shirt_mats := [ProcAssets.get_material("fabric_olive"), ProcAssets.get_material("fabric_navy"), ProcAssets.get_material("stucco_pastel"), ProcAssets.get_material("fabric_cream")]
			for rx in [-4.9, 4.9]:
				for rz in [-1.8, 1.8]:
					_add_room_box(room, body, Vector3(rx, 0.08, rz), Vector3(0.65, 0.16, 2.2), trim_mat)
					_add_decor_box(room, Vector3(rx, 0.95, rz - 1.0), Vector3(0.08, 1.8, 0.08), metal_mat)
					_add_decor_box(room, Vector3(rx, 0.95, rz + 1.0), Vector3(0.08, 1.8, 0.08), metal_mat)
					_add_decor_box(room, Vector3(rx, 1.82, rz), Vector3(0.08, 0.08, 2.1), metal_mat)
					for gi in range(5):
						_add_decor_box(room, Vector3(rx, 1.25, rz - 0.8 + float(gi) * 0.4), Vector3(0.46, 0.78, 0.14), shirt_mats[(gi + int(absf(rx))) % shirt_mats.size()])
			# Display mannequins
			for mx in [-2.6, 2.6]:
				_add_decor_box(room, Vector3(mx, 0.08, 2.4), Vector3(0.9, 0.16, 0.9), marble_mat)
				var man := HumanRigScript.new()
				man.position = Vector3(mx, 0.16, 2.4)
				room.add_child(man)
				man.setup_character("rafe" if mx < 0 else "cami", "resort" if mx < 0 else "exec", "Swept", Color("#1d1612"))
				man.update_pose(0.0, "idle", 0.0, 0.0, "fists")
			# Fitting rooms & wall mirror
			_add_room_box(room, body, Vector3(-5.8, 1.35, -5.2), Vector3(2.8, 2.7, 0.16), wood_mat)
			_add_decor_box(room, Vector3(-4.5, 1.35, -4.3), Vector3(0.10, 2.5, 1.8), ProcAssets.get_material("fabric_charcoal"))
			_add_decor_box(room, Vector3(5.8, 1.5, -5.6), Vector3(1.8, 2.4, 0.08), ProcAssets.get_material("chrome"))

		"guns":
			for wx in [-4.4, 0.0, 4.4]:
				_add_room_box(room, body, Vector3(wx, 1.85, -d * 0.5 + 0.35), Vector3(3.2, 2.0, 0.18), trim_mat)
				for gy in [1.4, 2.1]:
					_add_decor_box(room, Vector3(wx, gy, -d * 0.5 + 0.48), Vector3(2.2, 0.16, 0.10), metal_mat)
			# Glass display cases
			for cx in [-4.5, 4.5]:
				_add_room_box(room, body, Vector3(cx, 0.48, 0.8), Vector3(1.4, 0.96, 3.6), trim_mat)
				_add_decor_box(room, Vector3(cx, 1.15, 0.8), Vector3(1.36, 0.42, 3.56), glass_mat)
			# Ammo crates
			for az in [-0.6, 0.6]:
				_add_room_box(room, body, Vector3(5.6, 0.35, az - 4.0), Vector3(1.0, 0.7, 0.8), ProcAssets.get_material("fabric_olive"))

		"food":
			# Dining booths + tables + chairs + kitchen backline pass-through
			for bz in [-0.4, 2.2]:
				for sx in [-4.8, 4.8]:
					_add_room_box(room, body, Vector3(sx, 0.42, bz - 0.9), Vector3(2.1, 0.84, 0.65), ProcAssets.get_material("stucco_pastel"))
					_add_room_box(room, body, Vector3(sx, 0.42, bz + 0.9), Vector3(2.1, 0.84, 0.65), ProcAssets.get_material("stucco_pastel"))
					_add_room_box(room, body, Vector3(sx, 0.76, bz), Vector3(2.0, 0.10, 0.95), wood_mat)
					_add_decor_box(room, Vector3(sx, 0.38, bz), Vector3(0.18, 0.72, 0.18), trim_mat)
					# Napkin & plate props
					_add_decor_box(room, Vector3(sx - 0.45, 0.83, bz), Vector3(0.28, 0.04, 0.28), ProcAssets.get_material("metal_white"))
					_add_decor_box(room, Vector3(sx + 0.45, 0.83, bz), Vector3(0.28, 0.04, 0.28), ProcAssets.get_material("metal_white"))
			# Kitchen hood & grill behind counter
			_add_room_box(room, body, Vector3(0.0, 0.55, -d * 0.5 + 1.0), Vector3(7.6, 1.1, 1.2), metal_mat)
			_add_decor_box(room, Vector3(0.0, 2.55, -d * 0.5 + 1.0), Vector3(6.8, 0.65, 1.3), ProcAssets.get_material("chrome"))
			_add_decor_box(room, Vector3(0.0, 2.85, -d * 0.5 + 0.30), Vector3(5.6, 0.9, 0.10), ProcAssets.make_sign_material("TACOS  BOWLS  CAFE", Color("#eb9462"), Color("#18222a"), 1.3))

		"barber":
			# 3 barber chairs + mirrors + vanity shelves + waiting bench
			for cx in [-3.8, 0.0, 3.8]:
				_add_decor_box(room, Vector3(cx, 0.08, 0.6), Vector3(0.75, 0.16, 0.75), ProcAssets.get_material("chrome"))
				_add_room_box(room, body, Vector3(cx, 0.48, 0.6), Vector3(0.78, 0.64, 0.78), leather_mat)
				_add_decor_box(room, Vector3(cx, 0.92, 0.92), Vector3(0.74, 0.56, 0.18), leather_mat)
				_add_decor_box(room, Vector3(cx, 1.75, -d * 0.5 + 0.32), Vector3(1.8, 2.1, 0.08), ProcAssets.get_material("chrome"))
				_add_room_box(room, body, Vector3(cx, 0.78, -d * 0.5 + 0.55), Vector3(2.0, 0.12, 0.55), marble_mat)
			# Waiting sofa on side wall
			_add_room_box(room, body, Vector3(-w * 0.5 + 1.0, 0.42, 2.5), Vector3(0.95, 0.84, 3.2), leather_mat)

		"dealer":
			# Central rotating turntable + 2 flanking display vehicles + spec boards
			var tt := Node3D.new()
			tt.position = Vector3(0.0, 0.18, 0.8)
			room.add_child(tt)
			var plinth := MeshInstance3D.new()
			var pcyl := CylinderMesh.new()
			pcyl.top_radius = 3.1
			pcyl.bottom_radius = 3.3
			pcyl.height = 0.24
			plinth.mesh = pcyl
			plinth.material_override = trim_mat
			tt.add_child(plinth)
			var show_vis := VehicleMeshFactory.build_vehicle_visual("sports", Color("#e0a458"))
			var show_car: Node3D = show_vis["root"]
			show_car.position = Vector3(0.0, 0.14, 0.0)
			tt.add_child(show_car)
			_turntable_nodes.append(tt)
			for spec in [
				{"x": -6.8, "z": 0.6, "yaw": 0.42, "type": "suv", "col": Color("#2d6f74"), "label": "PALMA SUV $7600"},
				{"x": 6.8, "z": 0.6, "yaw": -0.42, "type": "sedan", "col": Color("#b83a3e"), "label": "SOLARA SEDAN $4500"},
			]:
				var v := VehicleMeshFactory.build_vehicle_visual(String(spec["type"]), spec["col"])
				var vr: Node3D = v["root"]
				vr.position = Vector3(float(spec["x"]), 0.04, float(spec["z"]))
				vr.rotation.y = float(spec["yaw"])
				room.add_child(vr)
				_add_sign_board(room, Vector3(float(spec["x"]), 1.15, float(spec["z"]) + 3.2), 2.2, 0.65, ProcAssets.make_sign_material(String(spec["label"]), accent, Color("#0d151d"), 1.2), 1.0)

		"garage":
			_add_room_box(room, body, Vector3(-5.2, 0.9, 0.8), Vector3(1.1, 1.8, 4.4), metal_mat)
			_add_room_box(room, body, Vector3(5.2, 0.85, 0.8), Vector3(1.2, 1.7, 2.2), ProcAssets.make_sign_material("TOOLS", accent, Color("#242a32"), 0.8))
			for tx in [-5.8, -5.8]:
				for ty in [0.22, 0.54, 0.86]:
					_add_decor_box(room, Vector3(tx, ty, 4.2), Vector3(0.72, 0.28, 0.72), ProcAssets.get_material("tire_rubber"))
			# Hydraulic car lift posts
			for lx in [-1.5, 1.5]:
				_add_room_box(room, body, Vector3(lx, 1.4, 0.8), Vector3(0.28, 2.8, 0.28), ProcAssets.get_material("metal_yellow"))
			var lift_car := VehicleMeshFactory.build_vehicle_visual("sedan", Color("#4ba3a6"))
			var lc_root: Node3D = lift_car["root"]
			lc_root.position = Vector3(0.0, 0.55, 0.8)
			room.add_child(lc_root)

		"market":
			# Grocery shelving aisles with colorful packaged food boxes + beverage refrigerators
			var pkg_mats := [ProcAssets.get_material("stucco_coral"), ProcAssets.get_material("metal_yellow"), ProcAssets.get_material("pastel_mint"), ProcAssets.get_material("brick_red"), ProcAssets.get_material("fabric_navy")]
			for ax in [-4.8, -2.0, 4.8]:
				_add_room_box(room, body, Vector3(ax, 1.0, 1.2), Vector3(0.95, 2.0, 5.2), trim_mat)
				for shelf_y in [0.55, 1.05, 1.55]:
					for pi in range(5):
						var pz := -0.8 + float(pi) * 0.98
						_add_decor_box(room, Vector3(ax, shelf_y, pz), Vector3(1.06, 0.34, 0.72), pkg_mats[(pi + int(shelf_y * 3.0)) % pkg_mats.size()])
			# Glass-door coolers on right wall
			for cz in [-2.0, 1.0, 4.0]:
				_add_room_box(room, body, Vector3(w * 0.5 - 0.65, 1.25, cz), Vector3(0.9, 2.5, 2.2), ProcAssets.get_material("metal_white"))
				_add_decor_box(room, Vector3(w * 0.5 - 1.12, 1.25, cz), Vector3(0.08, 2.0, 1.9), glass_mat)

		"petrol_station":
			# Convenience mart shelves + drink coolers + coffee bar
			var snacks_mats := [ProcAssets.get_material("metal_yellow"), ProcAssets.get_material("stucco_coral"), ProcAssets.get_material("pastel_mint")]
			for ax in [-4.2, 4.2]:
				_add_room_box(room, body, Vector3(ax, 0.95, 1.4), Vector3(1.0, 1.9, 4.4), trim_mat)
				for sy in [0.55, 1.05, 1.50]:
					for pi in range(4):
						_add_decor_box(room, Vector3(ax, sy, -0.1 + float(pi) * 1.0), Vector3(1.12, 0.32, 0.72), snacks_mats[pi % snacks_mats.size()])
			for cz in [-3.4, -1.0]:
				_add_room_box(room, body, Vector3(w * 0.5 - 0.6, 1.2, cz), Vector3(0.85, 2.4, 2.0), ProcAssets.get_material("metal_white"))
				_add_decor_box(room, Vector3(w * 0.5 - 1.04, 1.2, cz), Vector3(0.08, 1.9, 1.7), glass_mat)

		"safehouse":
			# Bed with pillows & frame, coastal sofa, rug, coffee table, kitchen counter, wardrobe & stash
			_add_decor_box(room, Vector3(0.0, 0.015, 0.6), Vector3(5.8, 0.03, 4.4), ProcAssets.get_material("fabric_olive"))
			_add_room_box(room, body, Vector3(-4.6, 0.32, -3.2), Vector3(2.8, 0.64, 3.6), wood_mat)
			_add_room_box(room, body, Vector3(-4.6, 0.72, -3.2), Vector3(2.55, 0.24, 3.35), ProcAssets.get_material("fabric_cream"))
			_add_decor_box(room, Vector3(-5.2, 0.90, -4.4), Vector3(0.9, 0.20, 0.6), ProcAssets.get_material("stucco_pastel"))
			_add_decor_box(room, Vector3(-4.0, 0.90, -4.4), Vector3(0.9, 0.20, 0.6), ProcAssets.get_material("stucco_pastel"))
			_add_room_box(room, body, Vector3(4.0, 0.42, -2.2), Vector3(3.6, 0.84, 1.3), ProcAssets.get_material("fabric_navy"))
			_add_decor_box(room, Vector3(4.0, 0.86, -2.75), Vector3(3.6, 0.68, 0.32), ProcAssets.get_material("fabric_navy"))
			_add_room_box(room, body, Vector3(0.0, 1.2, -d * 0.5 + 0.7), Vector3(2.8, 2.4, 0.85), ProcAssets.make_sign_material("WARDROBE & STASH", Color("#e0a458"), Color("#1a222b"), 1.2))
			_add_room_box(room, body, Vector3(3.8, 0.32, 0.2), Vector3(2.2, 0.52, 1.1), wood_mat)

	return room


func _add_room_box(room: Node3D, body: StaticBody3D, pos: Vector3, sz: Vector3, mat: Material) -> void:
	_add_decor_box(room, pos, sz, mat)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)


func _add_decor_box(room: Node3D, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	room.add_child(mi)


func _add_sign_board(room: Node3D, pos: Vector3, width: float, height: float, mat: Material, facing_z: float = 1.0) -> void:
	var back := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width + 0.08, height + 0.08, 0.08)
	back.mesh = bm
	back.position = pos
	back.material_override = ProcAssets.get_material("dark_metal")
	room.add_child(back)

	var face := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(width, height)
	face.mesh = qm
	face.position = pos + Vector3(0.0, 0.0, 0.048 * facing_z)
	if facing_z < 0.0:
		face.rotation.y = PI
	face.material_override = mat
	room.add_child(face)
