class_name InteriorsManager
extends Node3D

## Builds physically enterable storefront portals across Solara Bay for all 7 shop
## categories + the Paloma Loft Safehouse, plus 8 furnished 3D interior rooms
## (with walls, counters, shop-specific props, shopkeeper HumanRig, exit door,
## and live [E] / Use triggers).

signal entered_interior(shop_id: String)
signal exited_interior(shop_id: String)

const HumanRigScript := preload("res://scripts/player/human_rig.gd")
const INTERIOR_BASE_X: float = 2200.0
const INTERIOR_STEP_X: float = 90.0

var _portals: Array[Dictionary] = [] # {shop_id, name, door_pos, door_yaw, interior_spawn, exit_pos, counter_pos, room_root}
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

		# Street doorway awning + glowing frame + neon sign + pulsing threshold ring
		_build_street_portal(shop, door_pos, yaw, accent)

		# Isolated furnished 3D interior room at x = 2200 + idx * 90
		var room_origin := Vector3(INTERIOR_BASE_X + float(idx) * INTERIOR_STEP_X, 0.0, 0.0)
		var room_root := _build_furnished_room(shop, room_origin, accent)

		var interior_spawn := room_origin + Vector3(0.0, 0.08, 4.3)
		var exit_pos := room_origin + Vector3(0.0, 0.08, 5.9)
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
			if p.global_position.distance_to(exit_pos) <= 2.2:
				GameState.set_prompt("[E] Exit %s to Solara Bay" % String(info["name"]), "interact")
			elif p.global_position.distance_to(counter_pos) <= 3.6:
				var verb := "Open Safehouse Menu" if _active_shop_id == "safehouse" else "Browse %s" % String(info["name"])
				GameState.set_prompt("[E] %s" % verb, "interact")


func get_nearest_portal(pos: Vector3, max_dist: float = 4.2) -> Dictionary:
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
	# Push return position slightly out toward the street so exit doesn't overlap doorway wall
	var fwd := Vector3(-sin(float(info["door_yaw"])), 0.0, -cos(float(info["door_yaw"])))
	var safe_street := Vector3(info["door_pos"]) + fwd * 1.4
	if not CityData.is_water(safe_street.x, safe_street.z):
		_return_pos = Vector3(safe_street.x, CityData.get_drive_height(safe_street.x, safe_street.z) + 0.08, safe_street.z)

	var room_root: Node3D = info["room_root"]
	if is_instance_valid(room_root):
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
		GameState.notify(String(info["name"]), "Walk to counter & press [E] to shop, or exit behind you", "info")

	if ProcAssets:
		ProcAssets.play_sfx("door", player.global_position, 0.0)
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
		ProcAssets.play_sfx("door", _return_pos, 0.0)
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
	if player.global_position.distance_to(counter_pos) <= 5.2 or player.global_position.z < 3.0:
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

	# Glowing storefront threshold ring
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.05
	torus.outer_radius = 1.28
	torus.rings = 20
	torus.ring_segments = 10
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.07, 0.0)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = accent
	rmat.emission_enabled = true
	rmat.emission = accent
	rmat.emission_energy_multiplier = 2.4
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	_portal_rings.append(ring)

	# Door kiosk archway + neon overhead sign
	var arch_mat := ProcAssets.get_material("dark_metal")
	for sx in [-1.45, 1.45]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.24, 3.0, 0.24)
		post.mesh = pm
		post.position = Vector3(sx, 1.5, -0.75)
		post.material_override = arch_mat
		post.visibility_range_end = 180.0
		root.add_child(post)

	var canopy := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(3.4, 0.28, 1.45)
	canopy.mesh = cm
	canopy.position = Vector3(0.0, 3.05, -0.35)
	canopy.material_override = arch_mat
	canopy.visibility_range_end = 220.0
	root.add_child(canopy)

	var sign_panel := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(3.2, 0.72, 0.14)
	sign_panel.mesh = sm
	sign_panel.position = Vector3(0.0, 3.56, -0.25)
	sign_panel.material_override = ProcAssets.make_sign_material(
		String(shop["name"]).to_upper(),
		accent,
		Color("#0c1218"),
		2.0
	)
	sign_panel.visibility_range_end = 240.0
	sign_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sign_panel)

	var glow := OmniLight3D.new()
	glow.position = Vector3(0.0, 2.55, 0.2)
	glow.light_color = accent
	glow.light_energy = 1.2
	glow.omni_range = 6.5
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = 40.0
	glow.distance_fade_length = 20.0
	root.add_child(glow)


