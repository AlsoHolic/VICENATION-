class_name CityTerrain
extends Node3D

## Procedural Solara Bay terrain mesh + collision, tropical ocean/swamp water,
## asphalt roads, sidewalks, crosswalks, Sunset Boardwalk, Commercial Port,
## Bayview Marina, Elevated Coastal Highway, 2 arched Harbor Bridges,
## and MultiMeshInstance3D palms, mangroves, and night-glowing streetlamps.

const TERRAIN_MIN_X: float = -880.0
const TERRAIN_MAX_X: float = 880.0
const TERRAIN_MIN_Z: float = -880.0
const TERRAIN_MAX_Z: float = 920.0
const GRID_X: int = 180
const GRID_Z: int = 184

var _built: bool = false
var _water_mat: ShaderMaterial = null
var _palm_foliage_mat: ShaderMaterial = null
var _mangrove_foliage_mat: ShaderMaterial = null
var _lamp_globe_mat: StandardMaterial3D = null
var _night_lamp_factor: float = 0.2

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if not _built:
		build_world()


func build_world(chunk_streamer: Node = null) -> void:
	if _built:
		return
	_built = true
	_rng.seed = 4082026

	_build_terrain_mesh_and_collision()
	_build_water_plane()
	_build_road_network_and_sidewalks()
	_build_secondary_roads_and_lots()
	_build_harbor_bridges(chunk_streamer)
	_build_elevated_coastal_highway(chunk_streamer)
	_build_sunset_boardwalk(chunk_streamer)
	_build_commercial_port(chunk_streamer)
	_build_bayview_marina(chunk_streamer)
	_build_palms_multimesh()
	_build_mangroves_multimesh()
	_build_broadleaf_and_bus_stops()
	_build_streetlamps_multimesh()


func get_water_material() -> ShaderMaterial:
	return _water_mat


func get_foliage_materials() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if _palm_foliage_mat != null:
		out.append(_palm_foliage_mat)
	if _mangrove_foliage_mat != null:
		out.append(_mangrove_foliage_mat)
	return out


func set_night_lamps(factor: float) -> void:
	_night_lamp_factor = clampf(factor, 0.0, 1.0)
	if _lamp_globe_mat != null:
		_lamp_globe_mat.emission_energy_multiplier = lerpf(0.18, 3.35, _night_lamp_factor)


