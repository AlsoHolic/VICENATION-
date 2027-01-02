class_name FullMapOverlay
extends Control

## Full-screen interactive Solara Bay tactical map.
## Supports pan/zoom (mouse & touch), 11 district labels, 8 shop markers,
## active mission & side job quick-start buttons, and click-to-drop GPS waypoint.

signal closed()
signal opened()
signal job_start_requested(job_type: String)
signal job_cancel_requested()
signal waypoint_dropped(pos: Vector3)

const COL_BG_BACKDROP := Color(0.031, 0.047, 0.067, 0.94)
const COL_PANEL := Color(0.055, 0.082, 0.110, 0.92)
const COL_CARD := Color(0.082, 0.118, 0.157, 0.92)
const COL_BORDER := Color(0.957, 0.937, 0.902, 0.16)
const COL_BORDER_STRONG := Color(0.957, 0.937, 0.902, 0.30)
const COL_IVORY := Color(0.957, 0.937, 0.902, 0.96)
const COL_IVORY_SOFT := Color(0.957, 0.937, 0.902, 0.72)
const COL_IVORY_MUTED := Color(0.957, 0.937, 0.902, 0.50)
const COL_AMBER := Color(0.878, 0.643, 0.345, 1.0)
const COL_CORAL := Color(0.851, 0.420, 0.322, 1.0)
const COL_TEAL := Color(0.294, 0.639, 0.651, 1.0)
const COL_SAGE := Color(0.498, 0.690, 0.549, 1.0)

var _job_manager: Node = null
var _map_canvas: Control
var _coords_label: Label
var _zoom_label: Label
var _mission_title_lbl: Label
var _mission_desc_lbl: Label
var _job_status_lbl: Label
var _cancel_job_btn: Button
var _clear_gps_btn: Button
var _btn_mission_gps: Button

var _pan_world: Vector2 = Vector2(24.0, 24.0)
var _px_per_m: float = 0.46
var _pulse_time: float = 0.0
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_drag_pos: Vector2 = Vector2.ZERO
var _drag_dist: float = 0.0
var _touch_points: Dictionary = {}
var _prev_pinch_dist: float = 0.0
var _prev_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _hover_world: Vector2 = Vector2(24.0, 24.0)


func _ready() -> void:
	add_to_group("full_map")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	_build_ui()

	GameState.mission_changed.connect(_on_mission_or_job_changed)
	GameState.job_changed.connect(_on_mission_or_job_changed)
	GameState.waypoint_changed.connect(_on_waypoint_changed)
	GameState.game_mode_changed.connect(_on_game_mode_changed)


func set_job_manager(jm: Node) -> void:
	_job_manager = jm


func is_open() -> bool:
	return visible


func open() -> void:
	if visible:
		return
	if GameState.in_menu or GameState.is_paused:
		return
	get_tree().call_group("game_menus", "close_overlays_for_map")

	var p := _get_player_pos_2d()
	_pan_world = p
	_hover_world = p
	_prev_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	visible = true
	get_tree().call_group("game_hud", "set_map_open", true)
	get_tree().call_group("touch_controls", "set_modal_blocked", true)
	_refresh_side_panel()
	_update_coords_text(_hover_world)
	_map_canvas.queue_redraw()
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	_dragging = false
	_touch_points.clear()
	get_tree().call_group("game_hud", "set_map_open", false)
	get_tree().call_group("touch_controls", "set_modal_blocked", false)
	if not GameState.in_menu and not GameState.is_paused and not GameState.touch_enabled and not OS.has_feature("mobile"):
		if _prev_mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func _process(delta: float) -> void:
	if not visible:
		return
	var prev_step := int(_pulse_time * 12.0)
	_pulse_time += delta
	if int(_pulse_time * 12.0) != prev_step:
		_map_canvas.queue_redraw()


func _input(event: InputEvent) -> void:
	if GameState.in_menu or GameState.is_paused:
		return
	if event.is_action_pressed("map"):
		# Do not hijack map toggle if shop/inventory/jobs modal is open
		if _has_blocking_menu_modal() and not visible:
			return
		toggle()
		get_viewport().set_input_as_handled()
		return
	if visible and (event.is_action_pressed("pause") or (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE)):
		close()
		get_viewport().set_input_as_handled()


func _has_blocking_menu_modal() -> bool:
	for m in get_tree().get_nodes_in_group("game_menus"):
		if m.has_method("is_any_modal_open") and bool(m.call("is_any_modal_open")):
			return true
	return false


func _on_game_mode_changed(in_menu: bool, is_paused: bool) -> void:
	if (in_menu or is_paused) and visible:
		visible = false
		_dragging = false
		_touch_points.clear()
		get_tree().call_group("game_hud", "set_map_open", false)


func _on_mission_or_job_changed(_d: Dictionary) -> void:
	if visible:
		_refresh_side_panel()


