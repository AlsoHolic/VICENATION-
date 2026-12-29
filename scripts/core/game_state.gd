extends Node

## Central reactive game state autoload for VICE NATION.

signal money_changed(new_amount: int)
signal health_changed(hp: float, max_hp: float)
signal armor_changed(armor: float, max_armor: float)
signal stamina_changed(stamina: float, max_stamina: float)
signal wanted_changed(stars: int, evading: bool)
signal weapon_changed(weapon_id: String, ammo: int)
signal protagonist_changed(protagonist_id: String)
signal outfit_changed(outfit_id: String)
signal appearance_changed(hair_style: String, hair_color: Color)
signal inventory_changed()
signal vehicles_changed()
signal vehicle_state_changed(in_veh: bool, veh: Node)
signal radio_changed(station_idx: int, station_name: String)
signal time_changed(hour: float)
signal weather_changed(weather_name: String)
signal quality_changed(preset_name: String)
signal district_changed(district: Dictionary)
signal mission_changed(mission_data: Dictionary)
signal job_changed(job_data: Dictionary)
signal shop_requested(shop_id: String)
signal prompt_changed(text: String, action_tag: String)
signal toast_requested(title: String, body: String, kind: String)
signal dialogue_requested(speaker: String, prompt: String, choices: Array)
signal dialogue_choice_made(choice_index: int)
signal waypoint_changed(waypoint: Vector3)
signal settings_changed()
signal game_mode_changed(in_menu: bool, is_paused: bool)
signal player_wasted()
signal combat_shot_fired(origin: Vector3, dir: Vector3, weapon_id: String, shooter_tag: String)
signal vehicle_spawn_requested(vehicle_type: String, pos: Vector3, yaw: float, color: Color)
signal vehicle_upgrade_requested(upgrade_id: String, payload: Variant)

const RADIO_STATIONS: Array[String] = [
	"Solara Sunset FM",
	"Bayview Bass",
	"Tropico Coast",
	"Radio Off",
]

var protagonist_id: String = "rafe"
var outfit_id: String = "coastal"
var owned_outfits: Array[String] = ["coastal"]
var hair_style: String = "Fade"
var hair_color: Color = Color("#1d1612")

var player_pos: Vector3 = CityData.SPAWN_POS
var player_yaw: float = 0.0
var money: int = 12500
var health: float = 100.0
var max_health: float = 100.0
var armor: float = 50.0
var max_armor: float = 100.0
var stamina: float = 100.0
var max_stamina: float = 100.0
var is_dead: bool = false

var owned_weapons: Array[String] = ["fists", "pistol"]
var active_weapon: String = "pistol"
var ammo_by_weapon: Dictionary = {
	"fists": -1,
	"pistol": 48,
	"smg": 0,
	"rifle": 0,
	"shotgun": 0,
}
var inventory: Dictionary = {
	"medkit": 1,
	"armor_plate": 1,
	"energy_drink": 2,
	"snacks": 0,
}

var wanted_stars: int = 0
var wanted_evading: bool = false
var wanted_heat: float = 0.0

var owned_vehicles: Array[String] = ["sedan"]
var in_vehicle: bool = false
var current_vehicle: Node = null
var active_vehicle_ref: Node = null
var radio_station: int = 0

var time_of_day: float = 16.8
var day_count: int = 1
var time_speed: float = 0.035
var sim_time: float = 0.0

var weather: String = "clear":
	set(v):
		if weather != v:
			weather = v
			weather_changed.emit(v)

var quality_preset: String = "Medium":
	set(v):
		if CityData.QUALITY_PRESETS.has(v) and quality_preset != v:
			quality_preset = v
			quality_changed.emit(v)

var touch_enabled: bool = false
var master_volume: float = 0.85
var music_volume: float = 0.70
var sfx_volume: float = 0.85

