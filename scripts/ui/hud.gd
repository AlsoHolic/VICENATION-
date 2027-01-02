class_name GameHUD
extends CanvasLayer

## Main gameplay HUD for VICE NATION (Solara Bay coastal editorial theme).
## Displays mission/job objectives, district tag, cash, health/armor/stamina,
## flashing 1-5 star wanted meter, weapon/ammo, time/weather, quick strip,
## bottom-left minimap, contextual interact prompt, radio banner, vehicle telemetry,
## toast notifications, district arrival banner, and dialogue choices.

signal map_requested()
signal inventory_requested()
signal jobs_requested()
signal swap_requested()
signal pause_requested()
signal interact_requested()

const COL_GLASS := Color(0.047, 0.071, 0.094, 0.78)
const COL_GLASS_STRONG := Color(0.043, 0.063, 0.086, 0.88)
const COL_BORDER := Color(0.957, 0.937, 0.902, 0.16)
const COL_IVORY := Color(0.957, 0.937, 0.902, 0.96)
const COL_IVORY_SOFT := Color(0.957, 0.937, 0.902, 0.74)
const COL_IVORY_MUTED := Color(0.957, 0.937, 0.902, 0.52)
const COL_AMBER := Color(0.878, 0.643, 0.345, 1.0)
const COL_CORAL := Color(0.851, 0.420, 0.322, 1.0)
const COL_TEAL := Color(0.294, 0.639, 0.651, 1.0)
const COL_SAGE := Color(0.498, 0.690, 0.549, 1.0)

var _root: Control
var _reticle: Control

# Top-left
var _district_dot: ColorRect
var _district_lbl: Label
var _protagonist_lbl: Label
var _mission_card: PanelContainer
var _mission_title_lbl: Label
var _mission_desc_lbl: Label
var _mission_dist_lbl: Label
var _job_card: PanelContainer
var _job_title_lbl: Label
var _job_desc_lbl: Label
var _job_meta_lbl: Label

# Top-right
var _cash_lbl: Label
var _hp_bar: ProgressBar
var _hp_val: Label
var _arm_bar: ProgressBar
var _arm_val: Label
var _stm_bar: ProgressBar
var _stm_val: Label
var _wanted_draw: Control
var _wanted_state_lbl: Label
var _weapon_lbl: Label
var _time_weather_lbl: Label
var _swap_btn: Button

# Bottom-left
var _minimap: MinimapWidget

# Center-bottom
var _interact_btn: Button
var _radio_banner: PanelContainer
var _radio_lbl: Label
var _radio_timer: float = 0.0
var _telemetry_panel: PanelContainer
var _speed_lbl: Label
var _gear_lbl: Label
var _veh_name_lbl: Label
var _fuel_bar: ProgressBar
var _hull_bar: ProgressBar

# Notifications & Dialogue
var _toast_vbox: VBoxContainer
var _district_banner: PanelContainer
var _district_banner_title: Label
var _district_banner_sub: Label
var _district_banner_timer: float = 0.0
var _dialogue_panel: PanelContainer
var _dialogue_speaker_lbl: Label
var _dialogue_prompt_lbl: Label
var _dialogue_choices_vb: VBoxContainer

var _map_open: bool = false
var _modal_open: bool = false
var _wanted_blink_t: float = 0.0
var _hud_dist_accum: float = 0.1
var _hud_veh_accum: float = 0.05
var _last_reticle_weapon: String = ""
var _current_prompt_tag: String = ""
var _initialized_district_banner: bool = false


func _ready() -> void:
	layer = 5
	add_to_group("game_hud")
	process_mode = Node.PROCESS_MODE_ALWAYS

	_build_ui()
	_connect_signals()
	_sync_all()


func _connect_signals() -> void:
	GameState.money_changed.connect(func(_v: int) -> void: _update_money())
	GameState.health_changed.connect(func(_h: float, _m: float) -> void: _update_vitals())
	GameState.armor_changed.connect(func(_a: float, _m: float) -> void: _update_vitals())
	GameState.stamina_changed.connect(func(_s: float, _m: float) -> void: _update_vitals())
	GameState.wanted_changed.connect(func(_st: int, _ev: bool) -> void: _update_wanted())
	GameState.weapon_changed.connect(func(_w: String, _am: int) -> void: _update_weapon())
	GameState.protagonist_changed.connect(func(_id: String) -> void: _update_protagonist())
	GameState.time_changed.connect(func(_t: float) -> void: _update_time_weather())
	GameState.weather_changed.connect(func(_w: String) -> void: _update_time_weather())
	GameState.district_changed.connect(_on_district_changed)
	GameState.mission_changed.connect(func(_d: Dictionary) -> void: _update_mission_job())
	GameState.job_changed.connect(func(_d: Dictionary) -> void: _update_mission_job())
	GameState.vehicle_state_changed.connect(func(_in_v: bool, _v: Node) -> void: _update_vehicle_telemetry())
	GameState.radio_changed.connect(_on_radio_changed)
	GameState.prompt_changed.connect(set_prompt)
	GameState.toast_requested.connect(show_toast)
	GameState.dialogue_requested.connect(show_dialogue)
	GameState.game_mode_changed.connect(func(_m: bool, _p: bool) -> void: _sync_visibility())


func set_map_open(open_state: bool) -> void:
	_map_open = open_state
	_sync_visibility()


func set_menu_modal_open(open_state: bool) -> void:
	_modal_open = open_state
	_sync_visibility()