func _on_waypoint_changed(_wp: Vector3) -> void:
	if visible:
		_refresh_side_panel()
		_map_canvas.queue_redraw()


func _make_style(bg: Color, border: Color = COL_BORDER, radius: int = 12, pad_x: int = 14, pad_y: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.anti_aliasing = true
	return sb


func _style_button(btn: Button, accent: Color = COL_AMBER, primary: bool = false) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(accent.r, accent.g, accent.b, 0.22) if primary else Color(0.09, 0.13, 0.17, 0.90)
	normal.border_color = accent if primary else Color(accent.r, accent.g, accent.b, 0.42)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(9)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(accent.r, accent.g, accent.b, 0.34) if primary else Color(accent.r, accent.g, accent.b, 0.18)
	hover.border_color = accent

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(accent.r, accent.g, accent.b, 0.45)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_color_override("font_color", COL_IVORY)
	btn.add_theme_color_override("font_hover_color", COL_IVORY)
	btn.add_theme_color_override("font_pressed_color", COL_IVORY)
	btn.add_theme_font_size_override("font_size", 13)


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = COL_BG_BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(root_vbox)

	# Header bar
	var header_panel := PanelContainer.new()
	header_panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER, 14, 16, 10))
	root_vbox.add_child(header_panel)

	var header_hb := HBoxContainer.new()
	header_hb.add_theme_constant_override("separation", 10)
	header_panel.add_child(header_hb)

	var title_vb := VBoxContainer.new()
	title_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hb.add_child(title_vb)

	var title_lbl := Label.new()
	title_lbl.text = "SOLARA BAY · TACTICAL MAP"
	title_lbl.add_theme_color_override("font_color", COL_IVORY)
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_vb.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "%d Districts · %d Venues · Click or tap anywhere to place a GPS waypoint" % [CityData.DISTRICTS.size(), CityData.SHOPS.size()]
	sub_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	sub_lbl.add_theme_font_size_override("font_size", 12)
	title_vb.add_child(sub_lbl)

	_zoom_label = Label.new()
	_zoom_label.text = "100%"
	_zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_zoom_label.add_theme_color_override("font_color", COL_AMBER)
	_zoom_label.add_theme_font_size_override("font_size", 13)
	header_hb.add_child(_zoom_label)

	var btn_zoom_out := Button.new()
	btn_zoom_out.text = " - "
	_style_button(btn_zoom_out, COL_IVORY)
	btn_zoom_out.pressed.connect(func() -> void: _adjust_zoom(0.8))
	header_hb.add_child(btn_zoom_out)

	var btn_zoom_in := Button.new()
	btn_zoom_in.text = " + "
	_style_button(btn_zoom_in, COL_IVORY)
	btn_zoom_in.pressed.connect(func() -> void: _adjust_zoom(1.25))
	header_hb.add_child(btn_zoom_in)

	var btn_center := Button.new()
	btn_center.text = "Center Player"
	_style_button(btn_center, COL_TEAL)
	btn_center.pressed.connect(_center_on_player)
	header_hb.add_child(btn_center)

	_clear_gps_btn = Button.new()
	_clear_gps_btn.text = "Clear GPS"
	_style_button(_clear_gps_btn, COL_CORAL)
	_clear_gps_btn.pressed.connect(func() -> void:
		GameState.clear_waypoint()
		_play_click()
	)
	header_hb.add_child(_clear_gps_btn)

	var btn_close := Button.new()
	btn_close.text = "Close [M]"
	_style_button(btn_close, COL_AMBER, true)
	btn_close.pressed.connect(func() -> void:
		_play_click()
		close()
	)
	header_hb.add_child(btn_close)

	# Body split: Interactive Map Canvas + Right Sidebar
	var body_hb := HBoxContainer.new()
	body_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hb.add_theme_constant_override("separation", 14)
	root_vbox.add_child(body_hb)

	var map_frame := PanelContainer.new()
	map_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_frame.add_theme_stylebox_override("panel", _make_style(Color("#08131b"), COL_BORDER_STRONG, 16, 2, 2))
	map_frame.clip_contents = true
	body_hb.add_child(map_frame)

	_map_canvas = Control.new()
	_map_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_canvas.clip_contents = true
	_map_canvas.draw.connect(_draw_map)
	_map_canvas.gui_input.connect(_on_map_gui_input)
	map_frame.add_child(_map_canvas)

	# Right Sidebar
	var side_panel := PanelContainer.new()
	side_panel.custom_minimum_size = Vector2(316, 0)
	side_panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER, 16, 14, 14))
	body_hb.add_child(side_panel)

	var side_scroll := ScrollContainer.new()
	side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_panel.add_child(side_scroll)

	var side_vb := VBoxContainer.new()
	side_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_vb.add_theme_constant_override("separation", 12)
	side_scroll.add_child(side_vb)

	# Mission Card
	var mis_card := PanelContainer.new()
	mis_card.add_theme_stylebox_override("panel", _make_style(COL_CARD, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.35), 12, 12, 10))
	side_vb.add_child(mis_card)
	var mis_vb := VBoxContainer.new()
	mis_vb.add_theme_constant_override("separation", 6)
	mis_card.add_child(mis_vb)

	var mis_hdr := Label.new()
	mis_hdr.text = "ACTIVE MISSION"
	mis_hdr.add_theme_color_override("font_color", COL_AMBER)
	mis_hdr.add_theme_font_size_override("font_size", 11)
	mis_vb.add_child(mis_hdr)

	_mission_title_lbl = Label.new()
	_mission_title_lbl.text = "Story Mission"
	_mission_title_lbl.add_theme_color_override("font_color", COL_IVORY)
	_mission_title_lbl.add_theme_font_size_override("font_size", 14)
	mis_vb.add_child(_mission_title_lbl)

	_mission_desc_lbl = Label.new()
	_mission_desc_lbl.text = "Explore Solara Bay or follow your active objective."
	_mission_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mission_desc_lbl.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_mission_desc_lbl.add_theme_font_size_override("font_size", 12)
	mis_vb.add_child(_mission_desc_lbl)

	_btn_mission_gps = Button.new()
	_btn_mission_gps.text = "Pin Mission Objective"
	_style_button(_btn_mission_gps, COL_AMBER)
	_btn_mission_gps.pressed.connect(_pin_active_mission)
	mis_vb.add_child(_btn_mission_gps)

	# Side Jobs Quick-Start Card
	var jobs_card := PanelContainer.new()
	jobs_card.add_theme_stylebox_override("panel", _make_style(COL_CARD, Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.35), 12, 12, 10))
	side_vb.add_child(jobs_card)
	var jobs_vb := VBoxContainer.new()
	jobs_vb.add_theme_constant_override("separation", 7)
	jobs_card.add_child(jobs_vb)

	var jobs_hdr := Label.new()
	jobs_hdr.text = "SIDE JOBS · QUICK DISPATCH"
	jobs_hdr.add_theme_color_override("font_color", COL_TEAL)
	jobs_hdr.add_theme_font_size_override("font_size", 11)
	jobs_vb.add_child(jobs_hdr)

	_job_status_lbl = Label.new()
	_job_status_lbl.text = "No active side job"
	_job_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_job_status_lbl.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_job_status_lbl.add_theme_font_size_override("font_size", 12)
	jobs_vb.add_child(_job_status_lbl)

	var job_defs := [
		{"id": "delivery", "label": "Delivery Run ($350-$650)", "col": COL_AMBER},
		{"id": "taxi", "label": "Taxi Dispatch ($280+)", "col": COL_TEAL},
		{"id": "racing", "label": "Coastal Street Race ($1,500)", "col": COL_CORAL},
	]
	for jd in job_defs:
		var jbtn := Button.new()
		jbtn.text = String(jd["label"])
		jbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_button(jbtn, jd["col"])
		var jid := String(jd["id"])
		jbtn.pressed.connect(func() -> void: _start_side_job(jid))
		jobs_vb.add_child(jbtn)

	_cancel_job_btn = Button.new()
	_cancel_job_btn.text = "Cancel Active Job"
	_style_button(_cancel_job_btn, COL_CORAL)
	_cancel_job_btn.pressed.connect(_cancel_side_job)
	jobs_vb.add_child(_cancel_job_btn)

	# Shops & Landmarks GPS List
	var shops_hdr := Label.new()
	shops_hdr.text = "VENUES & SAFEHOUSE (CLICK TO GPS)"
	shops_hdr.add_theme_color_override("font_color", COL_IVORY_MUTED)
	shops_hdr.add_theme_font_size_override("font_size", 11)
	side_vb.add_child(shops_hdr)

	for shop in CityData.SHOPS:
		var sbtn := Button.new()
		var dist_label: String = String(CityData.get_district(float(shop["x"]), float(shop["z"])).get("name", ""))
		sbtn.text = "%s · %s" % [String(shop["name"]), dist_label]
		sbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_button(sbtn, shop["color"])
		var sx := float(shop["x"])
		var sz := float(shop["z"])
		var sname := String(shop["name"])
		sbtn.pressed.connect(func() -> void:
			_pan_world = Vector2(sx, sz)
			var wp := Vector3(sx, CityData.get_drive_height(sx, sz), sz)
			GameState.set_waypoint(wp)
			waypoint_dropped.emit(wp)
			GameState.notify("GPS Set", sname, "info")
			_play_click()
			_map_canvas.queue_redraw()
		)
		side_vb.add_child(sbtn)

	# Footer bar
	var footer_panel := PanelContainer.new()
	footer_panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER, 12, 16, 8))
	root_vbox.add_child(footer_panel)

	var footer_hb := HBoxContainer.new()
	footer_hb.add_theme_constant_override("separation", 14)
	footer_panel.add_child(footer_hb)

	_coords_label = Label.new()
	_coords_label.text = "X 24 · Z 24"
	_coords_label.add_theme_color_override("font_color", COL_AMBER)
	_coords_label.add_theme_font_size_override("font_size", 13)
	footer_hb.add_child(_coords_label)

	var hint_lbl := Label.new()
	hint_lbl.text = "Drag to pan · Mouse wheel / + - to zoom · Click map to drop GPS waypoint"
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	hint_lbl.add_theme_font_size_override("font_size", 12)
	footer_hb.add_child(hint_lbl)


