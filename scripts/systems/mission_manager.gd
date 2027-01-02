class_name MissionManager
extends Node3D

## Manages the 10 original story missions starring Rafe Navarro & Cami Reyes
## dismantling Vega Logistics across Solara Bay, with 3D objective beacons,
## interactive props, mission enemies/vehicles, dialogue choices, and retry flow.

signal mission_started(mission_idx: int, info: Dictionary)
signal mission_updated(info: Dictionary)
signal mission_completed(mission_idx: int, reward: int)
signal mission_failed(mission_idx: int, reason: String)

const HumanRigScript := preload("res://scripts/player/human_rig.gd")

const MISSIONS: Array[Dictionary] = [
	{
		"index": 0,
		"id": "harbor_arrival",
		"title": "Harbor Arrival",
		"district": "Bayview Marina",
		"summary": "Drive from Downtown to Bayview Marina & meet Tomas Vera.",
		"reward": 800,
	},
	{
		"index": 1,
		"id": "boardwalk_drop",
		"title": "Boardwalk Drop",
		"district": "Sunset Boardwalk",
		"summary": "Deliver courier package at Sunset Boardwalk & evade street thugs.",
		"reward": 1100,
	},
	{
		"index": 2,
		"id": "old_town_debt",
		"title": "Old Town Debt",
		"district": "Old Town",
		"summary": "Confront Los Manglares lookout and enforcers in Old Town.",
		"reward": 1500,
	},
	{
		"index": 3,
		"id": "swamp_ledger",
		"title": "Swamp Ledger",
		"district": "Mangrove Swamps",
		"summary": "Wade or boat into Mangrove Swamps to recover drowned manifest crate.",
		"reward": 1800,
	},
	{
		"index": 4,
		"id": "port_sabotage",
		"title": "Port Sabotage",
		"district": "Commercial Port",
		"summary": "Infiltrate Commercial Port dock & disable 2 Vega cargo beacons.",
		"reward": 2400,
	},
	{
		"index": 5,
		"id": "bridge_blockade",
		"title": "Bridge Blockade",
		"district": "Harbor Bridges",
		"summary": "Race across Harbor Bridge in a sports car under time pressure.",
		"reward": 2800,
	},
	{
		"index": 6,
		"id": "highway_intercept",
		"title": "Highway Intercept",
		"district": "Coastal Highway",
		"summary": "Ram or shoot the Vega courier truck on Coastal Highway to stop it.",
		"reward": 3200,
	},
	{
		"index": 7,
		"id": "suburban_safe",
		"title": "Suburban Safe",
		"district": "Palms Suburbs",
		"summary": "Meet Elena Cruz in Palms Suburbs & decide the cipher's fate.",
		"reward": 3500,
	},
	{
		"index": 8,
		"id": "marina_escape",
		"title": "Marina Escape",
		"district": "Outer Cay",
		"summary": "Pilot a speedboat from Outer Cay back to Coral Beach evading 3-star heat!",
		"reward": 4200,
	},
	{
		"index": 9,
		"id": "solara_reckoning",
		"title": "Solara Reckoning",
		"district": "Downtown Towers",
		"summary": "Storm Downtown Vega Tower plaza, defeat Victor Vega's guards, claim $15,000 finale!",
		"reward": 15000,
	},
]

var _active: bool = false
var _mission_idx: int = 0
var _last_failed_idx: int = 0
var _stage: int = 0
var _timer: float = -1.0
var _objective_text: String = ""
var _marker_pos: Vector3 = Vector3.ZERO
var _secondary_pos: Vector3 = Vector3.ZERO
var _has_secondary: bool = false
var _anim_t: float = 0.0
var _dialogue_waiting: bool = false
var _dialogue_elapsed: float = 0.0
var _branch_choice: int = 0
var _bridge_cps: Array[Vector3] = []
var _bridge_cp_idx: int = 0
var _beacons: Array[Dictionary] = []

var _actors_root: Node3D
var _marker_root: Node3D
var _marker_ring: MeshInstance3D
var _marker_diamond: MeshInstance3D
var _secondary_root: Node3D
var _secondary_ring: MeshInstance3D

var _enemies: Array[Dictionary] = [] # {body: CharacterBody3D, rig: HumanRig, hp: float, max_hp: float, fire_cd: float, weapon: String, is_boss: bool}
var _props: Array[Node3D] = []
var _courier_truck: Dictionary = {} # {body: CharacterBody3D, hp: float, max_hp: float, speed: float, stopped: bool, dir_z: float, wheel_pivots: Array}


func _ready() -> void:
	add_to_group("mission_manager")
	_actors_root = Node3D.new()
	_actors_root.name = "MissionActors"
	add_child(_actors_root)

	_build_markers()

	if GameState:
		if not GameState.dialogue_choice_made.is_connected(_on_dialogue_choice):
			GameState.dialogue_choice_made.connect(_on_dialogue_choice)
		if not GameState.player_wasted.is_connected(_on_player_wasted):
			GameState.player_wasted.connect(_on_player_wasted)


func _process(delta: float) -> void:
	_anim_t += delta
	_animate_markers(delta)

	if not _active:
		_update_world_portal()
		return
	if GameState and (GameState.in_menu or GameState.is_paused or GameState.is_dead):
		return

	if _timer > 0.0:
		_timer = maxf(0.0, _timer - delta)
		if _timer <= 0.0:
			fail_mission("Time expired before objective completion!")
			return
		_sync_mission_state()

	if _dialogue_waiting:
		_dialogue_elapsed += delta

	_update_enemies(delta)
	_update_courier_truck(delta)
	_evaluate_mission_logic(delta)


func get_mission_count() -> int:
	return MISSIONS.size()


func get_mission_catalog() -> Array[Dictionary]:
	return MISSIONS


func get_mission_spec(idx: int) -> Dictionary:
	if idx < 0 or idx >= MISSIONS.size():
		return {}
	return MISSIONS[idx]


func is_mission_active() -> bool:
	return _active