func get_minimap() -> MinimapWidget:
	return _minimap


func _sync_visibility() -> void:
	var show_hud := not GameState.in_menu and not GameState.is_paused and not _map_open
	_root.visible = show_hud
	_reticle.visible = show_hud and not _modal_open and not GameState.in_vehicle and GameState.is_aiming and GameState.active_weapon != "fists"


func _sync_all() -> void:
	_update_money()
	_update_vitals()
	_update_wanted()
	_update_weapon()
	_update_protagonist()
	_update_time_weather()
	_update_district_tag(GameState.current_district)
	_update_mission_job()
	_update_vehicle_telemetry()
	_sync_visibility()


func _process(delta: float) -> void:
	if not _root.visible:
		return

	# Wanted blinking animation when evading
	if GameState.wanted_stars > 0:
		_wanted_blink_t += delta
		if _wanted_blink_t >= 0.08:
			_wanted_draw.queue_redraw()

	# Radio banner auto-hide
	if _radio_timer > 0.0:
		_radio_timer -= delta
		if _radio_timer <= 0.0:
			_radio_banner.visible = false

	# District arrival auto-hide
	if _district_banner_timer > 0.0:
		_district_banner_timer -= delta
		if _district_banner_timer <= 0.0:
			_district_banner.visible = false

	# Throttled live distance updates & vehicle telemetry (smooth without 60Hz string formatting)
	_hud_dist_accum += delta
	if _hud_dist_accum >= 0.10:
		_hud_dist_accum = 0.0
		_update_live_distances()
	if GameState.in_vehicle:
		_hud_veh_accum += delta
		if _hud_veh_accum >= 0.05:
			_hud_veh_accum = 0.0
			_update_vehicle_telemetry()
	var want_reticle := not _modal_open and not GameState.in_vehicle and GameState.is_aiming and GameState.active_weapon != "fists"
	if want_reticle != _reticle.visible:
		_reticle.visible = want_reticle
		if want_reticle:
			_reticle.queue_redraw()
	elif want_reticle and GameState.active_weapon != _last_reticle_weapon:
		_last_reticle_weapon = GameState.active_weapon
		_reticle.queue_redraw()


func _input(event: InputEvent) -> void:
	if _dialogue_panel.visible and event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			var idx := -1
			if ke.keycode == KEY_1:
				idx = 0
			elif ke.keycode == KEY_2:
				idx = 1
			elif ke.keycode == KEY_3:
				idx = 2
			elif ke.keycode == KEY_4:
				idx = 3
			if idx >= 0 and idx < _dialogue_choices_vb.get_child_count():
				_pick_dialogue_choice(idx)
				get_viewport().set_input_as_handled()


func _make_panel_style(bg: Color = COL_GLASS, border: Color = COL_BORDER, radius: int = 12, px: int = 12, py: int = 9) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = px
	sb.content_margin_right = px
	sb.content_margin_top = py
	sb.content_margin_bottom = py
	sb.anti_aliasing = true
	return sb


func _style_strip_button(btn: Button, accent: Color = COL_AMBER) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = COL_GLASS_STRONG
	normal.border_color = Color(COL_BORDER.r, COL_BORDER.g, COL_BORDER.b, 0.20)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(accent.r, accent.g, accent.b, 0.24)
	hover.border_color = accent

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_color_override("font_color", COL_IVORY)
	btn.add_theme_color_override("font_hover_color", COL_IVORY)
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_to_group("hud_interactive")


