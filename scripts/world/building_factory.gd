class_name BuildingFactory
extends Node3D

## Architectural building, neon sign, and street prop generator for VICE NATION (Solara Bay).
## Generates 80+ district-varied buildings (with plinths, cornices, recessed framed windows,
## balconies, rooftop HVAC/water tanks/antennas/helipads, neon signs, static collisions,
## OccluderInstance3D, and visibility_range_end LOD) plus MultiMesh street props and live
## intersection traffic signal poles.

const ROAD_CLEARANCE: float = 14.5
const HIGHWAY_CLEARANCE: float = 19.0
const SPAWN_CLEARANCE: float = 28.0
const ALLEY_GAP: float = 4.5
const CHUNK_SIZE: float = 160.0

@export var chunk_streamer: Node = null

var _built: bool = false
var _registered_with_streamer: bool = false
var _use_external_sim_time: bool = false
var _sim_time: float = 0.0

var _buildings_root: Node3D
var _props_root: Node3D
var _signals_root: Node3D

var _placed_rects: Array[Rect2] = []
var _building_records: Array[Dictionary] = []
var _chunk_prop_buckets: Dictionary = {} # Vector2i -> Dictionary of transform/collider arrays
var _chunk_nodes: Array[Dictionary] = [] # {"node": Node3D, "pos": Vector3, "bounds": Vector3, "is_building": bool, "lod_end": float}
var _signal_nodes: Array[Dictionary] = [] # {"rx": float, "rz": float, "ns_lenses": Array, "ew_lenses": Array, "last_ns": String, "last_ew": String}

var _mats: Dictionary = {}
var _mat_win_evening: StandardMaterial3D
var _mat_win_lobby: StandardMaterial3D
var _mat_win_dark: StandardMaterial3D
var _mat_helipad: StandardMaterial3D
var _mat_pool: StandardMaterial3D
var _mat_sig_red: StandardMaterial3D
var _mat_sig_yellow: StandardMaterial3D
var _mat_sig_green: StandardMaterial3D

var _prop_counts: Dictionary = {
	"buildings": 0,
	"benches": 0,
	"hydrants": 0,
	"trash_bins": 0,
	"traffic_poles": 0,
	"billboards": 0,
	"containers": 0,
}

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if not _built:
		build_world(chunk_streamer)


func setup(streamer: Node = null) -> void:
	build_world(streamer)


func build_world(streamer: Node = null) -> void:
	if streamer != null:
		chunk_streamer = streamer
	if not _built:
		_built = true
		_rng.seed = 20261229
		_init_materials()
		_setup_roots()
		_generate_shop_buildings()
		_generate_all_buildings()
		_generate_recreation_park()
		_generate_all_street_props()
		_generate_traffic_signals()
		_generate_highway_billboards()
		_flush_prop_chunks()
		_update_window_glow()
		CityData.register_building_footprints(_building_records)
	if chunk_streamer != null and not _registered_with_streamer:
		register_with_streamer(chunk_streamer)


func register_with_streamer(streamer: Node) -> void:
	if streamer == null or not is_instance_valid(streamer):
		return
	chunk_streamer = streamer
	if _registered_with_streamer:
		return
	_registered_with_streamer = true
	for rec in _chunk_nodes:
		var node: Node3D = rec["node"]
		if not is_instance_valid(node):
			continue
		if rec["is_building"]:
			if streamer.has_method("register_building"):
				streamer.call("register_building", node, rec["bounds"], true, rec["lod_end"])
			elif streamer.has_method("register_node"):
				streamer.call("register_node", node, rec["pos"], true, rec["lod_end"])
		else:
			if streamer.has_method("register_node"):
				streamer.call("register_node", node, rec["pos"], true, rec["lod_end"])


func set_sim_time(t: float) -> void:
	_use_external_sim_time = true
	_sim_time = maxf(0.0, t)
	_update_traffic_signals()


func get_building_count() -> int:
	return _building_records.size()


func get_buildings() -> Array[Dictionary]:
	return _building_records.duplicate()


func get_prop_counts() -> Dictionary:
	return _prop_counts.duplicate()


func _process(_delta: float) -> void:
	if not _built:
		return
	if not _use_external_sim_time and GameState != null:
		_sim_time = GameState.sim_time
	_update_traffic_signals()
	_update_window_glow()


func _setup_roots() -> void:
	_buildings_root = Node3D.new()
	_buildings_root.name = "Buildings"
	add_child(_buildings_root)

	_props_root = Node3D.new()
	_props_root.name = "StreetProps"
	add_child(_props_root)

	_signals_root = Node3D.new()
	_signals_root.name = "TrafficSignals"
	add_child(_signals_root)


func _init_materials() -> void:
	_mats["concrete"] = ProcAssets.get_material("concrete")
	_mats["plaza_stone"] = ProcAssets.get_material("plaza_stone")
	_mats["stucco_coral"] = ProcAssets.get_material("stucco_coral")
	_mats["stucco_warm"] = ProcAssets.get_material("stucco_warm")
	_mats["pastel_mint"] = ProcAssets.get_material("pastel_mint")
	_mats["pastel_cream"] = ProcAssets.get_material("pastel_cream")
	_mats["brick_red"] = ProcAssets.get_material("brick_red")
	_mats["marble"] = ProcAssets.get_material("marble")
	_mats["roof_tar"] = ProcAssets.get_material("roof_tar")
	_mats["corrugated"] = ProcAssets.get_material("corrugated_metal")
	_mats["dark_metal"] = ProcAssets.get_material("dark_metal")
	_mats["metal_yellow"] = ProcAssets.get_material("metal_yellow")
	_mats["metal_white"] = ProcAssets.get_material("metal_white")
	_mats["chrome"] = ProcAssets.get_material("chrome")
	_mats["wood"] = ProcAssets.get_material("wood_boardwalk")
	_mats["glass"] = ProcAssets.get_material("glass_tower")
	_mats["glass_storefront"] = ProcAssets.get_material("glass_storefront")
	_mats["sidewalk"] = ProcAssets.get_material("sidewalk")
	_mats["grass"] = ProcAssets.get_material("grass")
	_mats["road_line_white"] = ProcAssets.get_material("road_line_white")
	_mats["road_line_yellow"] = ProcAssets.get_material("road_line_yellow")

	_mats["stucco_ochre"] = _tinted_pbr("pastel_cream", Color("#dcc292"), 0.85, 0.0)
	_mats["stucco_lavender"] = _tinted_pbr("pastel_cream", Color("#c7bdd0"), 0.85, 0.0)
	_mats["stucco_sky"] = _tinted_pbr("pastel_mint", Color("#a2c4d4"), 0.84, 0.0)
	_mats["tower_limestone"] = _tinted_pbr("concrete", Color("#cbc3b5"), 0.78, 0.04)
	_mats["tower_slate"] = _tinted_pbr("concrete", Color("#4a5764"), 0.56, 0.24)
	_mats["tower_bronze"] = _tinted_pbr("dark_metal", Color("#6c5b4b"), 0.42, 0.65)
	_mats["terracotta"] = _tinted_pbr("stucco_coral", Color("#aa543c"), 0.82, 0.02)
	_mats["slate_roof"] = _tinted_pbr("concrete", Color("#43505c"), 0.72, 0.14)
	_mats["crane_amber"] = _tinted_pbr("corrugated_metal", Color("#d2962e"), 0.48, 0.45)
	_mats["beacon_white"] = _make_simple_mat(Color("#e8e2d8"), 0.62, 0.05)
	_mats["beacon_coral"] = _make_simple_mat(Color("#be4536"), 0.65, 0.05)
	_mats["hydrant_red"] = _make_simple_mat(Color("#c03028"), 0.38, 0.25)
	_mats["bin_green"] = _make_simple_mat(Color("#274d3b"), 0.62, 0.18)
	_mats["iron_black"] = _make_simple_mat(Color("#1d2126"), 0.52, 0.65)
	_mats["awning_teal"] = _make_simple_mat(Color("#328488"), 0.72, 0.04)
	_mats["awning_coral"] = _make_simple_mat(Color("#cb6048"), 0.72, 0.04)
	_mats["awning_amber"] = _make_simple_mat(Color("#d4964c"), 0.72, 0.04)
	_mats["court_blue"] = _make_simple_mat(Color("#2d5f84"), 0.76, 0.0)
	_mats["court_orange"] = _make_simple_mat(Color("#b65f34"), 0.78, 0.0)

	_mats["cont_coral"] = _tinted_pbr("corrugated_metal", Color("#b04736"), 0.55, 0.55)
	_mats["cont_slate"] = _tinted_pbr("corrugated_metal", Color("#2a4a62"), 0.55, 0.55)
	_mats["cont_amber"] = _tinted_pbr("corrugated_metal", Color("#be812c"), 0.55, 0.55)
	_mats["cont_teal"] = _tinted_pbr("corrugated_metal", Color("#2b6c6e"), 0.55, 0.55)

	_mat_win_dark = ProcAssets.get_material("window_dark")
	_mat_win_lobby = ProcAssets.get_material("window_lit")

	_mat_win_evening = StandardMaterial3D.new()
	_mat_win_evening.albedo_color = Color("#2b3e4c")
	_mat_win_evening.metallic = 0.65
	_mat_win_evening.roughness = 0.18
	_mat_win_evening.emission_enabled = true
	_mat_win_evening.emission = Color("#ffc46b")
	_mat_win_evening.emission_energy_multiplier = 0.9

	_mat_helipad = StandardMaterial3D.new()
	_mat_helipad.albedo_color = Color("#f0b84b")
	_mat_helipad.emission_enabled = true
	_mat_helipad.emission = Color("#e0a458")
	_mat_helipad.emission_energy_multiplier = 0.85
	_mat_helipad.roughness = 0.45

	_mat_pool = StandardMaterial3D.new()
	_mat_pool.albedo_color = Color("#24b8c2")
	_mat_pool.roughness = 0.10
	_mat_pool.metallic = 0.15
	_mat_pool.clearcoat_enabled = true
	_mat_pool.clearcoat = 0.85
	_mat_pool.emission_enabled = true
	_mat_pool.emission = Color("#137c88")
	_mat_pool.emission_energy_multiplier = 0.35

	_mat_sig_red = _make_emissive_mat(Color("#ff3028"), 3.2)
	_mat_sig_yellow = _make_emissive_mat(Color("#ffbe2e"), 3.2)
	_mat_sig_green = _make_emissive_mat(Color("#2ce878"), 3.2)


func _tinted_pbr(base_key: String, tint: Color, rough_mul: float, met: float) -> StandardMaterial3D:
	var base: StandardMaterial3D = ProcAssets.get_material(base_key)
	var m: StandardMaterial3D = base.duplicate()
	m.albedo_color = tint
	m.roughness = clampf(rough_mul, 0.1, 1.0)
	m.metallic = met
	return m


