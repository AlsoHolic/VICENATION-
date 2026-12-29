class_name GameMenus
extends CanvasLayer

## Unified menu & modal suite for VICE NATION (Solara Bay editorial UI):
## Main Menu, Shop/Safehouse Modal, Inventory Modal, Jobs/Phone Modal, Pause & Settings Modal.

signal play_requested()
signal continue_requested()
signal quit_to_menu_requested()
signal shop_item_bought(shop_id: String, item_id: String, result: Dictionary)
signal mission_selected(mission_idx: int)
signal job_selected(job_type: String)

const COL_BACKDROP := Color(0.025, 0.038, 0.055, 0.72)
const COL_PANEL := Color(0.047, 0.071, 0.094, 0.92)
const COL_CARD := Color(0.075, 0.110, 0.149, 0.90)
const COL_BORDER := Color(0.957, 0.937, 0.902, 0.16)
const COL_BORDER_STRONG := Color(0.957, 0.937, 0.902, 0.28)
const COL_IVORY := Color(0.957, 0.937, 0.902, 0.96)
const COL_IVORY_SOFT := Color(0.957, 0.937, 0.902, 0.74)
const COL_IVORY_MUTED := Color(0.957, 0.937, 0.902, 0.50)
const COL_AMBER := Color(0.878, 0.643, 0.345, 1.0)
const COL_CORAL := Color(0.851, 0.420, 0.322, 1.0)
const COL_TEAL := Color(0.294, 0.639, 0.651, 1.0)
const COL_SAGE := Color(0.498, 0.690, 0.549, 1.0)

var _shop_system: Node = null
var _mission_manager: Node = null
var _job_manager: Node = null

var _active_modal: String = "" # "", "main_menu", "shop", "inventory", "jobs", "pause"
var _prev_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var _dim_backdrop: ColorRect
var _main_menu_root: Control
var _shop_modal: Control
var _inventory_modal: Control
var _jobs_modal: Control
var _pause_modal: Control

# Main Menu widgets
var _mm_continue_btn: Button
var _mm_rafe_btn: Button
var _mm_cami_btn: Button
var _mm_bio_lbl: Label
var _mm_quality_btns: Dictionary = {}
var _mm_touch_btn: Button

# Shop Modal widgets
var _current_shop_id: String = ""
var _shop_title_lbl: Label
var _shop_cat_lbl: Label
var _shop_cash_lbl: Label
var _shop_status_lbl: Label
var _shop_items_vb: VBoxContainer
var _shop_safehouse_bar: HBoxContainer

# Inventory Modal widgets
var _inv_cash_lbl: Label
var _inv_weapons_vb: VBoxContainer
var _inv_consumables_vb: VBoxContainer
var _inv_outfits_vb: VBoxContainer
var _inv_vehicles_vb: VBoxContainer

# Jobs / Phone Modal widgets
var _jobs_active_lbl: Label
var _jobs_cancel_btn: Button
var _jobs_missions_vb: VBoxContainer
var _jobs_time_lbl: Label
var _jobs_weather_btns: Dictionary = {}

# Pause / Settings widgets
var _pause_load_btn: Button
var _pause_status_lbl: Label
var _pause_quality_btns: Dictionary = {}
var _pause_touch_btn: Button
var _master_slider: HSlider
var _music_slider: HSlider
var _sfx_slider: HSlider
var _master_val_lbl: Label
var _music_val_lbl: Label
var _sfx_val_lbl: Label


func _ready() -> void:
	layer = 20
	add_to_group("game_menus")
	process_mode = Node.PROCESS_MODE_ALWAYS

	_build_all_modals()
	_connect_signals()

	if GameState.in_menu:
		open_main_menu()
	else:
		_close_all_modals(false)


func set_systems(shop_sys: Node, mission_mgr: Node, job_mgr: Node) -> void:
	_shop_system = shop_sys
	_mission_manager = mission_mgr
	_job_manager = job_mgr


func is_any_modal_open() -> bool:
	return not _active_modal.is_empty()


func get_active_modal() -> String:
	return _active_modal


func close_overlays_for_map() -> void:
	if _active_modal in ["shop", "inventory", "jobs"]:
		_close_all_modals(false)


func _connect_signals() -> void:
	GameState.shop_requested.connect(open_shop)
	GameState.money_changed.connect(func(_m: int) -> void:
		if _active_modal == "shop":
			_refresh_shop_modal()
		elif _active_modal == "inventory":
			_refresh_inventory_modal()
	)
	GameState.inventory_changed.connect(func() -> void:
		if _active_modal == "inventory":
			_refresh_inventory_modal()
	)
	GameState.outfit_changed.connect(func(_o: String) -> void:
		if _active_modal == "shop":
			_refresh_shop_modal()
		elif _active_modal == "inventory":
			_refresh_inventory_modal()
	)
	GameState.vehicles_changed.connect(func() -> void:
		if _active_modal == "inventory":
			_refresh_inventory_modal()
	)
	GameState.protagonist_changed.connect(func(_p: String) -> void:
		if _active_modal == "main_menu":
			_refresh_main_menu()
		elif _active_modal == "shop":
			_refresh_shop_modal()
	)
	GameState.quality_changed.connect(func(_q: String) -> void:
		_refresh_quality_buttons()
	)
	GameState.settings_changed.connect(func() -> void:
		_refresh_main_menu()
		_refresh_pause_modal()
	)
	GameState.time_changed.connect(func(_t: float) -> void:
		if _active_modal == "jobs":
			_refresh_jobs_time_weather()
	)
	GameState.weather_changed.connect(func(_w: String) -> void:
		if _active_modal == "jobs":
			_refresh_jobs_time_weather()
	)
	GameState.job_changed.connect(func(_d: Dictionary) -> void:
		if _active_modal == "jobs":
			_refresh_jobs_modal()
	)
	GameState.mission_changed.connect(func(_d: Dictionary) -> void:
		if _active_modal == "jobs":
			_refresh_jobs_modal()
	)


func _input(event: InputEvent) -> void:
	if _active_modal == "main_menu" or GameState.in_menu:
		return

	if event.is_action_pressed("inventory"):
		if _active_modal == "inventory":
			close_modal()
		else:
			open_inventory()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("radio"):
		# Tab opens Phone/Jobs on foot (or closes Phone/Jobs if already open).
		# When driving and modal is closed, let Tab pass through to RadioSystem!
		if _active_modal == "jobs":
			close_modal()
			get_viewport().set_input_as_handled()
			return
		elif not GameState.in_vehicle:
			open_jobs()
			get_viewport().set_input_as_handled()
			return

	var esc_pressed := event.is_action_pressed("pause") or (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_ESCAPE)
	if esc_pressed:
		if _is_full_map_open():
			return
		if _active_modal in ["shop", "inventory", "jobs", "pause"]:
			close_modal()
		elif _active_modal.is_empty():
			open_pause()
		get_viewport().set_input_as_handled()


func _is_full_map_open() -> bool:
	for node in get_tree().get_nodes_in_group("full_map"):
		if node is Control and (node as Control).visible:
			return true
	return false