func _build_terrain_mesh_and_collision() -> void:
	var cols := GRID_X + 1
	var rows := GRID_Z + 1
	var v_count := cols * rows
	var step_x := (TERRAIN_MAX_X - TERRAIN_MIN_X) / float(GRID_X)
	var step_z := (TERRAIN_MAX_Z - TERRAIN_MIN_Z) / float(GRID_Z)

	var verts := PackedVector3Array()
	verts.resize(v_count)
	var colors := PackedColorArray()
	colors.resize(v_count)
	var uvs := PackedVector2Array()
	uvs.resize(v_count)
	var normals := PackedVector3Array()
	normals.resize(v_count)

	for gz in range(rows):
		var wz := TERRAIN_MIN_Z + float(gz) * step_z
		for gx in range(cols):
			var wx := TERRAIN_MIN_X + float(gx) * step_x
			var idx := gz * cols + gx
			var h := CityData.get_ground_height(wx, wz)
			verts[idx] = Vector3(wx, h, wz)
			uvs[idx] = Vector2(wx * 0.05, wz * 0.05)
			colors[idx] = _sample_terrain_color(wx, wz, h)
			normals[idx] = Vector3.ZERO

	var tri_count := GRID_X * GRID_Z * 2
	var indices := PackedInt32Array()
	indices.resize(tri_count * 3)
	var tri_faces := PackedVector3Array()
	tri_faces.resize(tri_count * 3)

	var ptr := 0
	for gz in range(GRID_Z):
		for gx in range(GRID_X):
			var i00 := gz * cols + gx
			var i10 := i00 + 1
			var i01 := i00 + cols
			var i11 := i01 + 1

			var v00 := verts[i00]
			var v10 := verts[i10]
			var v01 := verts[i01]
			var v11 := verts[i11]

			# Triangle 1 (CW winding from above -> normal +Y in Godot)
			indices[ptr] = i00
			indices[ptr + 1] = i10
			indices[ptr + 2] = i01
			tri_faces[ptr] = v00
			tri_faces[ptr + 1] = v10
			tri_faces[ptr + 2] = v01
			var n1 := (v01 - v00).cross(v10 - v00)
			normals[i00] += n1
			normals[i10] += n1
			normals[i01] += n1
			ptr += 3

			# Triangle 2
			indices[ptr] = i10
			indices[ptr + 1] = i11
			indices[ptr + 2] = i01
			tri_faces[ptr] = v10
			tri_faces[ptr + 1] = v11
			tri_faces[ptr + 2] = v01
			var n2 := (v01 - v10).cross(v11 - v10)
			normals[i10] += n2
			normals[i11] += n2
			normals[i01] += n2
			ptr += 3

	for i in range(v_count):
		var n := normals[i]
		normals[i] = n.normalized() if n.length_squared() > 0.00001 else Vector3.UP

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var terrain_mesh := ArrayMesh.new()
	terrain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.88
	mat.metallic = 0.0
	var ref_mat := ProcAssets.get_material("concrete")
	if ref_mat != null and ref_mat.normal_texture != null:
		mat.normal_enabled = true
		mat.normal_texture = ref_mat.normal_texture
		mat.normal_scale = 0.42
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3(0.20, 0.20, 0.20)
	terrain_mesh.surface_set_material(0, mat)

	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = terrain_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(tri_faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _sample_terrain_color(x: float, z: float, h: float) -> Color:
	var c_concrete := Color("#807a70")
	var c_old_town := Color("#9b8f7b")
	var c_sand := Color("#bc9b64")
	var c_wet_sand := Color("#826842")
	var c_turf := Color("#457540")
	var c_swamp_mud := Color("#353f2c")
	var c_swamp_moss := Color("#496037")

	var col := c_concrete

	# Old Town warm limestone tone
	var w_old := _smoothstep(-90.0, -145.0, x) * _smoothstep(10.0, 75.0, z) * (1.0 - _smoothstep(290.0, 360.0, z))
	col = col.lerp(c_old_town, w_old * 0.75)

	# Palms Suburbs & Western/Northern perimeter lush turf
	var d_road := CityData.distance_to_nearest_road(x, z)
	var w_sub := _smoothstep(-135.0, -190.0, x) * _smoothstep(-135.0, -190.0, z) * _smoothstep(11.0, 18.0, d_road)
	var w_rim := maxf(_smoothstep(-535.0, -590.0, x), _smoothstep(-535.0, -590.0, z))
	var w_grass := clampf(maxf(w_sub, w_rim), 0.0, 1.0)
	var turf_var := 0.92 + 0.14 * sin(x * 0.04) * cos(z * 0.04)
	col = col.lerp(c_turf * turf_var, w_grass)

	# Mangrove Swamps mud & mossy islets
	var w_swamp := _smoothstep(-320.0, -370.0, x) * _smoothstep(305.0, 355.0, z) * _smoothstep(10.5, 16.0, d_road)
	if w_swamp > 0.001:
		var islet_t := _smoothstep(-0.35, 0.25, h)
		var sw_col := c_swamp_mud.lerp(c_swamp_moss, islet_t)
		col = col.lerp(sw_col, w_swamp)

	# Coral Beach golden sand
	var w_beach := _smoothstep(302.0, 326.0, x) * (1.0 - _smoothstep(495.0, 540.0, z))
	if w_beach > 0.001:
		var wet_t := 1.0 - _smoothstep(CityData.WATER_Y - 0.35, CityData.WATER_Y + 0.45, h)
		var sand_col := c_sand.lerp(c_wet_sand, wet_t)
		col = col.lerp(sand_col, w_beach)

	# Harbor Bay seabed sand
	if z > 498.0:
		var w_bay := _smoothstep(496.0, 530.0, z)
		var bay_sand := c_sand.lerp(c_wet_sand, 0.85)
		col = col.lerp(bay_sand, w_bay)

	# Outer Cay island: sandy shore -> lush tropical cay turf plateau
	if x > -260.0 and x < 360.0 and z > 610.0 and z < 860.0:
		var ix := minf(_smoothstep(-245.0, -190.0, x), 1.0 - _smoothstep(285.0, 345.0, x))
		var iz := minf(_smoothstep(615.0, 655.0, z), 1.0 - _smoothstep(795.0, 845.0, z))
		var w_cay := ix * iz
		if w_cay > 0.001:
			var cay_turf := _smoothstep(0.15, 0.62, h)
			var cay_col := c_sand.lerp(Color("#497e43"), cay_turf)
			col = col.lerp(cay_col, w_cay)

	return col


func _build_water_plane() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(3200.0, 3200.0)
	plane.subdivide_width = 64
	plane.subdivide_depth = 64

	_water_mat = ShaderMaterial.new()
	var sh := load("res://shaders/water.gdshader") as Shader
	if sh != null:
		_water_mat.shader = sh
	plane.material = _water_mat

	var mi := MeshInstance3D.new()
	mi.name = "TropicalWater"
	mi.mesh = plane
	mi.position = Vector3(0.0, CityData.WATER_Y, 180.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_road_network_and_sidewalks() -> void:
	var road_mat := ProcAssets.get_material("road_asphalt")
	var sw_mat := ProcAssets.get_material("sidewalk")
	var yel_mat := ProcAssets.get_material("road_line_yellow")
	var wht_mat := ProcAssets.get_material("road_line_white")

	var road_verts := PackedVector3Array()
	var road_norms := PackedVector3Array()
	var road_uvs := PackedVector2Array()
	var road_idx := PackedInt32Array()

	var sw_verts := PackedVector3Array()
	var sw_norms := PackedVector3Array()
	var sw_uvs := PackedVector2Array()
	var sw_idx := PackedInt32Array()

	var yel_verts := PackedVector3Array()
	var yel_norms := PackedVector3Array()
	var yel_uvs := PackedVector2Array()
	var yel_idx := PackedInt32Array()

	var wht_verts := PackedVector3Array()
	var wht_norms := PackedVector3Array()
	var wht_uvs := PackedVector2Array()
	var wht_idx := PackedInt32Array()

	var half_rw := CityData.ROAD_WIDTH * 0.5 # 8.0m
	var sw_w := CityData.SIDEWALK_WIDTH # 3.5m
	var road_y := 0.028
	var sw_y := 0.115
	var line_y := 0.044

	# North-South roads along ROAD_XS (z from -528 to 488)
	for rx in CityData.ROAD_XS:
		_add_quad_xz(road_verts, road_norms, road_uvs, road_idx,
			Vector3(rx, road_y, -20.0), half_rw * 2.0, 1016.0)

	# East-West roads along ROAD_ZS (x from -528 to 288)
	for rz in CityData.ROAD_ZS:
		_add_quad_xz(road_verts, road_norms, road_uvs, road_idx,
			Vector3(-120.0, road_y + 0.002, rz), 816.0, half_rw * 2.0)

	# Outer Cay connecting Island Boulevard (linking bridge landings x=-120 & x=80 at z=680..760)
	var cay_y := 0.84
	for bx in [-120.0, 80.0]:
		_add_ramp_quad_z(road_verts, road_norms, road_uvs, road_idx, bx, 680.0, 0.82, 758.0, cay_y, half_rw * 2.0)
	_add_quad_xz(road_verts, road_norms, road_uvs, road_idx, Vector3(-20.0, cay_y + 0.003, 758.0), 216.0, half_rw * 2.0)
	_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(-120.16, cay_y + 0.018, 720.0), 0.13, 62.0)
	_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(-119.84, cay_y + 0.018, 720.0), 0.13, 62.0)
	_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(79.84, cay_y + 0.018, 720.0), 0.13, 62.0)
	_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(80.16, cay_y + 0.018, 720.0), 0.13, 62.0)
	_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(-20.0, cay_y + 0.020, 757.84), 182.0, 0.13)
	_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(-20.0, cay_y + 0.020, 758.16), 182.0, 0.13)

	# Road markings (double yellow center lines, shoulder lines, dashed lane lines, zebra crosswalks)
	for rx in CityData.ROAD_XS:
		for zi in range(CityData.ROAD_ZS.size() - 1):
			var z0 := CityData.ROAD_ZS[zi] + half_rw + 4.8
			var z1 := CityData.ROAD_ZS[zi + 1] - half_rw - 4.8
			var seg_len := z1 - z0
			var z_mid := (z0 + z1) * 0.5
			if seg_len > 4.0:
				_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(rx - 0.16, line_y, z_mid), 0.13, seg_len)
				_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(rx + 0.16, line_y, z_mid), 0.13, seg_len)
				_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(rx - 7.35, line_y, z_mid), 0.16, seg_len)
				_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(rx + 7.35, line_y, z_mid), 0.16, seg_len)
				# Dashed center-lane guide dashes every 12m
				var zd := z0 + 6.0
				while zd < z1 - 6.0:
					_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(rx - 3.8, line_y, zd), 0.12, 4.2)
					_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(rx + 3.8, line_y, zd), 0.12, 4.2)
					zd += 12.0

	for rz in CityData.ROAD_ZS:
		for xi in range(CityData.ROAD_XS.size() - 1):
			var x0 := CityData.ROAD_XS[xi] + half_rw + 4.8
			var x1 := CityData.ROAD_XS[xi + 1] - half_rw - 4.8
			var seg_len := x1 - x0
			var x_mid := (x0 + x1) * 0.5
			if seg_len > 4.0:
				_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(x_mid, line_y + 0.002, rz - 0.16), seg_len, 0.13)
				_add_quad_xz(yel_verts, yel_norms, yel_uvs, yel_idx, Vector3(x_mid, line_y + 0.002, rz + 0.16), seg_len, 0.13)
				_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(x_mid, line_y + 0.002, rz - 7.35), seg_len, 0.16)
				_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(x_mid, line_y + 0.002, rz + 7.35), seg_len, 0.16)
				var xd := x0 + 6.0
				while xd < x1 - 6.0:
					_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(xd, line_y + 0.002, rz - 3.8), 4.2, 0.12)
					_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx, Vector3(xd, line_y + 0.002, rz + 3.8), 4.2, 0.12)
					xd += 12.0

	# Zebra Crosswalks & Stop Lines at every intersection
	for rx in CityData.ROAD_XS:
		for rz in CityData.ROAD_ZS:
			# N & S crosswalks
			for sgn_z in [-1.0, 1.0]:
				var cz: float = rz + sgn_z * (half_rw + 2.0)
				if cz >= -530.0 and cz <= 490.0:
					for bar_i in range(-3, 4):
						_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx,
							Vector3(rx + float(bar_i) * 2.1, line_y + 0.004, cz), 0.72, 3.0)
					_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx,
						Vector3(rx, line_y + 0.004, rz + sgn_z * (half_rw + 4.3)), 14.4, 0.34)
			# E & W crosswalks
			for sgn_x in [-1.0, 1.0]:
				var cx: float = rx + sgn_x * (half_rw + 2.0)
				if cx >= -530.0 and cx <= 290.0:
					for bar_i in range(-3, 4):
						_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx,
							Vector3(cx, line_y + 0.004, rz + float(bar_i) * 2.1), 3.0, 0.72)
					_add_quad_xz(wht_verts, wht_norms, wht_uvs, wht_idx,
						Vector3(rx + sgn_x * (half_rw + 4.3), line_y + 0.004, rz), 0.34, 14.4)

	# Sidewalks & raised curbs framing every road edge between intersections
	for rx in CityData.ROAD_XS:
		for zi in range(CityData.ROAD_ZS.size() - 1):
			var z0 := CityData.ROAD_ZS[zi] + half_rw
			var z1 := CityData.ROAD_ZS[zi + 1] - half_rw
			var seg_len := z1 - z0
			var z_mid := (z0 + z1) * 0.5
			for side in [-1.0, 1.0]:
				var sx: float = rx + side * (half_rw + sw_w * 0.5)
				_add_curb_box_xz(sw_verts, sw_norms, sw_uvs, sw_idx, Vector3(sx, sw_y, z_mid), sw_w, seg_len, sw_y)

	for rz in CityData.ROAD_ZS:
		for xi in range(CityData.ROAD_XS.size() - 1):
			var x0 := CityData.ROAD_XS[xi] + half_rw + sw_w
			var x1 := CityData.ROAD_XS[xi + 1] - half_rw - sw_w
			var seg_len := x1 - x0
			var x_mid := (x0 + x1) * 0.5
			if seg_len > 1.0:
				for side in [-1.0, 1.0]:
					var sz: float = rz + side * (half_rw + sw_w * 0.5)
					_add_curb_box_xz(sw_verts, sw_norms, sw_uvs, sw_idx, Vector3(x_mid, sw_y, sz), seg_len, sw_w, sw_y)

	_create_mesh_node("RoadAsphaltMesh", road_verts, road_norms, road_uvs, road_idx, road_mat)
	_create_mesh_node("SidewalksCurbsMesh", sw_verts, sw_norms, sw_uvs, sw_idx, sw_mat)
	_create_mesh_node("RoadYellowLinesMesh", yel_verts, yel_norms, yel_uvs, yel_idx, yel_mat)
	_create_mesh_node("RoadWhiteLinesMesh", wht_verts, wht_norms, wht_uvs, wht_idx, wht_mat)