func _make_simple_mat(col: Color, rough: float, met: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	return m


func _make_emissive_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.2
	return m


func _update_window_glow() -> void:
	var tod := GameState.time_of_day
	var night_w := 0.0
	if tod >= 19.4 or tod < 5.5:
		night_w = 1.0
	elif tod >= 17.6:
		night_w = (tod - 17.6) / 1.8
	elif tod < 6.8:
		night_w = 1.0 - (tod - 5.5) / 1.3
	night_w = clampf(night_w, 0.0, 1.0)

	_mat_win_evening.emission_energy_multiplier = lerpf(0.0, 1.65, night_w)
	_mat_win_evening.albedo_color = Color("#244558").lerp(Color("#ffd68c"), night_w * 0.85)
	_mat_win_lobby.emission_energy_multiplier = lerpf(0.22, 1.85, night_w)
	_mat_win_lobby.albedo_color = Color("#345a6e").lerp(Color("#ffe2a6"), night_w * 0.85)


# ---------------------------------------------------------------------------
# Spatial Safety & Placement Checks
# ---------------------------------------------------------------------------

func _is_point_clear_of_roads(x: float, z: float) -> bool:
	if CityData.distance_to_nearest_road(x, z) < ROAD_CLEARANCE:
		return false
	if absf(x - 280.0) < HIGHWAY_CLEARANCE and z >= -555.0 and z <= 505.0:
		return false
	# Keep Harbor Bridge lanes & approaches wide open
	if z >= 460.0 and z <= 715.0:
		if absf(x - 80.0) < 24.0 or absf(x + 120.0) < 24.0:
			return false
	return true


func _is_rect_clear_of_shops(rect: Rect2) -> bool:
	for s in CityData.SHOPS:
		var sx := float(s["x"])
		var sz := float(s["z"])
		var yaw := float(s["yaw"])
		var fwd := Vector2(sin(yaw), cos(yaw))
		var rgt := Vector2(cos(yaw), -sin(yaw))
		# Reserve 28m width x 34m depth around each shop doorway & storefront shell
		var shop_center := Vector2(sx, sz) - fwd * 6.0
		var ext_x := absf(fwd.x) * 18.0 + absf(rgt.x) * 16.0
		var ext_z := absf(fwd.y) * 18.0 + absf(rgt.y) * 16.0
		var shop_rect := Rect2(shop_center - Vector2(ext_x, ext_z), Vector2(ext_x * 2.0, ext_z * 2.0))
		if rect.intersects(shop_rect):
			return false
	return true


func _world_extents_for_yaw(w: float, d: float, yaw: float) -> Vector2:
	var c := absf(cos(yaw))
	var s := absf(sin(yaw))
	return Vector2(w * c + d * s, w * s + d * c)


func _can_place_footprint(cx: float, cz: float, w: float, d: float, allow_shallow_edge: bool = false, yaw: float = 0.0) -> bool:
	var ext := _world_extents_for_yaw(w, d, yaw)
	var hw := ext.x * 0.5
	var hd := ext.y * 0.5
	if absf(cx) + hw > 765.0 or absf(cz) + hd > 815.0:
		return false

	# Keep (24, 24) player spawn plaza completely clear
	var dx_sp := maxf(0.0, absf(cx - CityData.SPAWN_POS.x) - hw)
	var dz_sp := maxf(0.0, absf(cz - CityData.SPAWN_POS.z) - hd)
	if Vector2(dx_sp, dz_sp).length() < SPAWN_CLEARANCE:
		return false

	# Check center, corners, and edge midpoints against roads, bridges, ramps, and water
	var samples := [
		Vector2(cx, cz),
		Vector2(cx - hw, cz - hd),
		Vector2(cx + hw, cz - hd),
		Vector2(cx - hw, cz + hd),
		Vector2(cx + hw, cz + hd),
		Vector2(cx - hw, cz),
		Vector2(cx + hw, cz),
		Vector2(cx, cz - hd),
		Vector2(cx, cz + hd),
	]
	var min_allowed_h := -0.65 if allow_shallow_edge else -0.35
	for p in samples:
		if not _is_point_clear_of_roads(p.x, p.y):
			return false
		if CityData.is_water(p.x, p.y):
			return false
		if CityData.get_ground_height(p.x, p.y) < min_allowed_h:
			return false

	var rect := Rect2(cx - hw - ALLEY_GAP * 0.5, cz - hd - ALLEY_GAP * 0.5, ext.x + ALLEY_GAP, ext.y + ALLEY_GAP)
	if not _is_rect_clear_of_shops(rect):
		return false

	for existing in _placed_rects:
		if rect.intersects(existing):
			return false

	return true


func _reserve_footprint(cx: float, cz: float, w: float, d: float, yaw: float = 0.0) -> void:
	var ext := _world_extents_for_yaw(w, d, yaw)
	var hw := ext.x * 0.5
	var hd := ext.y * 0.5
	_placed_rects.append(Rect2(cx - hw - ALLEY_GAP * 0.5, cz - hd - ALLEY_GAP * 0.5, ext.x + ALLEY_GAP, ext.y + ALLEY_GAP))


func _sample_footprint_heights(cx: float, cz: float, w: float, d: float, yaw: float = 0.0) -> Dictionary:
	var ext := _world_extents_for_yaw(w, d, yaw)
	var hw := ext.x * 0.48
	var hd := ext.y * 0.48
	var pts := [
		Vector2(cx, cz),
		Vector2(cx - hw, cz - hd),
		Vector2(cx + hw, cz - hd),
		Vector2(cx - hw, cz + hd),
		Vector2(cx + hw, cz + hd),
	]
	var min_h := 999.0
	var max_h := -999.0
	for p in pts:
		var h := CityData.get_ground_height(p.x, p.y)
		min_h = minf(min_h, h)
		max_h = maxf(max_h, h)
	return {"min_h": min_h, "max_h": max_h, "center_h": CityData.get_ground_height(cx, cz)}


# ---------------------------------------------------------------------------
# Exterior Shop Buildings (All 9 CityData.SHOPS) & Recreation Park
# ---------------------------------------------------------------------------

func _generate_shop_buildings() -> void:
	for s in CityData.SHOPS:
		var sid := String(s["id"])
		var sx := float(s["x"])
		var sz := float(s["z"])
		var yaw := float(s["yaw"])
		var accent: Color = s.get("color", Color("#e0a458"))
		var label := String(s["name"]).to_upper()
		var fwd := Vector2(sin(yaw), cos(yaw))
		var base_y := CityData.get_ground_height(sx, sz)

		if sid == "petrol_station":
			_build_petrol_station_exterior(sx, sz, yaw, base_y, accent, label)
			continue

		var layout := CityData.get_shop_layout(sid)
		var bsize: Vector3 = layout.get("building_size", Vector3(14.0, 5.4, 12.0))
		var bw := bsize.x
		var bd := bsize.z
		var bh := bsize.y + (3.4 if sid == "safehouse" else 0.4)
		var cx := sx - fwd.x * (bd * 0.5 + 0.35)
		var cz := sz - fwd.y * (bd * 0.5 + 0.35)

		_reserve_footprint(cx, cz, bw + 1.0, bd + 1.0, yaw)
		var pack := _create_surface_pack()
		var st_wall: SurfaceTool = pack["wall"]
		var st_trim: SurfaceTool = pack["trim"]
		var st_lobby: SurfaceTool = pack["win_lobby"]
		var st_win_dark: SurfaceTool = pack["win_dark"]
		var st_roof: SurfaceTool = pack["roof"]
		var st_metal: SurfaceTool = pack["metal"]
		var st_accent: SurfaceTool = pack["accent"]

		# Solid plinth + building body + roof parapet
		_add_box(st_trim, Vector3(0.0, -0.35, 0.0), Vector3(bw + 0.8, 0.9, bd + 0.8))
		_add_box(st_wall, Vector3(0.0, bh * 0.5, 0.0), Vector3(bw, bh, bd))
		_add_parapet(st_trim, Vector3(0.0, bh, 0.0), bw, bd, 0.85, 0.45)
		_add_box(st_roof, Vector3(0.0, bh + 0.08, 0.0), Vector3(bw - 0.6, 0.16, bd - 0.6))
		_add_rooftop_hvac_and_tank(st_metal, st_trim, Vector3(0.0, bh + 0.16, 0.0), bw * 0.72, bd * 0.72, sid in ["safehouse", "market"])

		# Real glazed entrance door, canopy, storefront windows, sconces & drain pipe
		ArchKit.add_entrance_door(st_trim, st_metal, st_lobby, Vector3(0.0, 0.0, bd * 0.5), 2.8, 2.9, 1.0)
		ArchKit.add_drain_pipe(st_metal, Vector3(bw * 0.5 + 0.06, 0.0, bd * 0.5 - 0.25), bh)
		ArchKit.add_wall_sconce(st_metal, st_lobby, Vector3(-2.1, 2.2, bd * 0.5), 1.0)
		ArchKit.add_wall_sconce(st_metal, st_lobby, Vector3(2.1, 2.2, bd * 0.5), 1.0)

		if sid == "dealer":
			ArchKit.add_storefront_bay_z(st_trim, st_metal, st_win_dark, Vector3(-bw * 0.29, 2.4, bd * 0.5), bw * 0.34, 4.0, 1.0)
			ArchKit.add_storefront_bay_z(st_trim, st_metal, st_win_dark, Vector3(bw * 0.29, 2.4, bd * 0.5), bw * 0.34, 4.0, 1.0)
		elif sid == "garage":
			for gx in [-bw * 0.28, bw * 0.28]:
				_add_box(st_trim, Vector3(gx, 2.2, bd * 0.5 + 0.12), Vector3(4.2, 3.8, 0.22))
				_add_box(st_metal, Vector3(gx, 2.1, bd * 0.5 + 0.20), Vector3(3.7, 3.4, 0.14))
				_add_box(st_accent, Vector3(gx - 2.3, 0.55, bd * 0.5 + 0.9), Vector3(0.22, 1.1, 0.22))
				_add_box(st_accent, Vector3(gx + 2.3, 0.55, bd * 0.5 + 0.9), Vector3(0.22, 1.1, 0.22))
		else:
			if bw > 11.0:
				ArchKit.add_storefront_bay_z(st_trim, st_metal, st_lobby, Vector3(-bw * 0.28, 1.9, bd * 0.5), bw * 0.28, 2.8, 1.0)
				ArchKit.add_storefront_bay_z(st_trim, st_metal, st_lobby, Vector3(bw * 0.28, 1.9, bd * 0.5), bw * 0.28, 2.8, 1.0)
			_add_sloped_awning(st_accent, st_metal, Vector3(0.0, 3.65, bd * 0.5 + 0.9), bw * 0.78, 1.9)

		if sid == "safehouse":
			_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 6.2, 0.0), bw, bd, 2.0, 3.6, false, 3)
			_add_balcony_row(st_trim, st_metal, Vector3(0.0, 4.9, bd * 0.5), bw * 0.72, 1.55)
		else:
			_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.2, 0.0), bw, bd, 1.9, 4.2, true, 1)

		var wall_k := "pastel_cream"
		var roof_k := "roof_tar"
		var acc_k := "awning_coral"
		match sid:
			"clothing":
				wall_k = "marble"; acc_k = "awning_amber"
			"guns":
				wall_k = "brick_red"; acc_k = "awning_coral"
			"food":
				wall_k = "stucco_warm"; acc_k = "awning_coral"
			"barber":
				wall_k = "pastel_mint"; acc_k = "awning_teal"
			"dealer":
				wall_k = "tower_slate"; acc_k = "metal_yellow"
			"garage":
				wall_k = "corrugated"; acc_k = "metal_yellow"
			"market":
				wall_k = "pastel_cream"; acc_k = "awning_teal"
			"safehouse":
				wall_k = "stucco_warm"; acc_k = "awning_amber"

		var mat_map := {
			"wall": _mats[wall_k],
			"trim": _mats["concrete"],
			"win_lit": _mat_win_evening,
			"win_dark": _mats["glass_storefront"] if sid == "dealer" else _mat_win_dark,
			"win_lobby": _mat_win_lobby,
			"roof": _mats[roof_k],
			"metal": _mats["dark_metal"],
			"accent": _mats[acc_k],
		}
		var b_node := _commit_building_mesh("Shop_%s" % sid, Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(bw, bh, bd), 440.0)
		_add_neon_sign(b_node, label, accent, Vector3(0.0, 4.25 if sid != "safehouse" else 4.35, bd * 0.5 + 0.34), 0.0, minf(bw * 0.62, 7.6), 1.25, 340.0)
		_building_records.append({"name": String(s["name"]), "district": "shop", "pos": Vector3(cx, base_y, cz), "size": Vector3(bw, bh, bd), "yaw": yaw})


func _build_petrol_station_exterior(sx: float, sz: float, yaw: float, base_y: float, accent: Color, label: String) -> void:
	# Convenience mart sits behind pumps at -Z; drive-under steel canopy spans over 4 fuel dispensers at +Z
	var fwd := Vector2(sin(yaw), cos(yaw))
	var cx := sx - fwd.x * 6.0
	var cz := sz - fwd.y * 6.0
	_reserve_footprint(cx, cz, 22.0, 20.0, yaw)

	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_metal: SurfaceTool = pack["metal"]
	var st_accent: SurfaceTool = pack["accent"]
	var st_roof: SurfaceTool = pack["roof"]

	var colliders: Array[Dictionary] = []
	# Convenience store rear building
	_add_box(st_wall, Vector3(0.0, 2.3, -4.5), Vector3(14.0, 4.6, 8.2))
	_add_box(st_trim, Vector3(0.0, 4.75, -4.5), Vector3(14.6, 0.38, 8.8))
	ArchKit.add_entrance_door(st_trim, st_metal, st_lobby, Vector3(0.0, 0.0, -0.4), 2.4, 2.6, 1.0)
	ArchKit.add_storefront_bay_z(st_trim, st_metal, st_lobby, Vector3(-4.2, 1.8, -0.4), 4.2, 2.6, 1.0)
	ArchKit.add_storefront_bay_z(st_trim, st_metal, st_lobby, Vector3(4.2, 1.8, -0.4), 4.2, 2.6, 1.0)
	colliders.append({"pos": Vector3(0.0, 2.3, -4.5), "size": Vector3(14.0, 4.6, 8.2)})

	# Drive-under canopy apron (clear 4.4m headroom!)
	_add_box(st_roof, Vector3(0.0, 4.9, 5.2), Vector3(19.0, 0.65, 9.6))
	_add_box(st_accent, Vector3(0.0, 5.28, 5.2), Vector3(19.3, 0.24, 9.9))
	for cx_col in [-3.4, 3.4]:
		for cz_col in [2.4, 7.8]:
			_add_cyl(st_trim, Vector3(cx_col, 2.4, cz_col), 0.28, 0.30, 4.8, 8)
			colliders.append({"pos": Vector3(cx_col, 2.4, cz_col), "size": Vector3(0.65, 4.8, 0.65)})

	# 4 Fuel dispenser islands with hoses/nozzles & payment terminals
	for ix in [-3.4, 3.4]:
		_add_box(st_trim, Vector3(ix, 0.14, 5.1), Vector3(1.5, 0.28, 4.8))
		colliders.append({"pos": Vector3(ix, 0.55, 5.1), "size": Vector3(1.3, 1.1, 4.4)})
		for iz in [3.8, 6.4]:
			_add_box(st_wall, Vector3(ix, 1.12, iz), Vector3(0.85, 1.72, 0.56))
			_add_box(st_accent, Vector3(ix, 1.65, iz), Vector3(0.88, 0.34, 0.60))
			_add_box(st_metal, Vector3(ix + 0.48, 1.0, iz), Vector3(0.10, 0.88, 0.10))

	# Forecourt apron slab
	_add_box(st_trim, Vector3(0.0, 0.02, 5.2), Vector3(20.0, 0.06, 11.4))

	var mat_map := {
		"wall": _mats["metal_white"],
		"trim": _mats["concrete"],
		"win_lobby": _mat_win_lobby,
		"metal": _mats["dark_metal"],
		"accent": _mats["metal_yellow"],
		"roof": _mats["tower_slate"],
	}
	var b_node := _commit_building_mesh("Shop_petrol_station", Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(20.0, 5.6, 18.0), 480.0, false, colliders)
	_add_neon_sign(b_node, label, accent, Vector3(0.0, 5.0, 10.08), 0.0, 9.6, 1.15, 360.0)
	_add_neon_sign(b_node, "FUEL 93  $85", Color("#4ba3a6"), Vector3(9.4, 3.8, 9.4), 0.0, 2.8, 2.2, 300.0)
	_building_records.append({"name": "Solara Fuel & Mart", "district": "shop", "pos": Vector3(cx, base_y, cz), "size": Vector3(20.0, 5.6, 18.0), "yaw": yaw})