func get_active_marker() -> Vector3:
	return _marker_pos if _active else Vector3.ZERO


func start_next_mission() -> bool:
	return start_mission(clampi(GameState.mission_index, 0, MISSIONS.size() - 1))


func retry_mission() -> bool:
	return start_mission(clampi(_last_failed_idx, 0, MISSIONS.size() - 1))


func cancel_mission() -> void:
	if not _active:
		return
	_cleanup_mission()
	_active = false
	_timer = -1.0
	_objective_text = ""
	_marker_pos = Vector3.ZERO
	_update_marker_visuals()
	GameState.active_mission_info = {}
	GameState.mission_changed.emit({})


func start_mission(idx: int = -1) -> bool:
	var target_idx := idx if idx >= 0 else GameState.mission_index
	target_idx = clampi(target_idx, 0, MISSIONS.size() - 1)
	_cleanup_mission()

	_active = true
	_mission_idx = target_idx
	_last_failed_idx = target_idx
	_stage = 0
	_timer = -1.0
	_dialogue_waiting = false
	_dialogue_elapsed = 0.0
	_has_secondary = false
	_beacons.clear()
	GameState.mission_index = target_idx

	_setup_mission_stage_0(target_idx)
	_update_marker_visuals()
	var info := _build_info_dict()
	GameState.active_mission_info = info
	GameState.mission_changed.emit(info)
	mission_started.emit(target_idx, info)

	var spec := MISSIONS[target_idx]
	GameState.notify("Mission %d: %s" % [target_idx + 1, spec["title"]], _objective_text, "info")
	ProcAssets.play_sfx("enter")
	return true


func complete_mission(override_reward: int = -1) -> void:
	if not _active:
		return
	var idx := _mission_idx
	var spec := MISSIONS[idx]
	var reward := override_reward if override_reward >= 0 else int(spec["reward"])
	_cleanup_mission()

	_active = false
	_timer = -1.0
	_objective_text = ""
	_marker_pos = Vector3.ZERO
	_update_marker_visuals()

	GameState.add_money(reward)
	GameState.missions_completed = maxi(GameState.missions_completed + 1, idx + 1)
	GameState.mission_index = (idx + 1) % MISSIONS.size()
	GameState.active_mission_info = {}
	GameState.mission_changed.emit({})
	mission_completed.emit(idx, reward)
	ProcAssets.play_sfx("pickup")

	if idx == 9:
		GameState.notify("SOLARA RECKONING COMPLETE!", "Victor Vega defeated! Claimed $%d finale!" % reward, "success")
	else:
		GameState.notify("Mission Passed: %s" % spec["title"], "+$%d Reward" % reward, "success")


func fail_mission(reason: String = "Mission failed") -> void:
	if not _active:
		return
	var idx := _mission_idx
	_last_failed_idx = idx
	_cleanup_mission()
	_active = false
	_timer = -1.0
	_objective_text = ""
	_marker_pos = Vector3.ZERO
	_update_marker_visuals()

	GameState.active_mission_info = {}
	GameState.mission_changed.emit({})
	mission_failed.emit(idx, reason)
	GameState.notify("Mission Failed", "%s (Retry from Phone/Map)" % reason, "warning")


