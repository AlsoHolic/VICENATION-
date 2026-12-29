class_name BoatController
extends CharacterBody3D

## Buoyant coastal watercraft controller for speedboats & harbor patrol craft.
## Supports player desktop/touch driving, wave bobbing, spinning prop, wake spray,
## hull damage, and 5-star Harbor Police Boat pursuit AI.

signal driver_entered(who: Node3D, was_traffic: bool)
signal driver_exited(who: Node3D)
signal damaged(hull_hp: float, max_hull_hp: float)
signal vehicle_exploded(veh: BoatController)

@export var vehicle_type: String = "boat"
@export var paint_color: Color = Color("#f0ece4")
@export var is_police_boat: bool = false

var is_watercraft: bool = true
var is_ai_traffic: bool = false
var ai_chase_target: Node3D = null

var hull_hp: float = 120.0
var max_hull_hp: float = 120.0
var hull_max: float = 120.0
var fuel: float = 120.0
var max_fuel: float = 120.0
var fuel_cap: float = 120.0
var is_destroyed: bool = false
var is_disabled: bool = false
var has_turbo: bool = false
var turbo_level: int = 0

var driver: Node3D = null
var is_occupied: bool = false
var current_speed: float = 0.0
var speed: float = 0.0
var speed_kmh: float = 0.0
var gear: String = "N"
var lights_on: bool = false
var siren_on: bool = false

var _spec: Dictionary = {}
var _visual: Dictionary = {}
var _chassis_pivot: Node3D = null
var _propeller: Node3D = null
var _wake_particles: GPUParticles3D = null
var _smoke_particles: GPUParticles3D = null
var _body_mat: StandardMaterial3D = null

var _vel_xz: Vector3 = Vector3.ZERO
var _wave_t: float = 0.0
var _touch_throttle: float = 0.0
var _touch_steer: float = 0.0
var _touch_timer: float = 0.0
var _entry_cooldown: float = 0.0
var _horn_cooldown: float = 0.0
var _built: bool = false


func _ready() -> void:
	collision_layer = 1
	collision_mask = 1
	if not is_in_group("boats"):
		add_to_group("boats")
	if not is_in_group("vehicles"):
		add_to_group("vehicles")
	if not is_in_group("drivable"):
		add_to_group("drivable")
	if not _built:
		setup(vehicle_type, paint_color)


func setup(v_type: String = "boat", col: Color = Color.TRANSPARENT) -> void:
	vehicle_type = "boat"
	_spec = CityData.VEHICLE_SPECS.get("boat", {
		"name": "Solara Interceptor",
		"max_speed": 34.0,
		"accel": 18.0,
		"brake": 16.0,
		"grip": 0.78,
		"hull_max": 120.0,
		"fuel_cap": 120.0,
	})
	if col.a > 0.01:
		paint_color = col
	max_hull_hp = float(_spec.get("hull_max", 120.0))
	hull_max = max_hull_hp
	hull_hp = max_hull_hp
	max_fuel = float(_spec.get("fuel_cap", 120.0))
	fuel_cap = max_fuel
	fuel = max_fuel
	is_destroyed = false
	is_disabled = false
	_vel_xz = Vector3.ZERO
	velocity = Vector3.ZERO

	_rebuild_visual()
	_sync_police_group()
	_built = true


func _rebuild_visual() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()

	_visual = VehicleMeshFactory.build_vehicle_visual("boat", paint_color)
	var root: Node3D = _visual["root"]
	add_child(root)
	_chassis_pivot = _visual.get("chassis_pivot", root)
	_propeller = _visual.get("propeller", null)
	_wake_particles = _visual.get("wake_particles", null)
	_smoke_particles = _visual.get("smoke_particles", null)
	_body_mat = _visual.get("body_mat", null)

	var col_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.1, 1.3, 5.6)
	col_shape.shape = box
	col_shape.position = Vector3(0.0, 0.7, 0.0)
	add_child(col_shape)

	_apply_lights_visual()