func _generate_recreation_park() -> void:
	# Palms Recreation Park inside CityData.PARKS ("palms_rec" -> Rect2(-294, -294, 148, 148))
	var park := Node3D.new()
	park.name = "PalmsRecreationPark"
	_props_root.add_child(park)

	var body := StaticBody3D.new()
	body.name = "ParkColliders"
	park.add_child(body)

	var center := Vector3(-220.0, 0.0, -220.0)
	var base_y := maxf(CityData.get_ground_height(center.x, center.z), 0.04)
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"] # court blue
	var st_trim: SurfaceTool = pack["trim"] # plaza stone paths & concrete
	var st_accent: SurfaceTool = pack["accent"] # basketball paint & playground
	var st_metal: SurfaceTool = pack["metal"] # goal posts & poles
	var st_roof: SurfaceTool = pack["roof"] # turf green field
	var st_win: SurfaceTool = pack["win_lobby"] # white paint lines

	# Paved walking cross-paths (with colliders so players stand flush on top)
	_add_box(st_trim, Vector3(center.x, base_y + 0.02, center.z), Vector3(110.0, 0.05, 5.0))
	_add_box(st_trim, Vector3(center.x, base_y + 0.02, center.z), Vector3(5.0, 0.05, 110.0))
	for p_sz: Vector3 in [Vector3(110.0, 0.05, 5.0), Vector3(5.0, 0.05, 110.0)]:
		var cs_walk := CollisionShape3D.new()
		var bs_walk := BoxShape3D.new()
		bs_walk.size = p_sz
		cs_walk.shape = bs_walk
		cs_walk.position = Vector3(center.x, base_y + 0.02, center.z)
		body.add_child(cs_walk)

	# Basketball Court (SW quadrant of park)
	var bc := Vector3(center.x - 24.0, base_y + 0.05, center.z + 24.0)
	_add_box(st_wall, bc, Vector3(28.0, 0.06, 16.0))
	_add_box(st_win, bc + Vector3(0.0, 0.04, 0.0), Vector3(0.18, 0.02, 15.6))
	_add_box(st_accent, bc + Vector3(-11.2, 0.04, 0.0), Vector3(5.2, 0.02, 5.0))
	_add_box(st_accent, bc + Vector3(11.2, 0.04, 0.0), Vector3(5.2, 0.02, 5.0))
	for sx_v in [-1.0, 1.0]:
		var sx: float = float(sx_v)
		var px: float = bc.x + sx * 13.5
		_add_cyl(st_metal, Vector3(px, base_y + 1.9, bc.z), 0.11, 0.13, 3.8, 8)
		_add_box(st_win, Vector3(px - sx * 0.65, base_y + 3.25, bc.z), Vector3(0.14, 1.25, 1.9))
		_add_box(st_accent, Vector3(px - sx * 1.0, base_y + 2.9, bc.z), Vector3(0.55, 0.08, 0.55))
		var cs_p := CollisionShape3D.new()
		var bs_p := BoxShape3D.new()
		bs_p.size = Vector3(0.5, 3.8, 0.5)
		cs_p.shape = bs_p
		cs_p.position = Vector3(px, base_y + 1.9, bc.z)
		body.add_child(cs_p)

	# Mini Football / Soccer Turf Field (SE quadrant)
	var fc := Vector3(center.x + 28.0, base_y + 0.04, center.z + 24.0)
	_add_box(st_roof, fc, Vector3(36.0, 0.05, 22.0))
	_add_box(st_win, fc + Vector3(0.0, 0.04, 0.0), Vector3(0.2, 0.02, 21.4))
	_add_box(st_win, fc + Vector3(0.0, 0.04, 10.7), Vector3(35.6, 0.02, 0.2))
	_add_box(st_win, fc + Vector3(0.0, 0.04, -10.7), Vector3(35.6, 0.02, 0.2))
	for sx_v in [-1.0, 1.0]:
		var sx: float = float(sx_v)
		var gx: float = fc.x + sx * 17.5
		for sz in [-3.4, 3.4]:
			_add_cyl(st_win, Vector3(gx, base_y + 1.3, fc.z + sz), 0.08, 0.08, 2.6, 6)
		_add_box(st_win, Vector3(gx, base_y + 2.6, fc.z), Vector3(0.16, 0.16, 7.0))

	# Playground frame (NW quadrant)
	var pg := Vector3(center.x - 24.0, base_y + 0.05, center.z - 24.0)
	_add_box(st_trim, pg, Vector3(16.0, 0.08, 12.0))
	_add_box(st_accent, pg + Vector3(-2.5, 1.2, 0.0), Vector3(2.4, 2.4, 2.4))
	_add_box(st_metal, pg + Vector3(3.0, 1.4, 0.0), Vector3(4.8, 0.14, 0.14))
	for lx in [0.8, 5.2]:
		_add_cyl(st_metal, pg + Vector3(lx, 1.4, -0.8), 0.08, 0.08, 2.8, 6)
		_add_cyl(st_metal, pg + Vector3(lx, 1.4, 0.8), 0.08, 0.08, 2.8, 6)

	var mat_map := {
		"wall": _mats["court_blue"],
		"trim": _mats["plaza_stone"],
		"accent": _mats["court_orange"],
		"metal": _mats["dark_metal"],
		"roof": _mats["grass"],
		"win_lobby": _mats["road_line_white"],
	}
	var mesh := ArrayMesh.new()
	for key in pack.keys():
		var st: SurfaceTool = pack[key]
		var arr := st.commit_to_arrays()
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null or (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		var sidx := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(sidx, mat_map.get(key, _mats["concrete"]))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.visibility_range_end = 420.0
	park.add_child(mi)


# ---------------------------------------------------------------------------
# Building Generation Across All Districts (80+ Buildings)
# ---------------------------------------------------------------------------

func _generate_all_buildings() -> void:
	var downtown_names := [
		"SOLARA TOWER", "VEGA CORP", "APEX BANK", "DORADO PLAZA", "PALOMA SUITES",
		"OCEANIC CTR", "BAYVIEW FIN", "SUNSET CLUB", "SOLARIS ONE", "CORAL TOWER",
		"HARBOR LIFE", "PACIFICA", "MERIDIAN", "VANGUARD", "ALTAMIRA", "COASTLINE",
	]
	var old_town_names := [
		"CAFE SOL", "BODEGA 88", "LA PALMA", "BAR RIO", "CASA VERDE",
		"SALON SOL", "TROPICANA", "EL FARO", "CANTINA 7", "MERCADO",
		"PATIO 24", "MARISCOS", "HOTEL LUNA", "TABACO",
	]
	var port_names := [
		"PORT AUTH", "CARGO BAY 1", "FREIGHT 4", "HARBOR DEPOT",
		"DOCKSIDE", "LOGISTICS", "BERTH 9", "MARINE CO",
	]
	var boardwalk_names := [
		"SURF & SUN", "ARCADE", "TIKI GRILL", "GELATO", "BOARDWALK", "WAVE BAR",
	]
	var highway_names := [
		"COAST INN", "SOLARA MOTEL", "BAY PLAZA", "PALM COURT", "ROADSIDE", "SUN MOTEL",
	]

	# 1. Downtown Towers (4 central blocks + high-rise skyline around (0, 0))
	var dt_slots: Array[Dictionary] = [
		# Central block [-120..80, -120..80] (avoiding spawn (24,24) and clothing (56,-30))
		{"x": -82.0, "z": -82.0, "w": 30.0, "d": 28.0, "h": 68.0, "yaw": 0.0, "heli": true},
		{"x": -28.0, "z": -82.0, "w": 26.0, "d": 26.0, "h": 54.0, "yaw": PI},
		{"x": -82.0, "z": -24.0, "w": 28.0, "d": 32.0, "h": 60.0, "yaw": -PI * 0.5},
		{"x": -30.0, "z": -26.0, "w": 24.0, "d": 24.0, "h": 42.0, "yaw": 0.0},
		{"x": -82.0, "z": 38.0, "w": 30.0, "d": 28.0, "h": 52.0, "yaw": -PI * 0.5},
		{"x": -32.0, "z": 46.0, "w": 22.0, "d": 22.0, "h": 38.0, "yaw": 0.0},

		# East Downtown block [80..280, -120..80] (avoiding food (104,20) and dealer (252,-40))
		{"x": 122.0, "z": -82.0, "w": 30.0, "d": 26.0, "h": 64.0, "yaw": PI},
		{"x": 182.0, "z": -82.0, "w": 28.0, "d": 28.0, "h": 82.0, "yaw": 0.0, "heli": true},
		{"x": 234.0, "z": -82.0, "w": 24.0, "d": 22.0, "h": 44.0, "yaw": PI * 0.5},
		{"x": 180.0, "z": -22.0, "w": 32.0, "d": 28.0, "h": 58.0, "yaw": 0.0},
		{"x": 122.0, "z": -34.0, "w": 24.0, "d": 24.0, "h": 48.0, "yaw": -PI * 0.5},
		{"x": 176.0, "z": 42.0, "w": 30.0, "d": 28.0, "h": 50.0, "yaw": 0.0},
		{"x": 234.0, "z": 42.0, "w": 26.0, "d": 26.0, "h": 40.0, "yaw": PI * 0.5},

		# North Downtown block [-120..80, -320..-120] (avoiding safehouse (-20,-144))
		{"x": -82.0, "z": -166.0, "w": 28.0, "d": 26.0, "h": 56.0, "yaw": -PI * 0.5},
		{"x": 42.0, "z": -166.0, "w": 28.0, "d": 26.0, "h": 62.0, "yaw": PI * 0.5},
		{"x": -82.0, "z": -224.0, "w": 28.0, "d": 26.0, "h": 46.0, "yaw": -PI * 0.5},
		{"x": -20.0, "z": -224.0, "w": 32.0, "d": 28.0, "h": 72.0, "yaw": 0.0, "heli": true},
		{"x": 42.0, "z": -224.0, "w": 28.0, "d": 26.0, "h": 50.0, "yaw": PI * 0.5},
		{"x": -82.0, "z": -282.0, "w": 26.0, "d": 24.0, "h": 40.0, "yaw": PI},
		{"x": -20.0, "z": -282.0, "w": 28.0, "d": 24.0, "h": 48.0, "yaw": PI},
		{"x": 42.0, "z": -282.0, "w": 26.0, "d": 24.0, "h": 44.0, "yaw": PI},

		# West Downtown block [-320..-120, -120..80] (avoiding guns (-144,40))
		{"x": -162.0, "z": -82.0, "w": 28.0, "d": 26.0, "h": 54.0, "yaw": PI * 0.5},
		{"x": -220.0, "z": -82.0, "w": 30.0, "d": 26.0, "h": 48.0, "yaw": PI},
		{"x": -278.0, "z": -82.0, "w": 26.0, "d": 26.0, "h": 38.0, "yaw": -PI * 0.5},
		{"x": -162.0, "z": -22.0, "w": 28.0, "d": 26.0, "h": 44.0, "yaw": PI * 0.5},
		{"x": -224.0, "z": -22.0, "w": 28.0, "d": 28.0, "h": 42.0, "yaw": 0.0},
		{"x": -278.0, "z": 38.0, "w": 26.0, "d": 28.0, "h": 34.0, "yaw": -PI * 0.5},
	]
	for i in range(dt_slots.size()):
		var sl := dt_slots[i]
		_try_spawn_downtown_tower(
			float(sl["x"]), float(sl["z"]),
			float(sl["w"]), float(sl["d"]), float(sl["h"]),
			float(sl["yaw"]),
			bool(sl.get("heli", false)),
			downtown_names[i % downtown_names.size()]
		)

	# 2. Old Town (pastel stucco, wrought-iron balconies, tiled pitched overhangs)
	var ot_slots: Array[Vector4] = [
		# Block [-320..-120, 80..280] (avoiding barber (-144, 140))
		Vector4(-280.0, 118.0, 22.0, 18.0),
		Vector4(-220.0, 118.0, 24.0, 18.0),
		Vector4(-172.0, 114.0, 18.0, 16.0),
		Vector4(-280.0, 180.0, 22.0, 20.0),
		Vector4(-220.0, 180.0, 26.0, 20.0),
		Vector4(-280.0, 240.0, 24.0, 18.0),
		Vector4(-220.0, 240.0, 22.0, 18.0),
		Vector4(-162.0, 240.0, 22.0, 18.0),
		# Block [-520..-320, 80..280]
		Vector4(-362.0, 120.0, 22.0, 18.0),
		Vector4(-420.0, 120.0, 24.0, 18.0),
		Vector4(-478.0, 120.0, 20.0, 18.0),
		Vector4(-362.0, 180.0, 22.0, 20.0),
		Vector4(-420.0, 180.0, 24.0, 20.0),
		Vector4(-478.0, 180.0, 20.0, 18.0),
		Vector4(-362.0, 240.0, 24.0, 18.0),
		Vector4(-420.0, 240.0, 22.0, 18.0),
		# Block [-120..80, 80..280] (mixed Old Town / Midtown)
		Vector4(-80.0, 120.0, 24.0, 20.0),
		Vector4(-20.0, 120.0, 26.0, 20.0),
		Vector4(40.0, 120.0, 24.0, 20.0),
		Vector4(-80.0, 184.0, 24.0, 20.0),
		Vector4(40.0, 184.0, 24.0, 20.0),
		Vector4(-80.0, 242.0, 24.0, 18.0),
		Vector4(-20.0, 242.0, 26.0, 18.0),
		Vector4(40.0, 242.0, 24.0, 18.0),
	]
	for i in range(ot_slots.size()):
		var v := ot_slots[i]
		var floors := 2 + (i % 3)
		var yaw := 0.0 if v.y > 200.0 else (PI if v.y < 140.0 else (PI * 0.5 if int(v.x) > -200 else -PI * 0.5))
		_try_spawn_old_town(v.x, v.y, v.z, v.w, float(floors) * 4.4 + 2.2, yaw, old_town_names[i % old_town_names.size()], i)

	# 3. Palms Suburbs (pitched-roof villas with porches & pools; [-300..-140, -300..-140] reserved for Palms Recreation Park)
	var sub_blocks: Array[Rect2] = [
		Rect2(-300.0, -500.0, 160.0, 160.0),
		Rect2(-500.0, -300.0, 160.0, 160.0),
		Rect2(-500.0, -500.0, 160.0, 160.0),
		Rect2(-100.0, -500.0, 160.0, 160.0),
	]
	var sub_idx := 0
	for blk in sub_blocks:
		for gz in range(3):
			for gx in range(3):
				# Skip center cell of each block for backyard lush space, keeping 8 perimeter villas per block
				if gx == 1 and gz == 1:
					continue
				var vx := blk.position.x + 26.0 + float(gx) * 54.0
				var vz := blk.position.y + 26.0 + float(gz) * 54.0
				var vw := 15.0 + float((sub_idx * 3) % 5)
				var vd := 13.0 + float((sub_idx * 5) % 4)
				var vyaw := PI if gz == 0 else (0.0 if gz == 2 else (-PI * 0.5 if gx == 0 else PI * 0.5))
				var has_pool := (sub_idx % 3 != 1)
				var stories := 2 if (sub_idx % 3 == 0) else 1
				_try_spawn_suburban_villa(vx, vz, vw, vd, stories, vyaw, has_pool, sub_idx)
				sub_idx += 1

	# 4. Coastal Highway & East Midtown blocks [80..280, -520..-120] & [80..280, 80..280]
	var hw_slots: Array[Vector4] = [
		Vector4(124.0, -162.0, 26.0, 20.0),
		Vector4(182.0, -162.0, 28.0, 22.0),
		Vector4(236.0, -162.0, 22.0, 20.0),
		Vector4(124.0, -280.0, 26.0, 20.0),
		Vector4(234.0, -280.0, 24.0, 20.0),
		Vector4(124.0, -362.0, 26.0, 20.0),
		Vector4(234.0, -362.0, 24.0, 20.0),
		Vector4(124.0, -478.0, 26.0, 20.0),
		Vector4(182.0, -478.0, 28.0, 22.0),
		Vector4(234.0, -478.0, 24.0, 20.0),
		Vector4(124.0, 122.0, 26.0, 22.0),
		Vector4(182.0, 122.0, 28.0, 22.0),
		Vector4(234.0, 122.0, 24.0, 20.0),
		Vector4(124.0, 238.0, 26.0, 22.0),
		Vector4(234.0, 238.0, 24.0, 20.0),
	]
	for i in range(hw_slots.size()):
		var v := hw_slots[i]
		var yaw := PI * 0.5 if v.x > 200.0 else (-PI * 0.5 if v.x < 140.0 else 0.0)
		_try_spawn_coastal_midrise(v.x, v.y, v.z, v.w, 16.0 + float((i % 4) * 5), yaw, highway_names[i % highway_names.size()], i)

	# 5. Commercial Port (corrugated freight warehouses + gantry cranes)
	var port_warehouses: Array[Vector4] = [
		Vector4(-20.0, 326.0, 34.0, 24.0),
		Vector4(36.0, 326.0, 30.0, 24.0),
		Vector4(-168.0, 326.0, 32.0, 22.0),
		Vector4(-230.0, 326.0, 34.0, 24.0),
		Vector4(-282.0, 326.0, 26.0, 22.0),
		Vector4(-22.0, 440.0, 36.0, 22.0),
		Vector4(36.0, 440.0, 28.0, 22.0),
		Vector4(-170.0, 440.0, 32.0, 22.0),
		Vector4(-232.0, 440.0, 32.0, 22.0),
		Vector4(-282.0, 440.0, 24.0, 20.0),
	]
	for i in range(port_warehouses.size()):
		var v := port_warehouses[i]
		var yaw := PI if v.y < 380.0 else 0.0
		_try_spawn_port_warehouse(v.x, v.y, v.z, v.w, 11.5 + float((i % 2) * 3.5), yaw, port_names[i % port_names.size()], i)

	# Gantry cranes along Port docks (tall yellow/amber truss portals!)
	var crane_spots: Array[Vector3] = [
		Vector3(-56.0, 0.0, 504.0),
		Vector3(18.0, 0.0, 504.0),
		Vector3(-186.0, 0.0, 504.0),
	]
	for i in range(crane_spots.size()):
		var cp := crane_spots[i]
		_try_spawn_gantry_crane(cp.x, cp.z, 24.0, 12.0, 28.0, i)

	# 6. Sunset Boardwalk & Coral Beach (pavilions & beachfront resort hotels, clear of z=115,210,295 ramps)
	var bw_spots: Array[Vector4] = [
		# Boardwalk pavilions (x ~ 314..328, clear of boardwalk entry ramps at z=115, 210, 295)
		Vector4(320.0, 146.0, 16.0, 14.0),
		Vector4(320.0, 238.0, 16.0, 14.0),
		Vector4(320.0, 272.0, 16.0, 14.0),
		Vector4(320.0, 322.0, 16.0, 14.0),
		# Coral Beach cabanas & resort hotels (x ~ 318, z in -220..80)
		Vector4(318.0, -180.0, 18.0, 18.0),
		Vector4(318.0, -120.0, 18.0, 18.0),
		Vector4(318.0, -56.0, 20.0, 18.0),
		Vector4(318.0, 8.0, 18.0, 18.0),
		Vector4(318.0, 62.0, 16.0, 16.0),
	]
	for i in range(bw_spots.size()):
		var v := bw_spots[i]
		if i < 4:
			_try_spawn_boardwalk_pavilion(v.x, v.y, v.z, v.w, PI * 0.5, boardwalk_names[i % boardwalk_names.size()], i)
		else:
			_try_spawn_beach_resort(v.x, v.y, v.z, v.w, 14.0 + float((i % 3) * 8.0), PI * 0.5, boardwalk_names[i % boardwalk_names.size()], i)

	# 7. Bayview Marina (Yacht Club, Boathouse & Harbor Tower)
	_try_spawn_marina_yacht_club(228.0, 444.0, 28.0, 20.0, 0.0)
	_try_spawn_marina_boathouse(166.0, 446.0, 24.0, 18.0, 0.0)
	_try_spawn_marina_boathouse(314.0, 444.0, 22.0, 18.0, -PI * 0.5)
	_try_spawn_coastal_midrise(164.0, 344.0, 26.0, 20.0, 18.0, -PI * 0.5, "MARINA INN", 1)

	# 8. Outer Cay Island (Resort villas + Lighthouse Beacon)
	_try_spawn_lighthouse(248.0, 724.0)
	_try_spawn_boardwalk_pavilion(160.0, 718.0, 18.0, 16.0, PI, "CAY CLUB", 2)
	_try_spawn_suburban_villa(-16.0, 720.0, 18.0, 15.0, 2, PI, true, 101)
	_try_spawn_suburban_villa(-176.0, 720.0, 16.0, 14.0, 1, PI * 0.5, true, 102)
	_try_spawn_suburban_villa(140.0, 766.0, 16.0, 14.0, 2, PI, false, 103)

	_prop_counts["buildings"] = _building_records.size()


# ---------------------------------------------------------------------------
# Architectural Mesh Builders (Single Multi-Surface ArrayMesh + Neon + Collider)
# ---------------------------------------------------------------------------

func _create_surface_pack() -> Dictionary:
	var pack := {}
	for key in ["wall", "trim", "win_lit", "win_dark", "win_lobby", "roof", "metal", "accent", "pool"]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		pack[key] = st
	return pack


func _commit_building_mesh(
	b_name: String,
	pos: Vector3,
	yaw: float,
	pack: Dictionary,
	mat_map: Dictionary,
	bounds: Vector3,
	lod_end: float,
	add_collider: bool = true,
	extra_colliders: Array[Dictionary] = []
) -> Node3D:
	var root := Node3D.new()
	root.name = b_name
	root.position = pos
	root.rotation.y = yaw

	var mesh := ArrayMesh.new()
	for key in pack.keys():
		var st: SurfaceTool = pack[key]
		var arr := st.commit_to_arrays()
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
			continue
		if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		var surf_idx := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat: Material = mat_map.get(key, _mats["concrete"])
		mesh.surface_set_material(surf_idx, mat)

	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	mi.visibility_range_end = lod_end
	mi.visibility_range_end_margin = 20.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)

	if add_collider:
		var sb := StaticBody3D.new()
		sb.name = "Collider"
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(bounds.x, bounds.y, bounds.z)
		cs.shape = box
		cs.position = Vector3(0.0, bounds.y * 0.5, 0.0)
		sb.add_child(cs)
		root.add_child(sb)

	if not extra_colliders.is_empty():
		var sb_ex := StaticBody3D.new()
		sb_ex.name = "ExtraColliders"
		for col_def in extra_colliders:
			var cs2 := CollisionShape3D.new()
			var b2 := BoxShape3D.new()
			b2.size = col_def["size"]
			cs2.shape = b2
			cs2.position = col_def["pos"]
			sb_ex.add_child(cs2)
		root.add_child(sb_ex)

	if bounds.y >= 12.0:
		var occ := OccluderInstance3D.new()
		occ.name = "BoxOccluder"
		var bo := BoxOccluder3D.new()
		bo.size = Vector3(maxf(4.0, bounds.x * 0.85), maxf(6.0, bounds.y * 0.86), maxf(4.0, bounds.z * 0.85))
		occ.occluder = bo
		occ.position = Vector3(0.0, bounds.y * 0.45, 0.0)
		root.add_child(occ)

	_buildings_root.add_child(root)
	_chunk_nodes.append({
		"node": root,
		"pos": pos,
		"bounds": bounds,
		"is_building": true,
		"lod_end": lod_end,
	})
	return root