func _setup_mission_stage_0(idx: int) -> void:
	match idx:
		0: # Harbor Arrival: Drive Downtown -> Bayview Marina & meet Tomas Vera
			var pos := Vector3(240.0, CityData.get_drive_height(240.0, 488.0), 488.0)
			_marker_pos = pos
			_objective_text = "Drive to Bayview Marina & meet Tomas Vera"
			_spawn_friendly_npc("Tomas Vera", pos + Vector3(1.5, 0.0, 1.5), PI, "npc", "resort", "Swept")

		1: # Boardwalk Drop: Deliver package at Sunset Boardwalk & evade thugs
			var y := maxf(0.0, CityData.get_drive_height(332.0, 210.0))
			var pos := Vector3(332.0, y, 210.0)
			_marker_pos = pos
			_objective_text = "Deliver courier package to Sunset Boardwalk"
			_spawn_crate_prop(pos, Color("#e0a458"), "DROP")

		2: # Old Town Debt: Confront Los Manglares lookout in Old Town
			var pos := Vector3(-128.0, CityData.get_drive_height(-128.0, 180.0), 180.0)
			_marker_pos = pos
			_objective_text = "Confront Los Manglares lookout in Old Town"
			_spawn_enemy(pos + Vector3(-2.5, 0.0, 2.0), "gang_manglar", "pistol", 70.0, false)
			_spawn_enemy(pos + Vector3(3.0, 0.0, 3.5), "gang_manglar", "pistol", 75.0, false)
			_spawn_enemy(pos + Vector3(0.0, 0.0, -3.5), "gang_manglar", "smg", 90.0, false)

		3: # Swamp Ledger: Wade/boat into Mangrove Swamps to recover drowned manifest crate
			var sx := -442.0
			var sz := 452.0
			var sy := maxf(CityData.WATER_Y + 0.15, CityData.get_ground_height(sx, sz))
			var pos := Vector3(sx, sy, sz)
			_marker_pos = pos
			_objective_text = "Recover the drowned Vega manifest crate in Mangrove Swamps"
			_spawn_crate_prop(pos, Color("#4ba3a6"), "MANIFEST")
			_spawn_enemy(Vector3(-372.0, maxf(CityData.WATER_Y + 0.1, CityData.get_ground_height(-372.0, 428.0)), 428.0), "gang_manglar", "pistol", 70.0, false)

		4: # Port Sabotage: Disable 2 Vega cargo beacons at Commercial Port
			var b1 := Vector3(-104.0, CityData.get_drive_height(-104.0, 466.0), 466.0)
			var b2 := Vector3(64.0, CityData.get_drive_height(64.0, 466.0), 466.0)
			var n1 := _spawn_beacon_prop(b1, "BEACON A")
			var n2 := _spawn_beacon_prop(b2, "BEACON B")
			_beacons = [
				{"pos": b1, "node": n1, "disabled": false},
				{"pos": b2, "node": n2, "disabled": false},
			]
			_marker_pos = b1
			_secondary_pos = b2
			_has_secondary = true
			_objective_text = "Disable 2 Vega cargo beacons at Commercial Port (0/2)"
			_spawn_enemy(b1 + Vector3(4.5, 0.0, -4.0), "gang_redline", "pistol", 75.0, false)
			_spawn_enemy(b2 + Vector3(-4.5, 0.0, -4.0), "gang_redline", "smg", 80.0, false)

		5: # Bridge Blockade: Race across Harbor Bridge in a sports car under time pressure
			var start_pos := Vector3(80.0, CityData.get_drive_height(80.0, 450.0), 450.0)
			_bridge_cps = [
				Vector3(80.0, CityData.get_drive_height(80.0, 520.0), 520.0),
				Vector3(80.0, CityData.get_drive_height(80.0, 600.0), 600.0),
				Vector3(80.0, CityData.get_drive_height(80.0, 680.0), 680.0),
				Vector3(80.0, CityData.get_drive_height(80.0, 725.0), 725.0),
			]
			_bridge_cp_idx = 0
			_ensure_vehicle_near("sports", Vector3(80.0, 0.0, 444.0), PI, Color("#e0a458"))
			if GameState.in_vehicle and _get_player_pos().distance_to(start_pos) < 55.0:
				_stage = 1
				_timer = 55.0
				_marker_pos = _bridge_cps[0]
				_objective_text = "Sprint across Harbor Bridge (1/4 checkpoints)"
			else:
				_marker_pos = start_pos
				_objective_text = "Board the Dorado GT Sports Car at Harbor Bridge approach"

		6: # Highway Intercept: Ram/stop Vega courier truck on Coastal Highway
			var truck_start := Vector3(280.0, CityData.get_drive_height(280.0, -320.0), -320.0)
			_spawn_courier_truck(truck_start)
			_marker_pos = truck_start
			_objective_text = "Intercept & disable the Vega courier truck on Coastal Highway (100%)"

		7: # Suburban Safe: Meet Elena Cruz in Palms Suburbs & make branching dialogue choice
			var pos := CityData.get_safe_offroad_pos(-220.0, -120.0)
			_marker_pos = pos
			_objective_text = "Meet Elena Cruz in Palms Suburbs"
			_spawn_friendly_npc("Elena Cruz", pos + Vector3(-1.5, 0.0, -1.5), 0.3, "cami", "resort", "Bob")

		8: # Marina Escape: Pilot speedboat from Outer Cay back to Coral Beach evading 3-star heat
			var boat_pos := Vector3(160.0, CityData.WATER_Y, 616.0)
			_ensure_vehicle_near("boat", boat_pos, -0.35, Color("#f4efe6"))
			if _is_player_on_boat():
				_stage = 1
				_marker_pos = Vector3(382.0, CityData.WATER_Y, 120.0)
				_objective_text = "Pilot the speedboat to Coral Beach & evade 3-star heat!"
				GameState.set_wanted(3, true)
			else:
				_marker_pos = boat_pos
				_objective_text = "Board the moored speedboat at Outer Cay north cove"

		9: # Solara Reckoning: Storm Downtown Vega Tower plaza, defeat Victor Vega's guards, claim $15,000
			var plaza := CityData.get_safe_offroad_pos(54.0, -96.0)
			_marker_pos = plaza
			_objective_text = "Storm Downtown Vega Tower Plaza & defeat Victor Vega's squad"
			_spawn_enemy(plaza + Vector3(-5.0, 0.0, 4.0), "gang_redline", "smg", 85.0, false)
			_spawn_enemy(plaza + Vector3(5.0, 0.0, 4.0), "gang_redline", "smg", 85.0, false)
			_spawn_enemy(plaza + Vector3(-4.0, 0.0, -5.0), "gang_redline", "rifle", 95.0, false)
			_spawn_enemy(plaza + Vector3(4.0, 0.0, -5.0), "gang_redline", "shotgun", 100.0, false)
			_spawn_enemy(plaza + Vector3(0.0, 0.0, -7.5), "swat", "rifle", 180.0, true)