func _build_secondary_roads_and_lots() -> void:
	var sec_mat := ProcAssets.get_material("asphalt_lot")
	var line_mat := ProcAssets.get_material("road_line_white")
	var iron_mat := ProcAssets.get_material("dark_metal")

	var sv := PackedVector3Array(); var sn := PackedVector3Array(); var suv := PackedVector2Array(); var si := PackedInt32Array()
	var lv := PackedVector3Array(); var ln := PackedVector3Array(); var luv := PackedVector2Array(); var li := PackedInt32Array()
	var mv := PackedVector3Array(); var mn := PackedVector3Array(); var muv := PackedVector2Array(); var mi := PackedInt32Array()

	for sr in CityData.SECONDARY_ROADS:
		var a: Vector2 = sr["from"]
		var b: Vector2 = sr["to"]
		var w := float(sr.get("width", 10.0))
		var mid := (a + b) * 0.5
		var span := b - a
		var sx := maxf(absf(span.x), w)
		var sz := maxf(absf(span.y), w)
		var y := maxf(CityData.get_ground_height(mid.x, mid.y), 0.0) + 0.025
		_add_quad_xz(sv, sn, suv, si, Vector3(mid.x, y, mid.y), sx, sz)
		if absf(span.x) > absf(span.y):
			_add_quad_xz(lv, ln, luv, li, Vector3(mid.x, y + 0.015, mid.y), sx - 8.0, 0.14)
		else:
			_add_quad_xz(lv, ln, luv, li, Vector3(mid.x, y + 0.015, mid.y), 0.14, sz - 8.0)

	for lot in CityData.PARKING_LOTS:
		var r: Rect2 = lot["rect"]
		var lc := r.position + r.size * 0.5
		var ly := maxf(CityData.get_ground_height(lc.x, lc.y), 0.0) + 0.024
		_add_quad_xz(sv, sn, suv, si, Vector3(lc.x, ly, lc.y), r.size.x, r.size.y)
		# Perimeter border & white parking bay stalls
		var bay_x := r.position.x + 4.0
		while bay_x <= r.end.x - 4.0:
			_add_quad_xz(lv, ln, luv, li, Vector3(bay_x, ly + 0.014, r.position.y + 3.8), 0.14, 5.4)
			_add_quad_xz(lv, ln, luv, li, Vector3(bay_x, ly + 0.014, r.end.y - 3.8), 0.14, 5.4)
			bay_x += 3.6

	# Manhole / drainage covers near intersections
	for rx in CityData.ROAD_XS:
		for rz in CityData.ROAD_ZS:
			if CityData.is_water(rx, rz):
				continue
			for off in [Vector2(5.2, 5.2), Vector2(-5.2, -5.2)]:
				var mx: float = rx + float(off.x)
				var mz: float = rz + float(off.y)
				_add_quad_xz(mv, mn, muv, mi, Vector3(mx, 0.048, mz), 0.85, 0.85)

	_create_mesh_node("SecondaryRoadsAndLotsMesh", sv, sn, suv, si, sec_mat)
	_create_mesh_node("ParkingBayLinesMesh", lv, ln, luv, li, line_mat)
	_create_mesh_node("RoadDrainCoversMesh", mv, mn, muv, mi, iron_mat)


func _build_harbor_bridges(chunk_streamer: Node) -> void:
	var bridges_root := Node3D.new()
	bridges_root.name = "HarborBridges"
	add_child(bridges_root)

	var road_mat := ProcAssets.get_material("road_asphalt")
	var conc_mat := ProcAssets.get_material("concrete")
	var steel_mat := ProcAssets.get_material("corrugated_metal")
	var yel_mat := ProcAssets.get_material("road_line_yellow")
	var wht_mat := ProcAssets.get_material("road_line_white")

	for b_idx in range(2):
		var bx := -120.0 if b_idx == 0 else 80.0
		var b_node := Node3D.new()
		b_node.name = "HarborBridge_%d" % b_idx
		b_node.position = Vector3(bx, 0.0, 580.0)
		bridges_root.add_child(b_node)

		var segs := 40
		var z_start := 480.0
		var z_end := 680.0
		var dz := (z_end - z_start) / float(segs)

		var deck_v := PackedVector3Array()
		var deck_n := PackedVector3Array()
		var deck_uv := PackedVector2Array()
		var deck_i := PackedInt32Array()

		var conc_v := PackedVector3Array()
		var conc_n := PackedVector3Array()
		var conc_uv := PackedVector2Array()
		var conc_i := PackedInt32Array()

		var mark_yv := PackedVector3Array()
		var mark_yn := PackedVector3Array()
		var mark_yuv := PackedVector2Array()
		var mark_yi := PackedInt32Array()

		var mark_wv := PackedVector3Array()
		var mark_wn := PackedVector3Array()
		var mark_wuv := PackedVector2Array()
		var mark_wi := PackedInt32Array()

		var col_faces := PackedVector3Array()

		for s in range(segs):
			var z0 := z_start + float(s) * dz
			var z1 := z0 + dz
			var y0 := CityData.get_bridge_height(bx, z0)
			var y1 := CityData.get_bridge_height(bx, z1)
			var lz0 := z0 - 580.0
			var lz1 := z1 - 580.0

			# Asphalt roadway (width 15.6m)
			_add_sloped_strip(deck_v, deck_n, deck_uv, deck_i, -7.8, 7.8, lz0, y0, lz1, y1, col_faces, true)

			# Double yellow & white shoulder lines
			_add_sloped_strip(mark_yv, mark_yn, mark_yuv, mark_yi, -0.22, -0.09, lz0, y0 + 0.02, lz1, y1 + 0.02)
			_add_sloped_strip(mark_yv, mark_yn, mark_yuv, mark_yi, 0.09, 0.22, lz0, y0 + 0.02, lz1, y1 + 0.02)
			_add_sloped_strip(mark_wv, mark_wn, mark_wuv, mark_wi, -7.45, -7.28, lz0, y0 + 0.02, lz1, y1 + 0.02)
			_add_sloped_strip(mark_wv, mark_wn, mark_wuv, mark_wi, 7.28, 7.45, lz0, y0 + 0.02, lz1, y1 + 0.02)

			# Raised pedestrian sidewalks & under-deck structural girder + side parapets
			for side in [-1.0, 1.0]:
				var x_in: float = 7.8 * side
				var x_out: float = 9.5 * side
				var xa := minf(x_in, x_out)
				var xb := maxf(x_in, x_out)
				_add_sloped_strip(conc_v, conc_n, conc_uv, conc_i, xa, xb, lz0, y0 + 0.14, lz1, y1 + 0.14, col_faces, true)
				# Parapet top & inner wall
				var pxa := minf(8.95 * side, 9.5 * side)
				var pxb := maxf(8.95 * side, 9.5 * side)
				_add_sloped_strip(conc_v, conc_n, conc_uv, conc_i, pxa, pxb, lz0, y0 + 1.05, lz1, y1 + 1.05, col_faces, true)
				# Inner vertical parapet face (faces roadway center -> face -X when side > 0, +X when side < 0)
				_add_vertical_wall_z(conc_v, conc_n, conc_uv, conc_i, 8.95 * side, lz0, y0 + 0.14, y0 + 1.05, lz1, y1 + 0.14, y1 + 1.05, side > 0.0, col_faces, true)
				_add_vertical_wall_z(conc_v, conc_n, conc_uv, conc_i, 9.5 * side, lz0, y0 - 0.85, y0 + 1.05, lz1, y1 - 0.85, y1 + 1.05, side < 0.0)

			# Underside deck fascia
			_add_sloped_strip(conc_v, conc_n, conc_uv, conc_i, -9.5, 9.5, lz0, y0 - 0.85, lz1, y1 - 0.85)

		_create_mesh_node("DeckAsphalt", deck_v, deck_n, deck_uv, deck_i, road_mat, b_node)
		_create_mesh_node("DeckConcrete", conc_v, conc_n, conc_uv, conc_i, conc_mat, b_node)
		_create_mesh_node("BridgeYellow", mark_yv, mark_yn, mark_yuv, mark_yi, yel_mat, b_node)
		_create_mesh_node("BridgeWhite", mark_wv, mark_wn, mark_wuv, mark_wi, wht_mat, b_node)

		var col_body := StaticBody3D.new()
		col_body.name = "BridgeCollider"
		var cshape := ConcavePolygonShape3D.new()
		cshape.set_faces(col_faces)
		var cnode := CollisionShape3D.new()
		cnode.shape = cshape
		col_body.add_child(cnode)
		b_node.add_child(col_body)

		# Support Piers anchored into bay seabed
		for pz in [506.0, 542.0, 580.0, 618.0, 654.0]:
			var deck_h := CityData.get_bridge_height(bx, pz)
			for px in [-6.4, 6.4]:
				var pier := MeshInstance3D.new()
				var pm := BoxMesh.new()
				var pier_h := deck_h + 6.0
				pm.size = Vector3(2.2, pier_h, 2.8)
				pm.material = conc_mat
				pier.mesh = pm
				pier.position = Vector3(px, (deck_h - 6.0) * 0.5, pz - 580.0)
				b_node.add_child(pier)

		# Twin Iconic Steel Tied-Arch Ribs over center span (z = 515..645)
		var arch_segs := 20
		var az0 := 515.0
		var az1 := 645.0
		var adz := (az1 - az0) / float(arch_segs)
		for s in range(arch_segs):
			var z_a := az0 + float(s) * adz
			var z_b := z_a + adz
			var ta := float(s) / float(arch_segs)
			var tb := float(s + 1) / float(arch_segs)
			var arch_ha := CityData.get_bridge_height(bx, z_a) + sin(ta * PI) * 14.5
			var arch_hb := CityData.get_bridge_height(bx, z_b) + sin(tb * PI) * 14.5
			var p_a := Vector3(0.0, arch_ha, z_a - 580.0)
			var p_b := Vector3(0.0, arch_hb, z_b - 580.0)
			var seg_vec := p_b - p_a
			var seg_len := seg_vec.length()
			var seg_mid := (p_a + p_b) * 0.5
			var pitch := atan2(seg_vec.y, seg_vec.z)

			for side in [-9.1, 9.1]:
				var rib := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.75, 0.95, seg_len + 0.15)
				bm.material = steel_mat
				rib.mesh = bm
				rib.position = Vector3(side, seg_mid.y, seg_mid.z)
				rib.rotation.x = -pitch
				b_node.add_child(rib)

			# Vertical suspender cables & overhead cross-braces
			if s > 0 and s % 2 == 0:
				var deck_y := CityData.get_bridge_height(bx, z_a)
				var cable_h := arch_ha - deck_y
				for side in [-9.1, 9.1]:
					var cab := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 0.08
					cm.bottom_radius = 0.08
					cm.height = maxf(cable_h, 0.5)
					cm.material = steel_mat
					cab.mesh = cm
					cab.position = Vector3(side, deck_y + cable_h * 0.5, z_a - 580.0)
					b_node.add_child(cab)
				if arch_ha > deck_y + 6.0:
					var brace := MeshInstance3D.new()
					var br_m := BoxMesh.new()
					br_m.size = Vector3(18.6, 0.55, 0.65)
					br_m.material = steel_mat
					brace.mesh = br_m
					brace.position = Vector3(0.0, arch_ha, z_a - 580.0)
					b_node.add_child(brace)

		if chunk_streamer != null and chunk_streamer.has_method("register_node"):
			chunk_streamer.call("register_node", b_node, Vector3(bx, 2.0, 580.0), true, 680.0)