func _add_neon_sign(
	parent: Node3D,
	text: String,
	accent: Color,
	pos: Vector3,
	rot_y: float,
	width: float,
	height: float,
	lod_end: float = 340.0
) -> void:
	var sign_node := Node3D.new()
	sign_node.name = "NeonSign"
	sign_node.position = pos
	sign_node.rotation.y = rot_y

	# Dark backing cabinet
	var back := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(width + 0.24, height + 0.20, 0.18)
	back.mesh = bmesh
	back.material_override = _mats["iron_black"]
	back.visibility_range_end = lod_end
	sign_node.add_child(back)

	# Glowing sign face
	var face := MeshInstance3D.new()
	var qmesh := QuadMesh.new()
	qmesh.size = Vector2(width, height)
	face.mesh = qmesh
	face.position = Vector3(0.0, 0.0, 0.105)
	face.material_override = ProcAssets.make_sign_material(text, accent, Color("#0c1218"), 2.35)
	face.visibility_range_end = lod_end
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sign_node.add_child(face)

	parent.add_child(sign_node)


func _try_spawn_downtown_tower(
	cx: float, cz: float, w: float, d: float, h: float, yaw: float,
	has_helipad: bool, label: String
) -> void:
	if not _can_place_footprint(cx, cz, w, d, false, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, d, yaw)
	var base_y := float(h_info["min_h"])
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]
	var st_accent: SurfaceTool = pack["accent"]

	# Foundation skirt & ground-floor podium + cornice
	var podium_h := 5.2
	_add_box(st_trim, Vector3(0.0, -0.5, 0.0), Vector3(w + 0.6, 1.0, d + 0.6))
	_add_box(st_wall, Vector3(0.0, podium_h * 0.5, 0.0), Vector3(w, podium_h, d))
	_add_box(st_trim, Vector3(0.0, podium_h + 0.28, 0.0), Vector3(w + 0.75, 0.56, d + 0.75))

	# Ground-floor recessed lobby storefront windows on all 4 sides + entrance door + corner drain pipes
	_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.5, 0.0), w, d, 3.2, 4.0, true, 0)
	ArchKit.add_entrance_door(st_trim, st_metal, st_lobby, Vector3(0.0, 0.0, d * 0.5), 3.0, 3.2, 1.0)
	ArchKit.add_drain_pipe(st_metal, Vector3(w * 0.5 + 0.08, 0.0, d * 0.5 - 0.35), podium_h)

	# Tier 1: Main shaft (from podium_h to 64% height)
	var t1_bot := podium_h + 0.55
	var t1_top := h * 0.66
	var t1_w := w * 0.90
	var t1_d := d * 0.90
	_add_box(st_wall, Vector3(0.0, (t1_bot + t1_top) * 0.5, 0.0), Vector3(t1_w, t1_top - t1_bot, t1_d))
	_add_box(st_trim, Vector3(0.0, t1_top + 0.24, 0.0), Vector3(t1_w + 0.6, 0.48, t1_d + 0.6))

	var floor_y := t1_bot + 2.2
	var fl_idx := 1
	while floor_y + 1.8 < t1_top:
		_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, floor_y, 0.0), t1_w, t1_d, 2.1, 3.6, false, fl_idx)
		if fl_idx % 3 == 0:
			_add_balcony_row(st_trim, st_metal, Vector3(0.0, floor_y - 1.05, t1_d * 0.5), t1_w * 0.62, 1.35)
		floor_y += 3.8
		fl_idx += 1

	# Corner vertical architectural fins on Tier 1
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(st_trim, Vector3(sx * t1_w * 0.5, (t1_bot + t1_top) * 0.5, sz * t1_d * 0.5), Vector3(0.85, t1_top - t1_bot + 0.4, 0.85))

	# Tier 2: Setback crown (66% to 100% height)
	var t2_bot := t1_top + 0.48
	var t2_top := h
	var t2_w := t1_w * 0.74
	var t2_d := t1_d * 0.74
	_add_box(st_wall, Vector3(0.0, (t2_bot + t2_top) * 0.5, 0.0), Vector3(t2_w, t2_top - t2_bot, t2_d))
	_add_parapet(st_trim, Vector3(0.0, t2_top, 0.0), t2_w, t2_d, 1.15, 0.55)
	_add_box(st_roof, Vector3(0.0, t2_top + 0.08, 0.0), Vector3(t2_w - 0.6, 0.16, t2_d - 0.6))

	floor_y = t2_bot + 2.2
	while floor_y + 1.8 < t2_top - 0.8:
		_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, floor_y, 0.0), t2_w, t2_d, 2.1, 3.4, false, fl_idx)
		floor_y += 3.8
		fl_idx += 1

	# Rooftop HVAC chillers, water tower / bulkhead, spire / antennas, or Helipad
	_add_rooftop_hvac_and_tank(st_metal, st_trim, Vector3(0.0, t2_top + 0.16, 0.0), t2_w, t2_d, not has_helipad)
	if has_helipad:
		_add_helipad(st_metal, st_accent, Vector3(0.0, t2_top + 0.22, 0.0), minf(t2_w, t2_d) * 0.64)
	else:
		# Tall architectural spire
		var spire_h := clampf(h * 0.22, 7.0, 16.0)
		_add_box(st_trim, Vector3(0.0, t2_top + 1.6, 0.0), Vector3(t2_w * 0.30, 3.2, t2_d * 0.30))
		_add_cyl(st_metal, Vector3(0.0, t2_top + 3.2 + spire_h * 0.5, 0.0), 0.12, 0.55, spire_h, 8)

	var is_glass_style := (_rng.randf() < 0.55)
	var mat_map := {
		"wall": _mats["tower_slate"] if is_glass_style else _mats["tower_limestone"],
		"trim": _mats["tower_limestone"] if is_glass_style else _mats["tower_bronze"],
		"win_lit": _mat_win_evening,
		"win_dark": _mats["glass"] if is_glass_style else _mat_win_dark,
		"win_lobby": _mat_win_lobby,
		"roof": _mats["concrete"],
		"metal": _mats["dark_metal"],
		"accent": _mat_helipad,
	}

	var b_node := _commit_building_mesh(
		"Tower_%s" % label.replace(" ", "_"),
		Vector3(cx, base_y, cz),
		yaw,
		pack,
		mat_map,
		Vector3(w, h, d),
		640.0
	)

	var neon_cols := [Color("#e0a458"), Color("#4ba3a6"), Color("#d96b52"), Color("#f4efe6")]
	var ncol: Color = neon_cols[_rng.randi() % neon_cols.size()]
	_add_neon_sign(b_node, label, ncol, Vector3(0.0, podium_h + 0.55, d * 0.5 + 0.25), 0.0, minf(w * 0.52, 8.8), 1.65, 360.0)
	if h >= 55.0:
		_add_neon_sign(b_node, label, ncol, Vector3(0.0, t2_top - 1.6, t2_d * 0.5 + 0.25), 0.0, minf(t2_w * 0.58, 9.2), 1.9, 560.0)

	_building_records.append({"name": label, "district": "downtown", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_old_town(cx: float, cz: float, w: float, d: float, h: float, yaw: float, label: String, idx: int) -> void:
	if not _can_place_footprint(cx, cz, w, d, false, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, d, yaw)
	var base_y := float(h_info["min_h"])
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]
	var st_accent: SurfaceTool = pack["accent"]

	# Ground plinth & cornice
	_add_box(st_trim, Vector3(0.0, -0.45, 0.0), Vector3(w + 0.5, 1.1, d + 0.5))
	_add_box(st_wall, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d))
	_add_box(st_trim, Vector3(0.0, 4.1, 0.0), Vector3(w + 0.6, 0.36, d + 0.6))

	# Ground-floor shaded storefront awning & lit windows
	_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.1, 0.0), w, d, 2.5, 3.8, true, idx)
	_add_sloped_awning(st_accent, st_metal, Vector3(0.0, 3.65, d * 0.5 + 0.85), w * 0.72, 1.8)

	# Upper stories with recessed framed windows + projecting wrought-iron balconies
	var fy := 6.0
	var fl := 1
	while fy + 1.5 < h - 0.5:
		_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, fy, 0.0), w, d, 2.0, 3.6, false, idx + fl)
		_add_balcony_row(st_trim, st_metal, Vector3(0.0, fy - 1.15, d * 0.5), w * 0.74, 1.45)
		fy += 4.2
		fl += 1

	# Terracotta tiled overhang pitched roof + rooftop AC / chimney
	_add_box(st_trim, Vector3(0.0, h + 0.2, 0.0), Vector3(w + 1.2, 0.4, d + 1.2))
	_add_hip_roof(st_roof, Vector3(0.0, h + 0.4, 0.0), w + 1.4, d + 1.4, 2.6)
	_add_box(st_trim, Vector3(w * 0.25, h + 2.0, -d * 0.2), Vector3(1.1, 1.8, 1.1))
	_add_box(st_metal, Vector3(-w * 0.22, h + 1.5, d * 0.15), Vector3(1.5, 0.9, 1.3))

	var stucco_keys := ["stucco_coral", "pastel_mint", "pastel_cream", "stucco_ochre", "stucco_lavender", "stucco_sky"]
	var wall_key: String = stucco_keys[idx % stucco_keys.size()]
	var awning_keys := ["awning_teal", "awning_coral", "awning_amber"]
	var mat_map := {
		"wall": _mats[wall_key],
		"trim": _mats["pastel_cream"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"win_lobby": _mat_win_lobby,
		"roof": _mats["terracotta"],
		"metal": _mats["iron_black"],
		"accent": _mats[awning_keys[idx % awning_keys.size()]],
	}

	var b_node := _commit_building_mesh(
		"OldTown_%d_%s" % [idx, label.replace(" ", "_")],
		Vector3(cx, base_y, cz),
		yaw,
		pack,
		mat_map,
		Vector3(w, h + 2.4, d),
		450.0
	)
	var sign_cols := [Color("#d96b52"), Color("#4ba3a6"), Color("#e0a458")]
	_add_neon_sign(b_node, label, sign_cols[idx % sign_cols.size()], Vector3(0.0, 4.45, d * 0.5 + 0.35), 0.0, minf(w * 0.56, 6.4), 1.35, 290.0)
	_building_records.append({"name": label, "district": "old_town", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_suburban_villa(
	cx: float, cz: float, w: float, d: float, stories: int, yaw: float, has_pool: bool, idx: int
) -> void:
	var total_d := d + (11.0 if has_pool else 6.0)
	if not _can_place_footprint(cx, cz, w + 2.0, total_d, false, yaw):
		return
	_reserve_footprint(cx, cz, w + 2.0, total_d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, total_d, yaw)
	var min_h := float(h_info["min_h"])
	var max_h := float(h_info["max_h"])
	var floor_base := max_h - min_h + 0.35 # keeps porch & pool comfortably above sloped ground!
	var body_h := 4.2 if stories == 1 else 7.8

	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]
	var st_pool: SurfaceTool = pack["pool"]

	# Raised plinth compensating for suburban slope
	_add_box(st_trim, Vector3(0.0, floor_base * 0.5 - 0.5, 0.0), Vector3(w + 0.8, floor_base + 1.0, d + 0.8))
	_add_box(st_wall, Vector3(0.0, floor_base + body_h * 0.5, 0.0), Vector3(w, body_h, d))
	_add_box(st_trim, Vector3(0.0, floor_base + 3.85, 0.0), Vector3(w + 0.45, 0.28, d + 0.45))

	# Front porch (columns + deck + porch roof overhang facing +Z)
	var porch_d := 2.8
	var porch_w := w * 0.72
	_add_box(st_trim, Vector3(0.0, floor_base * 0.5 - 0.25, d * 0.5 + porch_d * 0.5), Vector3(porch_w, floor_base + 0.4, porch_d))
	_add_box(st_trim, Vector3(0.0, floor_base + 3.65, d * 0.5 + porch_d * 0.5), Vector3(porch_w + 0.5, 0.32, porch_d + 0.4))
	for px in [-porch_w * 0.44, -porch_w * 0.14, porch_w * 0.14, porch_w * 0.44]:
		_add_cyl(st_trim, Vector3(px, floor_base + 1.85, d * 0.5 + porch_d - 0.28), 0.16, 0.19, 3.4, 8)
	# Porch steps
	_add_box(st_trim, Vector3(0.0, floor_base * 0.5 - 0.4, d * 0.5 + porch_d + 0.55), Vector3(3.2, floor_base * 0.65 + 0.2, 1.1))

	# Windows + upper balcony if 2-story
	_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, floor_base + 2.0, 0.0), w, d, 1.8, 3.4, false, idx)
	if stories >= 2:
		_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, floor_base + 5.7, 0.0), w, d, 1.8, 3.4, false, idx + 1)
		_add_balcony_row(st_trim, st_metal, Vector3(0.0, floor_base + 3.9, d * 0.5), porch_w * 0.68, 1.35)

	# Pitched gable/hip roof + chimney
	_add_gable_roof(st_roof, st_trim, Vector3(0.0, floor_base + body_h, 0.0), w + 1.3, d + 1.3, 2.8)
	_add_box(st_trim, Vector3(w * 0.28, floor_base + body_h + 1.6, -d * 0.18), Vector3(0.95, 2.1, 0.95))

	# Backyard swimming pool (-Z side)
	if has_pool:
		var pool_w := w * 0.62
		var pool_d := 4.4
		var pz := -d * 0.5 - 3.2
		_add_box(st_trim, Vector3(0.0, floor_base - 0.35, pz), Vector3(pool_w + 1.2, floor_base + 0.6, pool_d + 1.2))
		_add_box(st_pool, Vector3(0.0, floor_base + 0.02, pz), Vector3(pool_w, 0.14, pool_d))

	var wall_keys := ["pastel_cream", "pastel_mint", "stucco_coral", "stucco_sky", "stucco_ochre"]
	var mat_map := {
		"wall": _mats[wall_keys[idx % wall_keys.size()]],
		"trim": _mats["pastel_cream"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"win_lobby": _mat_win_lobby,
		"roof": _mats["terracotta"] if idx % 2 == 0 else _mats["slate_roof"],
		"metal": _mats["iron_black"],
		"accent": _mats["awning_teal"],
		"pool": _mat_pool,
	}

	var v_colliders: Array[Dictionary] = [
		{"pos": Vector3(0.0, floor_base * 0.5 - 0.25, d * 0.5 + porch_d * 0.5), "size": Vector3(porch_w, floor_base + 0.4, porch_d)},
	]
	if has_pool:
		var pool_w := w * 0.62
		var pool_d := 4.4
		var pz := -d * 0.5 - 3.2
		v_colliders.append({"pos": Vector3(0.0, floor_base - 0.35, pz), "size": Vector3(pool_w + 1.2, floor_base + 0.6, pool_d + 1.2)})

	_commit_building_mesh(
		"Villa_%d" % idx,
		Vector3(cx, min_h, cz),
		yaw,
		pack,
		mat_map,
		Vector3(w, floor_base + body_h + 2.4, d),
		360.0,
		true,
		v_colliders
	)
	_building_records.append({"name": "Villa %d" % idx, "district": "suburbs", "pos": Vector3(cx, min_h, cz), "size": Vector3(w, body_h, d), "yaw": yaw})


func _try_spawn_coastal_midrise(cx: float, cz: float, w: float, d: float, h: float, yaw: float, label: String, idx: int) -> void:
	if not _can_place_footprint(cx, cz, w, d, false, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, d, yaw)
	var base_y := float(h_info["min_h"])
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]

	_add_box(st_trim, Vector3(0.0, -0.4, 0.0), Vector3(w + 0.6, 1.0, d + 0.6))
	_add_box(st_wall, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d))
	_add_box(st_trim, Vector3(0.0, 4.3, 0.0), Vector3(w + 0.65, 0.40, d + 0.65))
	_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.2, 0.0), w, d, 2.6, 4.0, true, idx)

	var fy := 6.4
	var fl := 1
	while fy + 1.8 < h - 0.8:
		_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, fy, 0.0), w, d, 2.0, 3.8, false, idx + fl)
		if fl % 2 == 1:
			_add_balcony_row(st_trim, st_metal, Vector3(0.0, fy - 1.1, d * 0.5), w * 0.72, 1.35)
		fy += 3.9
		fl += 1

	_add_parapet(st_trim, Vector3(0.0, h, 0.0), w, d, 1.0, 0.5)
	_add_box(st_roof, Vector3(0.0, h + 0.08, 0.0), Vector3(w - 0.6, 0.16, d - 0.6))
	_add_rooftop_hvac_and_tank(st_metal, st_trim, Vector3(0.0, h + 0.16, 0.0), w, d, true)

	var wall_keys := ["pastel_cream", "stucco_sky", "stucco_coral", "tower_limestone"]
	var mat_map := {
		"wall": _mats[wall_keys[idx % wall_keys.size()]],
		"trim": _mats["concrete"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"win_lobby": _mat_win_lobby,
		"roof": _mats["slate_roof"],
		"metal": _mats["dark_metal"],
	}
	var b_node := _commit_building_mesh("Coastal_%d_%s" % [idx, label.replace(" ", "_")], Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(w, h, d), 460.0)
	_add_neon_sign(b_node, label, Color("#e0a458") if idx % 2 == 0 else Color("#4ba3a6"), Vector3(0.0, 4.7, d * 0.5 + 0.3), 0.0, minf(w * 0.55, 7.5), 1.45, 320.0)
	_building_records.append({"name": label, "district": "highway", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_port_warehouse(cx: float, cz: float, w: float, d: float, h: float, yaw: float, label: String, idx: int) -> void:
	if not _can_place_footprint(cx, cz, w, d, false, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, d, yaw)
	var base_y := float(h_info["min_h"])
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]

	# Concrete loading dock plinth + corrugated metal warehouse shell
	_add_box(st_trim, Vector3(0.0, 0.35, 0.0), Vector3(w + 1.2, 1.3, d + 1.2))
	_add_box(st_wall, Vector3(0.0, 1.0 + (h - 1.0) * 0.5, 0.0), Vector3(w, h - 1.0, d))

	# Corrugated cargo bay roll-up doors on front/back
	for bx in [-w * 0.26, w * 0.26]:
		_add_box(st_trim, Vector3(bx, 3.2, d * 0.5 + 0.12), Vector3(5.6, 4.6, 0.24))
		_add_box(st_metal, Vector3(bx, 3.1, d * 0.5 + 0.20), Vector3(4.9, 4.1, 0.14))

	# Clerestory high windows + rooftop vents/silos
	_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, h - 1.9, 0.0), w, d, 1.3, 4.2, false, idx)
	_add_gable_roof(st_roof, st_trim, Vector3(0.0, h, 0.0), w + 0.8, d + 0.8, 2.2)
	_add_rooftop_hvac_and_tank(st_metal, st_trim, Vector3(0.0, h + 1.1, 0.0), w * 0.7, d * 0.7, true)

	var mat_map := {
		"wall": _mats["corrugated"],
		"trim": _mats["concrete"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"roof": _mats["dark_metal"],
		"metal": _mats["iron_black"],
	}
	var b_node := _commit_building_mesh("Warehouse_%d_%s" % [idx, label.replace(" ", "_")], Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(w, h + 1.5, d), 440.0)
	_add_neon_sign(b_node, label, Color("#e0a458"), Vector3(0.0, h - 0.6, d * 0.5 + 0.3), 0.0, minf(w * 0.45, 7.2), 1.4, 300.0)
	_building_records.append({"name": label, "district": "port", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_gantry_crane(cx: float, cz: float, span_w: float, depth: float, height: float, idx: int) -> void:
	if not _can_place_footprint(cx, cz, span_w, depth, true):
		return
	_reserve_footprint(cx, cz, span_w, depth)

	var base_y := CityData.get_ground_height(cx, cz)
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"] # crane yellow steel
	var st_metal: SurfaceTool = pack["metal"] # dark steel cables/trolley
	var st_accent: SurfaceTool = pack["accent"] # suspended shipping container!

	var leg_x := span_w * 0.44
	var leg_z := depth * 0.38
	var colliders: Array[Dictionary] = []

	# 4 portal legs (driveable underneath!)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var lp := Vector3(sx * leg_x, height * 0.44, sz * leg_z)
			_add_box(st_wall, lp, Vector3(1.3, height * 0.88, 1.3))
			colliders.append({"pos": lp, "size": Vector3(1.5, height * 0.88, 1.5)})
		# Longitudinal sill beam connecting front/back legs
		_add_box(st_wall, Vector3(sx * leg_x, 0.9, 0.0), Vector3(1.5, 1.4, depth))
		colliders.append({"pos": Vector3(sx * leg_x, 0.9, 0.0), "size": Vector3(1.6, 1.6, depth)})
		# Crossbrace girder
		_add_box(st_wall, Vector3(sx * leg_x, height * 0.56, 0.0), Vector3(0.9, 1.1, depth * 0.82))

	# Overhead bridge beam & cantilevered boom reaching over harbor water (+Z)
	_add_box(st_wall, Vector3(0.0, height * 0.88, 3.0), Vector3(span_w + 3.0, 2.0, depth + 16.0))
	_add_box(st_wall, Vector3(-leg_x * 0.45, height * 0.96, -2.0), Vector3(2.8, 3.0, 3.6)) # Operator cab
	_add_box(st_metal, Vector3(0.0, height * 0.82, 9.0), Vector3(4.2, 1.0, 3.2)) # Trolley
	# Hoist cables & suspended shipping container
	var cont_y := height * 0.48
	for ox in [-1.4, 1.4]:
		for oz in [-2.6, 2.6]:
			_add_cyl(st_metal, Vector3(ox, (height * 0.82 + cont_y + 1.3) * 0.5, 9.0 + oz), 0.07, 0.07, height * 0.82 - (cont_y + 1.3), 6)
	_add_box(st_accent, Vector3(0.0, cont_y, 9.0), Vector3(2.6, 2.7, 6.2))

	var mat_map := {
		"wall": _mats["crane_amber"],
		"metal": _mats["iron_black"],
		"accent": _mats["cont_coral"] if idx % 2 == 0 else _mats["cont_teal"],
	}
	_commit_building_mesh("GantryCrane_%d" % idx, Vector3(cx, base_y, cz), 0.0, pack, mat_map, Vector3(span_w, height, depth), 560.0, false, colliders)
	_building_records.append({"name": "Gantry Crane %d" % idx, "district": "port", "pos": Vector3(cx, base_y, cz), "size": Vector3(span_w, height, depth)})


func _try_spawn_boardwalk_pavilion(cx: float, cz: float, w: float, d: float, yaw: float, label: String, idx: int) -> void:
	if not _can_place_footprint(cx, cz, w, d, true, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, d, yaw)
	var base_y := maxf(float(h_info["min_h"]), -0.2)
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_accent: SurfaceTool = pack["accent"]

	# Timber pier deck + pastel pavilion kiosk + wraparound canopy
	_add_box(st_trim, Vector3(0.0, 0.25, 0.0), Vector3(w + 2.4, 0.9, d + 2.4))
	_add_box(st_wall, Vector3(0.0, 2.6, 0.0), Vector3(w * 0.72, 4.0, d * 0.72))
	_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.4, 0.0), w * 0.72, d * 0.72, 2.0, 3.2, true, idx)

	# Perimeter veranda posts
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_cyl(st_trim, Vector3(sx * (w * 0.48), 2.5, sz * (d * 0.48)), 0.16, 0.18, 4.2, 8)
	_add_hip_roof(st_roof, Vector3(0.0, 4.5, 0.0), w + 1.6, d + 1.6, 2.4)
	_add_sloped_awning(st_accent, st_trim, Vector3(0.0, 3.7, d * 0.44), w * 0.85, 2.2)

	var mat_map := {
		"wall": _mats["pastel_cream"] if idx % 2 == 0 else _mats["pastel_mint"],
		"trim": _mats["wood"],
		"win_lobby": _mat_win_lobby,
		"win_dark": _mat_win_dark,
		"roof": _mats["terracotta"] if idx % 2 == 0 else _mats["awning_teal"],
		"accent": _mats["awning_coral"] if idx % 2 == 0 else _mats["awning_amber"],
	}
	var b_node := _commit_building_mesh("Pavilion_%d_%s" % [idx, label.replace(" ", "_")], Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(w, 6.2, d), 380.0)
	_add_neon_sign(b_node, label, Color("#e0a458"), Vector3(0.0, 4.25, d * 0.52), 0.0, minf(w * 0.55, 6.0), 1.25, 280.0)
	_building_records.append({"name": label, "district": "boardwalk", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, 6.2, d), "yaw": yaw})


