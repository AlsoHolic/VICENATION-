class_name MinimapWidget
extends Control

## Live custom-drawn Solara Bay radar minimap (168x168 rounded dark glass panel).
## Uses canonical CityData rects, secondary/Outer Cay roads, parks, parking lots,
## registered building footprints, A* road GPS route, boats, active vehicle & heading.

signal tapped()

const MAP_SIZE: Vector2 = Vector2(168.0, 168.0)
const TEX_RES: int = 256

const COL_BG := Color(0.047, 0.071, 0.094, 0.88)
const COL_BORDER := Color(0.957, 0.937, 0.902, 0.24)
const COL_IVORY := Color(0.957, 0.937, 0.902, 0.96)
const COL_AMBER := Color(0.878, 0.643, 0.345, 1.0)
const COL_CORAL := Color(0.851, 0.420, 0.322, 1.0)
const COL_TEAL := Color(0.294, 0.639, 0.651, 1.0)
const COL_SAGE := Color(0.498, 0.690, 0.549, 1.0)

static var _cached_map_tex: ImageTexture = null

var _clip_panel: Panel
var _radar_canvas: Control
var _view_radius_m: float = 220.0
var _pulse_time: float = 0.0
var _press_pos: Vector2 = Vector2.ZERO
var _pressing: bool = false
var _cached_route_key: String = ""
var _cached_route_pts: PackedVector2Array = PackedVector2Array()
var _route_timer: float = 0.0
var _redraw_accum: float = 0.05
var _boat_cache_accum: float = 0.35
var _cached_boats: Array[Vector3] = []
var _last_radar_p2: Vector2 = Vector2(99999.0, 99999.0)
var _last_radar_yaw: float = -999.0
var _cached_fp_count: int = -1
var _cached_fp_polys: Array[Dictionary] = []


static func get_world_map_texture() -> ImageTexture:
	if _cached_map_tex != null:
		return _cached_map_tex

	var img := Image.create(TEX_RES, TEX_RES, false, Image.FORMAT_RGBA8)
	var half := CityData.WORLD_HALF
	var span := CityData.WORLD_SIZE

	var col_deep_sea := Color("#0e2534")
	var col_shallow := Color("#1f5a66")
	var col_surf := Color("#367d82")
	var col_sand := Color("#c6a772")
	var col_swamp_water := Color("#1d3228")
	var col_swamp_mud := Color("#2c3f2c")
	var col_grass := Color("#355638")
	var col_urban := Color("#1b232c")
	var col_island := Color("#426948")

	for py in range(TEX_RES):
		var wz := -half + (float(py) + 0.5) / float(TEX_RES) * span
		for px in range(TEX_RES):
			var wx := -half + (float(px) + 0.5) / float(TEX_RES) * span
			var h := CityData.get_ground_height(wx, wz)
			var is_swamp := wx < -335.0 and wz > 315.0
			var c: Color

			if CityData.is_water_channel(wx, wz):
				if is_swamp:
					c = col_swamp_water
				else:
					var depth := clampf((CityData.WATER_Y - h) / 2.8, 0.0, 1.0)
					c = col_shallow.lerp(col_deep_sea, depth)
					if h > CityData.WATER_Y - 0.35:
						c = c.lerp(col_surf, 0.55)
			elif is_swamp:
				c = col_swamp_mud
			elif wx > 315.0 or (wz > 618.0 and h < 0.45):
				c = col_sand
			elif wz > 618.0 and wx >= -245.0 and wx <= 345.0:
				c = col_island
			elif wx < -140.0 and wz < -140.0:
				c = col_grass
			else:
				c = col_urban

			img.set_pixel(px, py, c)

	_cached_map_tex = ImageTexture.create_from_image(img)
	return _cached_map_tex


