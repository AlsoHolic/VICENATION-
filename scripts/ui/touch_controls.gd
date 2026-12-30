class_name TouchControls
extends Control

## Multi-touch virtual joystick, camera drag zone, and mode-aware on-foot / driving
## overlay for VICE NATION (Solara Bay coastal editorial theme).
## Emits signals exclusively (single-owner wiring in scripts/main.gd).

signal jump_pressed()
signal crouch_pressed()
signal crouch_toggled(active: bool)
signal interact_pressed()
signal melee_pressed()
signal aim_toggled(active: bool)
signal shoot_changed(held: bool)
signal sprint_toggled(active: bool)
signal reload_pressed()
signal heal_pressed()
signal camera_mode_pressed()
signal lights_toggled()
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
const COL_SAGE := Color(0.498, 0.690, 0.549, 0.95)
const COL_SAGE_FILL := Color(0.498, 0.690, 0.549, 0.24)

const BASE_JOYSTICK_RADIUS: float = 58.0
const BASE_JOYSTICK_KNOB_RADIUS: float = 24.0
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
var _joy_radius: float = BASE_JOYSTICK_RADIUS
var _knob_radius: float = BASE_JOYSTICK_KNOB_RADIUS
var _ui_scale: float = 1.0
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


func sync_toggles(aim: bool, sprint: bool, crouch: bool) -> void:
	if aim_active == aim and sprint_active == sprint and crouch_active == crouch:
		return
	aim_active = aim
	sprint_active = sprint
	crouch_active = crouch
	queue_redraw()


func is_touch_active() -> bool:
	return GameState.touch_enabled or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func consume_look_delta() -> Vector2:
	var d := look_delta
	look_delta = Vector2.ZERO
	return d


func get_move_vector() -> Vector2:
	return move_vector


func get_buttons() -> Array[Dictionary]:
	return _buttons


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


func _get_safe_rect() -> Rect2:
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		vp = get_viewport_rect().size
	if vp.x < 10.0 or vp.y < 10.0:
		vp = Vector2(1280.0, 720.0)
	var full := Rect2(Vector2.ZERO, vp)
	var win_sz := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win_sz.x <= 0 or win_sz.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return full
	# Only inset when safe area is meaningfully smaller than window (notched/cutout phones).
	if safe.size.x >= win_sz.x and safe.size.y >= win_sz.y:
		return full
	var sx := vp.x / float(win_sz.x)
	var sy := vp.y / float(win_sz.y)
	var left := maxf(0.0, float(safe.position.x) * sx)
	var top := maxf(0.0, float(safe.position.y) * sy)
	var right := minf(vp.x, float(safe.end.x) * sx)
	var bottom := minf(vp.y, float(safe.end.y) * sy)
	if right - left < vp.x * 0.65 or bottom - top < vp.y * 0.65:
		return full
	return Rect2(left, top, right - left, bottom - top)


func _get_minimap_exclusion_rect() -> Rect2:
	var safe := _get_safe_rect()
	var map_sz := 168.0 * clampf(_ui_scale, 0.78, 1.0)
	return Rect2(safe.position.x + 8.0, safe.end.y - map_sz - 28.0, map_sz + 20.0, map_sz + 22.0)


func _get_default_joy_base() -> Vector2:
	var safe := _get_safe_rect()
	var map_rect := _get_minimap_exclusion_rect()
	var bx := map_rect.end.x + _joy_radius + 22.0
	var by := safe.end.y - _joy_radius - 34.0
	# On very compact screens keep joystick cleanly inside left 40% without hiding behind minimap.
	if bx + _joy_radius > safe.position.x + safe.size.x * 0.42:
		bx = clampf(safe.position.x + safe.size.x * 0.28, safe.position.x + _joy_radius + 8.0, safe.position.x + safe.size.x * 0.40)
	return Vector2(bx, by)


