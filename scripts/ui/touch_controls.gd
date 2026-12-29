class_name TouchControls
extends Control

## Multi-touch virtual joystick, camera drag zone, and mode-aware on-foot / driving
## overlay for VICE NATION (Solara Bay coastal editorial theme).

signal jump_pressed()
signal crouch_pressed()
signal crouch_toggled(active: bool)
signal interact_pressed()
signal melee_pressed()
signal aim_toggled(active: bool)
signal shoot_changed(held: bool)
signal sprint_toggled(active: bool)
signal enter_vehicle_pressed()
signal exit_vehicle_pressed()
signal weapon_next_pressed()
signal radio_pressed()
signal horn_pressed()
signal horn_changed(held: bool)
signal look_dragged(delta: Vector2)

const COL_BG := Color(0.047, 0.071, 0.094, 0.66)
const COL_BG_ACTIVE := Color(0.075, 0.114, 0.153, 0.86)
const COL_BORDER := Color(0.957, 0.937, 0.902, 0.22)
const COL_IVORY := Color(0.957, 0.937, 0.902, 0.94)
const COL_IVORY_MUTED := Color(0.957, 0.937, 0.902, 0.60)
const COL_AMBER := Color(0.878, 0.643, 0.345, 0.95)
const COL_AMBER_FILL := Color(0.878, 0.643, 0.345, 0.24)
const COL_CORAL := Color(0.851, 0.420, 0.322, 0.95)
const COL_CORAL_FILL := Color(0.851, 0.420, 0.322, 0.24)
const COL_TEAL := Color(0.294, 0.639, 0.651, 0.95)
const COL_TEAL_FILL := Color(0.294, 0.639, 0.651, 0.24)

const JOYSTICK_RADIUS: float = 60.0
const JOYSTICK_KNOB_RADIUS: float = 25.0
const JOYSTICK_DEADZONE: float = 0.12
const MOUSE_SYNTH_FINGER: int = -99

## Live output state read by Main / Player / Vehicle controllers.
var move_vector: Vector2 = Vector2.ZERO
var look_delta: Vector2 = Vector2.ZERO
var sprint_active: bool = false
var aim_active: bool = false
var shoot_held: bool = false
var crouch_active: bool = false
var drive_throttle: float = 0.0
var drive_steer: float = 0.0
var drive_handbrake: bool = false
var gas_held: bool = false
var brake_held: bool = false
var steer_left_held: bool = false
var steer_right_held: bool = false
var horn_held: bool = false

var _modal_blocked: bool = false
var _joy_finger: int = -1
var _joy_base: Vector2 = Vector2.ZERO
var _joy_knob: Vector2 = Vector2.ZERO
var _look_finger: int = -1
var _button_fingers: Dictionary = {} # finger_id -> button_id
var _held_buttons: Dictionary = {} # button_id -> bool
var _buttons: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("touch_controls")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	GameState.settings_changed.connect(_sync_visibility)
	GameState.game_mode_changed.connect(_on_game_mode_changed)
	GameState.vehicle_state_changed.connect(_on_vehicle_state_changed)
	resized.connect(_rebuild_layout)

	_rebuild_layout()
	_sync_visibility()


func set_modal_blocked(blocked: bool) -> void:
	if _modal_blocked == blocked:
		return
	_modal_blocked = blocked
	if blocked:
		_reset_all_touches()
	_sync_visibility()


func is_touch_active() -> bool:
	return GameState.touch_enabled or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func consume_look_delta() -> Vector2:
	var d := look_delta
	look_delta = Vector2.ZERO
	return d


func get_move_vector() -> Vector2:
	return move_vector


func _on_game_mode_changed(_in_menu: bool, _is_paused: bool) -> void:
	_reset_all_touches()
	_sync_visibility()


func _on_vehicle_state_changed(_in_veh: bool, _veh: Node) -> void:
	_reset_all_touches()
	_rebuild_layout()
	queue_redraw()


func _sync_visibility() -> void:
	var should_show := is_touch_active() and not GameState.in_menu and not GameState.is_paused and not _modal_blocked
	visible = should_show
	if not should_show:
		_reset_all_touches()
	else:
		_rebuild_layout()
		queue_redraw()


func _get_default_joy_base() -> Vector2:
	var h := maxf(size.y, 480.0)
	# Positioned cleanly to the right of the 168x168 bottom-left minimap.
	return Vector2(276.0, h - 114.0)