func _evaluate_mission_logic(_delta: float) -> void:
	var p_pos := _get_player_pos()

	match _mission_idx:
		0: # Harbor Arrival
			if _stage == 0 and p_pos.distance_to(_marker_pos) <= 7.0:
				_stage = 1
				_dialogue_waiting = true
				_dialogue_elapsed = 0.0
				_objective_text = "Speak with Tomas Vera"
				_sync_mission_state()
				GameState.dialogue_requested.emit(
					"Tomas Vera",
					"Vega Logistics seized Bayview Marina overnight. Help us trace their shipments across Solara Bay — start at the Sunset Boardwalk drop.",
					["We're shutting Vega down.", "Keep the payouts coming."]
				)
			elif _stage == 1 and _dialogue_waiting and _dialogue_elapsed > 1.0 and Input.is_action_just_pressed("interact") and p_pos.distance_to(_marker_pos) <= 8.0:
				_dialogue_waiting = false
				complete_mission()

		1: # Boardwalk Drop
			if _stage == 0 and p_pos.distance_to(_marker_pos) <= 5.0:
				_stage = 1
				_clear_props()
				var escape_pt := Vector3(280.0, CityData.get_drive_height(280.0, 60.0), 60.0)
				_marker_pos = escape_pt
				_objective_text = "Evade Vega street thugs & reach Coastal Ave!"
				_spawn_enemy(Vector3(308.0, 0.0, 200.0), "gang_redline", "pistol", 70.0, false)
				_spawn_enemy(Vector3(312.0, 0.0, 224.0), "gang_redline", "pistol", 70.0, false)
				_update_marker_visuals()
				_sync_mission_state()
				GameState.notify("Ambush!", "Vega street thugs spotted the drop — escape or neutralize them!", "warning")
			elif _stage == 1:
				var alive := _count_alive_enemies()
				if alive == 0 or p_pos.distance_to(_marker_pos) <= 9.0:
					complete_mission()

		2: # Old Town Debt
			var alive := _count_alive_enemies()
			if _stage == 0 and p_pos.distance_to(_marker_pos) <= 28.0:
				_stage = 1
				_objective_text = "Defeat Los Manglares enforcers (%d/3 remaining)" % alive
				_sync_mission_state()
				GameState.notify("Old Town Standoff", "Los Manglares opened fire — clear all 3 enforcers!", "warning")
			if alive == 0:
				complete_mission()
			elif _stage == 1:
				_objective_text = "Defeat Los Manglares enforcers (%d/3 remaining)" % alive
				_sync_mission_state()

		3: # Swamp Ledger
			if _stage == 0 and p_pos.distance_to(_marker_pos) <= 5.5:
				_stage = 1
				_clear_props()
				var road_pt := Vector3(-320.0, CityData.get_drive_height(-320.0, 280.0), 280.0)
				_marker_pos = road_pt
				_objective_text = "Escape Mangrove Swamps to Old Town Road (-320, 280)"
				_update_marker_visuals()
				_sync_mission_state()
				ProcAssets.play_sfx("pickup")
				GameState.notify("Manifest Recovered", "Bring the ledger back to paved road!", "success")
			elif _stage == 1 and p_pos.distance_to(_marker_pos) <= 9.0:
				complete_mission()

		4: # Port Sabotage
			var done_count := 0
			var next_pos := Vector3.ZERO
			var second_pos := Vector3.ZERO
			for b in _beacons:
				if bool(b["disabled"]):
					done_count += 1
				else:
					var bpos: Vector3 = b["pos"]
					if p_pos.distance_to(bpos) <= 4.5:
						b["disabled"] = true
						done_count += 1
						_disable_beacon_visual(b["node"])
						ProcAssets.play_sfx("explosion", bpos)
						GameState.notify("Beacon Sabotaged", "Cargo relay disabled (%d/2)" % done_count, "info")
					elif next_pos == Vector3.ZERO:
						next_pos = bpos
					else:
						second_pos = bpos
			if done_count >= _beacons.size():
				complete_mission()
				return
			if next_pos != Vector3.ZERO:
				_marker_pos = next_pos
				_secondary_pos = second_pos
				_has_secondary = (second_pos != Vector3.ZERO)
				_objective_text = "Disable Vega cargo beacons at Commercial Port (%d/2)" % done_count
				_update_marker_visuals()
				_sync_mission_state()

		5: # Bridge Blockade
			if _stage == 0:
				if GameState.in_vehicle and p_pos.distance_to(_marker_pos) <= 20.0:
					if not _is_player_in_sports_car():
						_objective_text = "Board the Dorado GT Sports Car (must drive a sports car)!"
						_sync_mission_state()
						return
					_stage = 1
					_timer = 55.0
					_bridge_cp_idx = 0
					_marker_pos = _bridge_cps[0]
					_objective_text = "Race across Harbor Bridge! (1/%d)" % _bridge_cps.size()
					_update_marker_visuals()
					_sync_mission_state()
					ProcAssets.play_sfx("horn")
			elif _stage == 1:
				if p_pos.distance_to(_marker_pos) <= 13.0:
					_bridge_cp_idx += 1
					ProcAssets.play_sfx("pickup")
					if _bridge_cp_idx >= _bridge_cps.size():
						complete_mission()
						return
					_marker_pos = _bridge_cps[_bridge_cp_idx]
					_objective_text = "Race across Harbor Bridge! (%d/%d)" % [_bridge_cp_idx + 1, _bridge_cps.size()]
					_update_marker_visuals()
					_sync_mission_state()

		6: # Highway Intercept
			if _stage == 0:
				if not _courier_truck.is_empty() and is_instance_valid(_courier_truck["body"]):
					var tbody := _courier_truck["body"] as Node3D
					_marker_pos = tbody.global_position + Vector3(0.0, 1.2, 0.0)
					_update_marker_visuals()
					var hp_pct := int(ceil((float(_courier_truck["hp"]) / float(_courier_truck["max_hp"])) * 100.0))
					_objective_text = "Ram or shoot Vega Courier Truck (%d%% hull)" % maxi(0, hp_pct)
					_sync_mission_state()
					if bool(_courier_truck["stopped"]):
						_stage = 1
						_marker_pos = tbody.global_position + Vector3(2.8, 0.4, 0.0)
						_spawn_crate_prop(_marker_pos, Color("#e0a458"), "KEY")
						_objective_text = "Collect Vega Drive Key beside the disabled truck"
						_update_marker_visuals()
						_sync_mission_state()
			elif _stage == 1 and p_pos.distance_to(_marker_pos) <= 6.0:
				complete_mission()

		7: # Suburban Safe
			if _stage == 0 and p_pos.distance_to(_marker_pos) <= 7.0:
				_stage = 1
				_dialogue_waiting = true
				_dialogue_elapsed = 0.0
				_objective_text = "Choose how to handle Vega's Vault Cipher"
				_sync_mission_state()
				GameState.dialogue_requested.emit(
					"Elena Cruz",
					"I locked Victor Vega's vault cipher inside the safe. Turn it over to Port Customs for a clean takedown, or fence it to the Syndicate for $5,000?",
					["Hand cipher to Port Customs ($3,500)", "Fence cipher underground ($5,000, +2★ Heat)"]
				)
			elif _stage == 1 and _dialogue_waiting and _dialogue_elapsed > 1.0 and Input.is_action_just_pressed("interact") and p_pos.distance_to(_marker_pos) <= 8.0:
				_on_dialogue_choice(0)

		8: # Marina Escape
			if _stage == 0:
				if _is_player_on_boat():
					_stage = 1
					_marker_pos = Vector3(382.0, CityData.WATER_Y + 0.5, 120.0)
					_objective_text = "Pilot speedboat back to Coral Beach evading 3-star heat!"
					_update_marker_visuals()
					_sync_mission_state()
					GameState.set_wanted(3, true)
					GameState.notify("Harbor Pursuit!", "3-Star patrol alerted — race north to Coral Beach!", "warning")
			elif _stage == 1 and p_pos.distance_to(_marker_pos) <= 18.0:
				if not _is_player_on_boat():
					_objective_text = "Return to your speedboat to reach Coral Beach!"
					_sync_mission_state()
					return
				if GameState.wanted_stars > 0 and _nearest_cop_dist(p_pos) < 110.0:
					_objective_text = "Shake Solara PD patrol (>110m away) before docking!"
					_sync_mission_state()
					return
				GameState.set_wanted(0, false)
				complete_mission()

		9: # Solara Reckoning
			var alive := _count_alive_enemies()
			if alive == 0:
				complete_mission(15000)
			else:
				_objective_text = "Defeat Victor Vega & tower guards (%d remaining)" % alive
				_sync_mission_state()