func _refresh_side_panel() -> void:
	var minfo := GameState.active_mission_info
	if minfo.is_empty():
		_mission_title_lbl.text = "Mission %d / 10" % mini(GameState.mission_index + 1, 10)
		_mission_desc_lbl.text = "Open Phone/Jobs [Tab] or follow your mission marker."
		_btn_mission_gps.disabled = true
	else:
		_mission_title_lbl.text = String(minfo.get("title", minfo.get("name", "Mission %d" % (GameState.mission_index + 1))))
		_mission_desc_lbl.text = String(minfo.get("objective", minfo.get("desc", "Follow the gold beacon.")))
		_btn_mission_gps.disabled = not _extract_target(minfo)["valid"]

	var jinfo := GameState.active_job_info
	if jinfo.is_empty() or not bool(jinfo.get("active", true)):
		_job_status_lbl.text = "No active side job — select one below:"
		_cancel_job_btn.visible = false
	else:
		var jname := String(jinfo.get("title", jinfo.get("type", "Active Job")))
		var jdesc := String(jinfo.get("objective", jinfo.get("desc", "In progress")))
		_job_status_lbl.text = "%s: %s" % [jname, jdesc]
		_cancel_job_btn.visible = true

	_clear_gps_btn.disabled = not GameState.has_custom_waypoint
	_zoom_label.text = "%d%%" % int(round((_px_per_m / 0.46) * 100.0))


