extends CharacterBody3D

## Third-person player controller for VICE NATION — Solara Bay.
## Supports camera-relative locomotion (walk/sprint/crouch/cover/swim/climb),
## SpringArm3D orbit + right-shoulder aim camera, desktop & touch controls,
## melee & firearm combat via ProjectilePool, and seamless vehicle entry/exit.

const HumanRigScript = preload("res://scripts/player/human_rig.gd")

const WALK_SPEED: float = 5.2
const SPRINT_SPEED: float = 9.2
const CROUCH_SPEED: float = 2.6
const AIM_SPEED: float = 3.3
const SWIM_SPEED: float = 3.8
const SWIM_SPRINT_SPEED: float = 5.3
const JUMP_VELOCITY: float = 6.8
const GRAVITY: float = 20.0
const LOOK_SENSITIVITY: float = 0.0032
const TOUCH_LOOK_SENSITIVITY: float = 0.0046

const STAND_HEIGHT: float = 1.78
const CROUCH_HEIGHT: float = 1.14
const CAPSULE_RADIUS: float = 0.36

@onready var col_shape: CollisionShape3D = $CollisionShape3D
@onready var rig: HumanRigScript = $HumanRig
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var aim_light: SpotLight3D = $CameraPivot/AimLight
@onready var muzzle_light: OmniLight3D = $MuzzleFlashLight

@onready var climb_low_probe: RayCast3D = $ClimbLowProbe
@onready var climb_mid_probe: RayCast3D = $ClimbMidProbe
@onready var climb_high_probe: RayCast3D = $ClimbHighProbe
@onready var climb_down_probe: RayCast3D = $ClimbDownProbe
@onready var cover_probe_front: RayCast3D = $CoverProbeFront
@onready var cover_probe_high: RayCast3D = $CoverProbeHigh

# Camera state
var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.18
var _cam_recoil_pitch: float = 0.0
var _cam_shake: float = 0.0
var _target_fov: float = 68.0
var _target_spring_len: float = 4.2
var _target_shoulder_x: float = 0.24

# Movement & state flags
var _is_sprinting: bool = false
var _stamina_locked: bool = false
var _is_crouching: bool = false
var _is_in_cover: bool = false
var _is_swimming: bool = false
var _was_in_water: bool = false
var _swim_splash_cd: float = 0.0
var _coyote_timer: float = 0.0

# Mantle / climb state
var _is_climbing: bool = false
var _climb_t: float = 0.0
var _climb_start: Vector3 = Vector3.ZERO
var _climb_target: Vector3 = Vector3.ZERO

# Combat state
var _is_aiming: bool = false
var _fire_cd: float = 0.0
var _melee_anim_timer: float = 0.0
var _muzzle_flash_timer: float = 0.0
var _dead_timer: float = 0.0
var _semi_auto_shot_pending: bool = false
var _prev_attack_held: bool = false

# Touch / external control state
var _touch_move: Vector2 = Vector2.ZERO
var _touch_move_timer: float = 0.0
var _touch_sprint_held: bool = false
var _touch_aim_held: bool = false
var _touch_shoot_held: bool = false
var _jump_queued: bool = false

# Vehicle state
var _in_vehicle: bool = false
var _current_vehicle: Node = null
var _veh_enter_guard: bool = false
var _veh_exit_guard: bool = false

# Audio / prompt timers
var _step_timer: float = 0.0
var _prompt_timer: float = 0.0
var _prev_on_floor: bool = true
var _touch_crouch_synced: bool = false


func _ready() -> void:
	add_to_group("player")
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.25
	safe_margin = 0.04

	if spring_arm:
		spring_arm.add_excluded_object(get_rid())
	for probe in [climb_low_probe, climb_mid_probe, climb_high_probe, climb_down_probe, cover_probe_front, cover_probe_high]:
		if probe:
			probe.add_exception(self)

	_cam_yaw = rotation.y
	if GameState:
		GameState.player_ref = self
		var start_p := GameState.player_pos
		var gh := CityData.get_drive_height(start_p.x, start_p.z)
		if is_equal_approx(start_p.y, 0.0) or start_p.y < gh - 0.5:
			start_p.y = maxf(gh, CityData.WATER_Y + 0.05)
		global_position = start_p
		rotation.y = GameState.player_yaw
		_cam_yaw = GameState.player_yaw

		if not GameState.protagonist_changed.is_connected(_on_appearance_dirty):
			GameState.protagonist_changed.connect(_on_appearance_dirty)
		if not GameState.outfit_changed.is_connected(_on_appearance_dirty):
			GameState.outfit_changed.connect(_on_appearance_dirty)
		if not GameState.appearance_changed.is_connected(_on_appearance_pair_dirty):
			GameState.appearance_changed.connect(_on_appearance_pair_dirty)
		if not GameState.armor_changed.is_connected(_on_armor_changed):
			GameState.armor_changed.connect(_on_armor_changed)
		if not GameState.weapon_changed.is_connected(_on_weapon_changed):
			GameState.weapon_changed.connect(_on_weapon_changed)
		if not GameState.player_wasted.is_connected(_on_player_wasted):
			GameState.player_wasted.connect(_on_player_wasted)
		if not GameState.game_mode_changed.is_connected(_on_game_mode_changed):
			GameState.game_mode_changed.connect(_on_game_mode_changed)

	_sync_character_rig()


func get_camera() -> Camera3D:
	return camera


func activate_camera() -> void:
	if camera:
		camera.make_current()


func add_look_delta(dx: float, dy: float) -> void:
	var sens := TOUCH_LOOK_SENSITIVITY if (GameState and GameState.touch_enabled) else LOOK_SENSITIVITY
	_cam_yaw = wrapf(_cam_yaw - dx * sens, -PI, PI)
	_cam_pitch = clampf(_cam_pitch - dy * sens, deg_to_rad(-65.0), deg_to_rad(52.0))