func _on_dialogue_choice(choice_index: int) -> void:
	if not _active or not _dialogue_waiting:
		return
	_dialogue_waiting = false
	_branch_choice = choice_index
	if _mission_idx == 0:
		complete_mission()
	elif _mission_idx == 7:
		if choice_index == 1:
			GameState.set_wanted(2, false)
			GameState.notify("Syndicate Deal", "Fenced cipher for $5,000 — watch out for Solara PD!", "warning")
			complete_mission(5000)
		else:
			GameState.notify("Customs Alliance", "Port Customs cleared the path to Vega Tower!", "success")
			complete_mission(3500)


func _on_player_wasted() -> void:
	if _active:
		fail_mission("Protagonist incapacitated!")


func _update_enemies(delta: float) -> void:
	var p_pos := _get_player_pos()
	var veh := GameState.current_vehicle
	var veh_speed := 0.0
	if GameState.in_vehicle and is_instance_valid(veh):
		var v_val: Variant = veh.get("velocity")
		if v_val is Vector3:
			veh_speed = (v_val as Vector3).length()

	for entry in _enemies:
		var body: CharacterBody3D = entry["body"]
		if not is_instance_valid(body) or bool(entry["dead"]):
			continue

		var rig: Node3D = entry["rig"]
		var to_p := p_pos - body.global_position
		to_p.y = 0.0
		var dist := to_p.length()

		# Vehicle ram check
		if GameState.in_vehicle and is_instance_valid(veh) and veh_speed > 5.5 and dist < 2.6:
			_damage_enemy_entry(entry, veh_speed * 5.0, (body.global_position - p_pos).normalized())
			if bool(entry["dead"]):
				continue

		var move_dir := Vector3.ZERO
		var anim := "idle"
		var spd_norm := 0.0
		if dist > 0.2:
			var target_yaw := atan2(-to_p.x, -to_p.z)
			body.rotation.y = lerp_angle(body.rotation.y, target_yaw, clampf(delta * 7.0, 0.0, 1.0))

		if dist < 48.0 and dist > 11.0:
			move_dir = to_p.normalized() * 3.8
			anim = "walk"
			spd_norm = 0.75
		elif dist <= 11.0 and dist > 4.0:
			anim = "aim"
			spd_norm = 0.0

		body.velocity = Vector3(move_dir.x, 0.0, move_dir.z)
		body.move_and_slide()
		var gh := CityData.get_drive_height(body.global_position.x, body.global_position.z)
		body.global_position.y = maxf(gh, CityData.WATER_Y + 0.05)

		if dist < 38.0:
			entry["fire_cd"] = float(entry["fire_cd"]) - delta
			if float(entry["fire_cd"]) <= 0.0:
				var wid := String(entry["weapon"])
				entry["fire_cd"] = 1.15 if wid == "smg" else (1.45 if wid == "rifle" else 1.85)
				anim = "shoot"
				var origin: Vector3 = rig.call("get_muzzle_world_position") if (is_instance_valid(rig) and rig.has_method("get_muzzle_world_position")) else body.global_position + Vector3(0.0, 1.35, 0.0)
				var raw_dir := (p_pos + Vector3(0.0, 1.1, 0.0) - origin).normalized()
				var spread := Vector3(randf_range(-0.04, 0.04), randf_range(-0.02, 0.02), randf_range(-0.04, 0.04))
				var aim_dir := (raw_dir + spread).normalized()
				ProcAssets.play_sfx(wid, origin, -4.0)
				if is_instance_valid(rig) and rig.has_method("trigger_recoil"):
					rig.call("trigger_recoil", 0.75)
				var dmg := 9.0 if bool(entry["is_boss"]) else 6.0
				var pp := get_tree().get_first_node_in_group("projectile_pool") if get_tree() != null else null
				if not GameState.combat_shot_fired.get_connections().is_empty():
					GameState.combat_shot_fired.emit(origin, aim_dir, wid, "enemy")
				elif pp != null and pp.has_method("fire_projectile"):
					pp.call("fire_projectile", origin, aim_dir, 95.0, dmg, "enemy", 55.0)
				else:
					if dist < 32.0 and randf() < (0.48 if bool(entry["is_boss"]) else 0.34):
						GameState.damage_player(dmg)

		if is_instance_valid(rig) and rig.has_method("update_pose"):
			rig.call("update_pose", delta, anim, spd_norm, 0.0, String(entry["weapon"]))