func _make_bar(fill_col: Color, h: float = 7.0) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(148.0, h)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.max_value = 100.0
	bar.value = 100.0

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	bg.set_corner_radius_all(4)

	var fg := StyleBoxFlat.new()
	fg.bg_color = fill_col
	fg.set_corner_radius_all(4)

	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	return bar


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# Aim Reticle at center
	_reticle = Control.new()
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_reticle.custom_minimum_size = Vector2(40, 40)
	_reticle.size = Vector2(40, 40)
	_reticle.position = Vector2(-20, -20)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.draw.connect(_draw_reticle)
	_root.add_child(_reticle)

	# ================= TOP-LEFT: District + Mission + Active Job =================
	var tl_vb := VBoxContainer.new()
	tl_vb.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	tl_vb.offset_left = 18
	tl_vb.offset_top = 16
	tl_vb.offset_right = 338
	tl_vb.add_theme_constant_override("separation", 8)
	tl_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tl_vb)

	# District & Lead Pill
	var dist_panel := PanelContainer.new()
	dist_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS, COL_BORDER, 10, 11, 6))
	dist_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_vb.add_child(dist_panel)

	var dist_hb := HBoxContainer.new()
	dist_hb.add_theme_constant_override("separation", 8)
	dist_panel.add_child(dist_hb)

	_district_dot = ColorRect.new()
	_district_dot.custom_minimum_size = Vector2(9, 9)
	_district_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_district_dot.color = COL_AMBER
	dist_hb.add_child(_district_dot)

	_district_lbl = Label.new()
	_district_lbl.text = "DOWNTOWN TOWERS"
	_district_lbl.add_theme_color_override("font_color", COL_IVORY)
	_district_lbl.add_theme_font_size_override("font_size", 12)
	dist_hb.add_child(_district_lbl)

	_protagonist_lbl = Label.new()
	_protagonist_lbl.text = "| Rafe Navarro"
	_protagonist_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	_protagonist_lbl.add_theme_font_size_override("font_size", 11)
	dist_hb.add_child(_protagonist_lbl)

	# Mission Card
	_mission_card = PanelContainer.new()
	_mission_card.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.34), 12, 12, 9))
	_mission_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_vb.add_child(_mission_card)

	var mis_vb := VBoxContainer.new()
	mis_vb.add_theme_constant_override("separation", 3)
	_mission_card.add_child(mis_vb)

	var mis_top_hb := HBoxContainer.new()
	mis_vb.add_child(mis_top_hb)

	_mission_title_lbl = Label.new()
	_mission_title_lbl.text = "MISSION 1 · HARBOR ARRIVAL"
	_mission_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_title_lbl.add_theme_color_override("font_color", COL_AMBER)
	_mission_title_lbl.add_theme_font_size_override("font_size", 11)
	mis_top_hb.add_child(_mission_title_lbl)

	_mission_dist_lbl = Label.new()
	_mission_dist_lbl.text = ""
	_mission_dist_lbl.add_theme_color_override("font_color", COL_TEAL)
	_mission_dist_lbl.add_theme_font_size_override("font_size", 11)
	mis_top_hb.add_child(_mission_dist_lbl)

	_mission_desc_lbl = Label.new()
	_mission_desc_lbl.text = "Explore Solara Bay or head to Bayview Marina."
	_mission_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mission_desc_lbl.add_theme_color_override("font_color", COL_IVORY)
	_mission_desc_lbl.add_theme_font_size_override("font_size", 13)
	mis_vb.add_child(_mission_desc_lbl)

	# Active Side Job Card
	_job_card = PanelContainer.new()
	_job_card.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS, Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.38), 12, 12, 8))
	_job_card.visible = false
	_job_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_vb.add_child(_job_card)

	var job_vb := VBoxContainer.new()
	job_vb.add_theme_constant_override("separation", 3)
	_job_card.add_child(job_vb)

	var job_top_hb := HBoxContainer.new()
	job_vb.add_child(job_top_hb)

	_job_title_lbl = Label.new()
	_job_title_lbl.text = "SIDE JOB"
	_job_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_job_title_lbl.add_theme_color_override("font_color", COL_TEAL)
	_job_title_lbl.add_theme_font_size_override("font_size", 11)
	job_top_hb.add_child(_job_title_lbl)

	_job_meta_lbl = Label.new()
	_job_meta_lbl.text = ""
	_job_meta_lbl.add_theme_color_override("font_color", COL_AMBER)
	_job_meta_lbl.add_theme_font_size_override("font_size", 11)
	job_top_hb.add_child(_job_meta_lbl)

	_job_desc_lbl = Label.new()
	_job_desc_lbl.text = ""
	_job_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_job_desc_lbl.add_theme_color_override("font_color", COL_IVORY)
	_job_desc_lbl.add_theme_font_size_override("font_size", 12)
	job_vb.add_child(_job_desc_lbl)

	# ================= TOP-RIGHT: Cash, Vitals, Wanted, Weapon, Time, Quick Strip =================
	var tr_vb := VBoxContainer.new()
	tr_vb.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tr_vb.offset_left = -352
	tr_vb.offset_top = 16
	tr_vb.offset_right = -18
	tr_vb.add_theme_constant_override("separation", 7)
	tr_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tr_vb)

	var stats_panel := PanelContainer.new()
	stats_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS, COL_BORDER, 14, 14, 10))
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_vb.add_child(stats_panel)

	var stats_vb := VBoxContainer.new()
	stats_vb.add_theme_constant_override("separation", 6)
	stats_panel.add_child(stats_vb)

	# Row 1: Cash + Wanted Stars
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	stats_vb.add_child(row1)

	_cash_lbl = Label.new()
	_cash_lbl.text = "$12,500"
	_cash_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cash_lbl.add_theme_color_override("font_color", COL_SAGE)
	_cash_lbl.add_theme_font_size_override("font_size", 21)
	row1.add_child(_cash_lbl)

	var wanted_box := VBoxContainer.new()
	wanted_box.alignment = BoxContainer.ALIGNMENT_END
	row1.add_child(wanted_box)

	_wanted_draw = Control.new()
	_wanted_draw.custom_minimum_size = Vector2(106, 20)
	_wanted_draw.draw.connect(_draw_wanted_stars)
	wanted_box.add_child(_wanted_draw)

	_wanted_state_lbl = Label.new()
	_wanted_state_lbl.text = ""
	_wanted_state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wanted_state_lbl.add_theme_color_override("font_color", COL_CORAL)
	_wanted_state_lbl.add_theme_font_size_override("font_size", 9)
	_wanted_state_lbl.visible = false
	wanted_box.add_child(_wanted_state_lbl)

	# Row 2: Vitals (HP, Armor, Stamina)
	var vit_grid := GridContainer.new()
	vit_grid.columns = 3
	vit_grid.add_theme_constant_override("h_separation", 8)
	vit_grid.add_theme_constant_override("v_separation", 4)
	stats_vb.add_child(vit_grid)

	var hp_lbl := Label.new()
	hp_lbl.text = "HP"
	hp_lbl.add_theme_color_override("font_color", COL_CORAL)
	hp_lbl.add_theme_font_size_override("font_size", 10)
	vit_grid.add_child(hp_lbl)
	_hp_bar = _make_bar(COL_CORAL, 7.0)
	vit_grid.add_child(_hp_bar)
	_hp_val = Label.new()
	_hp_val.text = "100"
	_hp_val.custom_minimum_size = Vector2(30, 0)
	_hp_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hp_val.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_hp_val.add_theme_font_size_override("font_size", 10)
	vit_grid.add_child(_hp_val)

	var arm_lbl := Label.new()
	arm_lbl.text = "ARM"
	arm_lbl.add_theme_color_override("font_color", COL_TEAL)
	arm_lbl.add_theme_font_size_override("font_size", 10)
	vit_grid.add_child(arm_lbl)
	_arm_bar = _make_bar(COL_TEAL, 6.0)
	vit_grid.add_child(_arm_bar)
	_arm_val = Label.new()
	_arm_val.text = "50"
	_arm_val.custom_minimum_size = Vector2(30, 0)
	_arm_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_arm_val.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_arm_val.add_theme_font_size_override("font_size", 10)
	vit_grid.add_child(_arm_val)

	var stm_lbl := Label.new()
	stm_lbl.text = "STM"
	stm_lbl.add_theme_color_override("font_color", COL_AMBER)
	stm_lbl.add_theme_font_size_override("font_size", 10)
	vit_grid.add_child(stm_lbl)
	_stm_bar = _make_bar(COL_AMBER, 5.0)
	vit_grid.add_child(_stm_bar)
	_stm_val = Label.new()
	_stm_val.text = "100"
	_stm_val.custom_minimum_size = Vector2(30, 0)
	_stm_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stm_val.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_stm_val.add_theme_font_size_override("font_size", 10)
	vit_grid.add_child(_stm_val)

	# Row 3: Weapon Pill + Time/Weather Readout
	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 8)
	stats_vb.add_child(row3)

	var wpn_pill := PanelContainer.new()
	wpn_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.12, 0.16, 0.9), Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.35), 99, 10, 3))
	row3.add_child(wpn_pill)

	_weapon_lbl = Label.new()
	_weapon_lbl.text = "Coral 9mm · 48"
	_weapon_lbl.add_theme_color_override("font_color", COL_IVORY)
	_weapon_lbl.add_theme_font_size_override("font_size", 11)
	wpn_pill.add_child(_weapon_lbl)

	_time_weather_lbl = Label.new()
	_time_weather_lbl.text = "Day 1 · 16:48 · Clear"
	_time_weather_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_weather_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_time_weather_lbl.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_time_weather_lbl.add_theme_font_size_override("font_size", 11)
	row3.add_child(_time_weather_lbl)

	# Quick Action Strip (Map, Inventory, Phone/Jobs, Swap Character, Pause)
	var strip_hb := HBoxContainer.new()
	strip_hb.alignment = BoxContainer.ALIGNMENT_END
	strip_hb.add_theme_constant_override("separation", 6)
	tr_vb.add_child(strip_hb)

	var btn_map := Button.new()
	btn_map.text = "Map" if GameState.touch_enabled else "Map [M]"
	_style_strip_button(btn_map, COL_TEAL)
	btn_map.pressed.connect(func() -> void:
		_play_click()
		map_requested.emit()
	)
	strip_hb.add_child(btn_map)

	var btn_inv := Button.new()
	btn_inv.text = "Inv" if GameState.touch_enabled else "Inv [I]"
	_style_strip_button(btn_inv, COL_AMBER)
	btn_inv.pressed.connect(func() -> void:
		_play_click()
		inventory_requested.emit()
	)
	strip_hb.add_child(btn_inv)

	var btn_jobs := Button.new()
	btn_jobs.text = "Phone" if GameState.touch_enabled else "Phone [Tab]"
	_style_strip_button(btn_jobs, COL_TEAL)
	btn_jobs.pressed.connect(func() -> void:
		_play_click()
		jobs_requested.emit()
	)
	strip_hb.add_child(btn_jobs)

	_swap_btn = Button.new()
	_swap_btn.text = "Swap"
	_style_strip_button(_swap_btn, COL_AMBER)
	_swap_btn.pressed.connect(func() -> void:
		_play_click()
		swap_requested.emit()
	)
	strip_hb.add_child(_swap_btn)

	var btn_pause := Button.new()
	btn_pause.text = "Menu" if GameState.touch_enabled else "Menu [Esc]"
	_style_strip_button(btn_pause, COL_CORAL)
	btn_pause.pressed.connect(func() -> void:
		_play_click()
		pause_requested.emit()
	)
	strip_hb.add_child(btn_pause)

	# ================= BOTTOM-LEFT: Minimap (168x168) =================
	_minimap = MinimapWidget.new()
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_minimap.offset_left = 18
	_minimap.offset_top = -186
	_minimap.offset_right = 186
	_minimap.offset_bottom = -18
	_minimap.tapped.connect(func() -> void:
		_play_click()
		map_requested.emit()
	)
	_root.add_child(_minimap)

	# ================= UPPER-CENTER: District Arrival Banner & Toasts =================
	var uc_vb := VBoxContainer.new()
	uc_vb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	uc_vb.offset_left = -220
	uc_vb.offset_top = 18
	uc_vb.offset_right = 220
	uc_vb.add_theme_constant_override("separation", 8)
	uc_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(uc_vb)

	_district_banner = PanelContainer.new()
	_district_banner.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS_STRONG, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.45), 14, 22, 10))
	_district_banner.visible = false
	_district_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uc_vb.add_child(_district_banner)

	var db_vb := VBoxContainer.new()
	db_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_district_banner.add_child(db_vb)

	_district_banner_sub = Label.new()
	_district_banner_sub.text = "SOLARA BAY"
	_district_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_district_banner_sub.add_theme_color_override("font_color", COL_AMBER)
	_district_banner_sub.add_theme_font_size_override("font_size", 10)
	db_vb.add_child(_district_banner_sub)

	_district_banner_title = Label.new()
	_district_banner_title.text = "CORAL BEACH"
	_district_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_district_banner_title.add_theme_color_override("font_color", COL_IVORY)
	_district_banner_title.add_theme_font_size_override("font_size", 20)
	db_vb.add_child(_district_banner_title)

	_toast_vbox = VBoxContainer.new()
	_toast_vbox.add_theme_constant_override("separation", 6)
	_toast_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uc_vb.add_child(_toast_vbox)

	# ================= CENTER-BOTTOM: Dialogue, Interact Prompt, Radio, Vehicle Telemetry =================
	var cb_vb := VBoxContainer.new()
	cb_vb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	cb_vb.offset_left = -260
	cb_vb.offset_top = -240
	cb_vb.offset_right = 260
	cb_vb.offset_bottom = -16
	cb_vb.alignment = BoxContainer.ALIGNMENT_END
	cb_vb.add_theme_constant_override("separation", 8)
	cb_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(cb_vb)

	# Dialogue Choice Bar
	_dialogue_panel = PanelContainer.new()
	_dialogue_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS_STRONG, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.50), 14, 16, 12))
	_dialogue_panel.visible = false
	_dialogue_panel.add_to_group("hud_interactive")
	cb_vb.add_child(_dialogue_panel)

	var dlg_vb := VBoxContainer.new()
	dlg_vb.add_theme_constant_override("separation", 8)
	_dialogue_panel.add_child(dlg_vb)

	_dialogue_speaker_lbl = Label.new()
	_dialogue_speaker_lbl.text = "ELENA CRUZ"
	_dialogue_speaker_lbl.add_theme_color_override("font_color", COL_AMBER)
	_dialogue_speaker_lbl.add_theme_font_size_override("font_size", 11)
	dlg_vb.add_child(_dialogue_speaker_lbl)

	_dialogue_prompt_lbl = Label.new()
	_dialogue_prompt_lbl.text = ""
	_dialogue_prompt_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue_prompt_lbl.add_theme_color_override("font_color", COL_IVORY)
	_dialogue_prompt_lbl.add_theme_font_size_override("font_size", 14)
	dlg_vb.add_child(_dialogue_prompt_lbl)

	_dialogue_choices_vb = VBoxContainer.new()
	_dialogue_choices_vb.add_theme_constant_override("separation", 5)
	dlg_vb.add_child(_dialogue_choices_vb)

	# Radio Station Banner
	_radio_banner = PanelContainer.new()
	_radio_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_radio_banner.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS_STRONG, Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.55), 99, 16, 6))
	_radio_banner.visible = false
	_radio_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cb_vb.add_child(_radio_banner)

	_radio_lbl = Label.new()
	_radio_lbl.text = "RADIO · Solara Sunset FM"
	_radio_lbl.add_theme_color_override("font_color", COL_TEAL)
	_radio_lbl.add_theme_font_size_override("font_size", 12)
	_radio_banner.add_child(_radio_lbl)

	# Contextual [E] Interact Button
	_interact_btn = Button.new()
	_interact_btn.text = "[E] Interact"
	_interact_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_interact_btn.visible = false
	var p_norm := _make_panel_style(COL_GLASS_STRONG, COL_AMBER, 99, 18, 8)
	var p_hov := _make_panel_style(Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.25), COL_AMBER, 99, 18, 8)
	_interact_btn.add_theme_stylebox_override("normal", p_norm)
	_interact_btn.add_theme_stylebox_override("hover", p_hov)
	_interact_btn.add_theme_stylebox_override("pressed", p_hov)
	_interact_btn.add_theme_color_override("font_color", COL_IVORY)
	_interact_btn.add_theme_font_size_override("font_size", 13)
	_interact_btn.add_to_group("hud_interactive")
	_interact_btn.pressed.connect(_on_interact_button_pressed)
	cb_vb.add_child(_interact_btn)

	# Vehicle Telemetry Panel
	_telemetry_panel = PanelContainer.new()
	_telemetry_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_telemetry_panel.custom_minimum_size = Vector2(268, 0)
	_telemetry_panel.add_theme_stylebox_override("panel", _make_panel_style(COL_GLASS_STRONG, Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.35), 14, 14, 8))
	_telemetry_panel.visible = false
	_telemetry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cb_vb.add_child(_telemetry_panel)

	var tel_hb := HBoxContainer.new()
	tel_hb.add_theme_constant_override("separation", 12)
	_telemetry_panel.add_child(tel_hb)

	var spd_vb := VBoxContainer.new()
	spd_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	tel_hb.add_child(spd_vb)

	_speed_lbl = Label.new()
	_speed_lbl.text = "0 KM/H"
	_speed_lbl.add_theme_color_override("font_color", COL_IVORY)
	_speed_lbl.add_theme_font_size_override("font_size", 18)
	spd_vb.add_child(_speed_lbl)

	var gear_hb := HBoxContainer.new()
	gear_hb.add_theme_constant_override("separation", 6)
	spd_vb.add_child(gear_hb)

	_gear_lbl = Label.new()
	_gear_lbl.text = "GEAR N"
	_gear_lbl.add_theme_color_override("font_color", COL_AMBER)
	_gear_lbl.add_theme_font_size_override("font_size", 10)
	gear_hb.add_child(_gear_lbl)

	_veh_name_lbl = Label.new()
	_veh_name_lbl.text = "Solara Sedan"
	_veh_name_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	_veh_name_lbl.add_theme_font_size_override("font_size", 10)
	gear_hb.add_child(_veh_name_lbl)

	var bars_grid := GridContainer.new()
	bars_grid.columns = 2
	bars_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars_grid.add_theme_constant_override("h_separation", 6)
	bars_grid.add_theme_constant_override("v_separation", 5)
	tel_hb.add_child(bars_grid)

	var fl := Label.new()
	fl.text = "FUEL"
	fl.add_theme_color_override("font_color", COL_AMBER)
	fl.add_theme_font_size_override("font_size", 10)
	bars_grid.add_child(fl)
	_fuel_bar = _make_bar(COL_AMBER, 6.0)
	_fuel_bar.custom_minimum_size = Vector2(92, 6)
	bars_grid.add_child(_fuel_bar)

	var hl := Label.new()
	hl.text = "HULL"
	hl.add_theme_color_override("font_color", COL_TEAL)
	hl.add_theme_font_size_override("font_size", 10)
	bars_grid.add_child(hl)
	_hull_bar = _make_bar(COL_TEAL, 6.0)
	_hull_bar.custom_minimum_size = Vector2(92, 6)
	bars_grid.add_child(_hull_bar)