func set_touch_move(vec: Vector2) -> void:
	_touch_move = vec.limit_length(1.0)
	_touch_move_timer = 0.25


func trigger_jump() -> void:
	_jump_queued = true


func trigger_crouch() -> void:
	if _in_vehicle or _is_swimming or _is_climbing or (GameState and GameState.is_dead):
		return
	if _is_crouching:
		if _has_headroom_to_stand():
			_is_crouching = false
			_is_in_cover = false
	else:
		_is_crouching = true
		if cover_probe_front:
			cover_probe_front.force_raycast_update()
			_is_in_cover = cover_probe_front.is_colliding()


func trigger_melee() -> void:
	if _in_vehicle or _is_climbing or (GameState and GameState.is_dead):
		return
	_perform_melee()


func trigger_shoot(held: bool) -> void:
	var was_held := _touch_shoot_held
	_touch_shoot_held = held
	if held and not was_held:
		_semi_auto_shot_pending = true


func trigger_aim(held: bool) -> void:
	_touch_aim_held = held


func trigger_sprint(held: bool) -> void:
	_touch_sprint_held = held


func trigger_interact() -> void:
	if GameState and (GameState.in_menu or GameState.is_paused or GameState.is_dead):
		return
	_do_interact()


func trigger_heal() -> void:
	if GameState and (GameState.in_menu or GameState.is_paused or GameState.is_dead):
		return
	var ss := get_tree().get_first_node_in_group("shop_system") if get_tree() else null
	if ss == null or not ss.has_method("use_inventory_item"):
		return
	if int(GameState.inventory.get("medkit", 0)) > 0:
		ss.call("use_inventory_item", "medkit")
	elif int(GameState.inventory.get("snacks", 0)) > 0:
		ss.call("use_inventory_item", "snacks")
	elif GameState:
		GameState.notify("No Healing Items", "Visit Coral Market for Medkits", "info")


func take_damage(amount: float, hit_dir: Vector3 = Vector3.BACK) -> void:
	if amount <= 0.0 or (GameState and GameState.is_dead):
		return
	var final_dmg := amount * (0.65 if _is_in_cover else 1.0)
	if GameState:
		GameState.damage_player(final_dmg)
	if rig:
		var local_dir := global_transform.basis.inverse() * (hit_dir.normalized() if hit_dir.length_squared() > 0.001 else Vector3.BACK)
		rig.trigger_hit_react(local_dir)
	_cam_shake = clampf(_cam_shake + 0.16, 0.0, 0.35)


func respawn(pos: Vector3 = CityData.SPAWN_POS) -> void:
	var gh := CityData.get_drive_height(pos.x, pos.z)
	global_position = Vector3(pos.x, maxf(pos.y, gh + 0.05), pos.z)
	velocity = Vector3.ZERO
	_is_climbing = false
	_is_crouching = false
	_is_in_cover = false
	_is_swimming = false
	_is_aiming = false
	_dead_timer = 0.0
	_cam_yaw = rotation.y
	if col_shape:
		col_shape.disabled = false
	if GameState:
		GameState.is_aiming = false
		GameState.heal_player(GameState.max_health)
		GameState.stamina = GameState.max_stamina
		GameState.stamina_changed.emit(GameState.stamina, GameState.max_stamina)
	if rig:
		rig.visible = true
		rig.set_head_visible(GameState == null or GameState.camera_mode != "first_person")
		rig.reset_pose()


func enter_vehicle(veh: Node) -> void:
	if veh == null or not is_instance_valid(veh):
		return
	if _in_vehicle and _current_vehicle == veh:
		return
	if _veh_enter_guard:
		return
	_veh_enter_guard = true

	_in_vehicle = true
	_current_vehicle = veh
	_is_aiming = false
	_is_crouching = false
	_is_in_cover = false
	_is_climbing = false
	_is_swimming = false
	_touch_shoot_held = false
	velocity = Vector3.ZERO

	if col_shape:
		col_shape.disabled = true
	if spring_arm and veh is CollisionObject3D:
		spring_arm.add_excluded_object((veh as CollisionObject3D).get_rid())

	var vtype := String(veh.get("vehicle_type")) if veh.get("vehicle_type") != null else ""
	var open_seat := (vtype == "bike" or vtype == "boat")
	if rig:
		rig.visible = open_seat
		if open_seat:
			rig.set_weapon_visual("fists")
			rig.update_pose(0.02, "drive", 0.0, 0.0, "fists")

	if GameState:
		GameState.is_aiming = false
		GameState.enter_vehicle_state(veh)

	if veh.has_method("enter_driver"):
		var drv: Variant = veh.get("driver")
		if drv != self:
			veh.call("enter_driver", self)

	_veh_enter_guard = false


func exit_vehicle() -> void:
	if not _in_vehicle:
		return
	if _veh_exit_guard:
		return
	_veh_exit_guard = true

	var veh := _current_vehicle
	_in_vehicle = false
	_current_vehicle = null
	if spring_arm and is_instance_valid(veh) and veh is CollisionObject3D:
		spring_arm.remove_excluded_object((veh as CollisionObject3D).get_rid())

	if is_instance_valid(veh) and veh.has_method("exit_driver"):
		var drv: Variant = veh.get("driver")
		if drv == self:
			veh.call("exit_driver")

	var exit_pos := global_position
	if is_instance_valid(veh) and veh is Node3D:
		var v3d := veh as Node3D
		var left_cand := v3d.global_position - v3d.global_transform.basis.x * 2.1
		var right_cand := v3d.global_position + v3d.global_transform.basis.x * 2.1
		var back_cand := v3d.global_position + v3d.global_transform.basis.z * 2.8
		var chosen := left_cand
		if CityData.is_water(left_cand.x, left_cand.z) and not CityData.is_water(right_cand.x, right_cand.z):
			chosen = right_cand
		elif _has_blocking_wall(left_cand, veh) and not _has_blocking_wall(right_cand, veh):
			chosen = right_cand
		elif _has_blocking_wall(left_cand, veh) and _has_blocking_wall(right_cand, veh):
			chosen = back_cand
		var gy := CityData.get_drive_height(chosen.x, chosen.z)
		if CityData.is_water(chosen.x, chosen.z):
			chosen.y = maxf(gy, CityData.WATER_Y - 0.35)
		else:
			chosen.y = gy + 0.08
		exit_pos = chosen

	global_position = exit_pos
	velocity = Vector3.ZERO
	if col_shape:
		col_shape.disabled = false
	if rig:
		rig.visible = true
		rig.position = Vector3.ZERO
		rig.rotation = Vector3.ZERO
		rig.set_head_visible(GameState == null or GameState.camera_mode != "first_person")
		rig.set_weapon_visual(GameState.active_weapon if GameState else "fists")
		rig.reset_pose()

	if GameState:
		GameState.exit_vehicle_state()

	_veh_exit_guard = false