func _update_courier_truck(delta: float) -> void:
	if _courier_truck.is_empty() or not is_instance_valid(_courier_truck["body"]):
		return
	var body := _courier_truck["body"] as CharacterBody3D
	if bool(_courier_truck["stopped"]):
		return

	var spd := float(_courier_truck["speed"])
	var dir_z := float(_courier_truck["dir_z"])
	var next_z := body.global_position.z + dir_z * spd * delta
	if next_z > 360.0:
		dir_z = -1.0
		_courier_truck["dir_z"] = dir_z
	elif next_z < -420.0:
		dir_z = 1.0
		_courier_truck["dir_z"] = dir_z

	body.global_position.x = 280.0
	body.global_position.z = next_z
	body.global_position.y = CityData.get_drive_height(280.0, next_z)
	body.rotation.y = PI if dir_z > 0.0 else 0.0

	for wp in _courier_truck.get("wheel_pivots", []):
		if is_instance_valid(wp):
			(wp as Node3D).rotate_x(-spd * delta * 1.9)

	# Kinetic ram detection with player's current vehicle
	if GameState.in_vehicle and is_instance_valid(GameState.current_vehicle):
		var pveh := GameState.current_vehicle as Node3D
		var d := pveh.global_position.distance_to(body.global_position)
		var v_val: Variant = pveh.get("velocity")
		var pspd := (v_val as Vector3).length() if v_val is Vector3 else 0.0
		var ram_cd := float(_courier_truck.get("ram_cd", 0.0))
		if ram_cd > 0.0:
			_courier_truck["ram_cd"] = ram_cd - delta
		elif d < 4.4 and pspd > 5.0:
			_courier_truck["ram_cd"] = 0.65
			var dmg := clampf(pspd * 2.4, 14.0, 48.0)
			_damage_courier_truck(dmg)
			ProcAssets.play_sfx("hit", body.global_position)


func _damage_courier_truck(amount: float) -> void:
	if _courier_truck.is_empty() or bool(_courier_truck["stopped"]):
		return
	var next_hp := maxf(0.0, float(_courier_truck["hp"]) - amount)
	_courier_truck["hp"] = next_hp
	if next_hp <= 0.0:
		_courier_truck["stopped"] = true
		_courier_truck["speed"] = 0.0
		var body := _courier_truck["body"] as Node3D
		if is_instance_valid(body):
			ProcAssets.play_sfx("explosion", body.global_position)
		GameState.notify("Truck Disabled!", "Vega Courier Truck stopped — grab the Drive Key!", "success")


func _damage_enemy_entry(entry: Dictionary, amount: float, hit_dir: Vector3 = Vector3.BACK) -> void:
	if bool(entry["dead"]):
		return
	var hp := float(entry["hp"]) - amount
	entry["hp"] = hp
	var rig: Node3D = entry["rig"]
	var body: CharacterBody3D = entry["body"]
	if hp <= 0.0:
		entry["dead"] = true
		if is_instance_valid(rig) and rig.has_method("update_pose"):
			rig.call("update_pose", 0.05, "dead", 0.0, 0.0, "fists")
		if is_instance_valid(body):
			body.collision_layer = 0
			body.collision_mask = 0
			ProcAssets.play_sfx("hit", body.global_position)
	else:
		if is_instance_valid(rig) and rig.has_method("trigger_hit_react"):
			rig.call("trigger_hit_react", hit_dir)


func _count_alive_enemies() -> int:
	var n := 0
	for e in _enemies:
		if not bool(e["dead"]) and is_instance_valid(e["body"]):
			n += 1
	return n


func _spawn_enemy(pos: Vector3, role: String, weapon: String, hp: float, is_boss: bool) -> void:
	var body := _MissionEnemyBody.new()
	body.name = "MissionEnemy_%d" % _enemies.size()
	body.collision_layer = 1
	body.collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.78
	col.shape = cap
	col.position = Vector3(0.0, 0.9, 0.0)
	body.add_child(col)

	var rig: Node3D = HumanRigScript.new()
	rig.name = "HumanRig"
	body.add_child(rig)
	rig.call("setup_character", role, "", "", null)
	rig.call("set_weapon_visual", weapon)
	if is_boss:
		rig.call("set_armor_visible", true)

	# Small floating red target chevron above head so hostiles stand out cleanly
	var tag := MeshInstance3D.new()
	var diam := BoxMesh.new()
	diam.size = Vector3(0.24, 0.24, 0.24)
	tag.mesh = diam
	tag.position = Vector3(0.0, 2.22, 0.0)
	tag.rotation_degrees = Vector3(45.0, 45.0, 0.0)
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color("#e0a458") if is_boss else Color("#d96b52")
	tmat.emission_enabled = true
	tmat.emission = tmat.albedo_color
	tmat.emission_energy_multiplier = 2.2
	tag.material_override = tmat
	body.add_child(tag)

	body.add_to_group("mission_enemies")
	body.add_to_group("damageable")
	body.add_to_group("npcs")
	body.set_meta("mission_enemy", true)
	_actors_root.add_child(body)
	body.global_position = pos

	var entry := {
		"body": body,
		"rig": rig,
		"hp": hp,
		"max_hp": hp,
		"dead": false,
		"fire_cd": randf_range(0.6, 1.4),
		"weapon": weapon,
		"is_boss": is_boss,
	}
	body.damage_cb = func(amt: float, dir: Vector3): _damage_enemy_entry(entry, amt, dir)
	_enemies.append(entry)


func _spawn_friendly_npc(npc_name: String, pos: Vector3, yaw: float, role: String, outfit: String, hair: String) -> void:
	var root := Node3D.new()
	root.name = npc_name.replace(" ", "_")
	var rig: Node3D = HumanRigScript.new()
	root.add_child(rig)
	rig.call("setup_character", role, outfit, hair, null)
	rig.call("update_pose", 0.016, "idle", 0.0, 0.0, "fists")
	_actors_root.add_child(root)
	root.global_position = pos
	root.rotation.y = yaw
	_props.append(root)


func _spawn_crate_prop(pos: Vector3, accent: Color, label: String) -> Node3D:
	var root := Node3D.new()
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.1, 0.75, 0.85)
	mesh_inst.mesh = box
	mesh_inst.position = Vector3(0.0, 0.38, 0.0)
	mesh_inst.material_override = ProcAssets.make_sign_material(label, accent, Color("#151c24"), 1.6)
	root.add_child(mesh_inst)
	_actors_root.add_child(root)
	root.global_position = pos
	_props.append(root)
	return root