var in_menu: bool = true
var is_paused: bool = false
var in_interior: bool = false
var active_shop_id: String = ""
var exterior_pos: Vector3 = CityData.SPAWN_POS
var exterior_yaw: float = 0.0

var mission_index: int = 0
var missions_completed: int = 0
var active_mission_info: Dictionary = {}
var active_job_info: Dictionary = {}
var current_district: Dictionary = {}

var has_custom_waypoint: bool = false
var custom_waypoint: Vector3 = Vector3.ZERO:
	set(v):
		custom_waypoint = v
		has_custom_waypoint = (v != Vector3.ZERO)
		waypoint_changed.emit(v)

var player_ref: Node3D = null
var police_positions: Array[Vector3] = []

var _district_timer: float = 0.0
var _time_emit_accum: float = 0.0


func _ready() -> void:
	touch_enabled = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
	current_district = CityData.get_district(player_pos.x, player_pos.z)


func _process(delta: float) -> void:
	if in_menu or is_paused:
		return
	if time_speed > 0.0:
		time_of_day += delta * time_speed
		if time_of_day >= 24.0:
			time_of_day = fmod(time_of_day, 24.0)
			day_count += 1
		_time_emit_accum += delta
		if _time_emit_accum >= 0.25:
			_time_emit_accum = 0.0
			time_changed.emit(time_of_day)

	_district_timer += delta
	if _district_timer >= 0.4:
		_district_timer = 0.0
		sync_district_now()


func get_world_player_pos() -> Vector3:
	if in_interior:
		return exterior_pos
	if is_instance_valid(player_ref):
		return player_ref.global_position
	return player_pos


func get_world_player_yaw() -> float:
	if in_interior:
		return exterior_yaw
	if is_instance_valid(player_ref):
		return player_ref.rotation.y
	return player_yaw


func sync_district_now() -> void:
	if not in_interior and is_instance_valid(player_ref):
		player_pos = player_ref.global_position
		player_yaw = player_ref.rotation.y
		exterior_pos = player_pos
		exterior_yaw = player_yaw
	var dpos := get_world_player_pos()
	var d := CityData.get_district(dpos.x, dpos.z)
	if d.get("id", "") != current_district.get("id", "") or current_district.is_empty():
		current_district = d
		district_changed.emit(d)


func add_money(amount: int) -> void:
	if amount == 0:
		return
	money = maxi(0, money + amount)
	money_changed.emit(money)


func spend_money(amount: int) -> bool:
	if amount < 0 or money < amount:
		return false
	money -= amount
	money_changed.emit(money)
	return true


func damage_player(amount: float) -> void:
	if amount <= 0.0 or is_dead:
		return
	var rem := amount
	if armor > 0.0:
		var absorbed := minf(armor, rem * 0.72)
		armor = maxf(0.0, armor - absorbed)
		rem -= absorbed
		armor_changed.emit(armor, max_armor)
	health = maxf(0.0, health - rem)
	health_changed.emit(health, max_health)
	if health <= 0.0 and not is_dead:
		is_dead = true
		player_wasted.emit()


func heal_player(amount: float) -> void:
	if amount <= 0.0:
		return
	is_dead = false
	health = minf(max_health, health + amount)
	health_changed.emit(health, max_health)


func add_armor(amount: float) -> void:
	if amount <= 0.0:
		return
	armor = minf(max_armor, armor + amount)
	armor_changed.emit(armor, max_armor)


func consume_stamina(amount: float) -> bool:
	if stamina <= 0.5:
		stamina = 0.0
		stamina_changed.emit(stamina, max_stamina)
		return false
	stamina = maxf(0.0, stamina - amount)
	stamina_changed.emit(stamina, max_stamina)
	return true


func regen_stamina(amount: float) -> void:
	if stamina >= max_stamina:
		return
	stamina = minf(max_stamina, stamina + amount)
	stamina_changed.emit(stamina, max_stamina)