func _unhandled_input(event: InputEvent) -> void:
	if GameState and (GameState.in_menu or GameState.is_paused):
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_V and GameState:
			var next_mode := GameState.toggle_camera_mode()
			GameState.notify("Camera", "First Person" if next_mode == "first_person" else "Third Person", "info")
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if GameState and not GameState.touch_enabled and not GameState.in_interior:
				if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
					get_viewport().set_input_as_handled()
					return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			add_look_delta(mm.relative.x, mm.relative.y)


func _physics_process(delta: float) -> void:
	if GameState and (GameState.in_menu or GameState.is_paused):
		return

	var safe_dt := clampf(delta, 0.001, 0.05)
	_fire_cd = maxf(0.0, _fire_cd - safe_dt)
	_melee_anim_timer = maxf(0.0, _melee_anim_timer - safe_dt)
	_cam_recoil_pitch = lerpf(_cam_recoil_pitch, 0.0, clampf(safe_dt * 10.0, 0.0, 1.0))
	_cam_shake = maxf(0.0, _cam_shake - safe_dt * 1.4)

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= safe_dt
		if muzzle_light:
			if _muzzle_flash_timer <= 0.0:
				muzzle_light.visible = false
				muzzle_light.light_energy = 0.0
			else:
				muzzle_light.light_energy = 2.8 * (_muzzle_flash_timer / 0.06)

	# Decay external touch_move timer so released touch doesn't stick if caller stopped calling
	if _touch_move_timer > 0.0:
		_touch_move_timer -= safe_dt
		if _touch_move_timer <= 0.0:
			_touch_move = Vector2.ZERO

	# Pull fallback look delta from TouchControls if present and unread
	_pull_touch_overlay_fallback()

	# Handle dead state
	if GameState and GameState.is_dead:
		_dead_timer += safe_dt
		velocity = Vector3.ZERO
		if rig:
			rig.update_pose(safe_dt, "dead", 0.0, 0.0, GameState.active_weapon)
		_update_camera(safe_dt)
		if _dead_timer >= 3.2 and not _in_vehicle:
			var fee := mini(GameState.money, 250)
			if fee > 0:
				GameState.spend_money(fee)
			GameState.notify("Hospital Release", "Treated at Solara General (-$%d)" % fee if fee > 0 else "Treated at Solara General", "warning")
			respawn(CityData.SPAWN_POS)
		return

	# Vehicle exit / driving sync
	if Input.is_action_just_pressed("enter_vehicle"):
		_try_toggle_vehicle()

	if _in_vehicle:
		_tick_in_vehicle(safe_dt)
		_update_camera(safe_dt)
		return

	# On-foot input reading
	if Input.is_action_just_pressed("jump"):
		_jump_queued = true
	if Input.is_action_just_pressed("crouch"):
		trigger_crouch()
	if Input.is_action_just_pressed("cover"):
		_toggle_cover()
	if Input.is_action_just_pressed("interact"):
		trigger_interact()
	if Input.is_action_just_pressed("weapon_next") and GameState:
		GameState.cycle_weapon()
	if Input.is_action_just_pressed("reload"):
		_try_reload()

	# Block emulated mouse clicks from firing when TouchControls overlay owns touch input.
	var allow_desktop_fire := not (GameState and GameState.touch_enabled)
	var attack_held := (allow_desktop_fire and Input.is_action_pressed("attack")) or _touch_shoot_held
	if attack_held and not _prev_attack_held:
		_semi_auto_shot_pending = true
	_prev_attack_held = attack_held

	var want_aim := ((allow_desktop_fire and Input.is_action_pressed("aim")) or _touch_aim_held) and not _is_swimming and not _is_climbing
	if GameState and GameState.active_weapon == "fists":
		want_aim = false
	_is_aiming = want_aim
	if GameState:
		GameState.is_aiming = _is_aiming

	# Update mantle / climbing state
	if _is_climbing:
		_tick_climbing(safe_dt)
		_update_camera(safe_dt)
		_update_aim_light()
		return

	# Handle queued jump -> try ledge mantle first (< 2.6m), else jump
	var jumped_now := false
	if _jump_queued:
		_jump_queued = false
		if not _is_crouching and _try_mantle():
			_update_camera(safe_dt)
			return
		elif _is_swimming:
			velocity.y = 4.2
			jumped_now = true
		elif is_on_floor() or _coyote_timer > 0.0:
			if _is_crouching:
				trigger_crouch()
			if not _is_crouching:
				velocity.y = JUMP_VELOCITY
				_coyote_timer = 0.0
				jumped_now = true
				if ProcAssets:
					ProcAssets.play_sfx("jump", global_position, -4.0)

	# Compute movement wish vector relative to camera yaw
	var raw_move := _read_move_input()
	var move_mag := minf(1.0, raw_move.length())
	var fwd := Vector3(-sin(_cam_yaw), 0.0, -cos(_cam_yaw))
	var right := Vector3(cos(_cam_yaw), 0.0, -sin(_cam_yaw))
	var wish_dir := fwd * (-raw_move.y) + right * raw_move.x
	if wish_dir.length_squared() > 0.0001:
		wish_dir = wish_dir.normalized()
	else:
		wish_dir = Vector3.ZERO

	# Detect water / swimming
	var ground_h := CityData.get_drive_height(global_position.x, global_position.z)
	var in_water_zone := (not GameState or not GameState.in_interior) and CityData.is_water(global_position.x, global_position.z)
	if in_water_zone and (global_position.y <= CityData.WATER_Y - 0.12 or ground_h < CityData.WATER_Y - 0.38):
		if not _is_swimming and global_position.y <= CityData.WATER_Y + 0.15:
			_is_swimming = true
			_is_crouching = false
			_is_in_cover = false
			_is_aiming = false
			if not _was_in_water and ProcAssets:
				ProcAssets.play_sfx("splash", global_position, -2.0)
	elif not in_water_zone or ground_h >= CityData.WATER_Y - 0.25:
		_is_swimming = false
	_was_in_water = _is_swimming

	# Sprint & stamina
	var want_sprint := (Input.is_action_pressed("sprint") or _touch_sprint_held) and move_mag > 0.25 and not _is_crouching and not _is_aiming
	if GameState:
		if _stamina_locked and GameState.stamina >= 20.0:
			_stamina_locked = false
		if want_sprint and not _stamina_locked and GameState.stamina > 0.5:
			_is_sprinting = GameState.consume_stamina(18.0 * safe_dt)
			if not _is_sprinting:
				_stamina_locked = true
		else:
			_is_sprinting = false
			var regen_rate := 24.0 if move_mag < 0.1 else 12.5
			GameState.regen_stamina(regen_rate * safe_dt)
	else:
		_is_sprinting = want_sprint

	# Cover probe updates
	if _is_crouching and cover_probe_front:
		cover_probe_front.force_raycast_update()
		if _is_in_cover and not cover_probe_front.is_colliding():
			_is_in_cover = false
	else:
		_is_in_cover = false

	# Speed selection
	var target_speed := 0.0
	if move_mag > 0.05:
		if _is_swimming:
			target_speed = (SWIM_SPRINT_SPEED if _is_sprinting else SWIM_SPEED) * move_mag
		elif _is_crouching:
			target_speed = CROUCH_SPEED * move_mag
		elif _is_aiming:
			target_speed = AIM_SPEED * move_mag
		elif _is_sprinting:
			target_speed = SPRINT_SPEED
		else:
			target_speed = WALK_SPEED * move_mag

	var accel := 6.5 if _is_swimming else (14.0 if is_on_floor() else 5.5)
	var target_vel_xz := wish_dir * target_speed
	velocity.x = lerpf(velocity.x, target_vel_xz.x, clampf(safe_dt * accel, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, target_vel_xz.z, clampf(safe_dt * accel, 0.0, 1.0))

	# Vertical buoyancy or gravity
	if _is_swimming:
		var float_y := CityData.WATER_Y - 0.35
		if not jumped_now:
			velocity.y = lerpf(velocity.y, (float_y - global_position.y) * 6.5, clampf(safe_dt * 8.0, 0.0, 1.0))
		_swim_splash_cd -= safe_dt
		if move_mag > 0.25 and _swim_splash_cd <= 0.0:
			_swim_splash_cd = 0.65
			if ProcAssets:
				ProcAssets.play_sfx("splash", global_position, -7.0)
	else:
		if is_on_floor():
			_coyote_timer = 0.12
			if velocity.y < 0.0 and not jumped_now:
				velocity.y = -0.25
		else:
			_coyote_timer = maxf(0.0, _coyote_timer - safe_dt)
			velocity.y -= GRAVITY * safe_dt

	# Smoothly adjust collision capsule height for stand vs crouch
	_update_capsule_shape(safe_dt)

	# Facing direction: aim/shoot faces camera yaw; normal movement faces wish_dir
	var is_firing_now := _handle_combat(safe_dt, attack_held)
	var target_yaw := rotation.y
	if _is_aiming or is_firing_now or _melee_anim_timer > 0.0:
		target_yaw = _cam_yaw
	elif wish_dir.length_squared() > 0.01:
		target_yaw = atan2(-wish_dir.x, -wish_dir.z)

	var turn_rate := 16.0 if (_is_aiming or is_firing_now) else 11.5
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(safe_dt * turn_rate, 0.0, 1.0))

	# Keep within world bounds outdoors
	var bound := CityData.WORLD_HALF - 4.0
	if not GameState or not GameState.in_interior:
		global_position.x = clampf(global_position.x, -bound, bound)
		global_position.z = clampf(global_position.z, -bound, bound)

	move_and_slide()

	# Landing SFX & surface-matched footsteps
	var on_floor_now := is_on_floor()
	if on_floor_now and not _prev_on_floor and not _is_swimming and ProcAssets:
		ProcAssets.play_sfx("land", global_position, -4.5)
	_prev_on_floor = on_floor_now
	_tick_footsteps(safe_dt, on_floor_now)

	# Safety floor rescue if test scene lacks terrain StaticBody3D
	if not GameState or not GameState.in_interior:
		var safe_gh := CityData.get_drive_height(global_position.x, global_position.z)
		if not _is_swimming and not is_on_floor() and global_position.y < safe_gh - 0.15 and velocity.y <= 0.0:
			global_position.y = safe_gh
			velocity.y = 0.0

	# Sync toggle state back to TouchControls if active
	var tc_sync := get_tree().get_first_node_in_group("touch_controls")
	if tc_sync != null and tc_sync.has_method("sync_toggles"):
		tc_sync.call("sync_toggles", _is_aiming, _is_sprinting, _is_crouching)

	# Update procedural HumanRig pose
	_update_rig_animation(safe_dt, is_firing_now)
	_update_camera(safe_dt)
	_update_aim_light()
	_update_context_prompt(safe_dt)