func open_main_menu() -> void:
	get_tree().call_group("full_map", "close")
	_active_modal = "main_menu"
	_dim_backdrop.visible = false
	_main_menu_root.visible = true
	_shop_modal.visible = false
	_inventory_modal.visible = false
	_jobs_modal.visible = false
	_pause_modal.visible = false
	GameState.set_game_mode(true, false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().call_group("touch_controls", "set_modal_blocked", true)
	get_tree().call_group("game_hud", "set_menu_modal_open", true)
	_refresh_main_menu()


func open_shop(shop_id: String) -> void:
	if GameState.in_menu:
		return
	var shop := CityData.get_shop(shop_id.strip_edges().to_lower())
	if shop.is_empty():
		return
	_current_shop_id = String(shop["id"])
	_open_gameplay_modal("shop")
	_shop_status_lbl.text = ""
	_refresh_shop_modal()


func open_inventory() -> void:
	if GameState.in_menu:
		return
	_open_gameplay_modal("inventory")
	_refresh_inventory_modal()


func toggle_inventory() -> void:
	if _active_modal == "inventory":
		close_modal()
	else:
		open_inventory()


func open_jobs() -> void:
	if GameState.in_menu:
		return
	_open_gameplay_modal("jobs")
	_refresh_jobs_modal()


func toggle_jobs() -> void:
	if _active_modal == "jobs":
		close_modal()
	else:
		open_jobs()


func open_pause() -> void:
	if GameState.in_menu:
		return
	_open_gameplay_modal("pause")
	GameState.set_game_mode(false, true)
	_pause_status_lbl.text = ""
	_refresh_pause_modal()


func toggle_pause() -> void:
	if _active_modal == "pause":
		close_modal()
	else:
		open_pause()


func close_modal() -> void:
	_close_all_modals(true)


func _open_gameplay_modal(modal_name: String) -> void:
	get_tree().call_group("full_map", "close")
	if _active_modal.is_empty():
		_prev_mouse_mode = Input.mouse_mode
	_active_modal = modal_name
	_dim_backdrop.visible = true
	_main_menu_root.visible = false
	_shop_modal.visible = (modal_name == "shop")
	_inventory_modal.visible = (modal_name == "inventory")
	_jobs_modal.visible = (modal_name == "jobs")
	_pause_modal.visible = (modal_name == "pause")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().call_group("touch_controls", "set_modal_blocked", true)
	get_tree().call_group("game_hud", "set_menu_modal_open", true)


func _close_all_modals(restore_gameplay: bool) -> void:
	_active_modal = ""
	_dim_backdrop.visible = false
	_main_menu_root.visible = false
	_shop_modal.visible = false
	_inventory_modal.visible = false
	_jobs_modal.visible = false
	_pause_modal.visible = false

	if restore_gameplay:
		GameState.set_game_mode(false, false)
		get_tree().call_group("touch_controls", "set_modal_blocked", false)
		get_tree().call_group("game_hud", "set_menu_modal_open", false)
		if not GameState.touch_enabled and not OS.has_feature("mobile"):
			if _prev_mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ================= UI STYLE HELPERS =================

func _make_style(bg: Color, border: Color = COL_BORDER, radius: int = 14, px: int = 16, py: int = 14) -> StyleBoxFlat:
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


func _style_btn(btn: Button, accent: Color = COL_AMBER, primary: bool = false, font_sz: int = 13) -> void:
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(accent.r, accent.g, accent.b, 0.24) if primary else Color(0.086, 0.125, 0.165, 0.90)
	norm.border_color = accent if primary else Color(accent.r, accent.g, accent.b, 0.36)
	norm.set_border_width_all(1)
	norm.set_corner_radius_all(9)
	norm.content_margin_left = 14
	norm.content_margin_right = 14
	norm.content_margin_top = 8
	norm.content_margin_bottom = 8
	norm.anti_aliasing = true

	var hov := norm.duplicate() as StyleBoxFlat
	hov.bg_color = Color(accent.r, accent.g, accent.b, 0.38) if primary else Color(accent.r, accent.g, accent.b, 0.18)
	hov.border_color = accent

	var dis := norm.duplicate() as StyleBoxFlat
	dis.bg_color = Color(0.06, 0.08, 0.10, 0.50)
	dis.border_color = Color(1, 1, 1, 0.08)

	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)
	btn.add_theme_stylebox_override("focus", hov)
	btn.add_theme_stylebox_override("disabled", dis)
	btn.add_theme_color_override("font_color", COL_IVORY)
	btn.add_theme_color_override("font_hover_color", COL_IVORY)
	btn.add_theme_color_override("font_pressed_color", COL_IVORY)
	btn.add_theme_color_override("font_disabled_color", COL_IVORY_MUTED)
	btn.add_theme_font_size_override("font_size", font_sz)


func _build_all_modals() -> void:
	_dim_backdrop = ColorRect.new()
	_dim_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim_backdrop.color = COL_BACKDROP
	_dim_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim_backdrop.visible = false
	add_child(_dim_backdrop)

	_build_main_menu()
	_build_shop_modal()
	_build_inventory_modal()
	_build_jobs_modal()
	_build_pause_modal()


# ================= 1. MAIN MENU =================