func _ready() -> void:
	add_to_group("hud_interactive")
	custom_minimum_size = MAP_SIZE
	size = MAP_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "Tap or press [M] to open Solara Bay Map"

	_clip_panel = Panel.new()
	_clip_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip_panel.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = COL_BG
	panel_sb.set_corner_radius_all(16)
	panel_sb.anti_aliasing = true
	_clip_panel.add_theme_stylebox_override("panel", panel_sb)
	add_child(_clip_panel)

	_radar_canvas = Control.new()
	_radar_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_radar_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar_canvas.draw.connect(_draw_radar)
	_clip_panel.add_child(_radar_canvas)

	get_world_map_texture()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_pulse_time += delta
	_route_timer += delta
	_boat_cache_accum += delta
	_redraw_accum += delta
	var target_r := 285.0 if GameState.in_vehicle else 210.0
	_view_radius_m = lerpf(_view_radius_m, target_r, 1.0 - exp(-4.5 * delta))

	var p2 := _get_player_pos_2d()
	var yaw := GameState.get_world_player_yaw()
	var moved := p2.distance_squared_to(_last_radar_p2) > 0.25 or absf(wrapf(yaw - _last_radar_yaw, -PI, PI)) > 0.03
	if _redraw_accum >= 0.05 or moved:
		_redraw_accum = 0.0
		_last_radar_p2 = p2
		_last_radar_yaw = yaw
		_radar_canvas.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressing = true
				_press_pos = mb.position
			elif _pressing:
				_pressing = false
				if mb.position.distance_to(_press_pos) < 16.0:
					tapped.emit()
					accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_pressing = true
			_press_pos = st.position
		elif _pressing:
			_pressing = false
			if st.position.distance_to(_press_pos) < 20.0:
				tapped.emit()
				accept_event()


func _get_player_pos_2d() -> Vector2:
	var p := GameState.get_world_player_pos()
	return Vector2(p.x, p.z)


func _get_player_forward_2d() -> Vector2:
	if GameState.in_interior:
		var iyaw := GameState.get_world_player_yaw()
		return Vector2(-sin(iyaw), -cos(iyaw)).normalized()
	var node: Node3D = null
	if GameState.in_vehicle and is_instance_valid(GameState.current_vehicle) and GameState.current_vehicle is Node3D:
		node = GameState.current_vehicle as Node3D
	elif is_instance_valid(GameState.player_ref):
		node = GameState.player_ref
	if node != null:
		var fwd := -node.global_transform.basis.z
		var f2 := Vector2(fwd.x, fwd.z)
		if f2.length_squared() > 0.0001:
			return f2.normalized()
	var yaw := GameState.get_world_player_yaw()
	return Vector2(-sin(yaw), -cos(yaw)).normalized()


func _world_to_radar(wx: float, wz: float, center_w: Vector2, px_per_m: float, half_ui: Vector2) -> Vector2:
	return Vector2(
		half_ui.x + (wx - center_w.x) * px_per_m,
		half_ui.y + (wz - center_w.y) * px_per_m
	)


func _extract_target_2d(info: Dictionary) -> Dictionary:
	if info.is_empty():
		return {"valid": false, "pos": Vector2.ZERO}
	if info.has("active") and not bool(info["active"]):
		return {"valid": false, "pos": Vector2.ZERO}
	for key in ["marker", "target_pos", "marker_pos", "pos", "target"]:
		if info.has(key):
			var v: Variant = info[key]
			if v is Vector3:
				var v3 := v as Vector3
				if v3 != Vector3.ZERO or bool(info.get("has_target", false)):
					return {"valid": true, "pos": Vector2(v3.x, v3.z)}
			elif v is Vector2:
				var v2 := v as Vector2
				return {"valid": true, "pos": v2}
	if info.has("x") and info.has("z"):
		return {"valid": true, "pos": Vector2(float(info["x"]), float(info["z"]))}
	return {"valid": false, "pos": Vector2.ZERO}


func _get_cached_route(p2: Vector2, target: Vector2) -> PackedVector2Array:
	var key := "%d,%d->%d,%d" % [int(p2.x / 18.0), int(p2.y / 18.0), int(target.x), int(target.y)]
	if key != _cached_route_key or _route_timer >= 0.75:
		_cached_route_key = key
		_route_timer = 0.0
		_cached_route_pts = CityData.compute_road_path(p2, target)
	return _cached_route_pts