func _start_side_job(job_type: String) -> void:
	_play_click()
	job_start_requested.emit(job_type)
	close()


func _cancel_side_job() -> void:
	_play_click()
	job_cancel_requested.emit()
	_refresh_side_panel()


func _find_job_manager() -> Node:
	if is_instance_valid(_job_manager):
		return _job_manager
	return get_tree().get_first_node_in_group("job_manager")


func _pin_active_mission() -> void:
	var t := _extract_target(GameState.active_mission_info)
	if bool(t["valid"]):
		var p2: Vector2 = t["pos"]
		var wp := Vector3(p2.x, CityData.get_drive_height(p2.x, p2.y), p2.y)
		GameState.set_waypoint(wp)
		waypoint_dropped.emit(wp)
		_pan_world = p2
		_play_click()
		_map_canvas.queue_redraw()


func _center_on_player() -> void:
	_pan_world = _get_player_pos_2d()
	_play_click()
	_map_canvas.queue_redraw()


func _adjust_zoom(factor: float) -> void:
	_px_per_m = clampf(_px_per_m * factor, 0.24, 2.6)
	_zoom_label.text = "%d%%" % int(round((_px_per_m / 0.46) * 100.0))
	_map_canvas.queue_redraw()


func _on_map_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at_screen(mb.position, 1.15)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at_screen(mb.position, 0.87)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_press_pos = mb.position
				_last_drag_pos = mb.position
				_drag_dist = 0.0
			else:
				if _dragging and _drag_dist < 8.0:
					_drop_waypoint_at_screen(mb.position)
				_dragging = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover_world = _screen_to_world(mm.position)
		_update_coords_text(_hover_world)
		if _dragging:
			var delta := mm.position - _last_drag_pos
			_last_drag_pos = mm.position
			_drag_dist += delta.length()
			_pan_world -= delta / _px_per_m
			_clamp_pan()
			_map_canvas.queue_redraw()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_points[st.index] = st.position
			if _touch_points.size() == 1:
				_press_pos = st.position
				_last_drag_pos = st.position
				_drag_dist = 0.0
			elif _touch_points.size() == 2:
				var pts := _touch_points.values()
				_prev_pinch_dist = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
		else:
			if _touch_points.size() == 1 and _drag_dist < 12.0:
				_drop_waypoint_at_screen(st.position)
			_touch_points.erase(st.index)
			_prev_pinch_dist = 0.0
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touch_points[sd.index] = sd.position
		if _touch_points.size() == 1:
			_pan_world -= sd.relative / _px_per_m
			_drag_dist += sd.relative.length()
			_clamp_pan()
			_hover_world = _screen_to_world(sd.position)
			_update_coords_text(_hover_world)
			_map_canvas.queue_redraw()
		elif _touch_points.size() == 2:
			var pts := _touch_points.values()
			var p0 := pts[0] as Vector2
			var p1 := pts[1] as Vector2
			var dist := p0.distance_to(p1)
			if _prev_pinch_dist > 10.0:
				_zoom_at_screen((p0 + p1) * 0.5, dist / _prev_pinch_dist)
			_prev_pinch_dist = dist