func _tick_footsteps(dt: float, on_floor_now: bool) -> void:
	if not on_floor_now or _is_swimming or _in_vehicle or _is_climbing or not ProcAssets:
		_step_timer = 0.12
		return
	var hspd := Vector2(velocity.x, velocity.z).length()
	if hspd < 0.75:
		_step_timer = 0.12
		return
	var interval := 0.28 if _is_sprinting else (0.56 if _is_crouching else 0.41)
	_step_timer -= dt
	if _step_timer <= 0.0:
		_step_timer = interval
		var surf := "concrete"
		if GameState and GameState.in_interior:
			surf = "concrete"
		elif CityData.BOARDWALK_RECT.has_point(Vector2(global_position.x, global_position.z)) or CityData.OCEAN_PIER_RECT.has_point(Vector2(global_position.x, global_position.z)):
			surf = "wood"
		else:
			var stype := CityData.get_surface_type(global_position.x, global_position.z)
			if stype == "sand":
				surf = "sand"
			elif stype == "grass" or stype == "swamp":
				surf = "grass"
			elif stype == "water":
				surf = "water"
		ProcAssets.play_sfx("footstep_" + surf, global_position, -7.5 if _is_crouching else -3.5)


func _read_move_input() -> Vector2:
	var v := Vector2.ZERO
	v.x = Input.get_axis("move_left", "move_right")
	v.y = Input.get_axis("move_forward", "move_back")
	if v.length_squared() < 0.01:
		if _touch_move.length_squared() > 0.01:
			v = _touch_move
		else:
			var tc := get_tree().get_first_node_in_group("touch_controls")
			if tc and tc.get("move_vector") is Vector2:
				v = tc.get("move_vector")
	return v.limit_length(1.0)