func _build_main_menu() -> void:
	_main_menu_root = Control.new()
	_main_menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_main_menu_root)

	# Left-docked editorial card floating over live aerial camera of Solara Bay
	var card := PanelContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	card.offset_left = 44
	card.offset_right = 468
	card.offset_top = -310
	card.offset_bottom = 310
	card.add_theme_stylebox_override("panel", _make_style(COL_PANEL, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.35), 18, 26, 24))
	_main_menu_root.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)

	var eyebrow := Label.new()
	eyebrow.text = "SOLARA BAY · OPEN WORLD ACTION"
	eyebrow.add_theme_color_override("font_color", COL_AMBER)
	eyebrow.add_theme_font_size_override("font_size", 11)
	vb.add_child(eyebrow)

	var title := Label.new()
	title.text = "VICE NATION"
	title.add_theme_color_override("font_color", COL_IVORY)
	title.add_theme_font_size_override("font_size", 34)
	vb.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Take back the sunlit coast from Vega Logistics across 11 districts, 8 enterable venues, and 10 story missions."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_color_override("font_color", COL_IVORY_SOFT)
	subtitle.add_theme_font_size_override("font_size", 12)
	vb.add_child(subtitle)

	var play_btn := Button.new()
	play_btn.text = "PLAY GAME"
	_style_btn(play_btn, COL_AMBER, true, 15)
	play_btn.pressed.connect(_on_main_play_pressed)
	vb.add_child(play_btn)

	_mm_continue_btn = Button.new()
	_mm_continue_btn.text = "CONTINUE SAVE"
	_style_btn(_mm_continue_btn, COL_TEAL, true, 14)
	_mm_continue_btn.pressed.connect(_on_main_continue_pressed)
	vb.add_child(_mm_continue_btn)

	var sep1 := HSeparator.new()
	vb.add_child(sep1)

	var prot_hdr := Label.new()
	prot_hdr.text = "PROTAGONIST SELECT"
	prot_hdr.add_theme_color_override("font_color", COL_IVORY_MUTED)
	prot_hdr.add_theme_font_size_override("font_size", 11)
	vb.add_child(prot_hdr)

	var prot_hb := HBoxContainer.new()
	prot_hb.add_theme_constant_override("separation", 8)
	vb.add_child(prot_hb)

	_mm_rafe_btn = Button.new()
	_mm_rafe_btn.text = "Rafe Navarro"
	_mm_rafe_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mm_rafe_btn.pressed.connect(func() -> void:
		_play_click()
		GameState.set_protagonist("rafe")
	)
	prot_hb.add_child(_mm_rafe_btn)

	_mm_cami_btn = Button.new()
	_mm_cami_btn.text = "Cami Reyes"
	_mm_cami_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mm_cami_btn.pressed.connect(func() -> void:
		_play_click()
		GameState.set_protagonist("cami")
	)
	prot_hb.add_child(_mm_cami_btn)

	_mm_bio_lbl = Label.new()
	_mm_bio_lbl.text = ""
	_mm_bio_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mm_bio_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	_mm_bio_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(_mm_bio_lbl)

	var qual_hdr := Label.new()
	qual_hdr.text = "GRAPHICS QUALITY"
	qual_hdr.add_theme_color_override("font_color", COL_IVORY_MUTED)
	qual_hdr.add_theme_font_size_override("font_size", 11)
	vb.add_child(qual_hdr)

	var qual_hb := HBoxContainer.new()
	qual_hb.add_theme_constant_override("separation", 6)
	vb.add_child(qual_hb)

	for qname in ["Low", "Medium", "High", "Ultra"]:
		var qb := Button.new()
		qb.text = qname
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var qid := String(qname)
		qb.pressed.connect(func() -> void:
			_play_click()
			GameState.set_quality(qid)
		)
		qual_hb.add_child(qb)
		_mm_quality_btns[qid] = qb

	_mm_touch_btn = Button.new()
	_mm_touch_btn.text = "Touch Controls: OFF"
	_mm_touch_btn.pressed.connect(_toggle_touch_setting)
	vb.add_child(_mm_touch_btn)

	var controls_hint := Label.new()
	controls_hint.text = "WASD Move · Mouse Look · Click Shoot · F Vehicle · E Interact · M Map · I Inv · Tab Phone"
	controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_hint.add_theme_color_override("font_color", COL_IVORY_MUTED)
	controls_hint.add_theme_font_size_override("font_size", 10)
	vb.add_child(controls_hint)


func _refresh_main_menu() -> void:
	var has_save := SaveSystem.has_save()
	_mm_continue_btn.disabled = not has_save
	_mm_continue_btn.visible = true
	_mm_continue_btn.text = "CONTINUE SAVE" if has_save else "NO SAVED GAME"

	var is_rafe := GameState.protagonist_id == "rafe"
	_style_btn(_mm_rafe_btn, COL_AMBER, is_rafe, 13)
	_style_btn(_mm_cami_btn, COL_TEAL, not is_rafe, 13)
	var pspec: Dictionary = CityData.PROTAGONISTS.get(GameState.protagonist_id, {})
	_mm_bio_lbl.text = String(pspec.get("bio", ""))

	_refresh_quality_buttons()
	_style_btn(_mm_touch_btn, COL_TEAL if GameState.touch_enabled else COL_IVORY, GameState.touch_enabled, 12)
	_mm_touch_btn.text = "Touch Controls Overlay: %s" % ("ON" if GameState.touch_enabled else "OFF")


func _on_main_play_pressed() -> void:
	_play_click()
	# Preserve user-selected protagonist, quality preset, touch & audio settings across reset
	var keep_prot := GameState.protagonist_id
	var keep_qual := GameState.quality_preset
	var keep_touch := GameState.touch_enabled
	var keep_master := GameState.master_volume
	var keep_music := GameState.music_volume
	var keep_sfx := GameState.sfx_volume

	GameState.reset_new_game()
	GameState.set_protagonist(keep_prot)
	GameState.set_quality(keep_qual)
	GameState.touch_enabled = keep_touch
	GameState.master_volume = keep_master
	GameState.music_volume = keep_music
	GameState.sfx_volume = keep_sfx
	GameState.emit_settings()

	_close_all_modals(true)
	play_requested.emit()
	GameState.notify("Solara Bay", "Explore Downtown or follow your mission marker", "info")


func _on_main_continue_pressed() -> void:
	_play_click()
	if SaveSystem.load_game():
		_close_all_modals(true)
		continue_requested.emit()
		GameState.notify("Welcome Back", "Loaded saved progress in Solara Bay", "success")
	else:
		GameState.notify("Load Failed", "Could not read save file", "warning")


# ================= 2. SHOP / SAFEHOUSE MODAL =================