func _zoom_at_screen(screen_pos: Vector2, factor: float) -> void:
	var before := _screen_to_world(screen_pos)
	_px_per_m = clampf(_px_per_m * factor, 0.24, 2.6)
	var after := _screen_to_world(screen_pos)
	_pan_world += (before - after)
	_clamp_pan()
	_zoom_label.text = "%d%%" % int(round((_px_per_m / 0.46) * 100.0))
	_map_canvas.queue_redraw()


func _clamp_pan() -> void:
	_pan_world.x = clampf(_pan_world.x, -CityData.WORLD_HALF - 80.0, CityData.WORLD_HALF + 80.0)
	_pan_world.y = clampf(_pan_world.y, -CityData.WORLD_HALF - 80.0, CityData.WORLD_HALF + 80.0)


func _drop_waypoint_at_screen(screen_pos: Vector2) -> void:
	var w2 := _screen_to_world(screen_pos)
	var wx := clampf(w2.x, -CityData.WORLD_HALF, CityData.WORLD_HALF)
	var wz := clampf(w2.y, -CityData.WORLD_HALF, CityData.WORLD_HALF)
	var wy := CityData.get_drive_height(wx, wz)
	var wp := Vector3(wx, wy, wz)
	GameState.set_waypoint(wp)
	waypoint_dropped.emit(wp)
	_update_coords_text(Vector2(wx, wz))
	_play_click()
	_map_canvas.queue_redraw()


func _update_coords_text(w2: Vector2) -> void:
	var dist := CityData.get_district(w2.x, w2.y)
	_coords_label.text = "X %d · Z %d · %s" % [int(round(w2.x)), int(round(w2.y)), String(dist.get("name", "Solara Bay"))]


func _world_to_screen(wx: float, wz: float) -> Vector2:
	var c := _map_canvas.size * 0.5
	return Vector2(
		c.x + (wx - _pan_world.x) * _px_per_m,
		c.y + (wz - _pan_world.y) * _px_per_m
	)


func _screen_to_world(sp: Vector2) -> Vector2:
	var c := _map_canvas.size * 0.5
	return Vector2(
		_pan_world.x + (sp.x - c.x) / _px_per_m,
		_pan_world.y + (sp.y - c.y) / _px_per_m
	)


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
	return Vector2(-sin(GameState.get_world_player_yaw()), -cos(GameState.get_world_player_yaw())).normalized()


func _extract_target(info: Dictionary) -> Dictionary:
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
				return {"valid": true, "pos": v as Vector2}
	if info.has("x") and info.has("z"):
		return {"valid": true, "pos": Vector2(float(info["x"]), float(info["z"]))}
	return {"valid": false, "pos": Vector2.ZERO}


func _play_click() -> void:
	if ProcAssets != null and ProcAssets.has_method("play_sfx"):
		ProcAssets.play_sfx("ui_click")