func _build_elevated_coastal_highway(chunk_streamer: Node) -> void:
	var hwy := Node3D.new()
	hwy.name = "ElevatedCoastalHighway"
	add_child(hwy)

	var road_mat := ProcAssets.get_material("road_asphalt")
	var conc_mat := ProcAssets.get_material("concrete")
	var yel_mat := ProcAssets.get_material("road_line_yellow")
	var wht_mat := ProcAssets.get_material("road_line_white")

	var deck_y := 6.4
	var deck_w := 14.0
	var z_start := -430.0
	var z_end := -40.0
	var len_z := z_end - z_start
	var z_mid := (z_start + z_end) * 0.5

	# Elevated highway main deck over x = 280
	var main_body := StaticBody3D.new()
	main_body.name = "HighwayMainDeck"
	main_body.position = Vector3(280.0, deck_y, z_mid)
	hwy.add_child(main_body)

	var slab_m := BoxMesh.new()
	slab_m.size = Vector3(deck_w, 0.9, len_z)
	slab_m.material = conc_mat
	var slab := MeshInstance3D.new()
	slab.mesh = slab_m
	slab.position = Vector3(0.0, -0.45, 0.0)
	main_body.add_child(slab)

	var deck_col := CollisionShape3D.new()
	var deck_box := BoxShape3D.new()
	deck_box.size = Vector3(deck_w, 0.9, len_z)
	deck_col.shape = deck_box
	deck_col.position = Vector3(0.0, -0.45, 0.0)
	main_body.add_child(deck_col)

	var asph_m := BoxMesh.new()
	asph_m.size = Vector3(deck_w - 1.2, 0.05, len_z)
	asph_m.material = road_mat
	var asph := MeshInstance3D.new()
	asph.mesh = asph_m
	asph.position = Vector3(0.0, 0.02, 0.0)
	main_body.add_child(asph)

	# Yellow center & white shoulder stripes on elevated deck
	for ox in [-0.15, 0.15]:
		var ym := BoxMesh.new()
		ym.size = Vector3(0.12, 0.02, len_z - 4.0)
		ym.material = yel_mat
		var ymi := MeshInstance3D.new()
		ymi.mesh = ym
		ymi.position = Vector3(ox, 0.05, 0.0)
		main_body.add_child(ymi)
	for ox in [-6.1, 6.1]:
		var wm := BoxMesh.new()
		wm.size = Vector3(0.16, 0.02, len_z - 4.0)
		wm.material = wht_mat
		var wmi := MeshInstance3D.new()
		wmi.mesh = wm
		wmi.position = Vector3(ox, 0.05, 0.0)
		main_body.add_child(wmi)

	# Parapet walls
	for sx in [-6.75, 6.75]:
		var pm := BoxMesh.new()
		pm.size = Vector3(0.5, 0.9, len_z)
		pm.material = conc_mat
		var pmi := MeshInstance3D.new()
		pmi.mesh = pm
		pmi.position = Vector3(sx, 0.45, 0.0)
		main_body.add_child(pmi)
		var pc := CollisionShape3D.new()
		var pbox := BoxShape3D.new()
		pbox.size = Vector3(0.5, 0.9, len_z)
		pc.shape = pbox
		pc.position = Vector3(sx, 0.45, 0.0)
		main_body.add_child(pc)

	# Portal-frame concrete support bents (outside ground roadway x=272..288 so ground traffic flows freely)
	var bz := z_start + 10.0
	while bz <= z_end - 8.0:
		var bent := Node3D.new()
		bent.position = Vector3(280.0, 0.0, bz)
		hwy.add_child(bent)
		for cx in [-10.0, 10.0]:
			var col_m := CylinderMesh.new()
			col_m.top_radius = 0.65
			col_m.bottom_radius = 0.80
			col_m.height = deck_y - 0.8
			col_m.material = conc_mat
			var cmi := MeshInstance3D.new()
			cmi.mesh = col_m
			cmi.position = Vector3(cx, (deck_y - 0.8) * 0.5, 0.0)
			bent.add_child(cmi)
			var cb := StaticBody3D.new()
			var csh := CollisionShape3D.new()
			var ccyl := CylinderShape3D.new()
			ccyl.radius = 0.78
			ccyl.height = deck_y - 0.8
			csh.shape = ccyl
			csh.position = Vector3(cx, (deck_y - 0.8) * 0.5, 0.0)
			cb.add_child(csh)
			bent.add_child(cb)
		var beam_m := BoxMesh.new()
		beam_m.size = Vector3(21.4, 0.95, 1.35)
		beam_m.material = conc_mat
		var bmi := MeshInstance3D.new()
		bmi.mesh = beam_m
		bmi.position = Vector3(0.0, deck_y - 1.1, 0.0)
		bent.add_child(bmi)
		bz += 44.0

	# North & South East-Side Access Ramps (x = 294.5) connecting ground x=280 corridor cleanly to elevated deck
	_build_highway_ramp(hwy, Vector3(294.5, 0.0, -502.0), Vector3(294.5, deck_y, -424.0), 8.5, road_mat, conc_mat)
	_build_highway_ramp(hwy, Vector3(294.5, deck_y, -44.0), Vector3(294.5, 0.0, 34.0), 8.5, road_mat, conc_mat)

	# Connector cross-aprons at z = -428 and z = -42 bridging x=280..294.5 at deck_y
	for az in [-426.0, -44.0]:
		var conn := StaticBody3D.new()
		conn.position = Vector3(287.5, deck_y, az)
		hwy.add_child(conn)
		var cm := BoxMesh.new()
		cm.size = Vector3(17.5, 0.85, 14.0)
		cm.material = road_mat
		var cmi := MeshInstance3D.new()
		cmi.mesh = cm
		cmi.position = Vector3(0.0, -0.42, 0.0)
		conn.add_child(cmi)
		var cc := CollisionShape3D.new()
		var cbox := BoxShape3D.new()
		cbox.size = Vector3(17.5, 0.85, 14.0)
		cc.shape = cbox
		cc.position = Vector3(0.0, -0.42, 0.0)
		conn.add_child(cc)

	if chunk_streamer != null and chunk_streamer.has_method("register_node"):
		chunk_streamer.call("register_node", hwy, Vector3(280.0, 3.0, z_mid), true, 650.0)


func _build_highway_ramp(parent: Node3D, p0: Vector3, p1: Vector3, width: float, road_mat: Material, conc_mat: Material) -> void:
	var delta := p1 - p0
	var ramp_len := delta.length()
	var mid := (p0 + p1) * 0.5
	var pitch := atan2(delta.y, Vector2(delta.x, delta.z).length())

	var ramp := StaticBody3D.new()
	ramp.position = mid
	var horiz := Vector3(delta.x, 0.0, delta.z)
	if horiz.length_squared() > 0.001:
		ramp.rotation.y = atan2(horiz.x, horiz.z)
	ramp.rotation.x = -pitch
	parent.add_child(ramp)

	var deck_m := BoxMesh.new()
	deck_m.size = Vector3(width, 0.7, ramp_len)
	deck_m.material = road_mat
	var dmi := MeshInstance3D.new()
	dmi.mesh = deck_m
	dmi.position = Vector3(0.0, -0.35, 0.0)
	ramp.add_child(dmi)

	var col := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = Vector3(width, 0.7, ramp_len)
	col.shape = cbox
	col.position = Vector3(0.0, -0.35, 0.0)
	ramp.add_child(col)

	for sx in [-width * 0.5 + 0.25, width * 0.5 - 0.25]:
		var wall_m := BoxMesh.new()
		wall_m.size = Vector3(0.45, 0.75, ramp_len)
		wall_m.material = conc_mat
		var wmi := MeshInstance3D.new()
		wmi.mesh = wall_m
		wmi.position = Vector3(sx, 0.37, 0.0)
		ramp.add_child(wmi)