func _build_shop_modal() -> void:
	_shop_modal = _make_centered_modal_shell(680, 560)
	add_child(_shop_modal)

	var vb := _get_modal_vbox(_shop_modal)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	vb.add_child(hdr)

	var title_vb := VBoxContainer.new()
	title_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_vb)

	_shop_cat_lbl = Label.new()
	_shop_cat_lbl.text = "SOLARA VENUE"
	_shop_cat_lbl.add_theme_color_override("font_color", COL_AMBER)
	_shop_cat_lbl.add_theme_font_size_override("font_size", 11)
	title_vb.add_child(_shop_cat_lbl)

	_shop_title_lbl = Label.new()
	_shop_title_lbl.text = "Shop"
	_shop_title_lbl.add_theme_color_override("font_color", COL_IVORY)
	_shop_title_lbl.add_theme_font_size_override("font_size", 22)
	title_vb.add_child(_shop_title_lbl)

	_shop_cash_lbl = Label.new()
	_shop_cash_lbl.text = "$12,500"
	_shop_cash_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shop_cash_lbl.add_theme_color_override("font_color", COL_SAGE)
	_shop_cash_lbl.add_theme_font_size_override("font_size", 20)
	hdr.add_child(_shop_cash_lbl)

	var close_btn := Button.new()
	close_btn.text = "Close [Esc]"
	_style_btn(close_btn, COL_CORAL)
	close_btn.pressed.connect(func() -> void:
		_play_click()
		close_modal()
	)
	hdr.add_child(close_btn)

	# Safehouse quick actions bar
	_shop_safehouse_bar = HBoxContainer.new()
	_shop_safehouse_bar.add_theme_constant_override("separation", 8)
	_shop_safehouse_bar.visible = false
	vb.add_child(_shop_safehouse_bar)

	var sh_rest_btn := Button.new()
	sh_rest_btn.text = "Rest & Save (+6h)"
	sh_rest_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(sh_rest_btn, COL_SAGE, true)
	sh_rest_btn.pressed.connect(func() -> void: _trigger_shop_buy("safehouse", "rest_save"))
	_shop_safehouse_bar.add_child(sh_rest_btn)

	var sh_swap_btn := Button.new()
	sh_swap_btn.text = "Swap Protagonist (Rafe / Cami)"
	sh_swap_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(sh_swap_btn, COL_TEAL, true)
	sh_swap_btn.pressed.connect(func() -> void: _trigger_shop_buy("safehouse", "swap_protagonist"))
	_shop_safehouse_bar.add_child(sh_swap_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_shop_items_vb = VBoxContainer.new()
	_shop_items_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_items_vb.add_theme_constant_override("separation", 8)
	scroll.add_child(_shop_items_vb)

	_shop_status_lbl = Label.new()
	_shop_status_lbl.text = ""
	_shop_status_lbl.add_theme_color_override("font_color", COL_AMBER)
	_shop_status_lbl.add_theme_font_size_override("font_size", 12)
	vb.add_child(_shop_status_lbl)


func _refresh_shop_modal() -> void:
	var shop := CityData.get_shop(_current_shop_id)
	if shop.is_empty():
		return
	var accent: Color = shop.get("color", COL_AMBER)
	_shop_cat_lbl.text = "%s · SOLARA BAY" % String(shop.get("category", "shop")).to_upper()
	_shop_cat_lbl.add_theme_color_override("font_color", accent)
	_shop_title_lbl.text = String(shop.get("name", "Shop"))
	_shop_cash_lbl.text = "$%s" % _format_int(GameState.money)
	_shop_safehouse_bar.visible = (_current_shop_id == "safehouse")

	for ch in _shop_items_vb.get_children():
		ch.queue_free()

	var items: Array = shop.get("items", [])
	for raw_it in items:
		var item: Dictionary = raw_it
		var iid := String(item.get("id", ""))
		var iname := String(item.get("name", iid))
		var idesc := String(item.get("desc", ""))
		var price := int(item.get("price", 0))

		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _make_style(COL_CARD, COL_BORDER, 10, 12, 9))
		_shop_items_vb.add_child(row_panel)

		var row_hb := HBoxContainer.new()
		row_hb.add_theme_constant_override("separation", 12)
		row_panel.add_child(row_hb)

		var info_vb := VBoxContainer.new()
		info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vb.add_theme_constant_override("separation", 2)
		row_hb.add_child(info_vb)

		var nl := Label.new()
		nl.text = iname
		nl.add_theme_color_override("font_color", COL_IVORY)
		nl.add_theme_font_size_override("font_size", 14)
		info_vb.add_child(nl)

		if not idesc.is_empty():
			var dl := Label.new()
			dl.text = idesc
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			dl.add_theme_color_override("font_color", COL_IVORY_MUTED)
			dl.add_theme_font_size_override("font_size", 11)
			info_vb.add_child(dl)

		var btn := Button.new()
		var btn_label := "FREE" if price == 0 else ("$%s" % _format_int(price))
		var btn_disabled := false
		var btn_primary := true

		if _current_shop_id == "clothing":
			if GameState.outfit_id == iid:
				btn_label = "EQUIPPED"
				btn_disabled = true
				btn_primary = false
			elif GameState.owned_outfits.has(iid):
				btn_label = "EQUIP"
				btn_primary = false
			else:
				btn_label = "BUY $%s" % _format_int(price)
		elif _current_shop_id == "garage":
			btn_label = ("UPGRADE $%s" if iid.begins_with("turbo") else ("RESPRAY $%s" if iid.begins_with("respray") else "REPAIR $%s")) % _format_int(price)
		elif _current_shop_id == "barber":
			btn_label = "APPLY $%s" % _format_int(price)
		elif _current_shop_id == "safehouse":
			btn_label = "ACTIVATE" if price == 0 else ("BUY $%s" % _format_int(price))
		else:
			btn_label = "BUY $%s" % _format_int(price)

		if price > 0 and GameState.money < price and not (_current_shop_id == "clothing" and GameState.owned_outfits.has(iid)):
			btn_disabled = true

		btn.text = btn_label
		btn.disabled = btn_disabled
		btn.custom_minimum_size = Vector2(138, 0)
		_style_btn(btn, accent, btn_primary, 12)
		var sid := _current_shop_id
		btn.pressed.connect(func() -> void: _trigger_shop_buy(sid, iid))
		row_hb.add_child(btn)


func _trigger_shop_buy(shop_id: String, item_id: String) -> void:
	var ss := _find_shop_system()
	var res := {"ok": false, "message": ""}
	if ss != null and ss.has_method("buy_item"):
		res = ss.call("buy_item", shop_id, item_id)
	else:
		res = _fallback_shop_buy(shop_id, item_id)

	var ok := bool(res.get("ok", false))
	var msg := String(res.get("message", ""))
	_shop_status_lbl.text = msg
	_shop_status_lbl.add_theme_color_override("font_color", COL_SAGE if ok else COL_CORAL)
	shop_item_bought.emit(shop_id, item_id, res)
	_refresh_shop_modal()


func _fallback_shop_buy(shop_id: String, item_id: String) -> Dictionary:
	var shop := CityData.get_shop(shop_id)
	if shop.is_empty():
		return {"ok": false, "message": "Shop unavailable"}
	var item: Dictionary = {}
	for raw in shop.get("items", []):
		var d: Dictionary = raw
		if String(d.get("id", "")) == item_id:
			item = d
			break
	if item.is_empty():
		return {"ok": false, "message": "Item unavailable"}
	var price := int(item.get("price", 0))
	if shop_id == "clothing" and GameState.owned_outfits.has(item_id):
		GameState.set_outfit(item_id)
		return {"ok": true, "message": "Equipped %s" % item["name"]}
	if price > 0 and not GameState.spend_money(price):
		return {"ok": false, "message": "Insufficient funds"}
	match shop_id:
		"clothing":
			GameState.set_outfit(item_id)
		"guns":
			if item.has("weapon_id"):
				GameState.give_weapon(String(item["weapon_id"]), int(item.get("ammo", 24)))
				GameState.equip_weapon(String(item["weapon_id"]))
			elif item.has("armor"):
				GameState.add_armor(float(item["armor"]))
			elif item_id == "ammo_pack":
				for w in GameState.owned_weapons:
					if w != "fists":
						GameState.give_weapon(w, 24)
		"food":
			GameState.heal_player(float(item.get("hp", 25.0)))
			GameState.regen_stamina(float(item.get("stamina", 35.0)))
		"barber":
			GameState.set_appearance(String(item.get("hair_style", GameState.hair_style)), item.get("hair_color", GameState.hair_color))
		"dealer":
			var vt := String(item.get("vehicle_type", item_id))
			if not GameState.owned_vehicles.has(vt):
				GameState.owned_vehicles.append(vt)
				GameState.vehicles_changed.emit()
		"market":
			var ik := String(item.get("inv_id", item_id))
			GameState.inventory[ik] = int(GameState.inventory.get(ik, 0)) + 1
			GameState.inventory_changed.emit()
		"safehouse":
			if item_id == "rest_save":
				GameState.set_time(GameState.time_of_day + 6.0)
				GameState.heal_player(GameState.max_health)
				SaveSystem.save_game()
			elif item_id == "swap_protagonist":
				GameState.swap_protagonist()
			elif item.has("outfit_id"):
				GameState.set_outfit(String(item["outfit_id"]))
			elif item_id == "refill_stash":
				GameState.give_weapon("pistol", 24)
				GameState.inventory["medkit"] = int(GameState.inventory.get("medkit", 0)) + 1
				GameState.inventory_changed.emit()
	_play_click()
	return {"ok": true, "message": "Completed: %s" % item["name"]}


# ================= 3. INVENTORY MODAL =================