func _pull_touch_overlay_fallback() -> void:
	if not GameState or not GameState.touch_enabled:
		return
	var tc := get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		return
	if tc.has_method("consume_look_delta"):
		var ld: Vector2 = tc.call("consume_look_delta")
		if ld.length_squared() > 0.0001:
			add_look_delta(ld.x, ld.y)


func _update_capsule_shape(dt: float) -> void:
	if not col_shape or not (col_shape.shape is CapsuleShape3D):
		return
	var cap := col_shape.shape as CapsuleShape3D
	var tgt_h := CROUCH_HEIGHT if (_is_crouching or _is_swimming) else STAND_HEIGHT
	cap.height = lerpf(cap.height, tgt_h, clampf(dt * 12.0, 0.0, 1.0))
	col_shape.position.y = cap.height * 0.5


func _has_headroom_to_stand() -> bool:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return true
	var from := global_position + Vector3(0.0, CROUCH_HEIGHT * 0.5, 0.0)
	var to := global_position + Vector3(0.0, STAND_HEIGHT + 0.06, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collide_with_areas = false
	q.exclude = [get_rid()]
	return space.intersect_ray(q).is_empty()


func _has_blocking_wall(world_pos: Vector3, extra_exclude: Node = null) -> bool:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return false
	var from := global_position + Vector3(0.0, 0.9, 0.0)
	var to := world_pos + Vector3(0.0, 0.9, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collide_with_areas = false
	var excl: Array[RID] = [get_rid()]
	if is_instance_valid(extra_exclude) and extra_exclude is CollisionObject3D:
		excl.append((extra_exclude as CollisionObject3D).get_rid())
	q.exclude = excl
	return not space.intersect_ray(q).is_empty()


func _try_mantle() -> bool:
	if not climb_low_probe or not climb_mid_probe or not climb_high_probe or not climb_down_probe:
		return false
	climb_low_probe.force_raycast_update()
	climb_mid_probe.force_raycast_update()
	climb_high_probe.force_raycast_update()
	climb_down_probe.force_raycast_update()

	if not (climb_low_probe.is_colliding() or climb_mid_probe.is_colliding()):
		return false
	if climb_high_probe.is_colliding():
		return false
	if not climb_down_probe.is_colliding():
		return false

	var hit_pt := climb_down_probe.get_collision_point()
	var hit_n := climb_down_probe.get_collision_normal()
	var h_diff := hit_pt.y - global_position.y
	if hit_n.y < 0.65 or h_diff < 0.42 or h_diff > 2.60:
		return false

	_is_climbing = true
	_is_swimming = false
	_is_crouching = false
	_is_in_cover = false
	_climb_t = 0.0
	_climb_start = global_position
	_climb_target = Vector3(hit_pt.x, hit_pt.y + 0.04, hit_pt.z)
	velocity = Vector3.ZERO
	if ProcAssets:
		ProcAssets.play_sfx("melee", global_position, -6.0)
	return true


func _tick_climbing(dt: float) -> void:
	_climb_t += dt / 0.36
	var u := clampf(_climb_t, 0.0, 1.0)
	var vert_u := smoothstep(0.0, 0.72, u)
	var horiz_u := smoothstep(0.28, 1.0, u)
	global_position = Vector3(
		lerpf(_climb_start.x, _climb_target.x, horiz_u),
		lerpf(_climb_start.y, _climb_target.y, vert_u),
		lerpf(_climb_start.z, _climb_target.z, horiz_u)
	)
	if rig:
		rig.update_pose(dt, "climb", 1.0, 0.0, GameState.active_weapon if GameState else "fists")
	if _climb_t >= 1.0:
		_is_climbing = false
		global_position = _climb_target
		velocity = Vector3.ZERO


func _toggle_cover() -> void:
	if _is_swimming or _is_climbing:
		return
	if _is_in_cover:
		_is_in_cover = false
		if _has_headroom_to_stand():
			_is_crouching = false
		return
	if cover_probe_front:
		cover_probe_front.force_raycast_update()
		if cover_probe_front.is_colliding():
			_is_crouching = true
			_is_in_cover = true


func _handle_combat(dt: float, attack_held: bool) -> bool:
	var weapon_id := GameState.active_weapon if GameState else "fists"
	var spec: Dictionary = CityData.WEAPONS.get(weapon_id, CityData.WEAPONS["fists"])
	var is_melee := bool(spec.get("is_melee", weapon_id == "fists"))
	var is_auto := bool(spec.get("automatic", false))

	var wants_fire := false
	if is_auto or _touch_shoot_held:
		wants_fire = attack_held
	else:
		wants_fire = _semi_auto_shot_pending
	_semi_auto_shot_pending = false

	if not wants_fire or _fire_cd > 0.0:
		return false

	if is_melee:
		_perform_melee()
		return true

	# Check ammo
	if GameState and not GameState.consume_ammo(weapon_id, 1):
		_fire_cd = 0.25
		if ProcAssets:
			ProcAssets.play_sfx("ui_click", global_position, -2.0)
		GameState.notify("Out of Ammo", "Switch weapons [Q] or buy ammo at Bayside Armory", "warning")
		return false

	var fire_rate := float(spec.get("fire_rate", 0.24))
	var dmg := float(spec.get("damage", 24.0))
	var range_m := float(spec.get("range", 65.0))
	var spread := float(spec.get("spread", 0.02))
	var pellets := maxi(1, int(spec.get("pellets", 1)))
	_fire_cd = fire_rate

	# Snap facing yaw immediately when firing so muzzle points toward aim
	rotation.y = _cam_yaw
	var aim_point := _compute_aim_target_point(range_m)
	var muzzle_pos: Vector3 = rig.get_muzzle_world_position() if rig else (global_position + Vector3(0.0, 1.42, 0.0))
	var base_dir: Vector3 = (aim_point - muzzle_pos).normalized()
	if base_dir.length_squared() < 0.001:
		base_dir = -camera.global_transform.basis.z if camera else -global_transform.basis.z

	var pool := get_tree().get_first_node_in_group("projectile_pool")
	for _i in range(pellets):
		var shot_dir := _apply_spread(base_dir, spread)
		if pool and pool.has_method("fire_projectile"):
			pool.call("fire_projectile", muzzle_pos, shot_dir, 145.0, dmg, "player", range_m)
		else:
			_fallback_raycast_shot(muzzle_pos, shot_dir, dmg, range_m)
		if GameState:
			GameState.combat_shot_fired.emit(muzzle_pos, shot_dir, weapon_id, "player")

	if ProcAssets:
		ProcAssets.play_sfx(weapon_id, muzzle_pos, 0.0)
	if rig:
		rig.trigger_recoil(1.15 if weapon_id == "shotgun" else 0.75)

	if muzzle_light:
		muzzle_light.global_position = muzzle_pos
		muzzle_light.visible = true
		muzzle_light.light_energy = 2.8
		_muzzle_flash_timer = 0.06

	_cam_recoil_pitch = clampf(_cam_recoil_pitch + (0.045 if weapon_id == "shotgun" else 0.016), 0.0, 0.14)
	_cam_shake = clampf(_cam_shake + (0.10 if weapon_id == "shotgun" else 0.04), 0.0, 0.25)
	return true


func _perform_melee() -> void:
	var spec: Dictionary = CityData.WEAPONS["fists"]
	_fire_cd = float(spec.get("fire_rate", 0.42))
	_melee_anim_timer = 0.34
	var dmg := float(spec.get("damage", 22.0))
	var reach := float(spec.get("range", 2.1))
	rotation.y = _cam_yaw

	if rig:
		rig.trigger_melee()
	if ProcAssets:
		ProcAssets.play_sfx("melee", global_position, 0.0)

	var fwd := -global_transform.basis.z
	var origin := global_position + Vector3(0.0, 1.0, 0.0)
	var hit_any := false

	for npc_var in get_tree().get_nodes_in_group("npcs"):
		if not is_instance_valid(npc_var) or not (npc_var is Node3D):
			continue
		var npc := npc_var as Node3D
		if npc == self or not npc.visible or npc.get("is_dead") == true:
			continue
		var to_npc := npc.global_position - global_position
		to_npc.y = 0.0
		var dist := to_npc.length()
		if dist <= reach:
			var dir_n := to_npc.normalized() if dist > 0.01 else fwd
			if dir_n.dot(fwd) >= 0.15 or dist < 0.85:
				if npc.has_method("take_damage"):
					npc.call("take_damage", dmg, fwd)
					hit_any = true

	if hit_any and ProcAssets:
		ProcAssets.play_sfx("hit", origin + fwd * 0.8, 0.0)


func _compute_aim_target_point(max_range: float) -> Vector3:
	if not camera or not camera.is_inside_tree():
		return global_position + Vector3(0.0, 1.4, 0.0) - global_transform.basis.z * max_range
	var cam_pos := camera.global_position
	var cam_fwd := -camera.global_transform.basis.z
	var ray_end := cam_pos + cam_fwd * max_range
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(cam_pos + cam_fwd * 1.2, ray_end)
		q.collide_with_areas = false
		q.exclude = [get_rid()]
		var res := space.intersect_ray(q)
		if not res.is_empty():
			return res.get("position", ray_end)
	return ray_end


func _apply_spread(dir: Vector3, spread: float) -> Vector3:
	if spread <= 0.0001:
		return dir
	var jitter := Vector3(
		randf_range(-spread, spread),
		randf_range(-spread, spread),
		randf_range(-spread, spread)
	)
	return (dir + jitter).normalized()


func _fallback_raycast_shot(origin: Vector3, dir: Vector3, dmg: float, max_range: float) -> void:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_range)
	q.collide_with_areas = false
	q.exclude = [get_rid()]
	var res := space.intersect_ray(q)
	if res.is_empty():
		return
	var col: Variant = res.get("collider", null)
	if col is Object and (col as Object).has_method("take_damage"):
		(col as Object).call("take_damage", dmg, dir)


func _try_reload() -> void:
	if not GameState or GameState.active_weapon == "fists":
		return
	var wid := GameState.active_weapon
	var reserve := int(GameState.ammo_by_weapon.get(wid, 0))
	var spec: Dictionary = CityData.WEAPONS.get(wid, {})
	var mag_size := int(spec.get("mag_size", 30 if wid in ["smg", "rifle"] else (6 if wid == "shotgun" else 12)))
	var cur_mag := int(GameState.mag_ammo_by_weapon.get(wid, 0))
	var needed := mag_size - cur_mag
	if needed <= 0 or reserve <= 0:
		if ProcAssets:
			ProcAssets.play_sfx("ui_click", global_position, -3.0)
		return
	var loaded := mini(needed, reserve)
	GameState.mag_ammo_by_weapon[wid] = cur_mag + loaded
	if ProcAssets:
		ProcAssets.play_sfx("reload", global_position, -1.0)
	if rig:
		rig.play_one_shot_action("interact", 0.35)
	GameState.notify("Reloaded", "%s (%d/%d)" % [String(spec.get("name", wid.capitalize())), cur_mag + loaded, reserve], "info")


func _try_toggle_vehicle() -> void:
	if _in_vehicle:
		exit_vehicle()
		return

	var best: Node3D = null
	var best_d := 4.4
	var candidates: Array = []
	candidates.append_array(get_tree().get_nodes_in_group("vehicles"))
	candidates.append_array(get_tree().get_nodes_in_group("boats"))

	for v in candidates:
		if not is_instance_valid(v) or not (v is Node3D):
			continue
		var v3d := v as Node3D
		if not v3d.visible:
			continue
		if v3d.get("is_disabled") == true:
			continue
		var d := global_position.distance_to(v3d.global_position)
		if d < best_d:
			best_d = d
			best = v3d

	if best != null:
		enter_vehicle(best)


func _tick_in_vehicle(dt: float) -> void:
	if not is_instance_valid(_current_vehicle) or not (_current_vehicle is Node3D):
		exit_vehicle()
		return
	var v3d := _current_vehicle as Node3D
	global_position = v3d.global_position
	rotation.y = v3d.rotation.y
	if rig and rig.visible:
		if _current_vehicle.has_method("get_seat_global_transform"):
			var seat_xf: Transform3D = _current_vehicle.call("get_seat_global_transform")
			rig.global_transform = seat_xf
		else:
			var seat_offset := Vector3(0.0, 0.35, 0.15)
			if _current_vehicle.get("vehicle_type") == "boat":
				seat_offset = Vector3(0.0, 0.42, 0.25)
			rig.position = seat_offset
			rig.basis = Basis.IDENTITY
		rig.set_head_visible(GameState == null or GameState.camera_mode != "first_person")
		rig.update_pose(dt, "drive", 0.0, 0.0, "fists")


func _do_interact() -> void:
	var interiors := get_tree().get_first_node_in_group("interiors_manager")
	if interiors:
		if GameState and GameState.in_interior:
			if interiors.has_method("interact_or_exit"):
				if interiors.call("interact_or_exit", self):
					return
			if interiors.has_method("exit_interior"):
				interiors.call("exit_interior", self)
				return
		elif interiors.has_method("get_nearest_portal"):
			var portal: Variant = interiors.call("get_nearest_portal", global_position)
			if portal is Dictionary and not (portal as Dictionary).is_empty():
				var sid := String((portal as Dictionary).get("shop_id", ""))
				if not sid.is_empty() and interiors.has_method("enter_shop_door"):
					interiors.call("enter_shop_door", sid, self)
					return

	# Direct storefront fallback via CityData.SHOPS
	var nearest_shop := _find_nearest_shop(4.2)
	if not nearest_shop.is_empty() and GameState:
		GameState.open_shop(String(nearest_shop["id"]))
		return

	# If near a vehicle, enter it as convenient fallback
	_try_toggle_vehicle()


func _find_nearest_shop(max_dist: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d := max_dist
	for s in CityData.SHOPS:
		var sp := Vector3(float(s["x"]), 0.0, float(s["z"]))
		var d := Vector2(global_position.x - sp.x, global_position.z - sp.z).length()
		if d < best_d:
			best_d = d
			best = s
	return best


func _update_context_prompt(dt: float) -> void:
	_prompt_timer += dt
	if _prompt_timer < 0.2 or not GameState:
		return
	_prompt_timer = 0.0
	if _in_vehicle:
		GameState.set_prompt("[F] Exit Vehicle", "exit_vehicle")
		return

	var shop := _find_nearest_shop(4.2)
	if not shop.is_empty():
		GameState.set_prompt("[E] Enter %s" % String(shop["name"]), "interact")
		return

	for grp in ["vehicles", "boats"]:
		for v in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(v) and v is Node3D:
				var d := global_position.distance_to((v as Node3D).global_position)
				if d < 4.0:
					GameState.set_prompt("[F] Enter Vehicle", "enter_vehicle")
					return

	GameState.set_prompt("", "")


func _update_rig_animation(dt: float, is_firing: bool) -> void:
	if not rig:
		return
	rig.set_head_visible(GameState == null or GameState.camera_mode != "first_person")
	var weapon_id := GameState.active_weapon if GameState else "fists"
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var anim := "idle"
	var speed_norm := 0.0

	if _is_swimming:
		anim = "swim"
		speed_norm = clampf(horiz_speed / SWIM_SPEED, 0.0, 1.3)
	elif not is_on_floor() and not _is_climbing and (velocity.y > 0.6 or velocity.y < -1.8):
		anim = "jump"
		speed_norm = 0.5
	elif _melee_anim_timer > 0.0:
		anim = "melee"
		speed_norm = clampf(horiz_speed / WALK_SPEED, 0.0, 1.0)
	elif is_firing:
		anim = "shoot"
		speed_norm = clampf(horiz_speed / WALK_SPEED, 0.0, 1.0)
	elif _is_aiming:
		anim = "aim"
		speed_norm = clampf(horiz_speed / WALK_SPEED, 0.0, 1.0)
	elif _is_in_cover:
		anim = "cover"
		speed_norm = 0.0
	elif _is_crouching:
		anim = "crouch"
		speed_norm = clampf(horiz_speed / CROUCH_SPEED, 0.0, 1.0)
	elif horiz_speed > 6.4 and _is_sprinting:
		anim = "sprint"
		speed_norm = clampf(horiz_speed / SPRINT_SPEED, 0.5, 1.2)
	elif horiz_speed > 0.25:
		anim = "walk"
		speed_norm = clampf(horiz_speed / WALK_SPEED, 0.15, 1.2)

	var pitch_norm := clampf(_cam_pitch / 1.1, -0.9, 0.9)
	rig.update_pose(dt, anim, speed_norm, pitch_norm, weapon_id)


func _update_camera(dt: float) -> void:
	if not camera_pivot or not spring_arm or not camera:
		return

	var is_fp := (GameState != null and GameState.camera_mode == "first_person")
	var pivot_y := 1.12 if _is_crouching else (0.95 if _is_swimming else 1.54)
	if is_fp and not _in_vehicle:
		pivot_y = 1.08 if _is_crouching else (1.02 if _is_swimming else 1.62)
	elif _in_vehicle:
		pivot_y = 1.45
		if is_instance_valid(_current_vehicle) and _current_vehicle.has_method("get_camera_profile"):
			var prof: Dictionary = _current_vehicle.call("get_camera_profile")
			pivot_y = 1.38 if is_fp else float(prof.get("height", 2.05))
	camera_pivot.position.y = lerpf(camera_pivot.position.y, pivot_y, clampf(dt * 10.0, 0.0, 1.0))

	var effective_pitch := clampf(_cam_pitch + _cam_recoil_pitch, deg_to_rad(-65.0), deg_to_rad(52.0))
	camera_pivot.rotation = Vector3(effective_pitch, wrapf(_cam_yaw - rotation.y, -PI, PI), 0.0)

	if _in_vehicle:
		if is_fp:
			_target_fov = 76.0
			_target_spring_len = 0.0
			_target_shoulder_x = 0.0
		elif is_instance_valid(_current_vehicle) and _current_vehicle.has_method("get_camera_profile"):
			var prof2: Dictionary = _current_vehicle.call("get_camera_profile")
			_target_fov = float(prof2.get("fov", 68.0))
			_target_spring_len = float(prof2.get("dist", 6.8))
			_target_shoulder_x = 0.0
		else:
			var is_big := false
			if is_instance_valid(_current_vehicle):
				var vt := String(_current_vehicle.get("vehicle_type")) if _current_vehicle.get("vehicle_type") != null else ""
				is_big = vt in ["truck", "boat", "swat_suv"]
			_target_fov = 72.0
			_target_spring_len = 7.6 if is_big else 6.4
			_target_shoulder_x = 0.0
	elif is_fp:
		_target_fov = 50.0 if _is_aiming else 74.0
		_target_spring_len = 0.0
		_target_shoulder_x = 0.0
	elif _is_aiming:
		_target_fov = 46.0
		_target_spring_len = 2.05
		var right_probe := global_position + global_transform.basis.x * 0.72
		_target_shoulder_x = 0.0 if _has_blocking_wall(right_probe) else 0.62
	elif _is_sprinting:
		_target_fov = 73.0
		_target_spring_len = 4.5
		_target_shoulder_x = 0.28
	else:
		_target_fov = 68.0
		_target_spring_len = 4.15
		_target_shoulder_x = 0.26

	var cam_blend := clampf(dt * 11.0, 0.0, 1.0)
	camera.fov = lerpf(camera.fov, _target_fov, cam_blend)
	spring_arm.spring_length = lerpf(spring_arm.spring_length, _target_spring_len, cam_blend)
	spring_arm.position.x = lerpf(spring_arm.position.x, _target_shoulder_x, cam_blend)
	spring_arm.position.z = lerpf(spring_arm.position.z, -0.26 if (is_fp and not _in_vehicle) else 0.0, cam_blend)

	if _cam_shake > 0.001:
		camera.h_offset = randf_range(-_cam_shake, _cam_shake) * 0.14
		camera.v_offset = randf_range(-_cam_shake, _cam_shake) * 0.14
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0


func _update_aim_light() -> void:
	if not aim_light:
		return
	var is_night := false
	if GameState:
		is_night = GameState.time_of_day >= 18.5 or GameState.time_of_day <= 6.0
	aim_light.visible = (not _in_vehicle) and _is_aiming and is_night


func _sync_character_rig() -> void:
	if not rig:
		return
	if GameState:
		rig.setup_character(
			GameState.protagonist_id,
			GameState.outfit_id,
			GameState.hair_style,
			GameState.hair_color
		)
		rig.set_armor_visible(GameState.armor > 1.0)
		rig.set_weapon_visual(GameState.active_weapon)
	else:
		rig.setup_character("rafe", "coastal", "Fade", Color("#1d1612"))


func _on_appearance_dirty(_val: String) -> void:
	_sync_character_rig()


func _on_appearance_pair_dirty(_style: String, _col: Color) -> void:
	_sync_character_rig()


func _on_armor_changed(armor: float, _max_armor: float) -> void:
	if rig:
		rig.set_armor_visible(armor > 1.0)


func _on_weapon_changed(weapon_id: String, _ammo: int) -> void:
	if rig and not _in_vehicle:
		rig.set_weapon_visual(weapon_id)


func _on_player_wasted() -> void:
	_dead_timer = 0.0
	_is_aiming = false
	_touch_shoot_held = false
	if _in_vehicle:
		exit_vehicle()
	if rig:
		rig.update_pose(0.05, "dead", 0.0, 0.0, GameState.active_weapon if GameState else "fists")


func _on_game_mode_changed(in_menu: bool, is_paused: bool) -> void:
	if in_menu or is_paused:
		_touch_shoot_held = false
		_touch_aim_held = false
		_touch_move = Vector2.ZERO
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not in_menu and not is_paused:
		if not _in_vehicle:
			activate_camera()