func _try_spawn_beach_resort(cx: float, cz: float, w: float, d: float, h: float, yaw: float, label: String, idx: int) -> void:
	if not _can_place_footprint(cx, cz, w, d, true, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var h_info := _sample_footprint_heights(cx, cz, w, d, yaw)
	var base_y := maxf(float(h_info["min_h"]), -0.25)
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]

	_add_box(st_trim, Vector3(0.0, -0.35, 0.0), Vector3(w + 1.0, 1.1, d + 1.0))
	_add_box(st_wall, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d))
	_add_box(st_trim, Vector3(0.0, 4.1, 0.0), Vector3(w + 0.6, 0.35, d + 0.6))
	_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.1, 0.0), w, d, 2.5, 3.8, true, idx)

	var fy := 6.0
	var fl := 1
	while fy + 1.6 < h - 0.6:
		_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, fy, 0.0), w, d, 2.0, 3.6, false, idx + fl)
		_add_balcony_row(st_trim, st_metal, Vector3(0.0, fy - 1.1, d * 0.5), w * 0.78, 1.55)
		fy += 3.8
		fl += 1

	_add_parapet(st_trim, Vector3(0.0, h, 0.0), w, d, 0.9, 0.45)
	_add_box(st_roof, Vector3(0.0, h + 0.08, 0.0), Vector3(w - 0.6, 0.16, d - 0.6))
	_add_rooftop_hvac_and_tank(st_metal, st_trim, Vector3(0.0, h + 0.16, 0.0), w, d, false)

	var mat_map := {
		"wall": _mats["pastel_cream"] if idx % 2 == 0 else _mats["stucco_coral"],
		"trim": _mats["tower_limestone"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"win_lobby": _mat_win_lobby,
		"roof": _mats["concrete"],
		"metal": _mats["chrome"],
	}
	var b_node := _commit_building_mesh("Resort_%d_%s" % [idx, label.replace(" ", "_")], Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(w, h, d), 480.0)
	_add_neon_sign(b_node, label, Color("#4ba3a6"), Vector3(0.0, 4.5, d * 0.5 + 0.3), 0.0, minf(w * 0.55, 6.8), 1.35, 320.0)
	_building_records.append({"name": label, "district": "beach", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_marina_yacht_club(cx: float, cz: float, w: float, d: float, yaw: float) -> void:
	if not _can_place_footprint(cx, cz, w, d, true, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var base_y := maxf(CityData.get_ground_height(cx, cz), -0.2)
	var h := 10.2
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]

	# Raised timber promenade + 2-story Yacht Club + harbor lookout cupola
	_add_box(st_trim, Vector3(0.0, 0.35, 0.0), Vector3(w + 2.6, 1.2, d + 2.6))
	_add_box(st_wall, Vector3(0.0, h * 0.5 + 0.4, 0.0), Vector3(w, h, d))
	_add_recessed_window_band(st_trim, st_lobby, st_win_dark, Vector3(0.0, 2.7, 0.0), w, d, 2.6, 4.2, true, 0)
	_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, 7.2, 0.0), w, d, 2.2, 4.2, false, 1)
	_add_balcony_row(st_trim, st_metal, Vector3(0.0, 5.2, d * 0.5), w * 0.88, 2.0)
	_add_balcony_row(st_trim, st_metal, Vector3(0.0, 5.2, -d * 0.5), w * 0.88, 2.0)
	_add_hip_roof(st_roof, Vector3(0.0, h + 0.4, 0.0), w + 1.8, d + 1.8, 3.0)
	# Harbor lookout cupola
	_add_box(st_wall, Vector3(0.0, h + 4.0, 0.0), Vector3(5.2, 3.2, 5.2))
	_add_hip_roof(st_roof, Vector3(0.0, h + 5.6, 0.0), 6.2, 6.2, 1.8)

	var mat_map := {
		"wall": _mats["pastel_cream"],
		"trim": _mats["wood"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"win_lobby": _mat_win_lobby,
		"roof": _mats["slate_roof"],
		"metal": _mats["chrome"],
	}
	var b_node := _commit_building_mesh("Marina_YachtClub", Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(w, h + 6.0, d), 520.0)
	_add_neon_sign(b_node, "YACHT CLUB", Color("#4ba3a6"), Vector3(0.0, 5.7, d * 0.5 + 0.3), 0.0, 7.8, 1.55, 360.0)
	_building_records.append({"name": "Yacht Club", "district": "marina", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_marina_boathouse(cx: float, cz: float, w: float, d: float, yaw: float) -> void:
	if not _can_place_footprint(cx, cz, w, d, true, yaw):
		return
	_reserve_footprint(cx, cz, w, d, yaw)

	var base_y := maxf(CityData.get_ground_height(cx, cz), -0.2)
	var h := 7.4
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_win_lit: SurfaceTool = pack["win_lit"]
	var st_win_dark: SurfaceTool = pack["win_dark"]
	var st_roof: SurfaceTool = pack["roof"]
	var st_metal: SurfaceTool = pack["metal"]

	_add_box(st_trim, Vector3(0.0, 0.3, 0.0), Vector3(w + 1.4, 1.1, d + 1.4))
	_add_box(st_wall, Vector3(0.0, h * 0.5 + 0.3, 0.0), Vector3(w, h, d))
	_add_box(st_metal, Vector3(0.0, 2.5, d * 0.5 + 0.14), Vector3(w * 0.52, 4.0, 0.22))
	_add_recessed_window_band(st_trim, st_win_lit, st_win_dark, Vector3(0.0, 5.4, 0.0), w, d, 1.5, 4.0, false, 1)
	_add_gable_roof(st_roof, st_trim, Vector3(0.0, h + 0.3, 0.0), w + 1.2, d + 1.2, 2.4)

	var mat_map := {
		"wall": _mats["stucco_sky"],
		"trim": _mats["wood"],
		"win_lit": _mat_win_evening,
		"win_dark": _mat_win_dark,
		"roof": _mats["corrugated"],
		"metal": _mats["dark_metal"],
	}
	var b_node := _commit_building_mesh("Marina_Boathouse", Vector3(cx, base_y, cz), yaw, pack, mat_map, Vector3(w, h + 2.0, d), 440.0)
	_add_neon_sign(b_node, "BOATHOUSE", Color("#e0a458"), Vector3(0.0, 5.8, d * 0.5 + 0.3), 0.0, 6.4, 1.25, 300.0)
	_building_records.append({"name": "Boathouse", "district": "marina", "pos": Vector3(cx, base_y, cz), "size": Vector3(w, h, d), "yaw": yaw})


func _try_spawn_lighthouse(cx: float, cz: float) -> void:
	if not _can_place_footprint(cx, cz, 12.0, 12.0):
		return
	_reserve_footprint(cx, cz, 12.0, 12.0)

	var base_y := CityData.get_ground_height(cx, cz)
	var pack := _create_surface_pack()
	var st_wall: SurfaceTool = pack["wall"]
	var st_accent: SurfaceTool = pack["accent"]
	var st_trim: SurfaceTool = pack["trim"]
	var st_lobby: SurfaceTool = pack["win_lobby"]
	var st_roof: SurfaceTool = pack["roof"]

	_add_cyl(st_trim, Vector3(0.0, 0.8, 0.0), 5.2, 5.6, 2.2, 12)
	_add_cyl(st_wall, Vector3(0.0, 6.5, 0.0), 3.6, 4.4, 9.2, 12)
	_add_cyl(st_accent, Vector3(0.0, 15.0, 0.0), 2.8, 3.6, 7.8, 12)
	_add_cyl(st_wall, Vector3(0.0, 22.0, 0.0), 2.2, 2.8, 6.2, 12)
	_add_cyl(st_trim, Vector3(0.0, 25.4, 0.0), 3.2, 2.6, 0.8, 12)
	_add_cyl(st_lobby, Vector3(0.0, 27.3, 0.0), 1.8, 1.8, 3.0, 12)
	_add_cyl(st_roof, Vector3(0.0, 29.8, 0.0), 0.1, 2.5, 2.2, 12)

	var mat_map := {
		"wall": _mats["beacon_white"],
		"accent": _mats["beacon_coral"],
		"trim": _mats["concrete"],
		"win_lobby": _mat_win_lobby,
		"roof": _mats["dark_metal"],
	}
	_commit_building_mesh("OuterCay_Lighthouse", Vector3(cx, base_y, cz), 0.0, pack, mat_map, Vector3(10.0, 31.0, 10.0), 650.0)
	_building_records.append({"name": "Outer Cay Lighthouse", "district": "outer_cay", "pos": Vector3(cx, base_y, cz), "size": Vector3(10.0, 31.0, 10.0)})


# ---------------------------------------------------------------------------
# Architectural Detail Primitives (Recessed Windows, Balconies, Roofs, Helipads)
# ---------------------------------------------------------------------------

func _add_recessed_window_band(
	st_trim: SurfaceTool,
	st_lit: SurfaceTool,
	st_dark: SurfaceTool,
	center: Vector3,
	w: float,
	d: float,
	win_h: float,
	bay_spacing: float,
	all_lit: bool,
	seed_offset: int
) -> void:
	# Front (+Z) and Back (-Z) walls
	var nx := maxi(2, int(floor((w - 2.6) / bay_spacing)))
	var bay_w := minf(2.2, (w - 2.6) / float(nx) * 0.68)
	for side_val in [-1.0, 1.0]:
		var side_z: float = side_val
		var z_face: float = center.z + side_z * (d * 0.5)
		var out_z: float = side_z
		for ix in range(nx):
			var bx := center.x - (float(nx - 1) * 0.5 - float(ix)) * ((w - 2.4) / float(nx))
			var is_lit := all_lit or (((ix * 7 + seed_offset * 13 + int(side_z + 2.0)) % 10) < 5)
			_add_window_bay_z(st_trim, st_lit if is_lit else st_dark, Vector3(bx, center.y, z_face), bay_w, win_h, out_z)

	# Left (-X) and Right (+X) walls
	var nz := maxi(2, int(floor((d - 2.6) / bay_spacing)))
	var bay_d := minf(2.2, (d - 2.6) / float(nz) * 0.68)
	for side_val in [-1.0, 1.0]:
		var side_x: float = side_val
		var x_face: float = center.x + side_x * (w * 0.5)
		var out_x: float = side_x
		for iz in range(nz):
			var bz := center.z - (float(nz - 1) * 0.5 - float(iz)) * ((d - 2.4) / float(nz))
			var is_lit := all_lit or (((iz * 11 + seed_offset * 5 + int(side_x + 2.0)) % 10) < 5)
			_add_window_bay_x(st_trim, st_lit if is_lit else st_dark, Vector3(x_face, center.y, bz), bay_d, win_h, out_x)


func _add_window_bay_z(st_trim: SurfaceTool, st_glass: SurfaceTool, pos: Vector3, bw: float, bh: float, out_z: float) -> void:
	# Projecting 3D window frame (sill + lintel + jambs) creating deep recessed bay shadow around glass!
	var frame_d := 0.24
	var thick := 0.14
	var z_mid := pos.z + out_z * (frame_d * 0.5)
	_add_box(st_trim, Vector3(pos.x, pos.y + bh * 0.5 + thick * 0.5, z_mid), Vector3(bw + thick * 2.0, thick, frame_d))
	_add_box(st_trim, Vector3(pos.x, pos.y - bh * 0.5 - thick * 0.5, z_mid), Vector3(bw + thick * 2.4, thick * 1.25, frame_d * 1.3))
	_add_box(st_trim, Vector3(pos.x - bw * 0.5 - thick * 0.5, pos.y, z_mid), Vector3(thick, bh, frame_d))
	_add_box(st_trim, Vector3(pos.x + bw * 0.5 + thick * 0.5, pos.y, z_mid), Vector3(thick, bh, frame_d))
	# Recessed glass pane inset cleanly inside frame
	_add_box(st_glass, Vector3(pos.x, pos.y, pos.z + out_z * 0.05), Vector3(bw, bh, 0.08))


func _add_window_bay_x(st_trim: SurfaceTool, st_glass: SurfaceTool, pos: Vector3, bd: float, bh: float, out_x: float) -> void:
	var frame_d := 0.24
	var thick := 0.14
	var x_mid := pos.x + out_x * (frame_d * 0.5)
	_add_box(st_trim, Vector3(x_mid, pos.y + bh * 0.5 + thick * 0.5, pos.z), Vector3(frame_d, thick, bd + thick * 2.0))
	_add_box(st_trim, Vector3(x_mid, pos.y - bh * 0.5 - thick * 0.5, pos.z), Vector3(frame_d * 1.3, thick * 1.25, bd + thick * 2.4))
	_add_box(st_trim, Vector3(x_mid, pos.y, pos.z - bd * 0.5 - thick * 0.5), Vector3(frame_d, bh, thick))
	_add_box(st_trim, Vector3(x_mid, pos.y, pos.z + bd * 0.5 + thick * 0.5), Vector3(frame_d, bh, thick))
	_add_box(st_glass, Vector3(pos.x + out_x * 0.05, pos.y, pos.z), Vector3(0.08, bh, bd))


func _add_balcony_row(st_trim: SurfaceTool, st_rail: SurfaceTool, face_center: Vector3, width: float, depth: float) -> void:
	var out_sign := 1.0 if face_center.z >= 0.0 else -1.0
	var slab_z := face_center.z + out_sign * (depth * 0.5)
	_add_box(st_trim, Vector3(face_center.x, face_center.y, slab_z), Vector3(width, 0.22, depth))
	# Railing top bar + corner & center balusters
	var rail_z := face_center.z + out_sign * (depth - 0.08)
	_add_box(st_rail, Vector3(face_center.x, face_center.y + 0.92, rail_z), Vector3(width, 0.08, 0.08))
	_add_box(st_rail, Vector3(face_center.x - width * 0.5 + 0.04, face_center.y + 0.92, slab_z), Vector3(0.08, 0.08, depth))
	_add_box(st_rail, Vector3(face_center.x + width * 0.5 - 0.04, face_center.y + 0.92, slab_z), Vector3(0.08, 0.08, depth))
	var posts := maxi(3, int(width / 2.4))
	for i in range(posts + 1):
		var px := face_center.x - width * 0.5 + width * (float(i) / float(posts))
		_add_box(st_rail, Vector3(px, face_center.y + 0.48, rail_z), Vector3(0.07, 0.88, 0.07))


func _add_sloped_awning(st_fabric: SurfaceTool, st_metal: SurfaceTool, center: Vector3, width: float, depth: float) -> void:
	var p0 := Vector3(center.x - width * 0.5, center.y - 0.45, center.z + depth * 0.5)
	var p1 := Vector3(center.x + width * 0.5, center.y - 0.45, center.z + depth * 0.5)
	var p2 := Vector3(center.x + width * 0.5, center.y + 0.28, center.z - depth * 0.5)
	var p3 := Vector3(center.x - width * 0.5, center.y + 0.28, center.z - depth * 0.5)
	var n := (p1 - p0).cross(p3 - p0).normalized()
	_emit_quad(st_fabric, p0, p1, p2, p3, n)
	_emit_quad(st_fabric, p3, p2, p1, p0, -n)
	_add_box(st_metal, Vector3(center.x - width * 0.45, center.y - 0.2, center.z), Vector3(0.08, 0.08, depth))
	_add_box(st_metal, Vector3(center.x + width * 0.45, center.y - 0.2, center.z), Vector3(0.08, 0.08, depth))


func _add_parapet(st: SurfaceTool, roof_pos: Vector3, w: float, d: float, h: float, thick: float) -> void:
	var py := roof_pos.y + h * 0.5
	_add_box(st, Vector3(roof_pos.x, py, roof_pos.z + d * 0.5 - thick * 0.5), Vector3(w, h, thick))
	_add_box(st, Vector3(roof_pos.x, py, roof_pos.z - d * 0.5 + thick * 0.5), Vector3(w, h, thick))
	_add_box(st, Vector3(roof_pos.x - w * 0.5 + thick * 0.5, py, roof_pos.z), Vector3(thick, h, d - thick * 2.0))
	_add_box(st, Vector3(roof_pos.x + w * 0.5 - thick * 0.5, py, roof_pos.z), Vector3(thick, h, d - thick * 2.0))


func _add_rooftop_hvac_and_tank(st_metal: SurfaceTool, st_trim: SurfaceTool, roof_pos: Vector3, w: float, d: float, add_tank: bool) -> void:
	# HVAC Chiller boxes
	_add_box(st_metal, Vector3(roof_pos.x - w * 0.22, roof_pos.y + 0.65, roof_pos.z + d * 0.16), Vector3(2.4, 1.3, 1.8))
	_add_box(st_metal, Vector3(roof_pos.x + w * 0.20, roof_pos.y + 0.55, roof_pos.z - d * 0.18), Vector3(1.9, 1.1, 1.6))
	# Twin antennas
	_add_cyl(st_metal, Vector3(roof_pos.x + w * 0.34, roof_pos.y + 2.4, roof_pos.z + d * 0.32), 0.05, 0.09, 4.8, 6)
	if add_tank:
		# Elevated water tank on 4 steel stilts
		var tx := roof_pos.x - w * 0.24
		var tz := roof_pos.z - d * 0.22
		for sx in [-0.7, 0.7]:
			for sz in [-0.7, 0.7]:
				_add_box(st_metal, Vector3(tx + sx, roof_pos.y + 1.0, tz + sz), Vector3(0.18, 2.0, 0.18))
		_add_cyl(st_trim, Vector3(tx, roof_pos.y + 2.9, tz), 1.35, 1.35, 2.0, 10)


func _add_helipad(st_metal: SurfaceTool, st_h: SurfaceTool, roof_pos: Vector3, diameter: float) -> void:
	var r := clampf(diameter * 0.5, 4.2, 8.5)
	_add_cyl(st_metal, Vector3(roof_pos.x, roof_pos.y + 0.14, roof_pos.z), r, r + 0.3, 0.28, 16)
	var hy := roof_pos.y + 0.30
	var bar_h := r * 0.95
	var bar_w := r * 0.18
	_add_box(st_h, Vector3(roof_pos.x - r * 0.32, hy, roof_pos.z), Vector3(bar_w, 0.06, bar_h))
	_add_box(st_h, Vector3(roof_pos.x + r * 0.32, hy, roof_pos.z), Vector3(bar_w, 0.06, bar_h))
	_add_box(st_h, Vector3(roof_pos.x, hy, roof_pos.z), Vector3(r * 0.64, 0.06, bar_w))


func _add_hip_roof(st_roof: SurfaceTool, base_pos: Vector3, w: float, d: float, peak_h: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var ridge := maxf(0.4, absf(w - d) * 0.35)
	var y0 := base_pos.y
	var y1 := base_pos.y + peak_h
	var r0: Vector3
	var r1: Vector3
	if w >= d:
		r0 = Vector3(base_pos.x - ridge, y1, base_pos.z)
		r1 = Vector3(base_pos.x + ridge, y1, base_pos.z)
	else:
		r0 = Vector3(base_pos.x, y1, base_pos.z - ridge)
		r1 = Vector3(base_pos.x, y1, base_pos.z + ridge)

	var c0 := Vector3(base_pos.x - hw, y0, base_pos.z + hd)
	var c1 := Vector3(base_pos.x + hw, y0, base_pos.z + hd)
	var c2 := Vector3(base_pos.x + hw, y0, base_pos.z - hd)
	var c3 := Vector3(base_pos.x - hw, y0, base_pos.z - hd)

	if w >= d:
		_emit_auto_quad(st_roof, c0, c1, r1, r0, Vector3(0.0, 0.6, 0.8))
		_emit_auto_quad(st_roof, c2, c3, r0, r1, Vector3(0.0, 0.6, -0.8))
		_emit_auto_tri(st_roof, c3, c0, r0, Vector3(-0.8, 0.6, 0.0))
		_emit_auto_tri(st_roof, c1, c2, r1, Vector3(0.8, 0.6, 0.0))
	else:
		_emit_auto_quad(st_roof, c3, c0, r1, r0, Vector3(-0.8, 0.6, 0.0))
		_emit_auto_quad(st_roof, c1, c2, r0, r1, Vector3(0.8, 0.6, 0.0))
		_emit_auto_tri(st_roof, c0, c1, r1, Vector3(0.0, 0.6, 0.8))
		_emit_auto_tri(st_roof, c2, c3, r0, Vector3(0.0, 0.6, -0.8))
	# Bottom eave closure
	_emit_auto_quad(st_roof, c3, c2, c1, c0, Vector3.DOWN)


func _add_gable_roof(st_roof: SurfaceTool, st_gable: SurfaceTool, base_pos: Vector3, w: float, d: float, peak_h: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var y0 := base_pos.y
	var y1 := base_pos.y + peak_h
	var c0 := Vector3(base_pos.x - hw, y0, base_pos.z + hd)
	var c1 := Vector3(base_pos.x + hw, y0, base_pos.z + hd)
	var c2 := Vector3(base_pos.x + hw, y0, base_pos.z - hd)
	var c3 := Vector3(base_pos.x - hw, y0, base_pos.z - hd)
	var r_front := Vector3(base_pos.x, y1, base_pos.z + hd)
	var r_back := Vector3(base_pos.x, y1, base_pos.z - hd)

	_emit_auto_quad(st_roof, c3, c0, r_front, r_back, Vector3(-0.8, 0.6, 0.0))
	_emit_auto_quad(st_roof, c1, c2, r_back, r_front, Vector3(0.8, 0.6, 0.0))
	_emit_auto_quad(st_roof, c3, c2, c1, c0, Vector3.DOWN)
	# Gable end triangles
	_emit_auto_tri(st_gable, c0, c1, r_front, Vector3(0.0, 0.0, 1.0))
	_emit_auto_tri(st_gable, c2, c3, r_back, Vector3(0.0, 0.0, -1.0))


# ---------------------------------------------------------------------------
# Low-level Winding-Safe SurfaceTool Geometry Helpers
# ---------------------------------------------------------------------------

func _add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var x0 := center.x - hx
	var x1 := center.x + hx
	var y0 := center.y - hy
	var y1 := center.y + hy
	var z0 := center.z - hz
	var z1 := center.z + hz

	# +Z front
	_emit_quad(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK)
	# -Z back
	_emit_quad(st, Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3.FORWARD)
	# +X right
	_emit_quad(st, Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3.RIGHT)
	# -X left
	_emit_quad(st, Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT)
	# +Y top
	_emit_quad(st, Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.UP)
	# -Y bottom
	_emit_quad(st, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN)


func _add_cyl(st: SurfaceTool, center: Vector3, r_top: float, r_bot: float, height: float, segs: int = 10) -> void:
	var y0 := center.y - height * 0.5
	var y1 := center.y + height * 0.5
	var c_bot := Vector3(center.x, y0, center.z)
	var c_top := Vector3(center.x, y1, center.z)
	for i in range(segs):
		var a0 := float(i) / float(segs) * TAU
		var a1 := float(i + 1) / float(segs) * TAU
		var cs0 := cos(a0)
		var sn0 := sin(a0)
		var cs1 := cos(a1)
		var sn1 := sin(a1)
		var b0 := Vector3(center.x + cs0 * r_bot, y0, center.z + sn0 * r_bot)
		var b1 := Vector3(center.x + cs1 * r_bot, y0, center.z + sn1 * r_bot)
		var t1 := Vector3(center.x + cs1 * r_top, y1, center.z + sn1 * r_top)
		var t0 := Vector3(center.x + cs0 * r_top, y1, center.z + sn0 * r_top)
		var side_n := Vector3((cs0 + cs1) * 0.5, 0.0, (sn0 + sn1) * 0.5).normalized()
		_emit_auto_quad(st, b1, b0, t0, t1, side_n)
		_emit_auto_tri(st, c_top, t0, t1, Vector3.UP)
		_emit_auto_tri(st, c_bot, b1, b0, Vector3.DOWN)


func _emit_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	_emit_tri_exact(st, p0, p1, p2, n, Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0))
	_emit_tri_exact(st, p0, p2, p3, n, Vector2(0.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0))


func _emit_auto_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, hint_n: Vector3) -> void:
	var n := (p2 - p0).cross(p1 - p0)
	if n.length_squared() < 1e-6:
		n = hint_n
	n = n.normalized()
	if n.dot(hint_n) < 0.0:
		n = -n
	_emit_quad(st, p0, p1, p2, p3, n)


func _emit_auto_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, hint_n: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-6:
		return
	n = n.normalized()
	if n.dot(hint_n) < 0.0:
		n = -n
	_emit_tri_exact(st, a, b, c, n, Vector2.ZERO, Vector2.RIGHT, Vector2.UP)


func _emit_tri_exact(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	n: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2
) -> void:
	st.set_normal(n)
	if (c - a).cross(b - a).dot(n) >= 0.0:
		st.set_uv(ua)
		st.add_vertex(a)
		st.set_uv(ub)
		st.add_vertex(b)
		st.set_uv(uc)
		st.add_vertex(c)
	else:
		st.set_uv(ua)
		st.add_vertex(a)
		st.set_uv(uc)
		st.add_vertex(c)
		st.set_uv(ub)
		st.add_vertex(b)


# ---------------------------------------------------------------------------
# MultiMesh Street Props (Benches, Hydrants, Trash Bins, Shipping Containers)
# ---------------------------------------------------------------------------

func _get_prop_bucket(pos: Vector3) -> Dictionary:
	var ck := Vector2i(int(floor(pos.x / CHUNK_SIZE)), int(floor(pos.z / CHUNK_SIZE)))
	if not _chunk_prop_buckets.has(ck):
		_chunk_prop_buckets[ck] = {
			"center": Vector3((float(ck.x) + 0.5) * CHUNK_SIZE, 0.0, (float(ck.y) + 0.5) * CHUNK_SIZE),
			"benches": [],
			"hydrants": [],
			"bins": [],
			"cont_coral": [],
			"cont_slate": [],
			"cont_amber": [],
			"cont_teal": [],
		}
	return _chunk_prop_buckets[ck]


func _is_prop_clear(x: float, z: float) -> bool:
	if Vector2(x - CityData.SPAWN_POS.x, z - CityData.SPAWN_POS.z).length() < 8.0:
		return false
	if CityData.is_water(x, z) or CityData.get_ground_height(x, z) < -0.35:
		return false
	for s in CityData.SHOPS:
		if Vector2(x - float(s["x"]), z - float(s["z"])).length() < 6.5:
			return false
	return true


func _generate_all_street_props() -> void:
	# Sidewalk benches, fire hydrants, and trash bins along major avenues
	var idx := 0
	for rx in CityData.ROAD_XS:
		for rz in CityData.ROAD_ZS:
			if rz >= 480.0 and (rx < -320.0 or rx > 100.0):
				continue
			# Skip elevated highway bents zone along x=280
			if is_equal_approx(rx, 280.0) and rz >= -445.0 and rz <= -35.0:
				continue
			# Place sidewalk furniture cleanly on top of raised 0.115m sidewalks
			var bench_p := Vector3(rx + 9.8, 0.0, rz + 32.0)
			if rz + 32.0 < 470.0 and _is_prop_clear(bench_p.x, bench_p.z):
				bench_p.y = maxf(CityData.get_ground_height(bench_p.x, bench_p.z), 0.115)
				var b_xf := Transform3D(Basis(Vector3.UP, -PI * 0.5), bench_p)
				_get_prop_bucket(bench_p)["benches"].append(b_xf)
				_prop_counts["benches"] += 1

			var bench_p2 := Vector3(rx - 9.8, 0.0, rz - 44.0)
			if rz - 44.0 > -510.0 and _is_prop_clear(bench_p2.x, bench_p2.z):
				bench_p2.y = maxf(CityData.get_ground_height(bench_p2.x, bench_p2.z), 0.115)
				var b_xf2 := Transform3D(Basis(Vector3.UP, PI * 0.5), bench_p2)
				_get_prop_bucket(bench_p2)["benches"].append(b_xf2)
				_prop_counts["benches"] += 1

			var hyd_p := Vector3(rx + 9.2, 0.0, rz + 16.5)
			if _is_prop_clear(hyd_p.x, hyd_p.z):
				hyd_p.y = maxf(CityData.get_ground_height(hyd_p.x, hyd_p.z), 0.115)
				_get_prop_bucket(hyd_p)["hydrants"].append(Transform3D(Basis.IDENTITY, hyd_p))
				_prop_counts["hydrants"] += 1

			var hyd_p2 := Vector3(rx - 9.2, 0.0, rz - 16.5)
			if _is_prop_clear(hyd_p2.x, hyd_p2.z):
				hyd_p2.y = maxf(CityData.get_ground_height(hyd_p2.x, hyd_p2.z), 0.115)
				_get_prop_bucket(hyd_p2)["hydrants"].append(Transform3D(Basis(Vector3.UP, PI), hyd_p2))
				_prop_counts["hydrants"] += 1

			var bin_p := Vector3(rx + 9.5, 0.0, rz - 14.5)
			if _is_prop_clear(bin_p.x, bin_p.z):
				bin_p.y = maxf(CityData.get_ground_height(bin_p.x, bin_p.z), 0.115)
				_get_prop_bucket(bin_p)["bins"].append(Transform3D(Basis.IDENTITY, bin_p))
				_prop_counts["trash_bins"] += 1

			var bin_p2 := Vector3(rx - 9.5, 0.0, rz + 14.5)
			if _is_prop_clear(bin_p2.x, bin_p2.z):
				bin_p2.y = maxf(CityData.get_ground_height(bin_p2.x, bin_p2.z), 0.115)
				_get_prop_bucket(bin_p2)["bins"].append(Transform3D(Basis.IDENTITY, bin_p2))
				_prop_counts["trash_bins"] += 1
			idx += 1

	# Sunset Boardwalk promenade benches & trash bins sitting cleanly ON top of y=0.72 deck (clear of pier mouth at z=210)
	for bz in range(106, 314, 24):
		if absf(float(bz) - 210.0) > 6.5:
			var bp := Vector3(343.6, 0.72, float(bz))
			_get_prop_bucket(bp)["benches"].append(Transform3D(Basis(Vector3.UP, -PI * 0.5), bp))
			_prop_counts["benches"] += 1
		if absf(float(bz) + 8.0 - 210.0) > 6.5:
			var tp := Vector3(345.6, 0.72, float(bz) + 8.0)
			_get_prop_bucket(tp)["bins"].append(Transform3D(Basis.IDENTITY, tp))
			_prop_counts["trash_bins"] += 1

	# Commercial Port Shipping Containers (stacked 1-high and 2-high in dock rows!)
	var cont_rows: Array[Vector3] = [
		Vector3(-64.0, 0.0, 382.0), Vector3(-44.0, 0.0, 382.0), Vector3(-24.0, 0.0, 382.0),
		Vector3(-4.0, 0.0, 382.0), Vector3(16.0, 0.0, 382.0), Vector3(36.0, 0.0, 382.0),
		Vector3(-64.0, 0.0, 396.0), Vector3(-44.0, 0.0, 396.0), Vector3(-24.0, 0.0, 396.0),
		Vector3(-4.0, 0.0, 396.0), Vector3(16.0, 0.0, 396.0), Vector3(36.0, 0.0, 396.0),
		Vector3(-210.0, 0.0, 384.0), Vector3(-190.0, 0.0, 384.0), Vector3(-170.0, 0.0, 384.0),
		Vector3(-210.0, 0.0, 398.0), Vector3(-190.0, 0.0, 398.0), Vector3(-170.0, 0.0, 398.0),
	]
	var cont_keys := ["cont_coral", "cont_slate", "cont_amber", "cont_teal"]
	for i in range(cont_rows.size()):
		var cp: Vector3 = cont_rows[i]
		cp.y = CityData.get_ground_height(cp.x, cp.z)
		var key: String = cont_keys[i % cont_keys.size()]
		var yaw := 0.0 if (i % 3 != 0) else 0.03
		_get_prop_bucket(cp)[key].append(Transform3D(Basis(Vector3.UP, yaw), cp))
		_prop_counts["containers"] += 1
		if i % 2 == 0:
			var top_p: Vector3 = cp + Vector3(0.0, 2.65, 0.0)
			var key2: String = cont_keys[(i + 1) % cont_keys.size()]
			_get_prop_bucket(cp)[key2].append(Transform3D(Basis(Vector3.UP, -yaw), top_p))
			_prop_counts["containers"] += 1

	_build_downtown_civic_plaza()


func _build_downtown_civic_plaza() -> void:
	var plaza := Node3D.new()
	plaza.name = "DowntownCivicPlaza"
	_props_root.add_child(plaza)

	var body := StaticBody3D.new()
	body.name = "PlazaColliders"
	plaza.add_child(body)

	var stone_mat: Material = _mats["tower_limestone"]
	var dark_mat: Material = _mats["dark_metal"]
	var wood_mat: Material = _mats["wood"]
	var pool_mat: Material = _mat_pool
	var warm_mat: Material = _make_emissive_mat(Color("#ffd98e"), 1.6)

	# Textured stone paving apron across the central Downtown civic plaza
	var apron := MeshInstance3D.new()
	var ap_mesh := BoxMesh.new()
	ap_mesh.size = Vector3(112.0, 0.05, 112.0)
	apron.mesh = ap_mesh
	apron.position = Vector3(-4.0, 0.015, 6.0)
	apron.material_override = _mats["plaza_stone"]
	apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plaza.add_child(apron)

	# Tiered Solara Fountain at (-6, 0, 12) directly visible from spawn (24, 24)
	var fc := Vector3(-6.0, 0.0, 12.0)
	var base_cyl := MeshInstance3D.new()
	var c1 := CylinderMesh.new()
	c1.top_radius = 6.8
	c1.bottom_radius = 7.3
	c1.height = 0.28
	c1.radial_segments = 24
	base_cyl.mesh = c1
	base_cyl.position = fc + Vector3(0.0, 0.14, 0.0)
	base_cyl.material_override = stone_mat
	plaza.add_child(base_cyl)

	var curb_cyl := MeshInstance3D.new()
	var c2 := CylinderMesh.new()
	c2.top_radius = 5.4
	c2.bottom_radius = 5.7
	c2.height = 0.56
	c2.radial_segments = 24
	curb_cyl.mesh = c2
	curb_cyl.position = fc + Vector3(0.0, 0.42, 0.0)
	curb_cyl.material_override = stone_mat
	plaza.add_child(curb_cyl)

	var col_f := CollisionShape3D.new()
	var col_c := CylinderShape3D.new()
	col_c.radius = 5.7
	col_c.height = 1.4
	col_f.shape = col_c
	col_f.position = fc + Vector3(0.0, 0.7, 0.0)
	body.add_child(col_f)

	var water_cyl := MeshInstance3D.new()
	var cw := CylinderMesh.new()
	cw.top_radius = 4.95
	cw.bottom_radius = 4.95
	cw.height = 0.12
	cw.radial_segments = 24
	water_cyl.mesh = cw
	water_cyl.position = fc + Vector3(0.0, 0.68, 0.0)
	water_cyl.material_override = pool_mat
	plaza.add_child(water_cyl)

	var spire := MeshInstance3D.new()
	var cs := CylinderMesh.new()
	cs.top_radius = 0.35
	cs.bottom_radius = 1.15
	cs.height = 3.2
	cs.radial_segments = 16
	spire.mesh = cs
	spire.position = fc + Vector3(0.0, 2.0, 0.0)
	spire.material_override = dark_mat
	plaza.add_child(spire)

	var bowl := MeshInstance3D.new()
	var cb := CylinderMesh.new()
	cb.top_radius = 2.15
	cb.bottom_radius = 0.9
	cb.height = 0.45
	cb.radial_segments = 18
	bowl.mesh = cb
	bowl.position = fc + Vector3(0.0, 2.2, 0.0)
	bowl.material_override = stone_mat
	plaza.add_child(bowl)

	var finial := MeshInstance3D.new()
	var cf := SphereMesh.new()
	cf.radius = 0.42
	cf.height = 0.84
	finial.mesh = cf
	finial.position = fc + Vector3(0.0, 3.85, 0.0)
	finial.material_override = warm_mat
	plaza.add_child(finial)

	# 4 Curved-placement benches + glowing bollards around fountain
	for i in range(4):
		var ang := float(i) * PI * 0.5 + PI * 0.25
		var bpos := fc + Vector3(cos(ang) * 8.4, 0.0, sin(ang) * 8.4)
		_get_prop_bucket(bpos)["benches"].append(Transform3D(Basis(Vector3.UP, -ang + PI * 0.5), bpos))
		_prop_counts["benches"] += 1
		var bollard := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.11
		bm.bottom_radius = 0.14
		bm.height = 0.95
		bm.radial_segments = 8
		bollard.mesh = bm
		bollard.position = fc + Vector3(cos(ang + 0.35) * 7.8, 0.48, sin(ang + 0.35) * 7.8)
		bollard.material_override = dark_mat
		plaza.add_child(bollard)
		var cap := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = 0.13
		cm.height = 0.26
		cap.mesh = cm
		cap.position = bollard.position + Vector3(0.0, 0.52, 0.0)
		cap.material_override = warm_mat
		plaza.add_child(cap)

	# Palm Planter Beds & Outdoor Terrace Pergola framing the plaza
	var planter_spots: Array[Vector3] = [
		Vector3(56.0, 0.0, 52.0),
		Vector3(-48.0, 0.0, 54.0),
		Vector3(8.0, 0.0, -36.0),
		Vector3(-52.0, 0.0, -4.0),
	]
	for p_pos in planter_spots:
		var bed := MeshInstance3D.new()
		var bbm := BoxMesh.new()
		bbm.size = Vector3(3.6, 0.52, 3.6)
		bed.mesh = bbm
		bed.position = p_pos + Vector3(0.0, 0.26, 0.0)
		bed.material_override = stone_mat
		plaza.add_child(bed)

		var soil := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(3.0, 0.12, 3.0)
		soil.mesh = sm
		soil.position = p_pos + Vector3(0.0, 0.50, 0.0)
		soil.material_override = _mats["terracotta"]
		plaza.add_child(soil)

		var cs_p := CollisionShape3D.new()
		var bs_p := BoxShape3D.new()
		bs_p.size = Vector3(3.6, 0.9, 3.6)
		cs_p.shape = bs_p
		cs_p.position = p_pos + Vector3(0.0, 0.45, 0.0)
		body.add_child(cs_p)

		# Sculpted planter palm tree
		var trunk := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.16
		tm.bottom_radius = 0.26
		tm.height = 5.4
		tm.radial_segments = 8
		trunk.mesh = tm
		trunk.position = p_pos + Vector3(0.0, 3.0, 0.0)
		trunk.material_override = ProcAssets.get_material("bark")
		plaza.add_child(trunk)
		for fi in range(6):
			var fa := float(fi) * TAU / 6.0
			var frond := MeshInstance3D.new()
			var fm := BoxMesh.new()
			fm.size = Vector3(0.55, 0.08, 2.3)
			frond.mesh = fm
			frond.position = p_pos + Vector3(sin(fa) * 1.1, 5.55, cos(fa) * 1.1)
			frond.rotation = Vector3(-0.32, fa, 0.0)
			frond.material_override = ProcAssets.get_material("foliage")
			plaza.add_child(frond)

	# Café terrace pergola at (56, 0, 42) near Tropico Diner & Plaza edge
	var perg := Vector3(56.0, 0.0, 38.0)
	for px in [-2.8, 2.8]:
		for pz in [-2.8, 2.8]:
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.24, 3.4, 0.24)
			post.mesh = pm
			post.position = perg + Vector3(px, 1.7, pz)
			post.material_override = wood_mat
			plaza.add_child(post)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(6.4, 0.2, 6.4)
	roof.mesh = rm
	roof.position = perg + Vector3(0.0, 3.45, 0.0)
	roof.material_override = _mats["awning_coral"]
	plaza.add_child(roof)


func _flush_prop_chunks() -> void:
	var bench_mesh := _build_bench_mesh()
	var hydrant_mesh := _build_hydrant_mesh()
	var bin_mesh := _build_bin_mesh()
	var cont_meshes := {
		"cont_coral": _build_container_mesh(_mats["cont_coral"]),
		"cont_slate": _build_container_mesh(_mats["cont_slate"]),
		"cont_amber": _build_container_mesh(_mats["cont_amber"]),
		"cont_teal": _build_container_mesh(_mats["cont_teal"]),
	}

	for ck in _chunk_prop_buckets.keys():
		var b: Dictionary = _chunk_prop_buckets[ck]
		var chunk_node := Node3D.new()
		chunk_node.name = "PropChunk_%d_%d" % [ck.x, ck.y]
		_props_root.add_child(chunk_node)

		var col_body := StaticBody3D.new()
		col_body.name = "PropColliders"
		chunk_node.add_child(col_body)

		_add_multimesh_group(chunk_node, col_body, "Benches", bench_mesh, b["benches"], Vector3(1.85, 0.9, 0.72), Vector3(0.0, 0.45, 0.0), 200.0, false)
		_add_multimesh_group(chunk_node, col_body, "Hydrants", hydrant_mesh, b["hydrants"], Vector3(0.45, 0.95, 0.45), Vector3(0.0, 0.47, 0.0), 170.0, false)
		_add_multimesh_group(chunk_node, col_body, "TrashBins", bin_mesh, b["bins"], Vector3(0.62, 1.05, 0.62), Vector3(0.0, 0.52, 0.0), 170.0, false)

		for ckey in cont_meshes.keys():
			_add_multimesh_group(chunk_node, col_body, "Containers_" + ckey, cont_meshes[ckey], b[ckey], Vector3(6.2, 2.65, 2.5), Vector3(0.0, 1.32, 0.0), 380.0, true)

		_chunk_nodes.append({
			"node": chunk_node,
			"pos": b["center"],
			"bounds": Vector3(CHUNK_SIZE, 12.0, CHUNK_SIZE),
			"is_building": false,
			"lod_end": 260.0,
		})


func _add_multimesh_group(
	parent: Node3D,
	col_body: StaticBody3D,
	gname: String,
	mesh: Mesh,
	xfs: Array,
	col_size: Vector3,
	col_offset: Vector3,
	lod_end: float,
	cast_shadows: bool = true
) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = xfs.size()
	mm.mesh = mesh
	for i in range(xfs.size()):
		var xf: Transform3D = xfs[i]
		mm.set_instance_transform(i, xf)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = col_size
		cs.shape = box
		cs.transform = xf * Transform3D(Basis.IDENTITY, col_offset)
		col_body.add_child(cs)

	var mmi := MultiMeshInstance3D.new()
	mmi.name = gname
	mmi.multimesh = mm
	mmi.visibility_range_end = lod_end
	mmi.visibility_range_end_margin = 16.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func _build_bench_mesh() -> ArrayMesh:
	var st_wood := SurfaceTool.new()
	st_wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st_wood, Vector3(0.0, 0.44, 0.0), Vector3(1.80, 0.08, 0.56))
	_add_box(st_wood, Vector3(0.0, 0.74, -0.24), Vector3(1.80, 0.34, 0.08))
	var st_iron := SurfaceTool.new()
	st_iron.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-0.78, 0.78]:
		_add_box(st_iron, Vector3(sx, 0.22, 0.0), Vector3(0.08, 0.44, 0.54))
		_add_box(st_iron, Vector3(sx, 0.58, 0.0), Vector3(0.08, 0.08, 0.56))
		_add_box(st_iron, Vector3(sx, 0.68, -0.25), Vector3(0.08, 0.52, 0.08))

	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_wood.commit_to_arrays())
	m.surface_set_material(0, _mats["wood"])
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_iron.commit_to_arrays())
	m.surface_set_material(1, _mats["iron_black"])
	return m