func _on_interact_button_pressed() -> void:
	_play_click()
	interact_requested.emit()


func _update_money() -> void:
	_cash_lbl.text = "$%s" % _format_int(GameState.money)


func _update_vitals() -> void:
	_hp_bar.max_value = GameState.max_health
	_hp_bar.value = GameState.health
	_hp_val.text = "%d" % int(ceil(GameState.health))

	_arm_bar.max_value = GameState.max_armor
	_arm_bar.value = GameState.armor
	_arm_val.text = "%d" % int(ceil(GameState.armor))

	_stm_bar.max_value = GameState.max_stamina
	_stm_bar.value = GameState.stamina
	_stm_val.text = "%d" % int(ceil(GameState.stamina))


func _update_wanted() -> void:
	_wanted_draw.queue_redraw()
	if GameState.wanted_stars <= 0:
		_wanted_state_lbl.visible = false
	else:
		_wanted_state_lbl.visible = true
		if GameState.wanted_evading:
			_wanted_state_lbl.text = "EVADING PURSUIT"
			_wanted_state_lbl.add_theme_color_override("font_color", COL_AMBER)
		else:
			_wanted_state_lbl.text = "HEAT LEVEL %d" % GameState.wanted_stars
			_wanted_state_lbl.add_theme_color_override("font_color", COL_CORAL)