func _build_inventory_modal() -> void:
	_inventory_modal = _make_centered_modal_shell(760, 560)
	add_child(_inventory_modal)

	var vb := _get_modal_vbox(_inventory_modal)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	vb.add_child(hdr)

	var ttl := Label.new()
	ttl.text = "INVENTORY & GARAGE STASH"
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ttl.add_theme_color_override("font_color", COL_IVORY)
	ttl.add_theme_font_size_override("font_size", 20)
	hdr.add_child(ttl)

	_inv_cash_lbl = Label.new()
	_inv_cash_lbl.text = "$12,500"
	_inv_cash_lbl.add_theme_color_override("font_color", COL_SAGE)
	_inv_cash_lbl.add_theme_font_size_override("font_size", 18)
	hdr.add_child(_inv_cash_lbl)

	var close_btn := Button.new()
	close_btn.text = "Close [I]"
	_style_btn(close_btn, COL_AMBER)
	close_btn.pressed.connect(func() -> void:
		_play_click()
		close_modal()
	)
	hdr.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	var cols := GridContainer.new()
	cols.columns = 2
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("h_separation", 14)
	cols.add_theme_constant_override("v_separation", 14)
	scroll.add_child(cols)

	_inv_weapons_vb = _make_inv_section(cols, "WEAPONS & AMMO", COL_CORAL)
	_inv_consumables_vb = _make_inv_section(cols, "CONSUMABLES", COL_SAGE)
	_inv_outfits_vb = _make_inv_section(cols, "OWNED OUTFITS", COL_AMBER)
	_inv_vehicles_vb = _make_inv_section(cols, "OWNED VEHICLES", COL_TEAL)


func _make_inv_section(parent: Control, title: String, accent: Color) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _make_style(COL_CARD, Color(accent.r, accent.g, accent.b, 0.30), 12, 12, 10))
	parent.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 7)
	panel.add_child(vb)

	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_color_override("font_color", accent)
	lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(lbl)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	vb.add_child(inner)
	return inner


func _refresh_inventory_modal() -> void:
	_inv_cash_lbl.text = "$%s" % _format_int(GameState.money)

	for box in [_inv_weapons_vb, _inv_consumables_vb, _inv_outfits_vb, _inv_vehicles_vb]:
		for ch in box.get_children():
			ch.queue_free()

	# Weapons
	for wid in GameState.owned_weapons:
		var spec: Dictionary = CityData.WEAPONS.get(wid, {})
		var ammo := -1 if wid == "fists" else int(GameState.ammo_by_weapon.get(wid, 0))
		var ammo_str := "MELEE" if ammo < 0 else ("%d ammo" % ammo)
		var equipped := (GameState.active_weapon == wid)
		_add_inv_row(
			_inv_weapons_vb,
			String(spec.get("name", wid.capitalize())),
			ammo_str,
			"EQUIPPED" if equipped else "EQUIP",
			equipped,
			COL_CORAL,
			func() -> void:
				_play_click()
				GameState.equip_weapon(wid)
				_refresh_inventory_modal()
		)

	# Consumables
	var cons_defs := [
		{"id": "medkit", "name": "Trauma Medkit", "desc": "+50 Health"},
		{"id": "armor_plate", "name": "Ballistic Plate", "desc": "+50 Armor"},
		{"id": "energy_drink", "name": "Solara Surge Drink", "desc": "+100 Stamina"},
		{"id": "snacks", "name": "Tropical Trail Pack", "desc": "+20 HP / +30 Stm"},
	]
	for cd in cons_defs:
		var cid := String(cd["id"])
		var cnt := int(GameState.inventory.get(cid, 0))
		_add_inv_row(
			_inv_consumables_vb,
			"%s (x%d)" % [String(cd["name"]), cnt],
			String(cd["desc"]),
			"USE",
			cnt <= 0,
			COL_SAGE,
			func() -> void: _use_consumable(cid)
		)

	# Outfits
	for oid in GameState.owned_outfits:
		var ospec: Dictionary = CityData.OUTFITS.get(oid, {})
		var equipped := (GameState.outfit_id == oid)
		_add_inv_row(
			_inv_outfits_vb,
			String(ospec.get("name", oid.capitalize())),
			"Unlocked wardrobe outfit",
			"EQUIPPED" if equipped else "EQUIP",
			equipped,
			COL_AMBER,
			func() -> void:
				_play_click()
				GameState.set_outfit(oid)
				_refresh_inventory_modal()
		)

	# Vehicles
	for vid in GameState.owned_vehicles:
		var vspec: Dictionary = CityData.VEHICLE_SPECS.get(vid, {})
		var top_kmh := int(round(float(vspec.get("max_speed", 30.0)) * 3.6))
		_add_inv_row(
			_inv_vehicles_vb,
			String(vspec.get("name", vid.capitalize())),
			"Top Speed ~%d KM/H" % top_kmh,
			"SPAWN",
			false,
			COL_TEAL,
			func() -> void: _spawn_owned_vehicle(vid)
		)


func _add_inv_row(parent: VBoxContainer, title: String, sub: String, btn_text: String, disabled: bool, accent: Color, on_press: Callable) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	parent.add_child(hb)

	var tvb := VBoxContainer.new()
	tvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(tvb)

	var tl := Label.new()
	tl.text = title
	tl.add_theme_color_override("font_color", COL_IVORY)
	tl.add_theme_font_size_override("font_size", 13)
	tvb.add_child(tl)

	var sl := Label.new()
	sl.text = sub
	sl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	sl.add_theme_font_size_override("font_size", 10)
	tvb.add_child(sl)

	var btn := Button.new()
	btn.text = btn_text
	btn.disabled = disabled
	btn.custom_minimum_size = Vector2(92, 0)
	_style_btn(btn, accent, not disabled, 11)
	btn.pressed.connect(on_press)
	hb.add_child(btn)


func _use_consumable(item_id: String) -> void:
	var ss := _find_shop_system()
	if ss != null and ss.has_method("use_inventory_item"):
		ss.call("use_inventory_item", item_id)
	else:
		var cnt := int(GameState.inventory.get(item_id, 0))
		if cnt > 0:
			match item_id:
				"medkit": GameState.heal_player(50.0)
				"armor_plate": GameState.add_armor(50.0)
				"energy_drink": GameState.regen_stamina(100.0)
				"snacks":
					GameState.heal_player(20.0)
					GameState.regen_stamina(30.0)
			GameState.inventory[item_id] = cnt - 1
			GameState.inventory_changed.emit()
	_play_click()
	_refresh_inventory_modal()


func _spawn_owned_vehicle(vtype: String) -> void:
	_play_click()
	var pos := GameState.player_pos
	if is_instance_valid(GameState.player_ref):
		pos = GameState.player_ref.global_position
	var spawn_pos: Vector3
	if vtype == "boat":
		spawn_pos = Vector3(244.0, CityData.WATER_Y, 540.0)
	else:
		var sx := pos.x + 6.0
		var sz := pos.z + 6.0
		spawn_pos = Vector3(sx, CityData.get_drive_height(sx, sz), sz)
	GameState.vehicle_spawn_requested.emit(vtype, spawn_pos, 0.0, COL_AMBER)
	GameState.notify("Vehicle Delivered", "%s ready nearby" % String(CityData.VEHICLE_SPECS.get(vtype, {}).get("name", vtype)), "info")
	close_modal()