func _draw_radar() -> void:
	var sz := _radar_canvas.size
	if sz.x <= 4.0 or sz.y <= 4.0:
		sz = MAP_SIZE
	var half_ui := sz * 0.5
	var px_per_m := (sz.x * 0.5) / _view_radius_m
	var p2 := _get_player_pos_2d()

	# 1. Baked Solara Bay coastline, beach, swamp & Outer Cay texture
	var tex := get_world_map_texture()
	if tex != null:
		var tl := _world_to_radar(-CityData.WORLD_HALF, -CityData.WORLD_HALF, p2, px_per_m, half_ui)
		var br := _world_to_radar(CityData.WORLD_HALF, CityData.WORLD_HALF, p2, px_per_m, half_ui)
		_radar_canvas.draw_texture_rect(tex, Rect2(tl, br - tl), false)

	# 2. Parks & Parking Lots from CityData
	for park in CityData.PARKS:
		var pr: Rect2 = park["rect"]
		var p_tl := _world_to_radar(pr.position.x, pr.position.y, p2, px_per_m, half_ui)
		var p_br := _world_to_radar(pr.end.x, pr.end.y, p2, px_per_m, half_ui)
		var pcol := Color(0.28, 0.44, 0.30, 0.78) if String(park.get("kind", "")) != "plaza" else Color(0.32, 0.37, 0.42, 0.72)
		_radar_canvas.draw_rect(Rect2(p_tl, p_br - p_tl), pcol)

	for lot in CityData.PARKING_LOTS:
		var lr: Rect2 = lot["rect"]
		var l_tl := _world_to_radar(lr.position.x, lr.position.y, p2, px_per_m, half_ui)
		var l_br := _world_to_radar(lr.end.x, lr.end.y, p2, px_per_m, half_ui)
		_radar_canvas.draw_rect(Rect2(l_tl, l_br - l_tl), Color("#252d36"))

	# 3. Registered Building Footprints (precomputed rotated corners)
	var fps := CityData.get_building_footprints()
	if _cached_fp_count != fps.size():
		_cached_fp_count = fps.size()
		_cached_fp_polys.clear()
		for rec in fps:
			var c: Vector3 = rec.get("center", rec.get("pos", Vector3.ZERO))
			var bsz: Vector3 = rec.get("size", Vector3.ZERO)
			if bsz.x <= 0.5 or bsz.z <= 0.5:
				continue
			var yaw := float(rec.get("yaw", 0.0))
			var ca := cos(yaw)
			var sa := sin(yaw)
			var hx := bsz.x * 0.5
			var hz := bsz.z * 0.5
			var wc: Array[Vector2] = []
			for corner: Vector2 in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
				wc.append(Vector2(c.x + corner.x * ca - corner.y * sa, c.z + corner.x * sa + corner.y * ca))
			_cached_fp_polys.append({"cx": c.x, "cz": c.z, "pad": maxf(bsz.x, bsz.z), "corners": wc})

	var col_bldg := Color(0.09, 0.12, 0.16, 0.90)
	var col_bldg_edge := Color(0.45, 0.54, 0.64, 0.28)
	var pts := PackedVector2Array()
	pts.resize(5)
	for fp in _cached_fp_polys:
		var fcx: float = fp["cx"]
		var fcz: float = fp["cz"]
		var pad: float = fp["pad"]
		if absf(fcx - p2.x) > _view_radius_m + pad or absf(fcz - p2.y) > _view_radius_m + pad:
			continue
		var wc: Array[Vector2] = fp["corners"]
		for ci in range(4):
			pts[ci] = _world_to_radar(wc[ci].x, wc[ci].y, p2, px_per_m, half_ui)
		pts[4] = pts[0]
		_radar_canvas.draw_colored_polygon(pts.slice(0, 4), col_bldg)
		_radar_canvas.draw_polyline(pts, col_bldg_edge, 0.7)

	# 4. Road grid (main, secondary, Outer Cay)
	var road_w := maxf(3.2, CityData.ROAD_WIDTH * px_per_m)
	var col_road := Color("#333d4a")
	var col_curb := Color("#4d5a69")
	var col_line := Color(0.91, 0.71, 0.28, 0.45)

	for sr in CityData.SECONDARY_ROADS:
		var sa_p: Vector2 = sr["from"]
		var sb_p: Vector2 = sr["to"]
		var sw_px := maxf(2.0, float(sr.get("width", 10.0)) * px_per_m)
		_radar_canvas.draw_line(
			_world_to_radar(sa_p.x, sa_p.y, p2, px_per_m, half_ui),
			_world_to_radar(sb_p.x, sb_p.y, p2, px_per_m, half_ui),
			Color("#2d3642"), sw_px
		)

	for rx in CityData.ROAD_XS:
		var a := _world_to_radar(rx, -540.0, p2, px_per_m, half_ui)
		var b := _world_to_radar(rx, 496.0, p2, px_per_m, half_ui)
		_radar_canvas.draw_line(a, b, col_curb, road_w + 1.6)
		_radar_canvas.draw_line(a, b, col_road, road_w)
		_radar_canvas.draw_line(a, b, col_line, 0.9)

	for rz in CityData.ROAD_ZS:
		var a := _world_to_radar(-540.0, rz, p2, px_per_m, half_ui)
		var b := _world_to_radar(296.0, rz, p2, px_per_m, half_ui)
		_radar_canvas.draw_line(a, b, col_curb, road_w + 1.6)
		_radar_canvas.draw_line(a, b, col_road, road_w)
		_radar_canvas.draw_line(a, b, col_line, 0.9)

	for ocr in CityData.OUTER_CAY_ROADS:
		var oa: Vector2 = ocr["from"]
		var ob: Vector2 = ocr["to"]
		var ow := maxf(2.6, float(ocr.get("width", 14.0)) * px_per_m)
		_radar_canvas.draw_line(
			_world_to_radar(oa.x, oa.y, p2, px_per_m, half_ui),
			_world_to_radar(ob.x, ob.y, p2, px_per_m, half_ui),
			col_road, ow
		)

	# 5. Harbor Bridges, Sunset Boardwalk, Ocean Pier, Port Docks & Marina
	var col_bridge := Color("#667c8c")
	for bx in [-120.0, 80.0]:
		var ba := _world_to_radar(bx, 480.0, p2, px_per_m, half_ui)
		var bb := _world_to_radar(bx, 680.0, p2, px_per_m, half_ui)
		_radar_canvas.draw_line(ba, bb, Color("#d4b47a"), road_w + 2.2)
		_radar_canvas.draw_line(ba, bb, col_bridge, road_w * 0.9)

	var col_wood := Color("#8c6443")
	for rect_item in [CityData.BOARDWALK_RECT, CityData.OCEAN_PIER_RECT, CityData.OCEAN_PIER_PAVILION_RECT, CityData.MARINA_MAIN_PIER_RECT]:
		var rr: Rect2 = rect_item
		var r_tl := _world_to_radar(rr.position.x, rr.position.y, p2, px_per_m, half_ui)
		var r_br := _world_to_radar(rr.end.x, rr.end.y, p2, px_per_m, half_ui)
		_radar_canvas.draw_rect(Rect2(r_tl, r_br - r_tl), col_wood)

	var col_dock := Color("#5b6873")
	for dock in CityData.PORT_DOCK_RECTS:
		var d_tl := _world_to_radar(dock.position.x, dock.position.y, p2, px_per_m, half_ui)
		var d_br := _world_to_radar(dock.end.x, dock.end.y, p2, px_per_m, half_ui)
		_radar_canvas.draw_rect(Rect2(d_tl, d_br - d_tl), col_dock)

	# 6. A* road route to GPS waypoint (or active mission if no custom waypoint)
	var mis_t := _extract_target_2d(GameState.active_mission_info)
	var route_target := Vector2.ZERO
	var route_col := COL_TEAL
	var has_route := false
	if GameState.has_custom_waypoint:
		route_target = Vector2(GameState.custom_waypoint.x, GameState.custom_waypoint.z)
		route_col = COL_TEAL
		has_route = true
	elif bool(mis_t["valid"]):
		route_target = mis_t["pos"]
		route_col = COL_AMBER
		has_route = true

	if has_route:
		var pts_w := _get_cached_route(p2, route_target)
		if pts_w.size() >= 2:
			var ui_pts := PackedVector2Array()
			for wp in pts_w:
				ui_pts.append(_world_to_radar(wp.x, wp.y, p2, px_per_m, half_ui))
			_radar_canvas.draw_polyline(ui_pts, Color(route_col.r, route_col.g, route_col.b, 0.85), 2.2, true)

	# 7. Active/owned vehicle & moored boat blips
	if not GameState.in_vehicle and is_instance_valid(GameState.active_vehicle_ref) and GameState.active_vehicle_ref is Node3D:
		var av := (GameState.active_vehicle_ref as Node3D).global_position
		var av_ui := _world_to_radar(av.x, av.z, p2, px_per_m, half_ui)
		if av_ui.x >= 4.0 and av_ui.x <= sz.x - 4.0 and av_ui.y >= 4.0 and av_ui.y <= sz.y - 4.0:
			_radar_canvas.draw_rect(Rect2(av_ui - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), COL_IVORY)
			_radar_canvas.draw_rect(Rect2(av_ui - Vector2(2.4, 2.4), Vector2(4.8, 4.8)), COL_SAGE)

	if _boat_cache_accum >= 0.35:
		_boat_cache_accum = 0.0
		_cached_boats.clear()
		for veh in get_tree().get_nodes_in_group("vehicles"):
			if is_instance_valid(veh) and veh is Node3D and String(veh.get("vehicle_type")) == "boat":
				_cached_boats.append((veh as Node3D).global_position)
	for bp in _cached_boats:
		var b_ui := _world_to_radar(bp.x, bp.z, p2, px_per_m, half_ui)
		if b_ui.x >= 4.0 and b_ui.x <= sz.x - 4.0 and b_ui.y >= 4.0 and b_ui.y <= sz.y - 4.0:
			_radar_canvas.draw_circle(b_ui, 3.6, Color("#0c1218"))
			_radar_canvas.draw_circle(b_ui, 2.4, Color("#63d2d8"))

	# 8. Shop icons (all 9 venues including petrol_station)
	var font := get_theme_default_font()
	for shop in CityData.SHOPS:
		var sp := _world_to_radar(float(shop["x"]), float(shop["z"]), p2, px_per_m, half_ui)
		if sp.x < -12.0 or sp.x > sz.x + 12.0 or sp.y < -12.0 or sp.y > sz.y + 12.0:
			continue
		var scol: Color = shop["color"]
		_radar_canvas.draw_circle(sp, 5.2, Color(0.04, 0.06, 0.08, 0.9))
		_radar_canvas.draw_circle(sp, 4.0, scol)
		if font != null:
			var glyph := _shop_glyph(String(shop["id"]))
			var gsz := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 8)
			_radar_canvas.draw_string(font, Vector2(sp.x - gsz.x * 0.5, sp.y + 3.0), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#0c1218"))

	# 9. Custom GPS Waypoint marker
	if GameState.has_custom_waypoint:
		var wp2 := Vector2(GameState.custom_waypoint.x, GameState.custom_waypoint.z)
		var wp_ui := _world_to_radar(wp2.x, wp2.y, p2, px_per_m, half_ui)
		_draw_beacon(_radar_canvas, wp_ui, sz, COL_TEAL, false)

	# 10. Active Job beacon
	var job_t := _extract_target_2d(GameState.active_job_info)
	if bool(job_t["valid"]):
		var jp: Vector2 = job_t["pos"]
		var j_ui := _world_to_radar(jp.x, jp.y, p2, px_per_m, half_ui)
		_draw_beacon(_radar_canvas, j_ui, sz, COL_TEAL, true)

	# 11. Active Mission beacon
	if bool(mis_t["valid"]):
		var mp: Vector2 = mis_t["pos"]
		var m_ui := _world_to_radar(mp.x, mp.y, p2, px_per_m, half_ui)
		_draw_beacon(_radar_canvas, m_ui, sz, COL_AMBER, true)

	# 12. Police blips when wanted
	if GameState.wanted_stars > 0:
		var flash_red := int(Time.get_ticks_msec() / 220) % 2 == 0
		var cop_col := Color("#ef4444") if flash_red else Color("#3b82f6")
		for cpos in GameState.police_positions:
			var cp := _world_to_radar(cpos.x, cpos.z, p2, px_per_m, half_ui)
			if cp.x >= 0.0 and cp.x <= sz.x and cp.y >= 0.0 and cp.y <= sz.y:
				_radar_canvas.draw_circle(cp, 4.2, Color(1.0, 1.0, 1.0, 0.9))
				_radar_canvas.draw_circle(cp, 2.9, cop_col)

	# 13. Player heading triangle & subtle view cone
	var fwd := _get_player_forward_2d()
	var perp := Vector2(-fwd.y, fwd.x)
	var cone_a := half_ui + (fwd * 24.0 + perp * 12.0)
	var cone_b := half_ui + (fwd * 24.0 - perp * 12.0)
	_radar_canvas.draw_colored_polygon(PackedVector2Array([half_ui, cone_a, cone_b]), Color(0.957, 0.937, 0.902, 0.14))

	var tip := half_ui + fwd * 8.0
	var left_v := half_ui - fwd * 5.0 + perp * 5.5
	var right_v := half_ui - fwd * 5.0 - perp * 5.5
	var back_v := half_ui - fwd * 2.5
	_radar_canvas.draw_colored_polygon(PackedVector2Array([tip, left_v, back_v, right_v]), COL_IVORY)
	_radar_canvas.draw_polyline(PackedVector2Array([tip, left_v, back_v, right_v, tip]), Color("#0c1218"), 1.6, true)


func _draw_beacon(canvas: Control, pos: Vector2, sz: Vector2, col: Color, pulse: bool) -> void:
	var pad := 10.0
	var in_bounds := pos.x >= pad and pos.x <= sz.x - pad and pos.y >= pad and pos.y <= sz.y - pad
	if in_bounds:
		if pulse:
			var pr := 5.5 + 3.5 * (0.5 + 0.5 * sin(_pulse_time * 5.0))
			canvas.draw_arc(pos, pr, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.72), 1.6, true)
		var d := 5.2
		var pts := PackedVector2Array([
			pos + Vector2(0.0, -d),
			pos + Vector2(d, 0.0),
			pos + Vector2(0.0, d),
			pos + Vector2(-d, 0.0),
		])
		canvas.draw_colored_polygon(pts, col)
		canvas.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color("#0c1218"), 1.3, true)
	else:
		var center := sz * 0.5
		var dir := (pos - center).normalized()
		var edge_p := Vector2(
			clampf(center.x + dir.x * (sz.x * 0.5 - 9.0), 9.0, sz.x - 9.0),
			clampf(center.y + dir.y * (sz.y * 0.5 - 9.0), 9.0, sz.y - 9.0)
		)
		var perp := Vector2(-dir.y, dir.x)
		var tri := PackedVector2Array([
			edge_p + dir * 5.5,
			edge_p - dir * 3.5 + perp * 4.5,
			edge_p - dir * 3.5 - perp * 4.5,
		])
		canvas.draw_colored_polygon(tri, col)