func _physics_process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if dt <= 0.0 or (GameState and (GameState.in_menu or GameState.is_paused)):
		return

	_wave_t += dt
	if _entry_cooldown > 0.0:
		_entry_cooldown = maxf(0.0, _entry_cooldown - dt)
	if _horn_cooldown > 0.0:
		_horn_cooldown = maxf(0.0, _horn_cooldown - dt)
	if _touch_timer > 0.0:
		_touch_timer = maxf(0.0, _touch_timer - dt)

	var player_driving := is_instance_valid(driver) and ((GameState != null and driver == GameState.player_ref) or driver.is_in_group("player"))
	var throttle := 0.0
	var steer := 0.0

	if not is_destroyed:
		if player_driving:
			var kb_thr := Input.get_axis("move_back", "move_forward")
			var kb_str := Input.get_axis("move_left", "move_right")
			var t_thr := _touch_throttle if _touch_timer > 0.0 else 0.0
			var t_str := _touch_steer if _touch_timer > 0.0 else 0.0
			if _touch_timer <= 0.0 and GameState and GameState.touch_enabled and is_inside_tree():
				var tc := get_tree().get_first_node_in_group("touch_controls")
				if tc != null:
					t_thr = float(tc.get("drive_throttle")) if tc.get("drive_throttle") != null else 0.0
					t_str = float(tc.get("drive_steer")) if tc.get("drive_steer") != null else 0.0
			throttle = clampf(kb_thr + t_thr, -1.0, 1.0)
			steer = clampf(kb_str + t_str, -1.0, 1.0)
			if Input.is_action_just_pressed("lights"):
				toggle_lights()
			if Input.is_action_just_pressed("horn"):
				honk_horn()
		elif is_instance_valid(ai_chase_target):
			var to_t := ai_chase_target.global_position - global_position
			to_t.y = 0.0
			var d := to_t.length()
			if d > 18.0 and d < 280.0:
				var fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
				var dir := to_t.normalized()
				steer = clampf(-fwd.cross(dir).y * 1.8, -1.0, 1.0)
				throttle = 0.72 if fwd.dot(dir) > 0.1 else 0.35

	_simulate_boat(dt, throttle, steer, player_driving)


func _simulate_boat(dt: float, throttle: float, steer: float, player_driving: bool) -> void:
	var fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	var right := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))

	var in_water := CityData.is_water_channel(global_position.x, global_position.z) or CityData.is_water(global_position.x, global_position.z)
	var turbo_mult := 1.18 if (has_turbo or turbo_level > 0) else 1.0
	var max_spd := float(_spec.get("max_speed", 34.0)) * turbo_mult * (1.0 if in_water else 0.22)
	var accel := float(_spec.get("accel", 18.0)) * turbo_mult * (1.0 if in_water else 0.25)

	var fwd_spd := _vel_xz.dot(fwd)
	var lat_spd := _vel_xz.dot(right)

	if fuel > 0.0 and absf(throttle) > 0.05:
		if throttle > 0.0:
			fwd_spd = minf(max_spd, fwd_spd + throttle * accel * dt)
		else:
			fwd_spd = maxf(-max_spd * 0.38, fwd_spd + throttle * accel * 0.75 * dt)
		if player_driving:
			fuel = maxf(0.0, fuel - absf(throttle) * 0.22 * dt)
	else:
		fwd_spd = move_toward(fwd_spd, 0.0, (3.2 if in_water else 9.0) * dt)

	var steer_factor := clampf(absf(fwd_spd) / 3.5, 0.15, 1.0)
	var steer_dir := 1.0 if fwd_spd >= -0.3 else -1.0
	rotation.y -= steer * steer_dir * 1.65 * steer_factor * dt

	var new_fwd := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	var new_right := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))
	lat_spd *= exp(-4.8 * dt)
	_vel_xz = new_fwd * fwd_spd + new_right * lat_spd

	var target_y := CityData.WATER_Y + sin(_wave_t * 2.2 + global_position.x * 0.08) * 0.08
	if not in_water:
		target_y = maxf(target_y, CityData.get_ground_height(global_position.x, global_position.z) + 0.06)

	var next_x := clampf(global_position.x + _vel_xz.x * dt, -CityData.WORLD_HALF + 16.0, CityData.WORLD_HALF - 16.0)
	var next_z := clampf(global_position.z + _vel_xz.z * dt, -CityData.WORLD_HALF + 16.0, CityData.WORLD_HALF + 120.0)
	velocity = Vector3((next_x - global_position.x) / dt, (target_y - global_position.y) * 6.0, (next_z - global_position.z) / dt)
	move_and_slide()
	if get_slide_collision_count() > 0:
		_vel_xz *= 0.45

	current_speed = fwd_spd
	speed = absf(fwd_spd)
	speed_kmh = speed * 3.6
	gear = "R" if fwd_spd < -0.5 else ("N" if speed < 0.8 else "F")

	if is_instance_valid(_chassis_pivot):
		var planing_pitch := clampf(fwd_spd / maxf(max_spd, 1.0), -0.3, 1.0) * 0.085
		var wave_roll := sin(_wave_t * 2.6 + global_position.z * 0.1) * 0.045 - steer * clampf(speed / 18.0, 0.0, 1.0) * 0.12
		_chassis_pivot.rotation.x = lerpf(_chassis_pivot.rotation.x, planing_pitch, clampf(dt * 5.0, 0.0, 1.0))
		_chassis_pivot.rotation.z = lerpf(_chassis_pivot.rotation.z, wave_roll, clampf(dt * 6.0, 0.0, 1.0))

	if is_instance_valid(_propeller):
		_propeller.rotate_z((fwd_spd * 2.8 + 1.0) * dt)
	if is_instance_valid(_wake_particles):
		_wake_particles.emitting = in_water and speed > 3.5