func _build_sunset_boardwalk(chunk_streamer: Node) -> void:
	var bw := Node3D.new()
	bw.name = "SunsetBoardwalk"
	add_child(bw)

	var wood_mat := ProcAssets.get_material("wood_boardwalk")
	var metal_mat := ProcAssets.get_material("dark_metal")
	var deck_y := 0.72

	# Main coastal boardwalk promenade along Coral Beach (x=342, z=90..320)
	_add_walkable_box(bw, Vector3(342.0, deck_y - 0.14, 205.0), Vector3(10.0, 0.28, 230.0), wood_mat)

	# Ocean pier jutting east over the surf (x=347..418, z=210) + observation pavilion
	_add_walkable_box(bw, Vector3(382.5, deck_y - 0.14, 210.0), Vector3(71.0, 0.28, 8.5), wood_mat)
	_add_walkable_box(bw, Vector3(422.0, deck_y - 0.14, 210.0), Vector3(18.0, 0.32, 28.0), wood_mat)

	# Ramps from western beach level (x=322, y=0.0) up to boardwalk (x=337, y=0.72)
	for rz in [115.0, 210.0, 295.0]:
		_build_walk_ramp(bw, Vector3(322.0, 0.0, rz), Vector3(337.2, deck_y, rz), 5.0, wood_mat)

	# Timber pilings under boardwalk & ocean pier
	var z_p := 95.0
	while z_p <= 315.0:
		for px in [337.8, 346.2]:
			_add_piling(bw, Vector3(px, -1.2, z_p), 3.6, 0.24, wood_mat)
		z_p += 16.0

	var x_p := 355.0
	while x_p <= 428.0:
		for pz in [206.4, 213.6]:
			_add_piling(bw, Vector3(x_p, -1.6, pz), 4.4, 0.26, wood_mat)
		x_p += 14.0

	# Open post-and-rail boardwalk perimeter railings (clear ocean sightline + collision)
	_add_open_railing(bw, Vector3(346.8, deck_y, 146.0), 112.0, true, wood_mat)
	_add_open_railing(bw, Vector3(346.8, deck_y, 267.0), 106.0, true, wood_mat)
	_add_open_railing(bw, Vector3(382.5, deck_y, 205.9), 68.0, false, metal_mat)
	_add_open_railing(bw, Vector3(382.5, deck_y, 214.1), 68.0, false, metal_mat)

	if chunk_streamer != null and chunk_streamer.has_method("register_node"):
		chunk_streamer.call("register_node", bw, Vector3(365.0, 0.5, 210.0), true, 560.0)


func _build_commercial_port(chunk_streamer: Node) -> void:
	var port := Node3D.new()
	port.name = "CommercialPort"
	add_child(port)

	var conc_mat := ProcAssets.get_material("concrete")
	var steel_mat := ProcAssets.get_material("dark_metal")
	var curb_mat := ProcAssets.get_material("road_line_yellow")

	# Concrete seawall & port apron along z=492..506 (x=-265..165)
	_add_walkable_box(port, Vector3(-50.0, -1.9, 499.0), Vector3(430.0, 4.7, 14.0), conc_mat)
	_add_walkable_box(port, Vector3(-50.0, 0.02, 490.0), Vector3(430.0, 0.4, 8.0), conc_mat)

	# 3 Concrete Cargo Finger Docks (clear of Harbor Bridges at x=-120 & x=80)
	for dx in [-190.0, -48.0, 22.0]:
		_add_walkable_box(port, Vector3(dx, -1.8, 532.0), Vector3(18.0, 4.5, 56.0), conc_mat)
		_add_railing(port, Vector3(dx - 8.7, 0.52, 532.0), Vector3(0.45, 0.25, 55.0), curb_mat)
		_add_railing(port, Vector3(dx + 8.7, 0.52, 532.0), Vector3(0.45, 0.25, 55.0), curb_mat)
		for bz in [514.0, 532.0, 550.0]:
			_add_piling(port, Vector3(dx - 8.1, 0.72, bz), 0.65, 0.22, steel_mat)
			_add_piling(port, Vector3(dx + 8.1, 0.72, bz), 0.65, 0.22, steel_mat)

	if chunk_streamer != null and chunk_streamer.has_method("register_node"):
		chunk_streamer.call("register_node", port, Vector3(-50.0, 0.0, 515.0), true, 560.0)


func _build_bayview_marina(chunk_streamer: Node) -> void:
	var marina := Node3D.new()
	marina.name = "BayviewMarina"
	add_child(marina)

	var conc_mat := ProcAssets.get_material("concrete")
	var wood_mat := ProcAssets.get_material("wood_boardwalk")
	var dock_y := -0.35

	# Stone/concrete marina quay & protective west/east jetties framing yacht basin (x=170..330)
	_add_walkable_box(marina, Vector3(250.0, -1.8, 496.0), Vector3(164.0, 4.1, 10.0), conc_mat)
	_add_walkable_box(marina, Vector3(170.0, -1.6, 540.0), Vector3(7.0, 4.1, 86.0), conc_mat)
	_add_walkable_box(marina, Vector3(328.0, -1.6, 540.0), Vector3(7.0, 4.1, 86.0), conc_mat)

	# Ramp from seawall (y=0.25, z=501) down to wooden main pier (y=-0.35, z=508)
	_build_walk_ramp(marina, Vector3(248.0, 0.25, 500.5), Vector3(248.0, dock_y, 508.5), 4.4, wood_mat)

	# Wooden main yacht pier (x=248, z=508..578)
	_add_walkable_box(marina, Vector3(248.0, dock_y - 0.14, 543.0), Vector3(4.6, 0.28, 70.0), wood_mat)

	# 6 Wooden Yacht Finger Slips at z = 518, 538, 558
	for sz in [518.0, 538.0, 558.0]:
		_add_walkable_box(marina, Vector3(236.0, dock_y - 0.14, sz), Vector3(20.0, 0.26, 2.2), wood_mat)
		_add_walkable_box(marina, Vector3(260.0, dock_y - 0.14, sz), Vector3(20.0, 0.26, 2.2), wood_mat)
		_add_piling(marina, Vector3(226.4, -1.6, sz), 3.6, 0.22, wood_mat)
		_add_piling(marina, Vector3(269.6, -1.6, sz), 3.6, 0.22, wood_mat)

	for pz in [512.0, 528.0, 548.0, 568.0, 576.0]:
		_add_piling(marina, Vector3(245.8, -1.6, pz), 3.4, 0.22, wood_mat)
		_add_piling(marina, Vector3(250.2, -1.6, pz), 3.4, 0.22, wood_mat)

	if chunk_streamer != null and chunk_streamer.has_method("register_node"):
		chunk_streamer.call("register_node", marina, Vector3(248.0, 0.0, 536.0), true, 540.0)


func _build_palms_multimesh() -> void:
	var palm_mesh := _create_palm_tree_mesh()
	var transforms: Array[Transform3D] = []

	# Coral Beach & Sunset Boardwalk coastal palm grove
	for i in range(95):
		var z := -460.0 + float(i) * 9.8 + _rng.randf_range(-2.2, 2.2)
		var x := _rng.randf_range(314.0, 336.0)
		if absf(z - 210.0) < 12.0 and x > 325.0:
			continue
		if not _is_valid_tree_spot(x, z):
			continue
		var h := CityData.get_ground_height(x, z)
		if h > CityData.WATER_Y + 0.4:
			transforms.append(_random_tree_xform(Vector3(x, h, z), 0.85, 1.32))

	# Boulevard palms along Downtown, Beach, Suburbs & Marina sidewalks
	for rx in CityData.ROAD_XS:
		var z := -480.0
		while z <= 450.0:
			for side in [-1.0, 1.0]:
				var px: float = rx + side * 10.6
				if not CityData.is_near_road(px, z, 8.2) and _is_valid_tree_spot(px, z):
					var gh := CityData.get_ground_height(px, z)
					if gh > CityData.WATER_Y + 0.35:
						transforms.append(_random_tree_xform(Vector3(px, gh + 0.08, z), 0.82, 1.16))
			z += 56.0

	# Palms Suburbs lawns & yards
	for i in range(48):
		var px := _rng.randf_range(-495.0, -145.0)
		var pz := _rng.randf_range(-495.0, -145.0)
		if not CityData.is_near_road(px, pz, 14.5) and _is_valid_tree_spot(px, pz):
			var gh := CityData.get_ground_height(px, pz)
			transforms.append(_random_tree_xform(Vector3(px, gh, pz), 0.88, 1.25))

	# Outer Cay tropical island palms
	for i in range(45):
		var px := _rng.randf_range(-200.0, 290.0)
		var pz := _rng.randf_range(648.0, 805.0)
		if not CityData.is_near_road(px, pz, 12.0) and absf(pz - 758.0) > 13.0:
			var gh := CityData.get_ground_height(px, pz)
			if gh > CityData.WATER_Y + 0.45:
				transforms.append(_random_tree_xform(Vector3(px, gh, pz), 0.86, 1.30))

	# Bayview Marina promenade palms
	for mx in [178.0, 198.0, 222.0, 274.0, 298.0, 318.0]:
		var gh := CityData.get_ground_height(mx, 491.0)
		transforms.append(_random_tree_xform(Vector3(mx, gh + 0.1, 491.0), 0.9, 1.15))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PalmTreesMultiMesh"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = palm_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	mmi.multimesh = mm
	mmi.visibility_range_end = 520.0
	mmi.visibility_range_end_margin = 24.0
	add_child(mmi)

	# Lightweight trunk colliders for grounded palms
	var trunk_body := StaticBody3D.new()
	trunk_body.name = "PalmTrunkColliders"
	for xf in transforms:
		var cshape := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.28
		cyl.height = 4.2
		cshape.shape = cyl
		cshape.position = xf.origin + Vector3(0.0, 2.1, 0.0)
		trunk_body.add_child(cshape)
	add_child(trunk_body)