func _shop_glyph(shop_id: String) -> String:
	match shop_id:
		"clothing": return "C"
		"guns": return "W"
		"food": return "F"
		"barber": return "B"
		"dealer": return "A"
		"garage": return "G"
		"market": return "M"
		"safehouse": return "H"
		"petrol_station": return "P"
		_: return "S"


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var border_sb := StyleBoxFlat.new()
	border_sb.bg_color = Color(0, 0, 0, 0)
	border_sb.border_color = COL_CORAL if GameState.wanted_stars > 0 else COL_BORDER
	border_sb.set_border_width_all(2 if GameState.wanted_stars > 0 else 1)
	border_sb.set_corner_radius_all(16)
	border_sb.anti_aliasing = true
	draw_style_box(border_sb, r)

	var font := get_theme_default_font()
	if font != null:
		var n_pos := Vector2(size.x * 0.5, 9.0)
		draw_circle(n_pos, 7.5, Color(0.047, 0.071, 0.094, 0.92))
		draw_arc(n_pos, 7.5, 0.0, TAU, 20, COL_AMBER, 1.0, true)
		var nsz := font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, 9)
		draw_string(font, Vector2(n_pos.x - nsz.x * 0.5, n_pos.y + 3.2), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, COL_AMBER)

		var m_rect := Rect2(size.x - 24.0, size.y - 20.0, 20.0, 16.0)
		var m_sb := StyleBoxFlat.new()
		m_sb.bg_color = Color(0.047, 0.071, 0.094, 0.86)
		m_sb.set_corner_radius_all(5)
		draw_style_box(m_sb, m_rect)
		draw_string(font, Vector2(m_rect.position.x + 5.0, m_rect.position.y + 11.5), "M", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, COL_IVORY)