func set_touch_drive(throttle: float, steer: float, _handbrake: bool) -> void:
	_touch_throttle = clampf(throttle, -1.0, 1.0)
	_touch_steer = clampf(steer, -1.0, 1.0)
	_touch_timer = 0.16


func can_enter() -> bool:
	return not is_destroyed and not is_disabled and not is_instance_valid(driver)


func enter_driver(p: Node3D) -> bool:
	if not can_enter() or not is_instance_valid(p) or _entry_cooldown > 0.0:
		return false
	_entry_cooldown = 0.30
	driver = p
	is_occupied = true
	ai_chase_target = null
	if p is CollisionObject3D:
		add_collision_exception_with(p as CollisionObject3D)
	if GameState and (p == GameState.player_ref or p.is_in_group("player")):
		GameState.enter_vehicle_state(self)
	driver_entered.emit(p, false)
	return true


func exit_driver() -> Node3D:
	if not is_instance_valid(driver):
		driver = null
		is_occupied = false
		return null
	_entry_cooldown = 0.30
	var prev := driver
	driver = null
	is_occupied = false
	if prev is CollisionObject3D:
		remove_collision_exception_with(prev as CollisionObject3D)
	var exit_pos := global_transform * Vector3(-1.8, 0.45, 0.0)
	exit_pos.y = maxf(CityData.WATER_Y + 0.15, CityData.get_drive_height(exit_pos.x, exit_pos.z) + 0.15)
	prev.global_position = exit_pos
	if GameState and GameState.current_vehicle == self:
		GameState.exit_vehicle_state()
	driver_exited.emit(prev)
	return prev


func toggle_lights() -> void:
	lights_on = not lights_on
	_apply_lights_visual()


func _apply_lights_visual() -> void:
	var hl_mat: StandardMaterial3D = _visual.get("headlight_mat", null)
	if hl_mat:
		hl_mat.emission_enabled = lights_on
		hl_mat.emission_energy_multiplier = 2.6 if lights_on else 0.0
	for sp in _visual.get("headlight_spots", []):
		if is_instance_valid(sp) and sp is SpotLight3D:
			(sp as SpotLight3D).visible = lights_on


func honk_horn() -> void:
	if _horn_cooldown > 0.0:
		return
	_horn_cooldown = 0.45
	if ProcAssets:
		ProcAssets.play_sfx("horn", global_position, 0.0)


func take_damage(amount: float, _hit_pos: Vector3 = Vector3.ZERO, _attacker: Variant = null) -> void:
	if is_destroyed or amount <= 0.0:
		return
	hull_hp = maxf(0.0, hull_hp - amount)
	damaged.emit(hull_hp, max_hull_hp)
	if hull_hp < 45.0 and is_instance_valid(_smoke_particles):
		_smoke_particles.emitting = true
	if hull_hp <= 0.0:
		is_destroyed = true
		is_disabled = true
		if is_instance_valid(driver):
			exit_driver()
		vehicle_exploded.emit(self)


func apply_damage(amount: float, hit_pos: Vector3 = Vector3.ZERO) -> void:
	take_damage(amount, hit_pos, null)


func repair_full() -> void:
	hull_hp = max_hull_hp
	fuel = max_fuel
	is_destroyed = false
	is_disabled = false
	if is_instance_valid(_smoke_particles):
		_smoke_particles.emitting = false


func install_turbo() -> void:
	has_turbo = true
	turbo_level = 1


func set_paint_color(col: Color) -> void:
	paint_color = col
	if _body_mat != null and not is_destroyed:
		_body_mat.albedo_color = col


func _sync_police_group() -> void:
	if is_police_boat and not is_destroyed and not is_occupied:
		if not is_in_group("police_vehicles"):
			add_to_group("police_vehicles")
	elif is_in_group("police_vehicles"):
		remove_from_group("police_vehicles")