func _build_mangroves_multimesh() -> void:
	var m_mesh := _create_mangrove_tree_mesh()
	var transforms: Array[Transform3D] = []

	for i in range(135):
		var mx := _rng.randf_range(-650.0, -342.0)
		var mz := _rng.randf_range(325.0, 640.0)
		if CityData.is_near_road(mx, mz, 16.0):
			continue
		var gh := CityData.get_ground_height(mx, mz)
		if gh >= -1.65 and gh <= 0.55:
			var base_y := maxf(gh, CityData.WATER_Y - 0.35)
			transforms.append(_random_tree_xform(Vector3(mx, base_y, mz), 0.78, 1.38))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MangroveTreesMultiMesh"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = m_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	mmi.multimesh = mm
	mmi.visibility_range_end = 460.0
	mmi.visibility_range_end_margin = 20.0
	add_child(mmi)


func _build_streetlamps_multimesh() -> void:
	var lamp_mesh := _create_streetlamp_mesh()
	var transforms: Array[Transform3D] = []

	# North-South roads (facing inward onto road, skipping x=280 elevated highway bent zone)
	for rx in CityData.ROAD_XS:
		for zi in range(CityData.ROAD_ZS.size() - 1):
			var z0 := CityData.ROAD_ZS[zi] + 18.0
			var z1 := CityData.ROAD_ZS[zi + 1] - 18.0
			var z := z0
			var toggle := 0
			while z <= z1:
				if not (is_equal_approx(rx, 280.0) and z >= -445.0 and z <= -35.0):
					var side := -1.0 if (toggle % 2 == 0) else 1.0
					var lx: float = rx + side * 9.8
					var yaw := PI * 0.5 if side < 0.0 else -PI * 0.5
					var basis := Basis(Vector3.UP, yaw)
					transforms.append(Transform3D(basis, Vector3(lx, 0.115, z)))
				toggle += 1
				z += 44.0

	# East-West roads
	for rz in CityData.ROAD_ZS:
		for xi in range(CityData.ROAD_XS.size() - 1):
			var x0 := CityData.ROAD_XS[xi] + 22.0
			var x1 := CityData.ROAD_XS[xi + 1] - 22.0
			var x := x0
			var toggle := 0
			while x <= x1:
				var side := -1.0 if (toggle % 2 == 0) else 1.0
				var lz: float = rz + side * 9.8
				var yaw := 0.0 if side < 0.0 else PI
				var basis := Basis(Vector3.UP, yaw)
				transforms.append(Transform3D(basis, Vector3(x, 0.11, lz)))
				toggle += 1
				x += 48.0

	# Harbor Bridges streetlamps
	for bx in [-120.0, 80.0]:
		var bz := 496.0
		while bz <= 668.0:
			var by := CityData.get_bridge_height(bx, bz) + 0.14
			transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(bx - 8.6, by, bz)))
			transforms.append(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(bx + 8.6, by, bz)))
			bz += 34.0

	# Sunset Boardwalk lantern posts
	var bwz := 104.0
	while bwz <= 308.0:
		transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(338.2, 0.72, bwz)))
		bwz += 34.0

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "StreetlampsMultiMesh"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = lamp_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	mmi.multimesh = mm
	mmi.visibility_range_end = 360.0
	mmi.visibility_range_end_margin = 20.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _create_palm_tree_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()

	# Surface 0: Curved segmented palm trunk
	var st_trunk := SurfaceTool.new()
	st_trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	var rad_segs := 6
	var h_total := 7.4
	var rings: Array[Array] = []
	for s in range(segs + 1):
		var t := float(s) / float(segs)
		var y := t * h_total
		var curve_x := sin(t * PI * 0.7) * 0.65 + t * t * 0.45
		var r := lerpf(0.28, 0.13, t) * (1.0 + 0.08 * sin(t * 24.0))
		var ring: Array[Vector3] = []
		for k in range(rad_segs):
			var a := float(k) / float(rad_segs) * TAU
			ring.append(Vector3(curve_x + cos(a) * r, y, sin(a) * r))
		rings.append(ring)

	for s in range(segs):
		var r0: Array = rings[s]
		var r1: Array = rings[s + 1]
		for k in range(rad_segs):
			var kn := (k + 1) % rad_segs
			var v00: Vector3 = r0[k]
			var v10: Vector3 = r0[kn]
			var v01: Vector3 = r1[k]
			var v11: Vector3 = r1[kn]
			st_trunk.add_vertex(v00)
			st_trunk.add_vertex(v10)
			st_trunk.add_vertex(v01)
			st_trunk.add_vertex(v10)
			st_trunk.add_vertex(v11)
			st_trunk.add_vertex(v01)

	st_trunk.generate_normals()
	st_trunk.commit(mesh)
	mesh.surface_set_material(0, ProcAssets.get_material("trunk_palm"))

	# Surface 1: 10 arched feathered palm fronds radiating from trunk crown
	var crown := Vector3(sin(PI * 0.7) * 0.65 + 0.45, h_total - 0.05, 0.0)
	var st_frond := SurfaceTool.new()
	st_frond.begin(Mesh.PRIMITIVE_TRIANGLES)

	for fi in range(10):
		var yaw := float(fi) / 10.0 * TAU + (0.25 if fi % 2 == 1 else 0.0)
		var f_len := 3.15 if fi % 2 == 0 else 2.55
		var lift := 0.72 if fi % 2 == 0 else 1.25
		var dir_xz := Vector3(cos(yaw), 0.0, sin(yaw))
		var side_xz := Vector3(-sin(yaw), 0.0, cos(yaw))

		var f_segs := 6
		for fs in range(f_segs):
			var t0 := float(fs) / float(f_segs)
			var t1 := float(fs + 1) / float(f_segs)
			var p0 := crown + dir_xz * (t0 * f_len) + Vector3(0.0, lift * sin(t0 * PI * 0.85) - t0 * t0 * 1.15, 0.0)
			var p1 := crown + dir_xz * (t1 * f_len) + Vector3(0.0, lift * sin(t1 * PI * 0.85) - t1 * t1 * 1.15, 0.0)
			var w0 := sin(clampf(t0, 0.05, 0.95) * PI) * 0.56
			var w1 := sin(clampf(t1, 0.05, 0.95) * PI) * 0.56
			var droop0 := Vector3(0.0, -w0 * 0.35, 0.0)
			var droop1 := Vector3(0.0, -w1 * 0.35, 0.0)

			var l0 := p0 - side_xz * w0 + droop0
			var r0 := p0 + side_xz * w0 + droop0
			var l1 := p1 - side_xz * w1 + droop1
			var r1 := p1 + side_xz * w1 + droop1

			# Left & right V-folded frond blade
			st_frond.set_color(Color(0.86, 0.95, 0.82))
			st_frond.add_vertex(p0)
			st_frond.add_vertex(l0)
			st_frond.add_vertex(p1)
			st_frond.add_vertex(l0)
			st_frond.add_vertex(l1)
			st_frond.add_vertex(p1)

			st_frond.add_vertex(p0)
			st_frond.add_vertex(p1)
			st_frond.add_vertex(r0)
			st_frond.add_vertex(r0)
			st_frond.add_vertex(p1)
			st_frond.add_vertex(r1)

	st_frond.generate_normals()
	st_frond.commit(mesh)

	_palm_foliage_mat = ShaderMaterial.new()
	var f_shader := load("res://shaders/foliage_wind.gdshader") as Shader
	if f_shader != null:
		_palm_foliage_mat.shader = f_shader
		_palm_foliage_mat.set_shader_parameter("canopy_height", h_total)
		_palm_foliage_mat.set_shader_parameter("albedo_color", Color(0.18, 0.48, 0.17))
		_palm_foliage_mat.set_shader_parameter("tip_color", Color(0.36, 0.64, 0.22))
	mesh.surface_set_material(1, _palm_foliage_mat)
	return mesh