func _rebuild_layout() -> void:
	var safe := _get_safe_rect()
	var sw := safe.size.x
	var sh := safe.size.y
	_ui_scale = clampf(minf(sw / 1280.0, sh / 720.0), 0.70, 1.05)
	_joy_radius = BASE_JOYSTICK_RADIUS * _ui_scale
	_knob_radius = BASE_JOYSTICK_KNOB_RADIUS * _ui_scale

	if _joy_finger == -1:
		_joy_base = _get_default_joy_base()
		_joy_knob = _joy_base

	var s := _ui_scale
	var rx := safe.end.x
	var by := safe.end.y
	var lx := safe.position.x
	var map_rect := _get_minimap_exclusion_rect()
	var steer_y := by - 78.0 * s
	var steer_l_x := minf(map_rect.end.x + 48.0 * s, lx + sw * 0.30)
	var steer_r_x := steer_l_x + 86.0 * s
	# Keep steer_right clear of center telemetry band (which starts around center - 165*s on compact screens)
	var max_steer_r := lx + sw * 0.42 - 36.0 * s
	if steer_r_x > max_steer_r:
		steer_r_x = max_steer_r
		steer_l_x = maxf(map_rect.end.x + 32.0 * s, steer_r_x - 74.0 * s)

	_buttons.clear()
	if GameState.in_vehicle:
		_buttons = [
			{"id": "steer_left", "label": "<", "sub": "LEFT", "center": Vector2(steer_l_x, steer_y), "r": 36.0 * s, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
			{"id": "steer_right", "label": ">", "sub": "RIGHT", "center": Vector2(steer_r_x, steer_y), "r": 36.0 * s, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
			{"id": "gas", "label": "GAS", "sub": "", "center": Vector2(rx - 82.0 * s, by - 92.0 * s), "r": 42.0 * s, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "brake", "label": "BRAKE", "sub": "", "center": Vector2(rx - 184.0 * s, by - 82.0 * s), "r": 35.0 * s, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "handbrake", "label": "DRIFT", "sub": "", "center": Vector2(rx - 184.0 * s, by - 170.0 * s), "r": 30.0 * s, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
			{"id": "exit_car", "label": "EXIT", "sub": "CAR", "center": Vector2(rx - 82.0 * s, by - 198.0 * s), "r": 29.0 * s, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "radio", "label": "RADIO", "sub": "", "center": Vector2(rx - 172.0 * s, by - 252.0 * s), "r": 26.0 * s, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "horn", "label": "HORN", "sub": "", "center": Vector2(rx - 82.0 * s, by - 280.0 * s), "r": 26.0 * s, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
			{"id": "lights", "label": "LIGHTS", "sub": "", "center": Vector2(rx - 256.0 * s, by - 170.0 * s), "r": 25.0 * s, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
			{"id": "cam", "label": "CAM", "sub": "1P/3P", "center": Vector2(rx - 256.0 * s, by - 252.0 * s), "r": 25.0 * s, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
		]
	else:
		_buttons = [
			{"id": "shoot", "label": "SHOOT", "sub": "", "center": Vector2(rx - 96.0 * s, by - 108.0 * s), "r": 40.0 * s, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "aim", "label": "AIM", "sub": "TOG", "center": Vector2(rx - 192.0 * s, by - 134.0 * s), "r": 30.0 * s, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": true},
			{"id": "jump", "label": "JUMP", "sub": "", "center": Vector2(rx - 88.0 * s, by - 208.0 * s), "r": 30.0 * s, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "fight", "label": "FIGHT", "sub": "", "center": Vector2(rx - 186.0 * s, by - 56.0 * s), "r": 28.0 * s, "accent": COL_CORAL, "fill": COL_CORAL_FILL, "toggle": false},
			{"id": "crouch", "label": "CROUCH", "sub": "COVER", "center": Vector2(rx - 266.0 * s, by - 72.0 * s), "r": 26.0 * s, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": true},
			{"id": "run", "label": "RUN", "sub": "TOG", "center": Vector2(rx - 266.0 * s, by - 148.0 * s), "r": 26.0 * s, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": true},
			{"id": "use", "label": "USE", "sub": "CLIMB", "center": Vector2(rx - 178.0 * s, by - 220.0 * s), "r": 28.0 * s, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "enter_car", "label": "CAR", "sub": "ENTER", "center": Vector2(rx - 88.0 * s, by - 290.0 * s), "r": 26.0 * s, "accent": COL_AMBER, "fill": COL_AMBER_FILL, "toggle": false},
			{"id": "next_weapon", "label": "WPN", "sub": "NEXT", "center": Vector2(rx - 260.0 * s, by - 226.0 * s), "r": 25.0 * s, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
			{"id": "reload", "label": "RLD", "sub": "", "center": Vector2(rx - 332.0 * s, by - 148.0 * s), "r": 23.0 * s, "accent": COL_TEAL, "fill": COL_TEAL_FILL, "toggle": false},
			{"id": "heal", "label": "HEAL", "sub": "MED", "center": Vector2(rx - 332.0 * s, by - 72.0 * s), "r": 23.0 * s, "accent": COL_SAGE, "fill": COL_SAGE_FILL, "toggle": false},
			{"id": "cam", "label": "CAM", "sub": "1P/3P", "center": Vector2(rx - 332.0 * s, by - 226.0 * s), "r": 23.0 * s, "accent": COL_IVORY, "fill": COL_BG_ACTIVE, "toggle": false},
		]

	# Clamp every button strictly inside safe_rect.
	for i in range(_buttons.size()):
		var b: Dictionary = _buttons[i]
		var r: float = float(b["r"])
		var c: Vector2 = b["center"]
		c.x = clampf(c.x, safe.position.x + r + 6.0, safe.end.x - r - 6.0)
		c.y = clampf(c.y, safe.position.y + r + 6.0, safe.end.y - r - 6.0)
		b["center"] = c
		_buttons[i] = b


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
		# Allow desktop mouse interaction with virtual overlay (buttons, joystick, AND camera drag zone)
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if _hit_test_button(mb.position) != "" or _is_in_joystick_zone(mb.position) or _is_in_camera_zone(mb.position):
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


func _is_in_joystick_zone(pos: Vector2) -> bool:
	if GameState.in_vehicle:
		return false
	if _get_minimap_exclusion_rect().has_point(pos):
		return false
	var safe := _get_safe_rect()
	return pos.x >= safe.position.x and pos.x < safe.position.x + safe.size.x * 0.42 and pos.y > safe.position.y + safe.size.y * 0.36


func _is_in_camera_zone(pos: Vector2) -> bool:
	# Strictly disjoint from joystick zone and minimap exclusion rect.
	if _get_minimap_exclusion_rect().has_point(pos):
		return false
	if _is_in_joystick_zone(pos):
		return false
	var safe := _get_safe_rect()
	return pos.x >= safe.position.x + safe.size.x * 0.42 or (pos.y > safe.position.y + 64.0 and pos.y <= safe.position.y + safe.size.y * 0.36)


func _hit_test_button(pos: Vector2) -> String:
	for b in _buttons:
		var c: Vector2 = b["center"]
		var r: float = float(b["r"]) + 8.0 * _ui_scale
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
		var safe := _get_safe_rect()
		var map_rect := _get_minimap_exclusion_rect()
		_joy_finger = finger_id
		var clamped := pos
		clamped.x = clampf(clamped.x, map_rect.end.x + _joy_radius * 0.55, safe.position.x + safe.size.x * 0.38)
		clamped.y = clampf(clamped.y, safe.position.y + safe.size.y * 0.44, safe.end.y - _joy_radius - 10.0)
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
	if dist > _joy_radius:
		offset = offset * (_joy_radius / dist)
		_joy_knob = _joy_base + offset
	var norm := offset / maxf(_joy_radius, 1.0)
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
		"reload":
			reload_pressed.emit()
		"heal":
			heal_pressed.emit()
		"cam":
			camera_mode_pressed.emit()
		"lights":
			lights_toggled.emit()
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
		draw_circle(_joy_base, _joy_radius, COL_BG_ACTIVE if joy_active else COL_BG)
		draw_arc(_joy_base, _joy_radius, 0.0, TAU, 48, COL_AMBER if joy_active else COL_BORDER, 2.0, true)
		draw_arc(_joy_base, _joy_radius * 0.45, 0.0, TAU, 32, Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.12), 1.0, true)
		var dir_vecs: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
		for dir in dir_vecs:
			var p0 := _joy_base + dir * (_joy_radius - 10.0 * _ui_scale)
			var p1 := _joy_base + dir * (_joy_radius - 4.0 * _ui_scale)
			draw_line(p0, p1, Color(COL_IVORY.r, COL_IVORY.g, COL_IVORY.b, 0.35), 1.6, true)

		var knob_fill := Color(0.878, 0.643, 0.345, 0.42) if joy_active else Color(0.957, 0.937, 0.902, 0.18)
		draw_circle(_joy_knob, _knob_radius, knob_fill)
		draw_arc(_joy_knob, _knob_radius, 0.0, TAU, 32, COL_AMBER if joy_active else COL_IVORY_MUTED, 2.0, true)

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
			draw_arc(center, r - 4.5 * _ui_scale, 0.0, TAU, 32, Color(accent.r, accent.g, accent.b, 0.55), 1.5, true)

		if font != null:
			var label := String(b["label"])
			var sub := String(b.get("sub", ""))
			var fsize := maxi(9, int(round((12.0 if r >= 34.0 * _ui_scale else 10.0) * _ui_scale)))
			var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
			var y_off := (font.get_ascent(fsize) * 0.42) if sub.is_empty() else (font.get_ascent(fsize) * 0.08)
			var lpos := Vector2(center.x - sz.x * 0.5, center.y + y_off)
			draw_string(font, lpos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, COL_IVORY if lit else accent)

			if not sub.is_empty():
				var sub_fs := maxi(7, int(round(8.0 * _ui_scale)))
				var sub_sz := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fs)
				var spos := Vector2(center.x - sub_sz.x * 0.5, center.y + 11.5 * _ui_scale)
				draw_string(font, spos, sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fs, COL_IVORY_MUTED)