# ================= 4. JOBS / PHONE MODAL =================

func _build_jobs_modal() -> void:
	_jobs_modal = _make_centered_modal_shell(760, 580)
	add_child(_jobs_modal)

	var vb := _get_modal_vbox(_jobs_modal)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	vb.add_child(hdr)

	var ttl := Label.new()
	ttl.text = "SOLARA PHONE · JOBS, MISSIONS & WORLD TEST"
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ttl.add_theme_color_override("font_color", COL_IVORY)
	ttl.add_theme_font_size_override("font_size", 18)
	hdr.add_child(ttl)

	var close_btn := Button.new()
	close_btn.text = "Close [Tab]"
	_style_btn(close_btn, COL_TEAL)
	close_btn.pressed.connect(func() -> void:
		_play_click()
		close_modal()
	)
	hdr.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	var body_vb := VBoxContainer.new()
	body_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_vb.add_theme_constant_override("separation", 12)
	scroll.add_child(body_vb)

	# Side Jobs Section
	var jobs_panel := PanelContainer.new()
	jobs_panel.add_theme_stylebox_override("panel", _make_style(COL_CARD, Color(COL_TEAL.r, COL_TEAL.g, COL_TEAL.b, 0.35), 12, 14, 12))
	body_vb.add_child(jobs_panel)
	var jvb := VBoxContainer.new()
	jvb.add_theme_constant_override("separation", 8)
	jobs_panel.add_child(jvb)

	var jhdr := HBoxContainer.new()
	jvb.add_child(jhdr)

	var jlbl := Label.new()
	jlbl.text = "SIDE JOBS"
	jlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jlbl.add_theme_color_override("font_color", COL_TEAL)
	jlbl.add_theme_font_size_override("font_size", 12)
	jhdr.add_child(jlbl)

	_jobs_active_lbl = Label.new()
	_jobs_active_lbl.text = "None active"
	_jobs_active_lbl.add_theme_color_override("font_color", COL_IVORY_SOFT)
	_jobs_active_lbl.add_theme_font_size_override("font_size", 12)
	jhdr.add_child(_jobs_active_lbl)

	var jrow := HBoxContainer.new()
	jrow.add_theme_constant_override("separation", 8)
	jvb.add_child(jrow)

	for jd in [
		{"id": "delivery", "label": "Delivery ($350-$650)", "col": COL_TEAL},
		{"id": "taxi", "label": "Taxi ($280+)", "col": COL_AMBER},
		{"id": "racing", "label": "Racing ($1,500)", "col": COL_CORAL},
	]:
		var b := Button.new()
		b.text = String(jd["label"])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_btn(b, jd["col"], true, 12)
		var jtype := String(jd["id"])
		b.pressed.connect(func() -> void: _start_job_from_phone(jtype))
		jrow.add_child(b)

	_jobs_cancel_btn = Button.new()
	_jobs_cancel_btn.text = "Cancel Active Side Job"
	_style_btn(_jobs_cancel_btn, COL_CORAL, false, 12)
	_jobs_cancel_btn.pressed.connect(_cancel_job_from_phone)
	jvb.add_child(_jobs_cancel_btn)

	# Story Missions Section
	var mis_panel := PanelContainer.new()
	mis_panel.add_theme_stylebox_override("panel", _make_style(COL_CARD, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.35), 12, 14, 12))
	body_vb.add_child(mis_panel)
	var mvb := VBoxContainer.new()
	mvb.add_theme_constant_override("separation", 8)
	mis_panel.add_child(mvb)

	var mhdr := HBoxContainer.new()
	mhdr.add_theme_constant_override("separation", 8)
	mvb.add_child(mhdr)

	var mlbl := Label.new()
	mlbl.text = "STORY MISSIONS (VEGA LOGISTICS ARC)"
	mlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mlbl.add_theme_color_override("font_color", COL_AMBER)
	mlbl.add_theme_font_size_override("font_size", 12)
	mhdr.add_child(mlbl)

	var next_m_btn := Button.new()
	next_m_btn.text = "Start Current"
	_style_btn(next_m_btn, COL_AMBER, true, 11)
	next_m_btn.pressed.connect(func() -> void: _start_mission_from_phone(GameState.mission_index))
	mhdr.add_child(next_m_btn)

	var retry_m_btn := Button.new()
	retry_m_btn.text = "Retry Last"
	_style_btn(retry_m_btn, COL_IVORY, false, 11)
	retry_m_btn.pressed.connect(_retry_mission_from_phone)
	mhdr.add_child(retry_m_btn)

	_jobs_missions_vb = VBoxContainer.new()
	_jobs_missions_vb.add_theme_constant_override("separation", 5)
	mvb.add_child(_jobs_missions_vb)

	# Time / Weather Quick Test Section
	var env_panel := PanelContainer.new()
	env_panel.add_theme_stylebox_override("panel", _make_style(COL_CARD, COL_BORDER, 12, 14, 12))
	body_vb.add_child(env_panel)
	var evb := VBoxContainer.new()
	evb.add_theme_constant_override("separation", 8)
	env_panel.add_child(evb)

	var ehdr := HBoxContainer.new()
	evb.add_child(ehdr)

	var elbl := Label.new()
	elbl.text = "TIME & WEATHER CONTROLS"
	elbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	elbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	elbl.add_theme_font_size_override("font_size", 11)
	ehdr.add_child(elbl)

	_jobs_time_lbl = Label.new()
	_jobs_time_lbl.text = "16:48 · Clear"
	_jobs_time_lbl.add_theme_color_override("font_color", COL_AMBER)
	_jobs_time_lbl.add_theme_font_size_override("font_size", 12)
	ehdr.add_child(_jobs_time_lbl)

	var t_hb := HBoxContainer.new()
	t_hb.add_theme_constant_override("separation", 6)
	evb.add_child(t_hb)

	for tp in [
		{"lbl": "Dawn 06:30", "h": 6.5},
		{"lbl": "Noon 12:00", "h": 12.0},
		{"lbl": "Sunset 18:15", "h": 18.25},
		{"lbl": "Night 22:30", "h": 22.5},
	]:
		var tb := Button.new()
		tb.text = String(tp["lbl"])
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_btn(tb, COL_AMBER, false, 11)
		var hr := float(tp["h"])
		tb.pressed.connect(func() -> void:
			_play_click()
			GameState.set_time(hr)
			_refresh_jobs_time_weather()
		)
		t_hb.add_child(tb)

	var step_btn := Button.new()
	step_btn.text = "+2h"
	_style_btn(step_btn, COL_TEAL, false, 11)
	step_btn.pressed.connect(func() -> void:
		_play_click()
		GameState.set_time(GameState.time_of_day + 2.0)
		_refresh_jobs_time_weather()
	)
	t_hb.add_child(step_btn)

	var w_hb := HBoxContainer.new()
	w_hb.add_theme_constant_override("separation", 6)
	evb.add_child(w_hb)

	for wname in ["clear", "cloudy", "rain", "heavy_rain", "storm", "fog"]:
		var wb := Button.new()
		wb.text = String(wname).replace("_", " ").capitalize()
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var wk := String(wname)
		wb.pressed.connect(func() -> void:
			_play_click()
			GameState.set_weather(wk)
			_refresh_jobs_time_weather()
		)
		w_hb.add_child(wb)
		_jobs_weather_btns[wk] = wb