func _create_mangrove_tree_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()

	# Surface 0: Tangled stilt prop roots + short trunk
	var st_root := SurfaceTool.new()
	st_root.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ri in range(6):
		var a := float(ri) / 6.0 * TAU
		var base := Vector3(cos(a) * 1.45, -0.55, sin(a) * 1.45)
		var mid := Vector3(cos(a) * 0.65, 1.05, sin(a) * 0.65)
		var top := Vector3(0.0, 2.25, 0.0)
		_add_branch_prism(st_root, base, mid, 0.11, 0.13)
		_add_branch_prism(st_root, mid, top, 0.13, 0.16)
	_add_branch_prism(st_root, Vector3(0.0, 1.4, 0.0), Vector3(0.15, 3.6, -0.1), 0.24, 0.16)
	st_root.generate_normals()
	st_root.commit(mesh)
	mesh.surface_set_material(0, ProcAssets.get_material("swamp_mud"))

	# Surface 1: Multi-cluster mangrove leaf canopy
	var st_leaf := SurfaceTool.new()
	st_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var clusters := [
		[Vector3(0.0, 4.1, 0.0), 1.95],
		[Vector3(-1.35, 3.4, 0.75), 1.35],
		[Vector3(1.25, 3.55, -0.85), 1.40],
		[Vector3(0.55, 3.3, 1.25), 1.25],
		[Vector3(-0.75, 3.65, -1.15), 1.30],
	]
	for cl in clusters:
		var center: Vector3 = cl[0]
		var rad: float = cl[1]
		_add_foliage_cluster(st_leaf, center, rad)
	st_leaf.generate_normals()
	st_leaf.commit(mesh)

	_mangrove_foliage_mat = ShaderMaterial.new()
	var f_shader := load("res://shaders/foliage_wind.gdshader") as Shader
	if f_shader != null:
		_mangrove_foliage_mat.shader = f_shader
		_mangrove_foliage_mat.set_shader_parameter("canopy_height", 5.2)
		_mangrove_foliage_mat.set_shader_parameter("albedo_color", Color(0.14, 0.34, 0.15))
		_mangrove_foliage_mat.set_shader_parameter("tip_color", Color(0.24, 0.46, 0.19))
	mesh.surface_set_material(1, _mangrove_foliage_mat)
	return mesh


func _create_streetlamp_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()

	# Surface 0: Dark metal tapered pole + curved arm
	var st_pole := SurfaceTool.new()
	st_pole.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_branch_prism(st_pole, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 6.0, 0.0), 0.12, 0.07)
	_add_branch_prism(st_pole, Vector3(0.0, 5.85, 0.0), Vector3(0.0, 6.35, 1.55), 0.065, 0.048)
	st_pole.generate_normals()
	st_pole.commit(mesh)
	mesh.surface_set_material(0, ProcAssets.get_material("dark_metal"))

	# Surface 1: Glowing warm amber-ivory lantern globe
	var st_globe := SurfaceTool.new()
	st_globe.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_foliage_cluster(st_globe, Vector3(0.0, 6.22, 1.58), 0.24)
	st_globe.generate_normals()
	st_globe.commit(mesh)

	_lamp_globe_mat = StandardMaterial3D.new()
	_lamp_globe_mat.albedo_color = Color("#ffebc2")
	_lamp_globe_mat.emission_enabled = true
	_lamp_globe_mat.emission = Color("#ffcf78")
	_lamp_globe_mat.emission_energy_multiplier = 1.6
	_lamp_globe_mat.roughness = 0.2
	mesh.surface_set_material(1, _lamp_globe_mat)
	return mesh


func _add_branch_prism(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float) -> void:
	var dir := (p1 - p0).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var u := dir.cross(up).normalized()
	var v := dir.cross(u).normalized()
	var sides := 5
	for k in range(sides):
		var a0 := float(k) / float(sides) * TAU
		var a1 := float(k + 1) / float(sides) * TAU
		var o0 := u * cos(a0) + v * sin(a0)
		var o1 := u * cos(a1) + v * sin(a1)
		var b0 := p0 + o0 * r0
		var b1 := p0 + o1 * r0
		var t0 := p1 + o0 * r1
		var t1 := p1 + o1 * r1
		st.add_vertex(b0)
		st.add_vertex(b1)
		st.add_vertex(t0)
		st.add_vertex(b1)
		st.add_vertex(t1)
		st.add_vertex(t0)


func _add_foliage_cluster(st: SurfaceTool, center: Vector3, rad: float) -> void:
	var pts: Array[Vector3] = [
		Vector3(0, rad * 0.85, 0),
		Vector3(rad, 0, 0),
		Vector3(0, 0, rad),
		Vector3(-rad, 0, 0),
		Vector3(0, 0, -rad),
		Vector3(0, -rad * 0.68, 0),
	]
	var tris := [
		[0, 1, 2], [0, 2, 3], [0, 3, 4], [0, 4, 1],
		[5, 2, 1], [5, 3, 2], [5, 4, 3], [5, 1, 4],
	]
	st.set_color(Color.WHITE)
	for tri in tris:
		st.add_vertex(center + pts[tri[0]])
		st.add_vertex(center + pts[tri[1]])
		st.add_vertex(center + pts[tri[2]])


func _random_tree_xform(pos: Vector3, min_s: float, max_s: float) -> Transform3D:
	var yaw := _rng.randf_range(0.0, TAU)
	var tilt_x := _rng.randf_range(-0.07, 0.07)
	var tilt_z := _rng.randf_range(-0.07, 0.07)
	var s := _rng.randf_range(min_s, max_s)
	var b := Basis.from_euler(Vector3(tilt_x, yaw, tilt_z)).scaled(Vector3(s, s * _rng.randf_range(0.92, 1.12), s))
	return Transform3D(b, pos)


func _is_valid_tree_spot(x: float, z: float) -> bool:
	for shop in CityData.SHOPS:
		var sx := float(shop["x"])
		var sz := float(shop["z"])
		if Vector2(x - sx, z - sz).length() < 18.0:
			return false
	if Vector2(x - CityData.SPAWN_POS.x, z - CityData.SPAWN_POS.z).length() < 12.0:
		return false
	if CityData.is_point_in_building(x, z, 3.5):
		return false
	for lot in CityData.PARKING_LOTS:
		if (lot["rect"] as Rect2).grow(2.0).has_point(Vector2(x, z)):
			return false
	# Keep beachfront resort strips clear of palm clipping
	if x > 304.0 and x < 334.0 and z > -196.0 and z < 80.0:
		return false
	return true


func _build_broadleaf_and_bus_stops() -> void:
	# Broadleaf tropical shade trees in parks & suburban boulevards
	var t_mesh := _create_mangrove_tree_mesh()
	var tree_xfs: Array[Transform3D] = []
	var park_spots := [
		Vector3(-278.0, 0.0, -278.0), Vector3(-262.0, 0.0, -278.0), Vector3(-164.0, 0.0, -278.0),
		Vector3(-164.0, 0.0, -162.0), Vector3(-278.0, 0.0, -162.0), Vector3(-206.0, 0.0, -272.0),
		Vector3(-265.0, 0.0, 146.0), Vector3(-242.0, 0.0, 152.0),
		Vector3(212.0, 0.0, 412.0), Vector3(268.0, 0.0, 412.0),
	]
	for ps in park_spots:
		var gh := CityData.get_ground_height(ps.x, ps.z)
		tree_xfs.append(Transform3D(Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * 1.15), Vector3(ps.x, gh, ps.z)))
	if not tree_xfs.is_empty():
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "BroadleafTreesMultiMesh"
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = t_mesh
		mm.instance_count = tree_xfs.size()
		for i in range(tree_xfs.size()):
			mm.set_instance_transform(i, tree_xfs[i])
		mmi.multimesh = mm
		mmi.visibility_range_end = 440.0
		add_child(mmi)

	# Modern glass-and-steel Bus Shelters along Downtown & Commercial boulevards
	var shelter_spots := [
		{"pos": Vector3(-109.8, 0.115, -36.0), "yaw": PI * 0.5},
		{"pos": Vector3(69.8, 0.115, 22.0), "yaw": -PI * 0.5},
		{"pos": Vector3(90.2, 0.115, -162.0), "yaw": PI * 0.5},
		{"pos": Vector3(-130.2, 0.115, 198.0), "yaw": -PI * 0.5},
		{"pos": Vector3(269.8, 0.115, 150.0), "yaw": -PI * 0.5},
	]
	var frame_mat := ProcAssets.get_material("dark_metal")
	var glass_mat := ProcAssets.get_material("glass_storefront")
	var bench_mat := ProcAssets.get_material("wood_boardwalk")
	for i in range(shelter_spots.size()):
		var sp: Dictionary = shelter_spots[i]
		var sh := StaticBody3D.new()
		sh.name = "BusShelter_%d" % i
		sh.position = sp["pos"]
		sh.rotation.y = float(sp["yaw"])
		add_child(sh)
		_add_walkable_box(sh, Vector3(0.0, 2.45, 0.0), Vector3(4.2, 0.14, 1.9), frame_mat)
		for sx in [-1.95, 1.95]:
			_add_walkable_box(sh, Vector3(sx, 1.22, -0.78), Vector3(0.12, 2.44, 0.12), frame_mat)
			_add_walkable_box(sh, Vector3(sx, 1.22, 0.78), Vector3(0.12, 2.44, 0.12), frame_mat)
		_add_railing(sh, Vector3(0.0, 1.25, -0.80), Vector3(3.8, 2.1, 0.06), glass_mat)
		_add_walkable_box(sh, Vector3(0.0, 0.48, -0.45), Vector3(2.8, 0.10, 0.52), bench_mat)