func _update_weapon() -> void:
	var wspec: Dictionary = CityData.WEAPONS.get(GameState.active_weapon, {})
	var wname := String(wspec.get("name", GameState.active_weapon.capitalize()))
	var ammo := GameState.get_active_ammo()
	if ammo < 0:
		_weapon_lbl.text = "%s · MELEE" % wname
	else:
		_weapon_lbl.text = "%s · %d" % [wname, ammo]


func _update_protagonist() -> void:
	var pspec: Dictionary = CityData.PROTAGONISTS.get(GameState.protagonist_id, {})
	var pname := String(pspec.get("name", GameState.protagonist_id.capitalize()))
	_protagonist_lbl.text = "| %s" % pname


func _update_time_weather() -> void:
	var hr := int(floor(GameState.time_of_day)) % 24
	var mn := int(floor((GameState.time_of_day - floor(GameState.time_of_day)) * 60.0)) % 60
	var wlabel := GameState.weather.replace("_", " ").capitalize()
	_time_weather_lbl.text = "Day %d · %02d:%02d · %s" % [GameState.day_count, hr, mn, wlabel]


func _update_district_tag(d: Dictionary) -> void:
	if d.is_empty():
		return
	_district_lbl.text = String(d.get("name", "Solara Bay")).to_upper()
	_district_dot.color = d.get("color", COL_AMBER)