func _build_hydrant_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(st, Vector3(0.0, 0.08, 0.0), 0.19, 0.21, 0.16, 10)
	_add_cyl(st, Vector3(0.0, 0.46, 0.0), 0.14, 0.15, 0.62, 10)
	_add_cyl(st, Vector3(0.0, 0.80, 0.0), 0.17, 0.17, 0.10, 10)
	_add_cyl(st, Vector3(0.0, 0.90, 0.0), 0.07, 0.12, 0.12, 8)
	_add_box(st, Vector3(0.0, 0.60, 0.0), Vector3(0.42, 0.11, 0.11))
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	m.surface_set_material(0, _mats["hydrant_red"])
	return m


func _build_bin_mesh() -> ArrayMesh:
	var st_body := SurfaceTool.new()
	st_body.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(st_body, Vector3(0.0, 0.44, 0.0), 0.29, 0.26, 0.88, 10)
	var st_top := SurfaceTool.new()
	st_top.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(st_top, Vector3(0.0, 0.96, 0.0), 0.24, 0.30, 0.18, 10)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_body.commit_to_arrays())
	m.surface_set_material(0, _mats["bin_green"])
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_top.commit_to_arrays())
	m.surface_set_material(1, _mats["chrome"])
	return m


func _build_container_mesh(mat: StandardMaterial3D) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box(st, Vector3(0.0, 1.30, 0.0), Vector3(6.1, 2.60, 2.45))
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	m.surface_set_material(0, mat)
	return m