func _spawn_beacon_prop(pos: Vector3, label: String) -> Node3D:
	var root := Node3D.new()
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.45
	cyl.bottom_radius = 0.55
	cyl.height = 1.6
	base.mesh = cyl
	base.position = Vector3(0.0, 0.8, 0.0)
	base.material_override = ProcAssets.get_material("dark_metal")
	root.add_child(base)

	var orb := MeshInstance3D.new()
	orb.name = "BeaconOrb"
	var sph := SphereMesh.new()
	sph.radius = 0.32
	sph.height = 0.64
	orb.mesh = sph
	orb.position = Vector3(0.0, 1.85, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#ff4747")
	mat.emission_enabled = true
	mat.emission = Color("#ff4747")
	mat.emission_energy_multiplier = 3.0
	orb.material_override = mat
	root.add_child(orb)

	var panel := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(1.1, 0.32, 0.08)
	panel.mesh = pm
	panel.position = Vector3(0.0, 1.25, 0.55)
	panel.material_override = ProcAssets.make_sign_material(label, Color("#d96b52"), Color("#0c1218"), 2.0)
	root.add_child(panel)

	_actors_root.add_child(root)
	root.global_position = pos
	_props.append(root)
	return root


func _disable_beacon_visual(node: Node3D) -> void:
	if not is_instance_valid(node):
		return
	var orb := node.get_node_or_null("BeaconOrb") as MeshInstance3D
	if orb and orb.material_override is StandardMaterial3D:
		var m := orb.material_override as StandardMaterial3D
		m.albedo_color = Color("#4ba3a6")
		m.emission = Color("#4ba3a6")
		m.emission_energy_multiplier = 0.7


func _spawn_courier_truck(pos: Vector3) -> void:
	var body := _MissionEnemyBody.new()
	body.name = "VegaCourierTruck"
	body.collision_layer = 1
	body.collision_mask = 1
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 2.2, 5.4)
	col.shape = box
	col.position = Vector3(0.0, 1.25, 0.0)
	body.add_child(col)

	var cab := MeshInstance3D.new()
	var cab_m := BoxMesh.new()
	cab_m.size = Vector3(2.05, 1.55, 1.75)
	cab.mesh = cab_m
	cab.position = Vector3(0.0, 1.2, -1.75)
	cab.material_override = ProcAssets.get_material("dark_metal")
	body.add_child(cab)

	var cargo := MeshInstance3D.new()
	var cargo_m := BoxMesh.new()
	cargo_m.size = Vector3(2.15, 1.95, 3.35)
	cargo.mesh = cargo_m
	cargo.position = Vector3(0.0, 1.45, 0.95)
	cargo.material_override = ProcAssets.make_sign_material("VEGA LOGISTICS", Color("#d96b52"), Color("#16202a"), 1.5)
	body.add_child(cargo)

	var wheels: Array = []
	var w_offsets := [Vector3(-1.05, 0.45, -1.75), Vector3(1.05, 0.45, -1.75), Vector3(-1.05, 0.45, 1.75), Vector3(1.05, 0.45, 1.75)]
	for wo in w_offsets:
		var wp := Node3D.new()
		wp.position = wo
		var wm := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.45
		cyl.bottom_radius = 0.45
		cyl.height = 0.34
		wm.mesh = cyl
		wm.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		wm.material_override = ProcAssets.get_material("tire_rubber")
		wp.add_child(wm)
		body.add_child(wp)
		wheels.append(wp)

	body.add_to_group("mission_enemies")
	body.add_to_group("damageable")
	body.set_meta("mission_enemy", true)
	_actors_root.add_child(body)
	body.global_position = pos

	_courier_truck = {
		"body": body,
		"hp": 100.0,
		"max_hp": 100.0,
		"speed": 17.0,
		"stopped": false,
		"dir_z": 1.0,
		"ram_cd": 0.0,
		"wheel_pivots": wheels,
	}
	body.damage_cb = func(amt: float, _dir: Vector3): _damage_courier_truck(amt)
	_props.append(body)


func _ensure_vehicle_near(vtype: String, pos: Vector3, yaw: float, col: Color) -> void:
	var tree := get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group("vehicles"):
			if is_instance_valid(n) and n is Node3D:
				if String(n.get("vehicle_type")) == vtype and (n as Node3D).global_position.distance_to(pos) < 40.0:
					return
	GameState.vehicle_spawn_requested.emit(vtype, pos, yaw, col)


func _is_player_on_boat() -> bool:
	if not GameState.in_vehicle or not is_instance_valid(GameState.current_vehicle):
		return false
	var vt := String(GameState.current_vehicle.get("vehicle_type")).to_lower()
	return vt == "boat" or GameState.current_vehicle.is_in_group("boats")


func _is_player_in_sports_car() -> bool:
	if not GameState.in_vehicle or not is_instance_valid(GameState.current_vehicle):
		return false
	return String(GameState.current_vehicle.get("vehicle_type")).to_lower() == "sports"


func _nearest_cop_dist(p_pos: Vector3) -> float:
	var best := 9999.0
	if get_tree() == null:
		return best
	for grp in ["police", "police_vehicles"]:
		for n in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(n) and n is Node3D and (n as Node3D).visible and n.get("is_dead") != true:
				best = minf(best, (n as Node3D).global_position.distance_to(p_pos))
	return best


func get_portal_pos(idx: int) -> Vector3:
	match clampi(idx, 0, MISSIONS.size() - 1):
		0: return CityData.get_safe_offroad_pos(24.0, 48.0)
		1: return CityData.get_safe_offroad_pos(324.0, 210.0)
		2: return CityData.get_safe_offroad_pos(-132.0, 180.0)
		3: return CityData.get_safe_offroad_pos(-320.0, 280.0)
		4: return CityData.get_safe_offroad_pos(-40.0, 452.0)
		5: return CityData.get_safe_offroad_pos(80.0, 444.0)
		6: return CityData.get_safe_offroad_pos(268.0, -280.0)
		7: return CityData.get_safe_offroad_pos(-220.0, -120.0)
		8: return Vector3(160.0, CityData.WATER_Y + 0.5, 616.0)
		_: return CityData.get_safe_offroad_pos(54.0, -96.0)