func _on_district_changed(d: Dictionary) -> void:
	_update_district_tag(d)
	if not _initialized_district_banner:
		_initialized_district_banner = true
		return
	if GameState.in_menu or GameState.is_paused or GameState.in_interior:
		return
	_district_banner_title.text = String(d.get("name", "Solara Bay")).to_upper()
	_district_banner_title.add_theme_color_override("font_color", d.get("color", COL_IVORY))
	_district_banner.visible = true
	_district_banner_timer = 3.0


func _update_mission_job() -> void:
	var minfo := GameState.active_mission_info
	if minfo.is_empty():
		_mission_title_lbl.text = "SOLARA BAY · FREE ROAM"
		var phone_hint := "Phone" if GameState.touch_enabled else "Phone [Tab]"
		_mission_desc_lbl.text = "Visit shops, take side jobs (%s), or start Story Mission %d/10." % [phone_hint, mini(GameState.mission_index + 1, 10)]
	else:
		var idx := int(minfo.get("index", GameState.mission_index)) + 1
		var mtitle := String(minfo.get("title", minfo.get("name", "Story Mission")))
		var mtimer := float(minfo.get("timer", -1.0))
		if mtimer >= 0.0:
			_mission_title_lbl.text = "MISSION %d/10 · %s (%ds)" % [idx, mtitle.to_upper(), int(ceil(mtimer))]
		else:
			_mission_title_lbl.text = "MISSION %d/10 · %s" % [idx, mtitle.to_upper()]
		_mission_desc_lbl.text = String(minfo.get("objective", minfo.get("desc", "Complete objective")))

	var jinfo := GameState.active_job_info
	if jinfo.is_empty() or not bool(jinfo.get("active", true)):
		_job_card.visible = false
	else:
		_job_card.visible = true
		_job_title_lbl.text = String(jinfo.get("title", jinfo.get("type", "SIDE JOB"))).to_upper()
		_job_desc_lbl.text = String(jinfo.get("objective", jinfo.get("desc", "Active")))
		var t_left := float(jinfo.get("timer", jinfo.get("time_left", -1.0)))
		var payout := int(jinfo.get("earned", jinfo.get("payout", jinfo.get("fare", 0))))
		var meta_parts: Array[String] = []
		if t_left >= 0.0:
			meta_parts.append("%ds" % int(ceil(t_left)))
		if payout > 0:
			meta_parts.append("$%d" % payout)
		_job_meta_lbl.text = " · ".join(meta_parts)

	_update_live_distances()