func _refresh_jobs_modal() -> void:
	var jinfo := GameState.active_job_info
	if jinfo.is_empty() or not bool(jinfo.get("active", true)):
		_jobs_active_lbl.text = "No active side job"
		_jobs_cancel_btn.visible = false
	else:
		_jobs_active_lbl.text = "%s · %s" % [String(jinfo.get("title", "Job")), String(jinfo.get("objective", ""))]
		_jobs_cancel_btn.visible = true

	for ch in _jobs_missions_vb.get_children():
		ch.queue_free()

	var catalog := _get_mission_catalog()
	for m in catalog:
		var idx := int(m.get("index", 0))
		var mtitle := String(m.get("title", "Mission"))
		var msummary := String(m.get("summary", ""))
		var reward := int(m.get("reward", 0))
		var is_cur := (idx == GameState.mission_index)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_jobs_missions_vb.add_child(row)

		var lbl := Label.new()
		lbl.text = "%d. %s ($%s) — %s" % [idx + 1, mtitle, _format_int(reward), msummary]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_color_override("font_color", COL_AMBER if is_cur else COL_IVORY_SOFT)
		lbl.add_theme_font_size_override("font_size", 11)
		row.add_child(lbl)

		var btn := Button.new()
		btn.text = "Start" if idx >= GameState.missions_completed else "Replay"
		btn.custom_minimum_size = Vector2(78, 0)
		_style_btn(btn, COL_AMBER if is_cur else COL_TEAL, is_cur, 11)
		btn.pressed.connect(func() -> void: _start_mission_from_phone(idx))
		row.add_child(btn)

	_refresh_jobs_time_weather()


func _refresh_jobs_time_weather() -> void:
	var hr := int(floor(GameState.time_of_day)) % 24
	var mn := int(floor((GameState.time_of_day - floor(GameState.time_of_day)) * 60.0)) % 60
	_jobs_time_lbl.text = "%02d:%02d · %s" % [hr, mn, GameState.weather.replace("_", " ").capitalize()]
	for wk in _jobs_weather_btns.keys():
		var wb: Button = _jobs_weather_btns[wk]
		var active := (String(wk) == GameState.weather)
		_style_btn(wb, COL_TEAL if active else COL_IVORY, active, 11)


func _get_mission_catalog() -> Array:
	var mm := _find_mission_manager()
	if mm != null and mm.has_method("get_mission_catalog"):
		return mm.call("get_mission_catalog")
	return [
		{"index": 0, "title": "Harbor Arrival", "summary": "Drive to Bayview Marina & meet Tomas Vera.", "reward": 800},
		{"index": 1, "title": "Boardwalk Drop", "summary": "Deliver package at Sunset Boardwalk & evade thugs.", "reward": 1100},
		{"index": 2, "title": "Old Town Debt", "summary": "Confront Los Manglares lookout in Old Town.", "reward": 1500},
		{"index": 3, "title": "Swamp Ledger", "summary": "Recover drowned manifest crate in Mangrove Swamps.", "reward": 1800},
		{"index": 4, "title": "Port Sabotage", "summary": "Disable 2 Vega cargo beacons at Commercial Port.", "reward": 2400},
		{"index": 5, "title": "Bridge Blockade", "summary": "Race across Harbor Bridge in a sports car.", "reward": 2800},
		{"index": 6, "title": "Highway Intercept", "summary": "Stop the Vega courier truck on Coastal Highway.", "reward": 3200},
		{"index": 7, "title": "Suburban Safe", "summary": "Meet Elena Cruz in Palms Suburbs & decide.", "reward": 3500},
		{"index": 8, "title": "Marina Escape", "summary": "Pilot speedboat from Outer Cay evading 3-star heat.", "reward": 4200},
		{"index": 9, "title": "Solara Reckoning", "summary": "Storm Downtown Vega Tower plaza for $15,000!", "reward": 15000},
	]


func _start_job_from_phone(job_type: String) -> void:
	_play_click()
	var jm := _find_job_manager()
	if jm != null and jm.has_method("start_job"):
		jm.call("start_job", job_type)
	job_selected.emit(job_type)
	close_modal()


func _cancel_job_from_phone() -> void:
	_play_click()
	var jm := _find_job_manager()
	if jm != null and jm.has_method("cancel_job"):
		jm.call("cancel_job")
	_refresh_jobs_modal()


func _start_mission_from_phone(idx: int) -> void:
	_play_click()
	var mm := _find_mission_manager()
	if mm != null and mm.has_method("start_mission"):
		mm.call("start_mission", idx)
	mission_selected.emit(idx)
	close_modal()


func _retry_mission_from_phone() -> void:
	_play_click()
	var mm := _find_mission_manager()
	if mm != null and mm.has_method("retry_mission"):
		mm.call("retry_mission")
	close_modal()


# ================= 5. PAUSE & SETTINGS MODAL =================