func set_wanted(stars: int, evading: bool = false) -> void:
	var clamped := clampi(stars, 0, 5)
	if wanted_stars != clamped or wanted_evading != evading:
		wanted_stars = clamped
		wanted_evading = evading
		wanted_changed.emit(wanted_stars, wanted_evading)


func give_weapon(weapon_id: String, ammo: int = 0) -> void:
	if not CityData.WEAPONS.has(weapon_id):
		return
	if not owned_weapons.has(weapon_id):
		owned_weapons.append(weapon_id)
	if weapon_id != "fists" and ammo > 0:
		ammo_by_weapon[weapon_id] = int(ammo_by_weapon.get(weapon_id, 0)) + ammo
	if weapon_id == active_weapon:
		weapon_changed.emit(active_weapon, get_active_ammo())
	inventory_changed.emit()


func equip_weapon(weapon_id: String) -> void:
	if not owned_weapons.has(weapon_id):
		return
	active_weapon = weapon_id
	weapon_changed.emit(active_weapon, get_active_ammo())


func cycle_weapon() -> void:
	if owned_weapons.is_empty():
		return
	var idx := owned_weapons.find(active_weapon)
	var next_idx := (idx + 1) % owned_weapons.size()
	equip_weapon(owned_weapons[next_idx])


func get_active_ammo() -> int:
	if active_weapon == "fists":
		return -1
	return int(ammo_by_weapon.get(active_weapon, 0))


func consume_ammo(weapon_id: String, count: int = 1) -> bool:
	if weapon_id == "fists":
		return true
	var cur := int(ammo_by_weapon.get(weapon_id, 0))
	if cur < count:
		return false
	ammo_by_weapon[weapon_id] = cur - count
	if weapon_id == active_weapon:
		weapon_changed.emit(active_weapon, cur - count)
	return true


func set_protagonist(new_id: String) -> void:
	if not CityData.PROTAGONISTS.has(new_id):
		return
	protagonist_id = new_id
	var spec: Dictionary = CityData.PROTAGONISTS[new_id]
	var def_outfit := String(spec["default_outfit"])
	if not owned_outfits.has(def_outfit):
		owned_outfits.append(def_outfit)
	outfit_id = def_outfit
	hair_style = String(spec["default_hair"])
	hair_color = spec["default_hair_color"]
	protagonist_changed.emit(protagonist_id)
	outfit_changed.emit(outfit_id)
	appearance_changed.emit(hair_style, hair_color)


func swap_protagonist() -> String:
	var next_id := "cami" if protagonist_id == "rafe" else "rafe"
	set_protagonist(next_id)
	return next_id


func set_outfit(new_outfit: String) -> void:
	if not CityData.OUTFITS.has(new_outfit):
		return
	if not owned_outfits.has(new_outfit):
		owned_outfits.append(new_outfit)
	outfit_id = new_outfit
	outfit_changed.emit(outfit_id)


func set_appearance(style: String, color: Color) -> void:
	if style in CityData.HAIR_STYLES:
		hair_style = style
	hair_color = color
	appearance_changed.emit(hair_style, hair_color)


func set_quality(preset: String) -> void:
	quality_preset = preset


func set_weather(w: String) -> void:
	weather = w


func set_time(hour: float) -> void:
	time_of_day = fmod(maxf(hour, 0.0), 24.0)
	time_changed.emit(time_of_day)


func set_radio(idx: int) -> void:
	var wrapped := posmod(idx, RADIO_STATIONS.size())
	radio_station = wrapped
	radio_changed.emit(radio_station, RADIO_STATIONS[radio_station])


func set_game_mode(menu_active: bool, paused_active: bool) -> void:
	in_menu = menu_active
	is_paused = paused_active
	game_mode_changed.emit(in_menu, is_paused)


func enter_vehicle_state(veh: Node) -> void:
	in_vehicle = true
	current_vehicle = veh
	active_vehicle_ref = veh
	vehicle_state_changed.emit(true, veh)