func _draw_map() -> void:
	var sz := _map_canvas.size
	if sz.x <= 8.0 or sz.y <= 8.0:
		return
	var font := get_theme_default_font()

	# 1. Baked terrain / coastline / swamp / Outer Cay
	var tex := MinimapWidget.get_world_map_texture()
	if tex != null:
		var tl := _world_to_screen(-CityData.WORLD_HALF, -CityData.WORLD_HALF)
		var br := _world_to_screen(CityData.WORLD_HALF, CityData.WORLD_HALF)
		_map_canvas.draw_texture_rect(tex, Rect2(tl, br - tl), false)

	var wt := _world_to_screen(-CityData.WORLD_HALF, -CityData.WORLD_HALF)
	var wb := _world_to_screen(CityData.WORLD_HALF, CityData.WORLD_HALF)
	_map_canvas.draw_rect(Rect2(wt, wb - wt), Color(COL_BORDER.r, COL_BORDER.g, COL_BORDER.b, 0.25), false, 1.5)

	# 2. Parks & Parking Lots
	for park in CityData.PARKS:
		var pr: Rect2 = park["rect"]
		var p_tl := _world_to_screen(pr.position.x, pr.position.y)
		var p_br := _world_to_screen(pr.end.x, pr.end.y)
		var pcol := Color(0.28, 0.44, 0.30, 0.72) if String(park.get("kind", "")) != "plaza" else Color(0.32, 0.37, 0.42, 0.70)
		_map_canvas.draw_rect(Rect2(p_tl, p_br - p_tl), pcol)

	for lot in CityData.PARKING_LOTS:
		var lr: Rect2 = lot["rect"]
		var l_tl := _world_to_screen(lr.position.x, lr.position.y)
		var l_br := _world_to_screen(lr.end.x, lr.end.y)
		_map_canvas.draw_rect(Rect2(l_tl, l_br - l_tl), Color("#252d36"))

	# 3. Registered Building Footprints
	var col_bldg := Color(0.08, 0.11, 0.15, 0.90)
	var col_bldg_edge := Color(0.45, 0.54, 0.64, 0.32)
	for rec in CityData.get_building_footprints():
		var c: Vector3 = rec.get("center", rec.get("pos", Vector3.ZERO))
		var bsz: Vector3 = rec.get("size", Vector3.ZERO)
		if bsz.x <= 0.5 or bsz.z <= 0.5:
			continue
		var yaw := float(rec.get("yaw", 0.0))
		var ca := cos(yaw)
		var sa := sin(yaw)
		var hx := bsz.x * 0.5
		var hz := bsz.z * 0.5
		var pts := PackedVector2Array()
		var corners: Array[Vector2] = [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]
		for corner in corners:
			var wx: float = c.x + corner.x * ca - corner.y * sa
			var wz: float = c.z + corner.x * sa + corner.y * ca
			pts.append(_world_to_screen(wx, wz))
		_map_canvas.draw_colored_polygon(pts, col_bldg)
		pts.append(pts[0])
		_map_canvas.draw_polyline(pts, col_bldg_edge, 0.8)

	# 4. Roads (Secondary, Primary, Outer Cay)
	var rw := maxf(3.0, CityData.ROAD_WIDTH * _px_per_m)
	var col_road := Color("#2e3844")
	var col_curb := Color("#4e5c6b")
	var col_center := Color(0.91, 0.71, 0.28, 0.50)

	for sr in CityData.SECONDARY_ROADS:
		var sa_p: Vector2 = sr["from"]
		var sb_p: Vector2 = sr["to"]
		var sw_px := maxf(2.0, float(sr.get("width", 10.0)) * _px_per_m)
		_map_canvas.draw_line(_world_to_screen(sa_p.x, sa_p.y), _world_to_screen(sb_p.x, sb_p.y), Color("#28313c"), sw_px)

	for rx in CityData.ROAD_XS:
		var a := _world_to_screen(rx, -540.0)
		var b := _world_to_screen(rx, 496.0)
		_map_canvas.draw_line(a, b, col_curb, rw + 1.8)
		_map_canvas.draw_line(a, b, col_road, rw)
		_map_canvas.draw_line(a, b, col_center, 1.0)

	for rz in CityData.ROAD_ZS:
		var a := _world_to_screen(-540.0, rz)
		var b := _world_to_screen(296.0, rz)
		_map_canvas.draw_line(a, b, col_curb, rw + 1.8)
		_map_canvas.draw_line(a, b, col_road, rw)
		_map_canvas.draw_line(a, b, col_center, 1.0)

	for ocr in CityData.OUTER_CAY_ROADS:
		var oa: Vector2 = ocr["from"]
		var ob: Vector2 = ocr["to"]
		_map_canvas.draw_line(_world_to_screen(oa.x, oa.y), _world_to_screen(ob.x, ob.y), col_road, maxf(2.5, float(ocr.get("width", 14.0)) * _px_per_m))

	# 5. Harbor Bridges, Sunset Boardwalk, Ocean Pier, Port Seawall/Docks & Marina
	for bx in [-120.0, 80.0]:
		var ba := _world_to_screen(bx, 480.0)
		var bb := _world_to_screen(bx, 680.0)
		_map_canvas.draw_line(ba, bb, Color("#d4b47a"), rw + 2.5)
		_map_canvas.draw_line(ba, bb, Color("#667c8c"), rw)

	var col_wood := Color("#8c6443")
	for rect_item in [CityData.BOARDWALK_RECT, CityData.OCEAN_PIER_RECT, CityData.OCEAN_PIER_PAVILION_RECT, CityData.MARINA_MAIN_PIER_RECT]:
		var rr: Rect2 = rect_item
		var rtl := _world_to_screen(rr.position.x, rr.position.y)
		var rbr := _world_to_screen(rr.end.x, rr.end.y)
		_map_canvas.draw_rect(Rect2(rtl, rbr - rtl), col_wood)

	var sw_tl := _world_to_screen(CityData.PORT_SEAWALL_RECT.position.x, CityData.PORT_SEAWALL_RECT.position.y)
	var sw_br := _world_to_screen(CityData.PORT_SEAWALL_RECT.end.x, CityData.PORT_SEAWALL_RECT.end.y)
	_map_canvas.draw_rect(Rect2(sw_tl, sw_br - sw_tl), Color("#4e5964"))

	for dock in CityData.PORT_DOCK_RECTS:
		var dtl := _world_to_screen(dock.position.x, dock.position.y)
		var dbr := _world_to_screen(dock.end.x, dock.end.y)
		_map_canvas.draw_rect(Rect2(dtl, dbr - dtl), Color("#5b6873"))

	var p2 := _get_player_pos_2d()
	var p_ui := _world_to_screen(p2.x, p2.y)

	# 6. A* Road Route to Custom GPS or Active Mission
	var m_t := _extract_target(GameState.active_mission_info)
	if GameState.has_custom_waypoint:
		var wp2 := Vector2(GameState.custom_waypoint.x, GameState.custom_waypoint.z)
		var route := CityData.compute_road_path(p2, wp2)
		if route.size() >= 2:
			var ui_r := PackedVector2Array()
			for rpt in route:
				ui_r.append(_world_to_screen(rpt.x, rpt.y))
			_map_canvas.draw_polyline(ui_r, Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.88), 3.0, true)
	elif bool(m_t["valid"]):
		var mroute := CityData.compute_road_path(p2, m_t["pos"])
		if mroute.size() >= 2:
			var ui_mr := PackedVector2Array()
			for rpt in mroute:
				ui_mr.append(_world_to_screen(rpt.x, rpt.y))
			_map_canvas.draw_polyline(ui_mr, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.72), 2.5, true)

	# 7. All District Labels (with greedy vertical nudge so neighbors never overlap)
	var placed_pills: Array[Rect2] = []
	for d in CityData.DISTRICTS:
		var dp := _world_to_screen(float(d["x"]), float(d["z"]))
		var dr := float(d["radius"]) * _px_per_m
		var dc: Color = d["color"]
		_map_canvas.draw_arc(dp, dr, 0.0, TAU, 48, Color(dc.r, dc.g, dc.b, 0.14), 1.2, true)
		if font != null:
			var dname := String(d["name"]).to_upper()
			var tsz := font.get_string_size(dname, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
			var pill := Rect2(dp.x - tsz.x * 0.5 - 6.0, dp.y - 8.5, tsz.x + 12.0, 17.0)
			for attempt in range(4):
				var collided := false
				for prev in placed_pills:
					if pill.intersects(prev):
						pill.position.y = prev.end.y + 3.0
						collided = true
						break
				if not collided:
					break
			placed_pills.append(pill)
			var psb := StyleBoxFlat.new()
			psb.bg_color = Color(0.047, 0.071, 0.094, 0.78)
			psb.border_color = Color(dc.r, dc.g, dc.b, 0.45)
			psb.set_border_width_all(1)
			psb.set_corner_radius_all(6)
			_map_canvas.draw_style_box(psb, pill)
			_map_canvas.draw_string(font, Vector2(pill.position.x + 6.0, pill.position.y + 12.5), dname, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, dc.lightened(0.15))

	# 8. All Shop Markers (9 venues)
	for shop in CityData.SHOPS:
		var sp := _world_to_screen(float(shop["x"]), float(shop["z"]))
		var scol: Color = shop["color"]
		_map_canvas.draw_circle(sp, 7.5, Color(0.04, 0.06, 0.08, 0.92))
		_map_canvas.draw_circle(sp, 5.5, scol)
		if font != null and _px_per_m >= 0.38:
			var sname := String(shop["name"])
			var ssz := font.get_string_size(sname, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
			_map_canvas.draw_string(font, Vector2(sp.x - ssz.x * 0.5 + 1.0, sp.y - 10.0), sname, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0, 0, 0, 0.85))
			_map_canvas.draw_string(font, Vector2(sp.x - ssz.x * 0.5, sp.y - 11.0), sname, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_IVORY)

	# 9. Active Vehicle & Moored Boats
	if not GameState.in_vehicle and is_instance_valid(GameState.active_vehicle_ref) and GameState.active_vehicle_ref is Node3D:
		var av := (GameState.active_vehicle_ref as Node3D).global_position
		var av_ui := _world_to_screen(av.x, av.z)
		_map_canvas.draw_rect(Rect2(av_ui - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), COL_IVORY)
		_map_canvas.draw_rect(Rect2(av_ui - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), COL_SAGE)

	for veh in get_tree().get_nodes_in_group("vehicles"):
		if is_instance_valid(veh) and veh is Node3D and String(veh.get("vehicle_type")) == "boat":
			var bp := (veh as Node3D).global_position
			var b_ui := _world_to_screen(bp.x, bp.z)
			_map_canvas.draw_circle(b_ui, 5.5, Color("#0c1218"))
			_map_canvas.draw_circle(b_ui, 3.8, Color("#63d2d8"))

	# 10. Custom GPS Waypoint
	if GameState.has_custom_waypoint:
		var wp_ui := _world_to_screen(GameState.custom_waypoint.x, GameState.custom_waypoint.z)
		var pr := 10.0 + 4.0 * (0.5 + 0.5 * sin(_pulse_time * 4.5))
		_map_canvas.draw_arc(wp_ui, pr, 0.0, TAU, 32, COL_TEAL, 2.0, true)
		_map_canvas.draw_circle(wp_ui, 6.0, COL_TEAL)
		if font != null:
			_map_canvas.draw_string(font, wp_ui + Vector2(10.0, 4.0), "GPS WAYPOINT", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_TEAL)

	# 11. Active Job Beacon
	var j_t := _extract_target(GameState.active_job_info)
	if bool(j_t["valid"]):
		var jp: Vector2 = j_t["pos"]
		var j_ui := _world_to_screen(jp.x, jp.y)
		var jr := 12.0 + 5.0 * (0.5 + 0.5 * sin(_pulse_time * 5.0))
		_map_canvas.draw_arc(j_ui, jr, 0.0, TAU, 32, COL_TEAL, 2.2, true)
		_map_canvas.draw_circle(j_ui, 6.5, COL_TEAL)
		if font != null:
			_map_canvas.draw_string(font, j_ui + Vector2(10.0, 4.0), "SIDE JOB", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_TEAL)

	# 12. Active Mission Beacon
	if bool(m_t["valid"]):
		var mp: Vector2 = m_t["pos"]
		var m_ui := _world_to_screen(mp.x, mp.y)
		var mr := 14.0 + 6.0 * (0.5 + 0.5 * sin(_pulse_time * 5.0))
		_map_canvas.draw_arc(m_ui, mr, 0.0, TAU, 36, COL_AMBER, 2.5, true)
		_map_canvas.draw_circle(m_ui, 7.5, COL_AMBER)
		if font != null:
			_map_canvas.draw_string(font, m_ui + Vector2(12.0, 4.0), "MISSION", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_AMBER)

	# 13. Police Blips
	if GameState.wanted_stars > 0:
		var flash := int(Time.get_ticks_msec() / 220) % 2 == 0
		var c_col := Color("#ef4444") if flash else Color("#3b82f6")
		for cpos in GameState.police_positions:
			var cp := _world_to_screen(cpos.x, cpos.z)
			_map_canvas.draw_circle(cp, 5.5, Color.WHITE)
			_map_canvas.draw_circle(cp, 3.8, c_col)

	# 14. Player Cursor
	var fwd := _get_player_forward_2d()
	var perp := Vector2(-fwd.y, fwd.x)
	var tip := p_ui + fwd * 11.0
	var lv := p_ui - fwd * 7.0 + perp * 7.5
	var rv := p_ui - fwd * 7.0 - perp * 7.5
	var bv := p_ui - fwd * 3.5
	_map_canvas.draw_arc(p_ui, 14.0, 0.0, TAU, 28, Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.35), 1.5, true)
	_map_canvas.draw_colored_polygon(PackedVector2Array([tip, lv, bv, rv]), COL_IVORY)
	_map_canvas.draw_polyline(PackedVector2Array([tip, lv, bv, rv, tip]), Color("#0c1218"), 1.8, true)

	# 15. Compact Map Legend (bottom-left of canvas)
	if font != null:
		var leg_rect := Rect2(12.0, sz.y - 34.0, 386.0, 22.0)
		var lsb := StyleBoxFlat.new()
		lsb.bg_color = Color(0.047, 0.071, 0.094, 0.84)
		lsb.border_color = COL_BORDER
		lsb.set_border_width_all(1)
		lsb.set_corner_radius_all(6)
		_map_canvas.draw_style_box(lsb, leg_rect)
		var lx := leg_rect.position.x + 10.0
		var ly := leg_rect.position.y + 11.0
		for entry in [
			{"c": COL_AMBER, "t": "Mission"},
			{"c": COL_TEAL, "t": "GPS/Job"},
			{"c": COL_SAGE, "t": "Car"},
			{"c": Color("#63d2d8"), "t": "Boat"},
			{"c": COL_CORAL, "t": "Police"},
		]:
			_map_canvas.draw_circle(Vector2(lx, ly), 3.8, entry["c"])
			_map_canvas.draw_string(font, Vector2(lx + 7.0, ly + 3.5), String(entry["t"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_IVORY_SOFT)
			lx += 74.0


func _draw_dashed_line(a: Vector2, b: Vector2, col: Color, width: float, dash: float, gap: float) -> void:
	var diff := b - a
	var dist := diff.length()
	if dist < 1.0:
		return
	var dir := diff / dist
	var step := dash + gap
	var t := 0.0
	while t < dist:
		var t1 := minf(t + dash, dist)
		_map_canvas.draw_line(a + dir * t, a + dir * t1, col, width, true)
		t += step