# ---------------------------------------------------------------------------
# Synchronized Intersection Traffic Signal Poles (Live Red/Yellow/Green Lenses)
# ---------------------------------------------------------------------------

func _generate_traffic_signals() -> void:
	var pole_mesh := _build_signal_pole_mesh()
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.16
	lens_mesh.height = 0.32
	lens_mesh.radial_segments = 10
	lens_mesh.rings = 6

	var head_mesh := BoxMesh.new()
	head_mesh.size = Vector3(0.46, 1.28, 0.38)

	for rx in CityData.ROAD_XS:
		for rz in CityData.ROAD_ZS:
			if CityData.is_water(rx, rz):
				continue
			var inter_node := Node3D.new()
			inter_node.name = "Signal_%d_%d" % [int(rx), int(rz)]
			var base_y := CityData.get_ground_height(rx, rz)
			inter_node.position = Vector3(rx, base_y, rz)
			_signals_root.add_child(inter_node)

			var ns_lenses: Array[Array] = []
			var ew_lenses: Array[Array] = []

			# Two diagonal cantilevered signal poles covering N-S and E-W traffic cleanly
			var corners := [
				{"pos": Vector3(9.4, 0.0, 9.4), "yaw": 0.0, "is_ns": true},
				{"pos": Vector3(-9.4, 0.0, -9.4), "yaw": PI, "is_ns": true},
				{"pos": Vector3(-9.4, 0.0, 9.4), "yaw": -PI * 0.5, "is_ns": false},
				{"pos": Vector3(9.4, 0.0, -9.4), "yaw": PI * 0.5, "is_ns": false},
			]
			for c in corners:
				var pole := Node3D.new()
				pole.position = c["pos"]
				pole.rotation.y = float(c["yaw"])
				inter_node.add_child(pole)

				var p_mi := MeshInstance3D.new()
				p_mi.mesh = pole_mesh
				p_mi.visibility_range_end = 220.0
				pole.add_child(p_mi)

				var sb := StaticBody3D.new()
				var cs := CollisionShape3D.new()
				var bs := BoxShape3D.new()
				bs.size = Vector3(0.32, 5.4, 0.32)
				cs.shape = bs
				cs.position = Vector3(0.0, 2.7, 0.0)
				sb.add_child(cs)
				pole.add_child(sb)

				# Signal head cantilevered over the approach lane
				var head_pos := Vector3(-4.2, 5.65, 0.0)
				var h_mi := MeshInstance3D.new()
				h_mi.mesh = head_mesh
				h_mi.material_override = _mats["iron_black"]
				h_mi.position = head_pos
				h_mi.visibility_range_end = 220.0
				pole.add_child(h_mi)

				var r_mi := _make_lens_mi(lens_mesh, _mat_sig_red, head_pos + Vector3(0.0, 0.38, 0.19))
				var y_mi := _make_lens_mi(lens_mesh, _mat_sig_yellow, head_pos + Vector3(0.0, 0.0, 0.19))
				var g_mi := _make_lens_mi(lens_mesh, _mat_sig_green, head_pos + Vector3(0.0, -0.38, 0.19))
				pole.add_child(r_mi)
				pole.add_child(y_mi)
				pole.add_child(g_mi)
				_prop_counts["traffic_poles"] += 1

				if bool(c["is_ns"]):
					ns_lenses.append([r_mi, y_mi, g_mi])
				else:
					ew_lenses.append([r_mi, y_mi, g_mi])

			_signal_nodes.append({
				"rx": rx,
				"rz": rz,
				"ns_lenses": ns_lenses,
				"ew_lenses": ew_lenses,
				"last_ns": "",
				"last_ew": "",
			})
			_chunk_nodes.append({
				"node": inter_node,
				"pos": Vector3(rx, base_y, rz),
				"bounds": Vector3(24.0, 8.0, 24.0),
				"is_building": false,
				"lod_end": 240.0,
			})

	_update_traffic_signals()