func exit_vehicle_state() -> void:
	in_vehicle = false
	current_vehicle = null
	vehicle_state_changed.emit(false, null)


func open_shop(shop_id: String) -> void:
	active_shop_id = shop_id
	shop_requested.emit(shop_id)


func notify(title: String, body: String = "", kind: String = "info") -> void:
	toast_requested.emit(title, body, kind)


func set_prompt(text: String, action_tag: String = "interact") -> void:
	prompt_changed.emit(text, action_tag)


func set_waypoint(pos: Vector3) -> void:
	custom_waypoint = pos


func clear_waypoint() -> void:
	custom_waypoint = Vector3.ZERO


func emit_settings() -> void:
	settings_changed.emit()


func reset_new_game() -> void:
	protagonist_id = "rafe"
	outfit_id = "coastal"
	owned_outfits = ["coastal"]
	hair_style = "Fade"
	hair_color = Color("#1d1612")
	player_pos = CityData.SPAWN_POS
	player_yaw = 0.0
	money = 12500
	health = 100.0
	max_health = 100.0
	armor = 50.0
	max_armor = 100.0
	stamina = 100.0
	max_stamina = 100.0
	is_dead = false
	owned_weapons = ["fists", "pistol"]
	active_weapon = "pistol"
	ammo_by_weapon = {"fists": -1, "pistol": 48, "smg": 0, "rifle": 0, "shotgun": 0}
	inventory = {"medkit": 1, "armor_plate": 1, "energy_drink": 2, "snacks": 0}
	wanted_stars = 0
	wanted_evading = false
	wanted_heat = 0.0
	owned_vehicles = ["sedan"]
	in_vehicle = false
	current_vehicle = null
	radio_station = 0
	time_of_day = 16.8
	day_count = 1
	weather = "clear"
	mission_index = 0
	missions_completed = 0
	active_mission_info = {}
	active_job_info = {}
	clear_waypoint()
	current_district = CityData.get_district(player_pos.x, player_pos.z)
	money_changed.emit(money)
	health_changed.emit(health, max_health)
	armor_changed.emit(armor, max_armor)
	stamina_changed.emit(stamina, max_stamina)
	wanted_changed.emit(wanted_stars, wanted_evading)
	weapon_changed.emit(active_weapon, get_active_ammo())
	protagonist_changed.emit(protagonist_id)
	outfit_changed.emit(outfit_id)
	appearance_changed.emit(hair_style, hair_color)
	inventory_changed.emit()
	vehicles_changed.emit()
	time_changed.emit(time_of_day)
	district_changed.emit(current_district)


func to_save_dict() -> Dictionary:
	var pos := get_world_player_pos()
	var yaw := get_world_player_yaw()
	return {
		"protagonist_id": protagonist_id,
		"outfit_id": outfit_id,
		"owned_outfits": owned_outfits.duplicate(),
		"hair_style": hair_style,
		"hair_color": hair_color.to_html(false),
		"player_pos": [pos.x, pos.y, pos.z],
		"player_yaw": yaw,
		"money": money,
		"health": health,
		"armor": armor,
		"stamina": stamina,
		"owned_weapons": owned_weapons.duplicate(),
		"active_weapon": active_weapon,
		"ammo_by_weapon": ammo_by_weapon.duplicate(true),
		"inventory": inventory.duplicate(true),
		"owned_vehicles": owned_vehicles.duplicate(),
		"time_of_day": time_of_day,
		"day_count": day_count,
		"weather": weather,
		"quality_preset": quality_preset,
		"touch_enabled": touch_enabled,
		"master_volume": master_volume,
		"music_volume": music_volume,
		"sfx_volume": sfx_volume,
		"mission_index": mission_index,
		"missions_completed": missions_completed,
	}