func _update_world_portal() -> void:
	if _marker_root == null:
		return
	if GameState == null or GameState.in_menu or GameState.is_paused or GameState.in_interior:
		_marker_root.visible = false
		return
	var next_idx := clampi(GameState.mission_index, 0, MISSIONS.size() - 1)
	var portal_p := get_portal_pos(next_idx)
	_marker_root.visible = true
	_marker_root.global_position = portal_p
	if _secondary_root != null:
		_secondary_root.visible = false
	var p_pos := _get_player_pos()
	if p_pos.distance_to(portal_p) <= 4.5:
		start_mission(next_idx)


func _get_player_pos() -> Vector3:
	if GameState:
		return GameState.get_world_player_pos()
	return Vector3.ZERO


func _build_markers() -> void:
	_marker_root = Node3D.new()
	_marker_root.name = "MissionMarker"
	add_child(_marker_root)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color("#e0a458")
	ring_mat.emission_enabled = true
	ring_mat.emission = Color("#e0a458")
	ring_mat.emission_energy_multiplier = 2.6
	ring_mat.roughness = 0.2

	var torus := TorusMesh.new()
	torus.inner_radius = 2.25
	torus.outer_radius = 2.75
	torus.rings = 24
	torus.ring_segments = 12
	_marker_ring = MeshInstance3D.new()
	_marker_ring.mesh = torus
	_marker_ring.material_override = ring_mat
	_marker_ring.position = Vector3(0.0, 0.22, 0.0)
	_marker_root.add_child(_marker_ring)

	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_color = Color(0.88, 0.64, 0.35, 0.26)
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.emission_enabled = true
	beam_mat.emission = Color("#e0a458")
	beam_mat.emission_energy_multiplier = 1.6
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 1.35
	cyl.height = 28.0
	var pillar := MeshInstance3D.new()
	pillar.mesh = cyl
	pillar.material_override = beam_mat
	pillar.position = Vector3(0.0, 14.0, 0.0)
	_marker_root.add_child(pillar)

	var diam := BoxMesh.new()
	diam.size = Vector3(0.7, 0.7, 0.7)
	_marker_diamond = MeshInstance3D.new()
	_marker_diamond.mesh = diam
	_marker_diamond.material_override = ring_mat
	_marker_diamond.position = Vector3(0.0, 3.2, 0.0)
	_marker_diamond.rotation_degrees = Vector3(45.0, 0.0, 45.0)
	_marker_root.add_child(_marker_diamond)
	_marker_root.visible = false

	# Secondary marker for multi-target objectives (Port Sabotage beacons)
	_secondary_root = Node3D.new()
	_secondary_root.name = "MissionMarkerSecondary"
	add_child(_secondary_root)
	_secondary_ring = MeshInstance3D.new()
	_secondary_ring.mesh = torus
	_secondary_ring.material_override = ring_mat
	_secondary_ring.position = Vector3(0.0, 0.22, 0.0)
	_secondary_root.add_child(_secondary_ring)
	var pillar2 := MeshInstance3D.new()
	pillar2.mesh = cyl
	pillar2.material_override = beam_mat
	pillar2.position = Vector3(0.0, 14.0, 0.0)
	_secondary_root.add_child(pillar2)
	_secondary_root.visible = false


func _animate_markers(delta: float) -> void:
	if _marker_root.visible:
		_marker_ring.rotate_y(delta * 1.4)
		_marker_diamond.rotate_y(delta * 2.2)
		_marker_diamond.position.y = 3.2 + sin(_anim_t * 3.0) * 0.35
	if _secondary_root.visible:
		_secondary_ring.rotate_y(-delta * 1.4)


func _update_marker_visuals() -> void:
	_marker_root.visible = _active
	if _active:
		_marker_root.global_position = _marker_pos
	_secondary_root.visible = _active and _has_secondary
	if _secondary_root.visible:
		_secondary_root.global_position = _secondary_pos


func _build_info_dict() -> Dictionary:
	var spec := MISSIONS[_mission_idx]
	var dist_name := String(CityData.get_district(_marker_pos.x, _marker_pos.z).get("name", spec["district"]))
	return {
		"active": true,
		"index": _mission_idx,
		"id": spec["id"],
		"title": spec["title"],
		"objective": _objective_text,
		"stage": _stage,
		"marker": _marker_pos,
		"marker_pos": _marker_pos,
		"target_pos": _marker_pos,
		"has_target": true,
		"reward": int(spec["reward"]),
		"timer": _timer,
		"district": dist_name,
		"protagonist": GameState.protagonist_id,
	}


func _sync_mission_state() -> void:
	var info := _build_info_dict()
	GameState.active_mission_info = info
	GameState.mission_changed.emit(info)
	mission_updated.emit(info)


func _clear_props() -> void:
	for p in _props:
		if is_instance_valid(p):
			p.queue_free()
	_props.clear()


func _cleanup_mission() -> void:
	for e in _enemies:
		var b: Node = e.get("body", null)
		if is_instance_valid(b):
			b.queue_free()
	_enemies.clear()
	_clear_props()
	_courier_truck.clear()
	_beacons.clear()
	_has_secondary = false
	_dialogue_waiting = false


class _MissionEnemyBody extends CharacterBody3D:
	var damage_cb: Callable = Callable()

	func take_damage(amount: float, hit_dir: Vector3 = Vector3.BACK, _attacker: Node = null) -> void:
		if damage_cb.is_valid():
			damage_cb.call(amount, hit_dir)

	func apply_damage(amount: float, hit_dir: Vector3 = Vector3.BACK) -> void:
		take_damage(amount, hit_dir)

	func damage(amount: float) -> void:
		take_damage(amount, Vector3.BACK)