func _make_lens_mi(mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.visibility_range_end = 210.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _build_signal_pole_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl(st, Vector3(0.0, 0.25, 0.0), 0.22, 0.26, 0.5, 8)
	_add_cyl(st, Vector3(0.0, 3.0, 0.0), 0.11, 0.15, 5.6, 8)
	_add_box(st, Vector3(-2.4, 5.72, 0.0), Vector3(5.0, 0.16, 0.16))
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	m.surface_set_material(0, _mats["dark_metal"])
	return m


func _update_traffic_signals() -> void:
	for rec in _signal_nodes:
		var sig: Dictionary = CityData.get_traffic_signal(float(rec["rx"]), float(rec["rz"]), _sim_time)
		var ns := String(sig["ns"])
		var ew := String(sig["ew"])
		if ns != String(rec["last_ns"]):
			rec["last_ns"] = ns
			for trio in rec["ns_lenses"]:
				(trio[0] as MeshInstance3D).visible = (ns == "red")
				(trio[1] as MeshInstance3D).visible = (ns == "yellow")
				(trio[2] as MeshInstance3D).visible = (ns == "green")
		if ew != String(rec["last_ew"]):
			rec["last_ew"] = ew
			for trio in rec["ew_lenses"]:
				(trio[0] as MeshInstance3D).visible = (ew == "red")
				(trio[1] as MeshInstance3D).visible = (ew == "yellow")
				(trio[2] as MeshInstance3D).visible = (ew == "green")


# ---------------------------------------------------------------------------
# Highway & Bridge-Approach Billboards
# ---------------------------------------------------------------------------

func _generate_highway_billboards() -> void:
	var ads := [
		{"x": 298.0, "z": -420.0, "yaw": -PI * 0.5, "text": "SOLARA AUTO", "col": Color("#e0a458")},
		{"x": 298.0, "z": -240.0, "yaw": -PI * 0.5, "text": "CORAL BEACH", "col": Color("#4ba3a6")},
		{"x": 298.0, "z": -96.0, "yaw": -PI * 0.5, "text": "SUNSET FM", "col": Color("#d96b52")},
		{"x": 298.0, "z": 60.0, "yaw": -PI * 0.5, "text": "TROPICO DINER", "col": Color("#eb9462")},
		{"x": 260.0, "z": -340.0, "yaw": PI * 0.5, "text": "BAYVIEW MARINA", "col": Color("#5cc4b0")},
		{"x": 260.0, "z": -160.0, "yaw": PI * 0.5, "text": "SOLARA THREADS", "col": Color("#e0a458")},
		{"x": 102.0, "z": 452.0, "yaw": PI, "text": "VISIT OUTER CAY", "col": Color("#4ba3a6")},
		{"x": -98.0, "z": 452.0, "yaw": PI, "text": "VEGA LOGISTICS", "col": Color("#d96b52")},
		{"x": -302.0, "z": -150.0, "yaw": PI * 0.5, "text": "PALMS VILLAS", "col": Color("#78b878")},
		{"x": -102.0, "z": -350.0, "yaw": PI * 0.5, "text": "CLIP & TIDE", "col": Color("#4ba3a6")},
	]

	var pylon_mesh := CylinderMesh.new()
	pylon_mesh.top_radius = 0.24
	pylon_mesh.bottom_radius = 0.30
	pylon_mesh.height = 7.4
	pylon_mesh.radial_segments = 8

	var frame_mesh := BoxMesh.new()
	frame_mesh.size = Vector3(11.4, 4.3, 0.42)

	var board_mesh := QuadMesh.new()
	board_mesh.size = Vector2(10.8, 3.8)

	for i in range(ads.size()):
		var ad: Dictionary = ads[i]
		var bx := float(ad["x"])
		var bz := float(ad["z"])
		if CityData.is_water(bx, bz):
			continue
		var by := CityData.get_ground_height(bx, bz)
		var bb := Node3D.new()
		bb.name = "Billboard_%d" % i
		bb.position = Vector3(bx, by, bz)
		bb.rotation.y = float(ad["yaw"])
		_props_root.add_child(bb)

		for px in [-3.4, 3.4]:
			var p_mi := MeshInstance3D.new()
			p_mi.mesh = pylon_mesh
			p_mi.material_override = _mats["dark_metal"]
			p_mi.position = Vector3(px, 3.7, 0.0)
			p_mi.visibility_range_end = 360.0
			bb.add_child(p_mi)

		var f_mi := MeshInstance3D.new()
		f_mi.mesh = frame_mesh
		f_mi.material_override = _mats["iron_black"]
		f_mi.position = Vector3(0.0, 8.8, 0.0)
		f_mi.visibility_range_end = 360.0
		bb.add_child(f_mi)

		var sign_mat: StandardMaterial3D = ProcAssets.make_sign_material(String(ad["text"]), ad["col"], Color("#0c1218"), 2.1)
		for side in [-1.0, 1.0]:
			var q_mi := MeshInstance3D.new()
			q_mi.mesh = board_mesh
			q_mi.material_override = sign_mat
			q_mi.position = Vector3(0.0, 8.8, side * 0.22)
			if side < 0.0:
				q_mi.rotation.y = PI
			q_mi.visibility_range_end = 360.0
			q_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bb.add_child(q_mi)

		var sb := StaticBody3D.new()
		for px in [-3.4, 3.4]:
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(0.6, 7.4, 0.6)
			cs.shape = bs
			cs.position = Vector3(px, 3.7, 0.0)
			sb.add_child(cs)
		bb.add_child(sb)

		_prop_counts["billboards"] += 1
		_chunk_nodes.append({
			"node": bb,
			"pos": Vector3(bx, by, bz),
			"bounds": Vector3(12.0, 12.0, 2.0),
			"is_building": false,
			"lod_end": 380.0,
		})