func _build_furnished_room(shop: Dictionary, origin: Vector3, accent: Color) -> Node3D:
	var sid := String(shop["id"])
	var room := Node3D.new()
	room.name = "Interior_%s" % sid
	room.position = origin
	room.visible = false
	add_child(room)

	var w := 15.0
	var h := 4.6
	var d := 14.0

	var floor_mat := ProcAssets.get_material("wood" if sid in ["clothing", "food", "safehouse", "barber"] else "concrete")
	var wall_mat := ProcAssets.get_material("stucco_warm" if sid in ["food", "safehouse", "clothing", "market"] else "concrete")
	var ceil_mat := ProcAssets.get_material("sidewalk")
	var trim_mat := ProcAssets.get_material("dark_metal")

	# Static shell (floor, ceiling, 4 walls)
	var body := StaticBody3D.new()
	room.add_child(body)
	_add_room_box(room, body, Vector3(0.0, -0.2, 0.0), Vector3(w, 0.4, d), floor_mat)
	_add_room_box(room, body, Vector3(0.0, h + 0.2, 0.0), Vector3(w, 0.4, d), ceil_mat)
	_add_room_box(room, body, Vector3(0.0, h * 0.5, -d * 0.5), Vector3(w, h, 0.4), wall_mat)
	_add_room_box(room, body, Vector3(0.0, h * 0.5, d * 0.5), Vector3(w, h, 0.4), wall_mat)
	_add_room_box(room, body, Vector3(-w * 0.5, h * 0.5, 0.0), Vector3(0.4, h, d), wall_mat)
	_add_room_box(room, body, Vector3(w * 0.5, h * 0.5, 0.0), Vector3(0.4, h, d), wall_mat)

	# Glowing exit door on south (+Z) wall
	var exit_door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(2.2, 2.7, 0.16)
	exit_door.mesh = dm
	exit_door.position = Vector3(0.0, 1.35, d * 0.5 - 0.22)
	exit_door.material_override = ProcAssets.make_sign_material("EXIT TO STREET", Color("#4ba3a6"), Color("#121b24"), 1.6)
	room.add_child(exit_door)

	# Warm interior lighting
	for lx in [-3.4, 3.4]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(lx, h - 0.65, 0.0)
		lamp.light_color = Color("#fff0d4") if sid != "guns" else Color("#dce8f5")
		lamp.light_energy = 2.4
		lamp.omni_range = 14.0
		room.add_child(lamp)

		var fixture := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(1.4, 0.12, 0.42)
		fixture.mesh = fm
		fixture.position = Vector3(lx, h - 0.08, 0.0)
		var lmat := StandardMaterial3D.new()
		lmat.albedo_color = Color.WHITE
		lmat.emission_enabled = true
		lmat.emission = lamp.light_color
		lmat.emission_energy_multiplier = 2.5
		fixture.material_override = lmat
		room.add_child(fixture)

	# Backwall neon brand sign
	var brand := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(5.4, 1.05, 0.12)
	brand.mesh = bm
	brand.position = Vector3(0.0, 3.25, -d * 0.5 + 0.28)
	brand.material_override = ProcAssets.make_sign_material(String(shop["name"]).to_upper(), accent, Color("#0c1218"), 2.2)
	room.add_child(brand)

	# Main checkout / interaction counter & shopkeeper NPC
	if sid != "safehouse":
		_add_room_box(room, body, Vector3(0.0, 0.55, -2.6), Vector3(4.6, 1.1, 0.95), trim_mat)
		_add_room_box(room, body, Vector3(0.0, 1.12, -2.6), Vector3(4.75, 0.08, 1.05), ProcAssets.get_material("marble" if sid in ["clothing", "dealer", "barber"] else "wood"))
		var keeper := HumanRigScript.new()
		keeper.position = Vector3(0.0, 0.0, -3.5)
		room.add_child(keeper)
		keeper.setup_character("shopkeeper", "resort" if sid == "clothing" else "coastal", "Fade", Color("#2a1e18"))
		keeper.update_pose(0.02, "idle", 0.0, 0.0, "fists")

	# Shop-specific 3D interior furnishings
	match sid:
		"clothing":
			for rx in [-4.8, 4.8]:
				for rz in [-1.5, 1.8]:
					_add_room_box(room, body, Vector3(rx, 0.95, rz), Vector3(1.8, 1.7, 0.55), ProcAssets.get_material("metal"))
					_add_room_box(room, body, Vector3(rx, 1.25, rz), Vector3(1.6, 0.9, 0.62), ProcAssets.make_sign_material("APPAREL", accent, Color("#20303d"), 0.8))
			_add_room_box(room, body, Vector3(-5.8, 1.4, -4.5), Vector3(0.15, 2.4, 2.0), ProcAssets.get_material("glass_tower"))
		"guns":
			for wx in [-4.0, 0.0, 4.0]:
				_add_room_box(room, body, Vector3(wx, 1.8, -6.5), Vector3(3.0, 1.9, 0.16), ProcAssets.make_sign_material("ARMORY", Color("#d96b52"), Color("#181f28"), 1.3))
			_add_room_box(room, body, Vector3(4.6, 0.75, 1.5), Vector3(1.6, 1.5, 2.8), ProcAssets.get_material("metal"))
		"food":
			for bz in [-0.2, 2.4]:
				_add_room_box(room, body, Vector3(-4.6, 0.42, bz), Vector3(2.0, 0.84, 1.1), ProcAssets.get_material("stucco_pastel"))
				_add_room_box(room, body, Vector3(4.6, 0.42, bz), Vector3(2.0, 0.84, 1.1), ProcAssets.get_material("stucco_pastel"))
		"barber":
			for cx in [-3.4, 0.0, 3.4]:
				_add_room_box(room, body, Vector3(cx, 0.5, 0.8), Vector3(1.0, 1.0, 1.0), ProcAssets.get_material("leather_dark"))
				_add_room_box(room, body, Vector3(cx, 1.7, -5.8), Vector3(1.7, 2.1, 0.12), ProcAssets.get_material("glass_tower"))
		"dealer":
			var tt := Node3D.new()
			tt.position = Vector3(0.0, 0.18, 0.8)
			room.add_child(tt)
			var plinth := MeshInstance3D.new()
			var pcyl := CylinderMesh.new()
			pcyl.top_radius = 2.9
			pcyl.bottom_radius = 3.1
			pcyl.height = 0.25
			plinth.mesh = pcyl
			plinth.material_override = trim_mat
			tt.add_child(plinth)
			var show_vis := VehicleMeshFactory.build_vehicle_visual("sports", Color("#e0a458"))
			var show_car: Node3D = show_vis["root"]
			show_car.position = Vector3(0.0, 0.14, 0.0)
			tt.add_child(show_car)
			_turntable_nodes.append(tt)
		"garage":
			_add_room_box(room, body, Vector3(-4.5, 0.9, 1.0), Vector3(1.2, 1.8, 3.6), ProcAssets.get_material("metal"))
			_add_room_box(room, body, Vector3(4.8, 0.85, 0.5), Vector3(1.6, 1.7, 1.0), ProcAssets.make_sign_material("TOOLS", accent, Color("#242a32"), 0.8))
			var lift_car := VehicleMeshFactory.build_vehicle_visual("sedan", Color("#4ba3a6"))
			var lc_root: Node3D = lift_car["root"]
			lc_root.position = Vector3(0.0, 0.45, 1.0)
			room.add_child(lc_root)
		"market":
			for ax in [-4.5, 4.5]:
				_add_room_box(room, body, Vector3(ax, 1.0, 0.8), Vector3(1.1, 2.0, 5.4), ProcAssets.get_material("wood"))
				_add_room_box(room, body, Vector3(ax, 1.25, 0.8), Vector3(1.2, 1.2, 4.6), ProcAssets.make_sign_material("GOODS", Color("#5cc4b0"), Color("#18252d"), 0.9))
		"safehouse":
			# Loft bed, coastal sofa, wardrobe, and weapon stash locker
			_add_room_box(room, body, Vector3(-4.2, 0.35, -3.5), Vector3(2.8, 0.7, 3.4), ProcAssets.get_material("wood"))
			_add_room_box(room, body, Vector3(-4.2, 0.72, -3.5), Vector3(2.5, 0.25, 3.1), ProcAssets.get_material("stucco_warm"))
			_add_room_box(room, body, Vector3(3.8, 0.42, -2.5), Vector3(3.4, 0.84, 1.3), ProcAssets.get_material("stucco_pastel"))
			_add_room_box(room, body, Vector3(0.0, 1.15, -5.8), Vector3(2.6, 2.3, 0.8), ProcAssets.make_sign_material("WARDROBE & STASH", Color("#e0a458"), Color("#1a222b"), 1.2))
			_add_room_box(room, body, Vector3(0.0, 0.45, 0.5), Vector3(2.2, 0.55, 1.2), ProcAssets.get_material("wood"))

	return room


func _add_room_box(room: Node3D, body: StaticBody3D, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	room.add_child(mi)

	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	body.add_child(cs)