func _add_open_railing(parent: Node3D, center: Vector3, length: float, along_z: bool, mat: Material) -> void:
	var rail_body := StaticBody3D.new()
	parent.add_child(rail_body)
	var top_size := Vector3(0.14, 0.10, length) if along_z else Vector3(length, 0.10, 0.14)
	var mid_size := Vector3(0.08, 0.06, length) if along_z else Vector3(length, 0.06, 0.08)
	_add_railing(parent, center + Vector3(0.0, 0.98, 0.0), top_size, mat)
	_add_railing(parent, center + Vector3(0.0, 0.52, 0.0), mid_size, mat)
	var step := 4.0
	var count := maxi(2, int(floor(length / step)))
	for i in range(count + 1):
		var offset := -length * 0.5 + (float(i) / float(count)) * length
		var p := center + (Vector3(0.0, 0.50, offset) if along_z else Vector3(offset, 0.50, 0.0))
		_add_railing(parent, p, Vector3(0.14, 1.0, 0.14), mat)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.24, 1.05, length) if along_z else Vector3(length, 1.05, 0.24)
	cs.shape = bs
	cs.position = center + Vector3(0.0, 0.52, 0.0)
	rail_body.add_child(cs)


func _add_walkable_box(parent: Node3D, center: Vector3, size: Vector3, mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.position = center
	parent.add_child(sb)
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	sb.add_child(col)


func _build_walk_ramp(parent: Node3D, p0: Vector3, p1: Vector3, width: float, mat: Material) -> void:
	var delta := p1 - p0
	var r_len := delta.length()
	var mid := (p0 + p1) * 0.5
	var pitch := atan2(delta.y, Vector2(delta.x, delta.z).length())
	var sb := StaticBody3D.new()
	sb.position = mid
	sb.rotation.y = atan2(delta.x, delta.z)
	sb.rotation.x = -pitch
	parent.add_child(sb)
	var bm := BoxMesh.new()
	bm.size = Vector3(width, 0.28, r_len)
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = Vector3(0.0, -0.14, 0.0)
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(width, 0.28, r_len)
	col.shape = sh
	col.position = Vector3(0.0, -0.14, 0.0)
	sb.add_child(col)


func _add_piling(parent: Node3D, center: Vector3, height: float, radius: float, mat: Material) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 8
	cm.rings = 1
	cm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_railing(parent: Node3D, center: Vector3, size: Vector3, mat: Material) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_quad_xz(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	center: Vector3,
	width_x: float,
	depth_z: float
) -> void:
	var base := verts.size()
	var hx := width_x * 0.5
	var hz := depth_z * 0.5
	var y := center.y
	verts.append(Vector3(center.x - hx, y, center.z - hz))
	verts.append(Vector3(center.x + hx, y, center.z - hz))
	verts.append(Vector3(center.x - hx, y, center.z + hz))
	verts.append(Vector3(center.x + hx, y, center.z + hz))
	for _i in range(4):
		norms.append(Vector3.UP)
	uvs.append(Vector2(0.0, 0.0))
	uvs.append(Vector2(width_x * 0.1, 0.0))
	uvs.append(Vector2(0.0, depth_z * 0.1))
	uvs.append(Vector2(width_x * 0.1, depth_z * 0.1))
	indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])


func _add_ramp_quad_z(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	cx: float,
	z0: float,
	y0: float,
	z1: float,
	y1: float,
	width_x: float
) -> void:
	var base := verts.size()
	var hx := width_x * 0.5
	var v0 := Vector3(cx - hx, y0, z0)
	var v1 := Vector3(cx + hx, y0, z0)
	var v2 := Vector3(cx - hx, y1, z1)
	var v3 := Vector3(cx + hx, y1, z1)
	var n := (v2 - v0).cross(v1 - v0).normalized()
	verts.append_array([v0, v1, v2, v3])
	for _i in range(4):
		norms.append(n)
	uvs.append_array([Vector2(0, 0), Vector2(width_x * 0.1, 0), Vector2(0, absf(z1 - z0) * 0.1), Vector2(width_x * 0.1, absf(z1 - z0) * 0.1)])
	indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])


func _add_curb_box_xz(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	center: Vector3,
	width_x: float,
	depth_z: float,
	height_y: float
) -> void:
	_add_quad_xz(verts, norms, uvs, indices, center, width_x, depth_z)
	var hx := width_x * 0.5
	var hz := depth_z * 0.5
	var y_top := center.y
	var y_bot := y_top - height_y
	# Vertical curb lips on all 4 sides
	_add_vertical_wall_z(verts, norms, uvs, indices, center.x - hx, center.z - hz, y_bot, y_top, center.z + hz, y_bot, y_top, true)
	_add_vertical_wall_z(verts, norms, uvs, indices, center.x + hx, center.z - hz, y_bot, y_top, center.z + hz, y_bot, y_top, false)
	_add_vertical_wall_x(verts, norms, uvs, indices, center.z - hz, center.x - hx, y_bot, y_top, center.x + hx, y_bot, y_top, true)
	_add_vertical_wall_x(verts, norms, uvs, indices, center.z + hz, center.x - hx, y_bot, y_top, center.x + hx, y_bot, y_top, false)


func _add_sloped_strip(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	x0: float,
	x1: float,
	z0: float,
	y0: float,
	z1: float,
	y1: float,
	col_faces: PackedVector3Array = PackedVector3Array(),
	collect_col: bool = false
) -> void:
	var base := verts.size()
	var v0 := Vector3(x0, y0, z0)
	var v1 := Vector3(x1, y0, z0)
	var v2 := Vector3(x0, y1, z1)
	var v3 := Vector3(x1, y1, z1)
	var n := (v2 - v0).cross(v1 - v0).normalized()
	verts.append_array([v0, v1, v2, v3])
	for _i in range(4):
		norms.append(n)
	uvs.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
	indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
	if collect_col:
		col_faces.append_array([v0, v1, v2, v1, v3, v2])


func _add_vertical_wall_z(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	x: float,
	z0: float,
	y0b: float,
	y0t: float,
	z1: float,
	y1b: float,
	y1t: float,
	face_neg_x: bool,
	col_faces: PackedVector3Array = PackedVector3Array(),
	collect_col: bool = false
) -> void:
	var base := verts.size()
	var v0 := Vector3(x, y0b, z0)
	var v1 := Vector3(x, y0t, z0)
	var v2 := Vector3(x, y1b, z1)
	var v3 := Vector3(x, y1t, z1)
	var n := Vector3(-1, 0, 0) if face_neg_x else Vector3(1, 0, 0)
	verts.append_array([v0, v1, v2, v3])
	for _i in range(4):
		norms.append(n)
	uvs.append_array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)])
	if face_neg_x:
		indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
		if collect_col:
			col_faces.append_array([v0, v1, v2, v1, v3, v2])
	else:
		indices.append_array([base, base + 2, base + 1, base + 1, base + 2, base + 3])
		if collect_col:
			col_faces.append_array([v0, v2, v1, v1, v2, v3])


func _add_vertical_wall_x(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	z: float,
	x0: float,
	y0b: float,
	y0t: float,
	x1: float,
	y1b: float,
	y1t: float,
	face_neg_z: bool
) -> void:
	var base := verts.size()
	var v0 := Vector3(x0, y0b, z)
	var v1 := Vector3(x0, y0t, z)
	var v2 := Vector3(x1, y1b, z)
	var v3 := Vector3(x1, y1t, z)
	var n := Vector3(0, 0, -1) if face_neg_z else Vector3(0, 0, 1)
	verts.append_array([v0, v1, v2, v3])
	for _i in range(4):
		norms.append(n)
	uvs.append_array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)])
	if face_neg_z:
		indices.append_array([base, base + 2, base + 1, base + 1, base + 2, base + 3])
	else:
		indices.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])


func _create_mesh_node(
	node_name: String,
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	mat: Material,
	parent: Node3D = null
) -> MeshInstance3D:
	if verts.is_empty() or indices.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = am
	if (
		node_name.begins_with("Road")
		or node_name.begins_with("Sidewalk")
		or node_name.begins_with("Parking")
		or node_name.begins_with("Secondary")
	):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if parent != null:
		parent.add_child(mi)
	else:
		add_child(mi)
	return mi


static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0 if x < edge0 else 1.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