func _build_pause_modal() -> void:
	_pause_modal = _make_centered_modal_shell(500, 520)
	add_child(_pause_modal)

	var vb := _get_modal_vbox(_pause_modal)

	var hdr := Label.new()
	hdr.text = "PAUSED · SOLARA BAY"
	hdr.add_theme_color_override("font_color", COL_IVORY)
	hdr.add_theme_font_size_override("font_size", 22)
	vb.add_child(hdr)

	var resume_btn := Button.new()
	resume_btn.text = "RESUME GAME [Esc]"
	_style_btn(resume_btn, COL_AMBER, true, 14)
	resume_btn.pressed.connect(func() -> void:
		_play_click()
		close_modal()
	)
	vb.add_child(resume_btn)

	var sl_hb := HBoxContainer.new()
	sl_hb.add_theme_constant_override("separation", 8)
	vb.add_child(sl_hb)

	var save_btn := Button.new()
	save_btn.text = "Save Game"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(save_btn, COL_SAGE, true)
	save_btn.pressed.connect(_on_pause_save_pressed)
	sl_hb.add_child(save_btn)

	_pause_load_btn = Button.new()
	_pause_load_btn.text = "Load Game"
	_pause_load_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(_pause_load_btn, COL_TEAL, true)
	_pause_load_btn.pressed.connect(_on_pause_load_pressed)
	sl_hb.add_child(_pause_load_btn)

	_pause_status_lbl = Label.new()
	_pause_status_lbl.text = ""
	_pause_status_lbl.add_theme_color_override("font_color", COL_SAGE)
	_pause_status_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(_pause_status_lbl)

	var q_lbl := Label.new()
	q_lbl.text = "GRAPHICS PRESET"
	q_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	q_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(q_lbl)

	var q_hb := HBoxContainer.new()
	q_hb.add_theme_constant_override("separation", 6)
	vb.add_child(q_hb)
	for qname in ["Low", "Medium", "High", "Ultra"]:
		var qb := Button.new()
		qb.text = String(qname)
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var qid := String(qname)
		qb.pressed.connect(func() -> void:
			_play_click()
			GameState.set_quality(qid)
		)
		q_hb.add_child(qb)
		_pause_quality_btns[qid] = qb

	_pause_touch_btn = Button.new()
	_pause_touch_btn.text = "Touch Overlay: OFF"
	_pause_touch_btn.pressed.connect(_toggle_touch_setting)
	vb.add_child(_pause_touch_btn)

	var mix_lbl := Label.new()
	mix_lbl.text = "AUDIO LEVELS"
	mix_lbl.add_theme_color_override("font_color", COL_IVORY_MUTED)
	mix_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(mix_lbl)

	var m_row := _make_slider_row("Master", GameState.master_volume)
	_master_slider = m_row["slider"]
	_master_val_lbl = m_row["label"]
	_master_slider.value_changed.connect(func(v: float) -> void:
		GameState.master_volume = v
		_master_val_lbl.text = "%d%%" % int(round(v * 100.0))
		_apply_master_bus_volume()
		GameState.emit_settings()
	)
	vb.add_child(m_row["row"])

	var mu_row := _make_slider_row("Music", GameState.music_volume)
	_music_slider = mu_row["slider"]
	_music_val_lbl = mu_row["label"]
	_music_slider.value_changed.connect(func(v: float) -> void:
		GameState.music_volume = v
		_music_val_lbl.text = "%d%%" % int(round(v * 100.0))
		GameState.emit_settings()
	)
	vb.add_child(mu_row["row"])

	var s_row := _make_slider_row("SFX", GameState.sfx_volume)
	_sfx_slider = s_row["slider"]
	_sfx_val_lbl = s_row["label"]
	_sfx_slider.value_changed.connect(func(v: float) -> void:
		GameState.sfx_volume = v
		_sfx_val_lbl.text = "%d%%" % int(round(v * 100.0))
		GameState.emit_settings()
	)
	vb.add_child(s_row["row"])

	var quit_btn := Button.new()
	quit_btn.text = "Quit to Main Menu"
	_style_btn(quit_btn, COL_CORAL, false, 13)
	quit_btn.pressed.connect(func() -> void:
		_play_click()
		open_main_menu()
		quit_to_menu_requested.emit()
	)
	vb.add_child(quit_btn)


func _make_slider_row(name_str: String, init_val: float) -> Dictionary:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)

	var nl := Label.new()
	nl.text = name_str
	nl.custom_minimum_size = Vector2(64, 0)
	nl.add_theme_color_override("font_color", COL_IVORY_SOFT)
	nl.add_theme_font_size_override("font_size", 12)
	hb.add_child(nl)

	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = init_val
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(sl)

	var vl := Label.new()
	vl.text = "%d%%" % int(round(init_val * 100.0))
	vl.custom_minimum_size = Vector2(44, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.add_theme_color_override("font_color", COL_AMBER)
	vl.add_theme_font_size_override("font_size", 12)
	hb.add_child(vl)

	return {"row": hb, "slider": sl, "label": vl}


func _refresh_pause_modal() -> void:
	_pause_load_btn.disabled = not SaveSystem.has_save()
	_refresh_quality_buttons()
	_style_btn(_pause_touch_btn, COL_TEAL if GameState.touch_enabled else COL_IVORY, GameState.touch_enabled, 12)
	_pause_touch_btn.text = "Touch Overlay: %s" % ("ON" if GameState.touch_enabled else "OFF")
	_master_slider.set_value_no_signal(GameState.master_volume)
	_master_val_lbl.text = "%d%%" % int(round(GameState.master_volume * 100.0))
	_music_slider.set_value_no_signal(GameState.music_volume)
	_music_val_lbl.text = "%d%%" % int(round(GameState.music_volume * 100.0))
	_sfx_slider.set_value_no_signal(GameState.sfx_volume)
	_sfx_val_lbl.text = "%d%%" % int(round(GameState.sfx_volume * 100.0))


func _on_pause_save_pressed() -> void:
	_play_click()
	var ok := SaveSystem.save_game()
	_pause_status_lbl.text = "Game saved to disk" if ok else "Save failed!"
	_pause_status_lbl.add_theme_color_override("font_color", COL_SAGE if ok else COL_CORAL)
	_pause_load_btn.disabled = not SaveSystem.has_save()
	if ok:
		GameState.notify("Saved", "Progress saved to Solara Bay slot", "success")


func _on_pause_load_pressed() -> void:
	_play_click()
	if SaveSystem.load_game():
		_pause_status_lbl.text = "Save loaded!"
		GameState.notify("Loaded", "Restored saved progress", "success")
		close_modal()
	else:
		_pause_status_lbl.text = "No valid save file found"
		_pause_status_lbl.add_theme_color_override("font_color", COL_CORAL)


func _refresh_quality_buttons() -> void:
	for qk in _mm_quality_btns.keys():
		var active := (String(qk) == GameState.quality_preset)
		_style_btn(_mm_quality_btns[qk] as Button, COL_AMBER if active else COL_IVORY, active, 12)
	for qk in _pause_quality_btns.keys():
		var active := (String(qk) == GameState.quality_preset)
		_style_btn(_pause_quality_btns[qk] as Button, COL_AMBER if active else COL_IVORY, active, 12)


func _toggle_touch_setting() -> void:
	_play_click()
	GameState.touch_enabled = not GameState.touch_enabled
	GameState.emit_settings()


func _apply_master_bus_volume() -> void:
	if AudioServer.get_bus_count() > 0:
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(GameState.master_volume, 0.001)))
		AudioServer.set_bus_mute(0, GameState.master_volume <= 0.005)


# ================= MODAL SHELL & NODE DISCOVERY =================

func _make_centered_modal_shell(w: float, h: float) -> Control:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.visible = false

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -w * 0.5
	panel.offset_right = w * 0.5
	panel.offset_top = -h * 0.5
	panel.offset_bottom = h * 0.5
	panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER_STRONG, 18, 22, 18))
	holder.add_child(panel)

	var vb := VBoxContainer.new()
	vb.name = "ModalVBox"
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	return holder


func _get_modal_vbox(shell: Control) -> VBoxContainer:
	return shell.find_child("ModalVBox", true, false) as VBoxContainer


func _find_shop_system() -> Node:
	if is_instance_valid(_shop_system):
		return _shop_system
	var grp := get_tree().get_first_node_in_group("shop_system")
	if grp != null:
		return grp
	return _find_node_with_method(get_tree().root, "buy_item")


func _find_mission_manager() -> Node:
	if is_instance_valid(_mission_manager):
		return _mission_manager
	var grp := get_tree().get_first_node_in_group("mission_manager")
	if grp != null:
		return grp
	return _find_node_with_method(get_tree().root, "start_mission")


func _find_job_manager() -> Node:
	if is_instance_valid(_job_manager):
		return _job_manager
	var grp := get_tree().get_first_node_in_group("job_manager")
	if grp != null:
		return grp
	return _find_node_with_method(get_tree().root, "start_job")


func _find_node_with_method(root_node: Node, method_name: String) -> Node:
	if root_node == null:
		return null
	if root_node != self and root_node.has_method(method_name):
		return root_node
	for ch in root_node.get_children():
		var found := _find_node_with_method(ch, method_name)
		if found != null:
			return found
	return null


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