func _update_live_distances() -> void:
	var ppos := GameState.get_world_player_pos()

	var m_target := _extract_target(GameState.active_mission_info)
	if bool(m_target["valid"]):
		var tpos: Vector3 = m_target["pos"]
		var d := Vector2(ppos.x - tpos.x, ppos.z - tpos.z).length()
		_mission_dist_lbl.text = "%d m" % int(round(d))
	elif GameState.has_custom_waypoint:
		var wd := Vector2(ppos.x - GameState.custom_waypoint.x, ppos.z - GameState.custom_waypoint.z).length()
		_mission_dist_lbl.text = "GPS %d m" % int(round(wd))
	else:
		_mission_dist_lbl.text = ""


func _extract_target(info: Dictionary) -> Dictionary:
	if info.is_empty():
		return {"valid": false, "pos": Vector3.ZERO}
	if info.has("active") and not bool(info["active"]):
		return {"valid": false, "pos": Vector3.ZERO}
	for key in ["marker", "target_pos", "marker_pos", "pos", "target"]:
		if info.has(key):
			var v: Variant = info[key]
			if v is Vector3:
				var v3 := v as Vector3
				if v3 != Vector3.ZERO or bool(info.get("has_target", false)):
					return {"valid": true, "pos": v3}
			elif v is Vector2:
				var v2 := v as Vector2
				return {"valid": true, "pos": Vector3(v2.x, 0.0, v2.y)}
	if info.has("x") and info.has("z"):
		return {"valid": true, "pos": Vector3(float(info["x"]), 0.0, float(info["z"]))}
	return {"valid": false, "pos": Vector3.ZERO}


func _on_radio_changed(station_idx: int, station_name: String) -> void:
	if not GameState.in_vehicle and station_idx == 3:
		return
	_radio_lbl.text = "RADIO · %s" % station_name
	_radio_banner.visible = true
	_radio_timer = 3.5


func set_prompt(text: String, action_tag: String = "interact") -> void:
	_current_prompt_tag = action_tag
	var cleaned := text.strip_edges()
	if cleaned.is_empty():
		_interact_btn.visible = false
	else:
		if GameState.touch_enabled:
			cleaned = cleaned.replace("[E] ", "").replace("[F] ", "")
			_interact_btn.text = cleaned
		else:
			_interact_btn.text = cleaned if cleaned.begins_with("[") else "[E] %s" % cleaned
		_interact_btn.visible = true


func show_toast(title: String, body: String = "", kind: String = "info") -> void:
	var accent := COL_AMBER
	match kind.to_lower():
		"danger", "error", "wanted", "coral":
			accent = COL_CORAL
		"success", "cash", "sage":
			accent = COL_SAGE
		"teal", "job", "gps":
			accent = COL_TEAL

	var card := PanelContainer.new()
	var sb := _make_panel_style(COL_GLASS_STRONG, accent, 10, 14, 8)
	sb.border_width_left = 4
	card.add_theme_stylebox_override("panel", sb)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	card.add_child(vb)

	var tl := Label.new()
	tl.text = title
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tl.add_theme_color_override("font_color", accent)
	tl.add_theme_font_size_override("font_size", 12)
	vb.add_child(tl)

	if not body.strip_edges().is_empty():
		var bl := Label.new()
		bl.text = body
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.add_theme_color_override("font_color", COL_IVORY)
		bl.add_theme_font_size_override("font_size", 11)
		vb.add_child(bl)

	_toast_vbox.add_child(card)
	while _toast_vbox.get_child_count() > 2:
		var oldest := _toast_vbox.get_child(0)
		_toast_vbox.remove_child(oldest)
		oldest.queue_free()

	var card_ref: WeakRef = weakref(card)
	var timer := get_tree().create_timer(3.2)
	timer.timeout.connect(func() -> void:
		var c: Node = card_ref.get_ref() as Node
		if is_instance_valid(c):
			c.queue_free()
	)