func _rebuild_layout() -> void:
	var w := maxf(size.x, 960.0)
	var h := maxf(size.y, 540.0)
	if _joy_finger == -1:
		_joy_base = _get_default_joy_base()
		_joy_knob = _joy_base

	_buttons.clear()
	if GameState.in_vehicle:
		_buttons = [
			{"id": "steer_left", "label": "<", "sub": "LEFT", "center": Vector2(244.0, h - 96.0), "r": 38.0, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
			{"id": "steer_right", "label": ">", "sub": "RIGHT", "center": Vector2(340.0, h - 96.0), "r": 38.0, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
			{"id": "gas", "label": "GAS", "sub": "", "center": Vector2(w - 96.0, h - 108.0), "r": 44.0, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "brake", "label": "BRAKE", "sub": "", "center": Vector2(w - 202.0, h - 96.0), "r": 36.0, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "handbrake", "label": "DRIFT", "sub": "", "center": Vector2(w - 202.0, h - 188.0), "r": 31.0, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
			{"id": "exit_car", "label": "EXIT", "sub": "CAR", "center": Vector2(w - 96.0, h - 218.0), "r": 30.0, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "radio", "label": "RADIO", "sub": "", "center": Vector2(w - 188.0, h - 274.0), "r": 28.0, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "horn", "label": "HORN", "sub": "", "center": Vector2(w - 96.0, h - 302.0), "r": 28.0, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
		]
	else:
		_buttons = [
			{"id": "shoot", "label": "SHOOT", "sub": "", "center": Vector2(w - 116.0, h - 122.0), "r": 42.0, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "aim", "label": "AIM", "sub": "TOG", "center": Vector2(w - 210.0, h - 146.0), "r": 32.0, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": true},
			{"id": "jump", "label": "JUMP", "sub": "", "center": Vector2(w - 104.0, h - 226.0), "r": 32.0, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "fight", "label": "FIGHT", "sub": "", "center": Vector2(w - 204.0, h - 62.0), "r": 30.0, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "crouch", "label": "CROUCH", "sub": "COVER", "center": Vector2(w - 290.0, h - 80.0), "r": 28.0, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": true},
			{"id": "run", "label": "RUN", "sub": "TOG", "center": Vector2(w - 290.0, h - 162.0), "r": 28.0, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": true},
			{"id": "use", "label": "USE", "sub": "CLIMB", "center": Vector2(w - 194.0, h - 238.0), "r": 30.0, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "enter_car", "label": "CAR", "sub": "ENTER", "center": Vector2(w - 104.0, h - 312.0), "r": 28.0, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
			{"id": "next_weapon", "label": "WPN", "sub": "NEXT", "center": Vector2(w - 278.0, h - 242.0), "r": 28.0, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
		]


func _input(event: InputEvent) -> void:
	if not visible:
		return

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_handle_finger_down(st.index, st.position)
		else:
			_handle_finger_up(st.index)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_handle_finger_drag(sd.index, sd.position, sd.relative)
	elif not OS.has_feature("mobile") and not DisplayServer.is_touchscreen_available():
		# Allow desktop mouse interaction with virtual overlay when explicitly enabled
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if _hit_test_button(mb.position) != "" or _is_in_joystick_zone(mb.position):
						_handle_finger_down(MOUSE_SYNTH_FINGER, mb.position)
				else:
					if _joy_finger == MOUSE_SYNTH_FINGER or _button_fingers.has(MOUSE_SYNTH_FINGER) or _look_finger == MOUSE_SYNTH_FINGER:
						_handle_finger_up(MOUSE_SYNTH_FINGER)
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if _joy_finger == MOUSE_SYNTH_FINGER or _look_finger == MOUSE_SYNTH_FINGER:
				_handle_finger_drag(MOUSE_SYNTH_FINGER, mm.position, mm.relative)


func _is_over_hud_interactive(pos: Vector2) -> bool:
	for node in get_tree().get_nodes_in_group("hud_interactive"):
		if node is Control:
			var ctrl := node as Control
			if ctrl.is_visible_in_tree() and ctrl.get_global_rect().has_point(pos):
				return true
	return false


func _get_minimap_exclusion_rect() -> Rect2:
	var h := maxf(size.y, 480.0)
	return Rect2(8.0, h - 198.0, 188.0, 190.0)


func _is_in_joystick_zone(pos: Vector2) -> bool:
	if GameState.in_vehicle:
		return false
	if _get_minimap_exclusion_rect().has_point(pos):
		return false
	return pos.x < size.x * 0.44 and pos.y > size.y * 0.34


func _is_in_camera_zone(pos: Vector2) -> bool:
	# Upper-right and open viewport area excluding buttons, minimap, and HUD strip.
	if _get_minimap_exclusion_rect().has_point(pos):
		return false
	if pos.x >= size.x * 0.36 or pos.y <= size.y * 0.42:
		return true
	return false


func _hit_test_button(pos: Vector2) -> String:
	for b in _buttons:
		var c: Vector2 = b["center"]
		var r: float = float(b["r"]) + 8.0
		if pos.distance_to(c) <= r:
			return String(b["id"])
	return ""


func _handle_finger_down(finger_id: int, pos: Vector2) -> void:
	if _is_over_hud_interactive(pos):
		return

	var btn_id := _hit_test_button(pos)
	if not btn_id.is_empty():
		_button_fingers[finger_id] = btn_id
		_on_button_pressed(btn_id)
		get_viewport().set_input_as_handled()
		queue_redraw()
		return

	if _joy_finger == -1 and _is_in_joystick_zone(pos):
		_joy_finger = finger_id
		var clamped := pos
		clamped.x = clampf(clamped.x, 218.0, size.x * 0.38)
		clamped.y = clampf(clamped.y, size.y * 0.45, size.y - 76.0)
		_joy_base = clamped
		_joy_knob = pos
		_update_joystick_vector()
		get_viewport().set_input_as_handled()
		queue_redraw()
		return

	if _look_finger == -1 and _is_in_camera_zone(pos):
		_look_finger = finger_id
		get_viewport().set_input_as_handled()


func _handle_finger_drag(finger_id: int, pos: Vector2, rel: Vector2) -> void:
	if finger_id == _joy_finger:
		_joy_knob = pos
		_update_joystick_vector()
		get_viewport().set_input_as_handled()
		queue_redraw()
	elif finger_id == _look_finger:
		look_delta += rel
		look_dragged.emit(rel)
		get_viewport().set_input_as_handled()


func _handle_finger_up(finger_id: int) -> void:
	if _button_fingers.has(finger_id):
		var btn_id := String(_button_fingers[finger_id])
		_button_fingers.erase(finger_id)
		_on_button_released(btn_id)
		queue_redraw()
	if finger_id == _joy_finger:
		_joy_finger = -1
		_joy_base = _get_default_joy_base()
		_joy_knob = _joy_base
		move_vector = Vector2.ZERO
		queue_redraw()
	if finger_id == _look_finger:
		_look_finger = -1


func _update_joystick_vector() -> void:
	var offset := _joy_knob - _joy_base
	var dist := offset.length()
	if dist > JOYSTICK_RADIUS:
		offset = offset * (JOYSTICK_RADIUS / dist)
		_joy_knob = _joy_base + offset
	var norm := offset / JOYSTICK_RADIUS
	if norm.length() < JOYSTICK_DEADZONE:
		move_vector = Vector2.ZERO
	else:
		var scaled := (norm.length() - JOYSTICK_DEADZONE) / (1.0 - JOYSTICK_DEADZONE)
		move_vector = norm.normalized() * clampf(scaled, 0.0, 1.0)


func _on_button_pressed(btn_id: String) -> void:
	_held_buttons[btn_id] = true
	match btn_id:
		"run":
			sprint_active = not sprint_active
			sprint_toggled.emit(sprint_active)
		"jump":
			jump_pressed.emit()
		"crouch":
			crouch_active = not crouch_active
			crouch_pressed.emit()
			crouch_toggled.emit(crouch_active)
		"use":
			interact_pressed.emit()
		"fight":
			melee_pressed.emit()
		"aim":
			aim_active = not aim_active
			aim_toggled.emit(aim_active)
		"shoot":
			shoot_held = true
			shoot_changed.emit(true)
		"enter_car":
			enter_vehicle_pressed.emit()
		"next_weapon":
			weapon_next_pressed.emit()
			if GameState.owned_weapons.size() > 1:
				GameState.cycle_weapon()
		"gas":
			gas_held = true
			_recompute_drive_axes()
		"brake":
			brake_held = true
			_recompute_drive_axes()
		"steer_left":
			steer_left_held = true
			_recompute_drive_axes()
		"steer_right":
			steer_right_held = true
			_recompute_drive_axes()
		"handbrake":
			drive_handbrake = true
		"exit_car":
			exit_vehicle_pressed.emit()
		"radio":
			radio_pressed.emit()
		"horn":
			horn_held = true
			horn_pressed.emit()
			horn_changed.emit(true)


func _on_button_released(btn_id: String) -> void:
	_held_buttons[btn_id] = false
	match btn_id:
		"shoot":
			shoot_held = false
			shoot_changed.emit(false)
		"gas":
			gas_held = false
			_recompute_drive_axes()
		"brake":
			brake_held = false
			_recompute_drive_axes()
		"steer_left":
			steer_left_held = false
			_recompute_drive_axes()
		"steer_right":
			steer_right_held = false
			_recompute_drive_axes()
		"handbrake":
			drive_handbrake = false
		"horn":
			horn_held = false
			horn_changed.emit(false)


func _recompute_drive_axes() -> void:
	drive_throttle = (1.0 if gas_held else 0.0) - (1.0 if brake_held else 0.0)
	drive_steer = (1.0 if steer_right_held else 0.0) - (1.0 if steer_left_held else 0.0)


func _reset_all_touches() -> void:
	var was_shooting := shoot_held
	var was_horn := horn_held
	_joy_finger = -1
	_look_finger = -1
	_button_fingers.clear()
	_held_buttons.clear()
	move_vector = Vector2.ZERO
	look_delta = Vector2.ZERO
	shoot_held = false
	gas_held = false
	brake_held = false
	steer_left_held = false
	steer_right_held = false
	drive_throttle = 0.0
	drive_steer = 0.0
	drive_handbrake = false
	horn_held = false
	_joy_base = _get_default_joy_base()
	_joy_knob = _joy_base
	if was_shooting:
		shoot_changed.emit(false)
	if was_horn:
		horn_changed.emit(false)
	queue_redraw()


func _is_button_lit(btn_id: String) -> bool:
	if _held_buttons.get(btn_id, false):
		return true
	match btn_id:
		"run":
			return sprint_active
		"aim":
			return aim_active
		"crouch":
			return crouch_active
	return false


func _draw() -> void:
	if not visible:
		return

	var font := get_theme_default_font()

	# Draw Left Virtual Joystick when on foot
	if not GameState.in_vehicle:
		var joy_active := (_joy_finger != -1)
		draw_circle(_joy_base, JOYSTICK_RADIUS, COL_BG_ACTIVE if joy_active else COL_BG)
		draw_arc(_joy_base, JOYSTICK_RADIUS, 0.0, TAU, 48, COL_AMBER if joy_active else COL_BORDER, 2.0, true)
		draw_arc(_joy_base, JOYSTICK_RADIUS * 0.45, 0.0, TAU, 32, Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.12), 1.0, true)
		# Directional ticks
		var dir_vecs: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
		for dir in dir_vecs:
			var p0 := _joy_base + dir * (JOYSTICK_RADIUS - 10.0)
			var p1 := _joy_base + dir * (JOYSTICK_RADIUS - 4.0)
			draw_line(p0, p1, Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.35), 1.6, true)

		var knob_fill := Color(0.878, 0.643, 0.345, 0.42) if joy_active else Color(0.957, 0.937, 0.902, 0.18)
		draw_circle(_joy_knob, JOYSTICK_KNOB_RADIUS, knob_fill)
		draw_arc(_joy_knob, JOYSTICK_KNOB_RADIUS, 0.0, TAU, 32, COL_AMBER if joy_active else COL_IVORY_MUTED, 2.0, true)

	# Draw mode buttons
	for b in _buttons:
		var id := String(b["id"])
		var center: Vector2 = b["center"]
		var r: float = float(b["r"])
		var accent: Color = b["accent"]
		var fill: Color = b["fill"]
		var lit := _is_button_lit(id)

		draw_circle(center, r, fill if lit else COL_BG)
		draw_arc(center, r, 0.0, TAU, 40, accent if lit else Color(accent.r, accent.g, accent.b, 0.52), 2.5 if lit else 1.6, true)

		if bool(b.get("toggle", false)) and lit:
			draw_arc(center, r - 4.5, 0.0, TAU, 32, Color(accent.r, accent.g, accent.b, 0.55), 1.5, true)

		if font != null:
			var label := String(b["label"])
			var sub := String(b.get("sub", ""))
			var fsize := 12 if r >= 36.0 else 10
			var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
			var y_off := (font.get_ascent(fsize) * 0.42) if sub.is_empty() else (font.get_ascent(fsize) * 0.10)
			var lpos := Vector2(center.x - sz.x * 0.5, center.y + y_off)
			draw_string(font, lpos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, COL_IVORY if lit else accent)

			if not sub.is_empty():
				var sub_sz := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8)
				var spos := Vector2(center.x - sub_sz.x * 0.5, center.y + 12.0)
				draw_string(font, spos, sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, COL_IVORY_MUTED)