func from_save_dict(d: Dictionary) -> void:
	protagonist_id = String(d.get("protagonist_id", "rafe"))
	if not CityData.PROTAGONISTS.has(protagonist_id):
		protagonist_id = "rafe"
	outfit_id = String(d.get("outfit_id", "coastal"))
	owned_outfits.clear()
	for o in d.get("owned_outfits", ["coastal"]):
		owned_outfits.append(String(o))
	if not owned_outfits.has(outfit_id):
		owned_outfits.append(outfit_id)
	hair_style = String(d.get("hair_style", "Fade"))
	hair_color = Color("#" + String(d.get("hair_color", "1d1612")).trim_prefix("#"))

	var p_arr: Array = d.get("player_pos", [CityData.SPAWN_POS.x, CityData.SPAWN_POS.y, CityData.SPAWN_POS.z])
	if p_arr.size() >= 3:
		player_pos = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
	player_yaw = float(d.get("player_yaw", 0.0))
	exterior_pos = player_pos
	exterior_yaw = player_yaw
	in_interior = false
	active_shop_id = ""

	money = int(d.get("money", 12500))
	health = clampf(float(d.get("health", 100.0)), 1.0, max_health)
	armor = clampf(float(d.get("armor", 50.0)), 0.0, max_armor)
	stamina = clampf(float(d.get("stamina", 100.0)), 0.0, max_stamina)
	is_dead = false

	owned_weapons.clear()
	for w in d.get("owned_weapons", ["fists", "pistol"]):
		owned_weapons.append(String(w))
	if not owned_weapons.has("fists"):
		owned_weapons.insert(0, "fists")
	active_weapon = String(d.get("active_weapon", "pistol"))
	if not owned_weapons.has(active_weapon):
		active_weapon = owned_weapons[0]

	var saved_ammo: Dictionary = d.get("ammo_by_weapon", {})
	for wk in ammo_by_weapon.keys():
		if saved_ammo.has(wk):
			ammo_by_weapon[wk] = int(saved_ammo[wk])

	var saved_inv: Dictionary = d.get("inventory", {})
	for ik in inventory.keys():
		if saved_inv.has(ik):
			inventory[ik] = int(saved_inv[ik])

	owned_vehicles.clear()
	for v in d.get("owned_vehicles", ["sedan"]):
		owned_vehicles.append(String(v))

	time_of_day = fmod(maxf(float(d.get("time_of_day", 16.8)), 0.0), 24.0)
	day_count = maxi(1, int(d.get("day_count", 1)))
	weather = String(d.get("weather", "clear"))
	var qp := String(d.get("quality_preset", quality_preset))
	if CityData.QUALITY_PRESETS.has(qp):
		quality_preset = qp
	touch_enabled = bool(d.get("touch_enabled", touch_enabled))
	master_volume = clampf(float(d.get("master_volume", 0.85)), 0.0, 1.0)
	music_volume = clampf(float(d.get("music_volume", 0.70)), 0.0, 1.0)
	sfx_volume = clampf(float(d.get("sfx_volume", 0.85)), 0.0, 1.0)
	mission_index = maxi(0, int(d.get("mission_index", 0)))
	missions_completed = maxi(0, int(d.get("missions_completed", 0)))
	wanted_stars = 0
	wanted_evading = false
	wanted_heat = 0.0

	current_district = CityData.get_district(player_pos.x, player_pos.z)
	money_changed.emit(money)
	health_changed.emit(health, max_health)
	armor_changed.emit(armor, max_armor)
	stamina_changed.emit(stamina, max_stamina)
	wanted_changed.emit(wanted_stars, wanted_evading)
	weapon_changed.emit(active_weapon, get_active_ammo())
	protagonist_changed.emit(protagonist_id)
	outfit_changed.emit(outfit_id)
	appearance_changed.emit(hair_style, hair_color)
	inventory_changed.emit()
	vehicles_changed.emit()
	time_changed.emit(time_of_day)
	district_changed.emit(current_district)
	settings_changed.emit()