func show_dialogue(speaker: String, prompt: String, choices: Array) -> void:
	if prompt.is_empty() and choices.is_empty():
		_dialogue_panel.visible = false
		get_tree().call_group("touch_controls", "set_modal_blocked", _modal_open or _map_open)
		return

	_dialogue_speaker_lbl.text = speaker.to_upper()
	_dialogue_prompt_lbl.text = prompt
	for c in _dialogue_choices_vb.get_children():
		c.queue_free()

	for i in range(choices.size()):
		var cbtn := Button.new()
		cbtn.text = "%s" % String(choices[i]) if GameState.touch_enabled else "[%d] %s" % [i + 1, String(choices[i])]
		cbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_strip_button(cbtn, COL_AMBER)
		var idx := i
		cbtn.pressed.connect(func() -> void: _pick_dialogue_choice(idx))
		_dialogue_choices_vb.add_child(cbtn)

	_dialogue_panel.visible = true
	get_tree().call_group("touch_controls", "set_modal_blocked", true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _pick_dialogue_choice(idx: int) -> void:
	_play_click()
	_dialogue_panel.visible = false
	get_tree().call_group("touch_controls", "set_modal_blocked", _modal_open or _map_open)
	GameState.dialogue_choice_made.emit(idx)
	if not GameState.in_menu and not GameState.is_paused and not GameState.touch_enabled and not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _update_vehicle_telemetry() -> void:
	if not GameState.in_vehicle or not is_instance_valid(GameState.current_vehicle):
		_telemetry_panel.visible = false
		return

	_telemetry_panel.visible = true
	var veh := GameState.current_vehicle
	var vtype := String(veh.get("vehicle_type") if veh.get("vehicle_type") != null else "sedan")
	var spec: Dictionary = CityData.VEHICLE_SPECS.get(vtype, {})
	_veh_name_lbl.text = String(spec.get("name", vtype.capitalize()))

	var speed_mps := 0.0
	if veh.get("current_speed") != null:
		speed_mps = float(veh.get("current_speed"))
	elif veh.get("speed") != null:
		speed_mps = float(veh.get("speed"))
	elif veh is CharacterBody3D:
		speed_mps = (veh as CharacterBody3D).velocity.length()

	var kmh := int(round(absf(speed_mps) * 3.6))
	_speed_lbl.text = "%d KM/H" % kmh

	var gear_str := "N"
	if veh.get("gear") != null:
		gear_str = String(veh.get("gear"))
	elif speed_mps < -0.5:
		gear_str = "R"
	elif kmh > 95:
		gear_str = "5"
	elif kmh > 65:
		gear_str = "4"
	elif kmh > 40:
		gear_str = "3"
	elif kmh > 18:
		gear_str = "2"
	elif kmh >= 2:
		gear_str = "1"
	_gear_lbl.text = "GEAR %s" % gear_str

	var fuel_max := float(spec.get("fuel_cap", 100.0))
	var fuel_cur := fuel_max if veh.get("fuel") == null else float(veh.get("fuel"))
	_fuel_bar.max_value = maxf(fuel_max, 1.0)
	_fuel_bar.value = clampf(fuel_cur, 0.0, _fuel_bar.max_value)

	var hull_max := float(spec.get("hull_max", 100.0))
	var hull_cur := hull_max if veh.get("hull_hp") == null else float(veh.get("hull_hp"))
	_hull_bar.max_value = maxf(hull_max, 1.0)
	_hull_bar.value = clampf(hull_cur, 0.0, _hull_bar.max_value)


func _draw_wanted_stars() -> void:
	var stars := GameState.wanted_stars
	var blink_on := true
	if GameState.wanted_evading and stars > 0:
		blink_on = sin(_wanted_blink_t * 8.0) > -0.15

	var spacing := 20.0
	var start_x := 14.0
	var cy := 10.0

	for i in range(5):
		var center := Vector2(start_x + float(i) * spacing, cy)
		var active := i < stars
		var fill := Color(1.0, 1.0, 1.0, 0.14)
		var outline := Color(1.0, 1.0, 1.0, 0.25)
		if active:
			if blink_on:
				fill = COL_CORAL if stars >= 3 else COL_AMBER
				outline = COL_IVORY
			else:
				fill = Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.22)
				outline = Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.45)
		_draw_star(_wanted_draw, center, 8.0, 3.6, fill, outline)


func _draw_star(canvas: Control, center: Vector2, outer_r: float, inner_r: float, fill: Color, outline: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var ang := -PI * 0.5 + float(i) * (PI / 5.0)
		var r := outer_r if (i % 2 == 0) else inner_r
		pts.append(center + Vector2(cos(ang) * r, sin(ang) * r))
	canvas.draw_colored_polygon(pts, fill)
	var closed := pts.duplicate()
	closed.append(pts[0])
	canvas.draw_polyline(closed, outline, 1.2, true)


func _draw_reticle() -> void:
	var c := _reticle.size * 0.5
	var col := Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.85)
	_reticle.draw_circle(c, 2.0, COL_AMBER)
	_reticle.draw_line(c + Vector2(-9.0, 0.0), c + Vector2(-4.0, 0.0), col, 1.5, true)
	_reticle.draw_line(c + Vector2(4.0, 0.0), c + Vector2(9.0, 0.0), col, 1.5, true)
	_reticle.draw_line(c + Vector2(0.0, -9.0), c + Vector2(0.0, -4.0), col, 1.5, true)
	_reticle.draw_line(c + Vector2(0.0, 4.0), c + Vector2(0.0, 9.0), col, 1.5, true)


func _format_int(val: int) -> String:
	var neg := val < 0
	var s := str(absi(val))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = s[i] + out
		count += 1
	return ("-" + out) if neg else out


func _play_click() -> void:
	if ProcAssets != null and ProcAssets.has_method("play_sfx"):
		ProcAssets.play_sfx("ui_click")
