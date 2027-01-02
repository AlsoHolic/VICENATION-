class_name ProjectilePool
extends Node3D

## Object-pooled tracer bolts, muzzle flashes, impact spark/blood bursts,
## explosion visuals, and crisp PhysicsRayQueryParameters3D + dynamic hit detection.

const POOL_TRACER := "vfx_tracer"
const POOL_MUZZLE := "vfx_muzzle"
const POOL_SPARK := "vfx_spark"
const POOL_BLOOD := "vfx_blood"
const POOL_EXPLOSION := "vfx_explosion"

var _pools_ready: bool = false
var _shared_meshes: Dictionary = {}
var _shared_mats: Dictionary = {}


func _ready() -> void:
	add_to_group("projectile_pool")
	_ensure_pools()
	if GameState and not GameState.combat_shot_fired.is_connected(_on_combat_shot_fired):
		GameState.combat_shot_fired.connect(_on_combat_shot_fired)


func _exit_tree() -> void:
	if GameState and GameState.combat_shot_fired.is_connected(_on_combat_shot_fired):
		GameState.combat_shot_fired.disconnect(_on_combat_shot_fired)
	if ObjectPool:
		for pname in [POOL_TRACER, POOL_MUZZLE, POOL_SPARK, POOL_BLOOD, POOL_EXPLOSION]:
			ObjectPool.clear_pool(pname)
	_pools_ready = false


func _on_combat_shot_fired(origin: Vector3, dir: Vector3, weapon_id: String, shooter_tag: String) -> void:
	if shooter_tag == "player":
		return # Player fires directly via fire_projectile or handled once player.gd contract verified
	var spec: Dictionary = CityData.WEAPONS.get(weapon_id, CityData.WEAPONS.get("pistol", {}))
	var base_dmg := float(spec.get("damage", 16.0))
	var dmg := clampf(base_dmg * 0.35, 5.0, 12.0)
	var range_m := float(spec.get("range", 55.0))
	fire_projectile(origin, dir, 105.0, dmg, shooter_tag, range_m)


func _ensure_pools() -> void:
	if _pools_ready:
		return
	_pools_ready = true
	_build_shared_resources()
	if not ObjectPool:
		return
	ObjectPool.register_factory(POOL_TRACER, _make_tracer_node, 24, self)
	ObjectPool.register_factory(POOL_MUZZLE, _make_muzzle_node, 10, self)
	ObjectPool.register_factory(POOL_SPARK, _make_spark_node, 14, self)
	ObjectPool.register_factory(POOL_BLOOD, _make_blood_node, 14, self)
	ObjectPool.register_factory(POOL_EXPLOSION, _make_explosion_node, 4, self)


func _build_shared_resources() -> void:
	if not _shared_meshes.is_empty():
		return
	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.038, 0.038, 1.35)
	_shared_meshes["tracer"] = tracer_mesh

	var muzzle_mesh := SphereMesh.new()
	muzzle_mesh.radius = 0.14
	muzzle_mesh.height = 0.28
	muzzle_mesh.radial_segments = 8
	muzzle_mesh.rings = 5
	_shared_meshes["muzzle"] = muzzle_mesh

	var muzzle_fin := BoxMesh.new()
	muzzle_fin.size = Vector3(0.36, 0.06, 0.06)
	_shared_meshes["muzzle_fin"] = muzzle_fin

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.045, 0.045, 0.16)
	_shared_meshes["spark"] = spark_mesh

	var blood_mesh := SphereMesh.new()
	blood_mesh.radius = 0.055
	blood_mesh.height = 0.11
	blood_mesh.radial_segments = 6
	blood_mesh.rings = 4
	_shared_meshes["blood"] = blood_mesh

	var exp_mesh := SphereMesh.new()
	exp_mesh.radius = 0.85
	exp_mesh.height = 1.7
	exp_mesh.radial_segments = 12
	exp_mesh.rings = 8
	_shared_meshes["explosion"] = exp_mesh

	var mat_tracer := StandardMaterial3D.new()
	mat_tracer.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_tracer.albedo_color = Color("#ffe38f")
	mat_tracer.emission_enabled = true
	mat_tracer.emission = Color("#ffbe4f")
	mat_tracer.emission_energy_multiplier = 3.2
	_shared_mats["tracer"] = mat_tracer

	var mat_muzzle := StandardMaterial3D.new()
	mat_muzzle.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_muzzle.albedo_color = Color("#fff0b5")
	mat_muzzle.emission_enabled = true
	mat_muzzle.emission = Color("#ff9c33")
	mat_muzzle.emission_energy_multiplier = 4.0
	mat_muzzle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shared_mats["muzzle"] = mat_muzzle

	var mat_spark := StandardMaterial3D.new()
	mat_spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_spark.albedo_color = Color("#ffd470")
	mat_spark.emission_enabled = true
	mat_spark.emission = Color("#ff9436")
	mat_spark.emission_energy_multiplier = 2.8
	_shared_mats["spark"] = mat_spark

	var mat_blood := StandardMaterial3D.new()
	mat_blood.albedo_color = Color("#8f161a")
	mat_blood.roughness = 0.32
	mat_blood.emission_enabled = true
	mat_blood.emission = Color("#4a080a")
	mat_blood.emission_energy_multiplier = 0.6
	_shared_mats["blood"] = mat_blood

	var mat_exp_core := StandardMaterial3D.new()
	mat_exp_core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_exp_core.albedo_color = Color("#ffb347")
	mat_exp_core.emission_enabled = true
	mat_exp_core.emission = Color("#ff5b1f")
	mat_exp_core.emission_energy_multiplier = 3.8
	mat_exp_core.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shared_mats["exp_core"] = mat_exp_core

	var mat_exp_smoke := StandardMaterial3D.new()
	mat_exp_smoke.albedo_color = Color(0.18, 0.17, 0.18, 0.82)
	mat_exp_smoke.roughness = 0.95
	mat_exp_smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shared_mats["exp_smoke"] = mat_exp_smoke


func fire_projectile(
	origin: Vector3,
	dir: Vector3,
	speed: float = 120.0,
	damage: float = 24.0,
	shooter_tag: String = "player",
	range_m: float = 90.0
) -> Dictionary:
	_ensure_pools()

	var n_dir := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var max_dist := maxf(range_m, 1.0)
	var ray_end := origin + n_dir * max_dist

	spawn_muzzle_flash(origin, n_dir)

	# 1. Physics raycast against world geometry, vehicles, NPCs, player
	var best_t := max_dist
	var hit_pos := ray_end
	var hit_normal := -n_dir
	var hit_collider: Object = null
	var target_type := "none"

	var space: PhysicsDirectSpaceState3D = null
	if is_inside_tree():
		var w3d := get_world_3d()
		if w3d != null:
			space = w3d.direct_space_state

	if space != null:
		var q := PhysicsRayQueryParameters3D.create(origin, ray_end)
		q.collide_with_areas = false
		var excl: Array[RID] = []
		if shooter_tag == "player" and GameState:
			if is_instance_valid(GameState.player_ref) and GameState.player_ref is CollisionObject3D:
				excl.append((GameState.player_ref as CollisionObject3D).get_rid())
			if is_instance_valid(GameState.current_vehicle) and GameState.current_vehicle is CollisionObject3D:
				excl.append((GameState.current_vehicle as CollisionObject3D).get_rid())
		q.exclude = excl
		var res := space.intersect_ray(q)
		if not res.is_empty():
			hit_pos = res.get("position", ray_end)
			hit_normal = res.get("normal", -n_dir)
			hit_collider = res.get("collider", null)
			best_t = origin.distance_to(hit_pos)
			target_type = _classify_collider(hit_collider)

	# 2. Dynamic sweep check against moving NPCs, vehicles, and player so fast moving actors
	#    or non-physics test setups still register crisp hits within best_t.
	var tree := get_tree() if is_inside_tree() else null
	if tree != null:
		for npc_var in tree.get_nodes_in_group("npcs"):
			if not is_instance_valid(npc_var) or not (npc_var is Node3D):
				continue
			var npc := npc_var as Node3D
			if not npc.visible or npc.get("is_dead") == true:
				continue
			if npc is CollisionObject3D and (npc as CollisionObject3D).collision_layer == 0:
				continue
			if _same_faction_block(shooter_tag, npc):
				continue
			if npc == hit_collider:
				continue
			var t_npc := _segment_cylinder_hit(origin, n_dir, best_t, npc.global_position, 0.42, 1.82)
			if t_npc >= 0.0 and t_npc < best_t:
				best_t = t_npc
				hit_pos = origin + n_dir * t_npc
				var center := npc.global_position + Vector3(0.0, 1.0, 0.0)
				hit_normal = (hit_pos - center).normalized()
				if hit_normal.length_squared() < 0.01:
					hit_normal = -n_dir
				hit_collider = npc
				target_type = "npc"

		for veh_var in tree.get_nodes_in_group("vehicles"):
			if not is_instance_valid(veh_var) or not (veh_var is Node3D):
				continue
			var veh := veh_var as Node3D
			if not veh.visible:
				continue
			if shooter_tag == "player" and GameState and veh == GameState.current_vehicle:
				continue
			if veh == hit_collider:
				continue
			var t_veh := _segment_sphere_hit(origin, n_dir, best_t, veh.global_position + Vector3(0.0, 0.85, 0.0), 1.85)
			if t_veh >= 0.0 and t_veh < best_t:
				best_t = t_veh
				hit_pos = origin + n_dir * t_veh
				hit_normal = (hit_pos - (veh.global_position + Vector3(0.0, 0.85, 0.0))).normalized()
				hit_collider = veh
				target_type = "vehicle"

	if shooter_tag != "player" and GameState and is_instance_valid(GameState.player_ref) and not GameState.is_dead:
		var p_node: Node3D = GameState.player_ref
		if p_node != hit_collider:
			var t_p := _segment_cylinder_hit(origin, n_dir, best_t, p_node.global_position, 0.42, 1.80)
			if t_p >= 0.0 and t_p < best_t:
				best_t = t_p
				hit_pos = origin + n_dir * t_p
				hit_normal = (hit_pos - (p_node.global_position + Vector3(0.0, 1.0, 0.0))).normalized()
				hit_collider = p_node
				target_type = "player"

	# Check water plane intersection if no solid hit closer
	var water_hit := false
	if hit_collider == null and n_dir.y < -0.02 and origin.y > CityData.WATER_Y:
		var t_water := (CityData.WATER_Y - origin.y) / n_dir.y
		if t_water > 0.0 and t_water < best_t:
			var wpos := origin + n_dir * t_water
			if CityData.is_water(wpos.x, wpos.z):
				best_t = t_water
				hit_pos = wpos
				hit_normal = Vector3.UP
				target_type = "water"
				water_hit = true

	# 3. Spawn tracer bolt from muzzle to final impact point
	var tracer_col := Color("#ffe38f") if shooter_tag == "player" else Color("#ff8a5b")
	spawn_tracer(origin, hit_pos, speed, tracer_col)

	# 4. Apply damage & spawn hit reaction VFX
	var did_hit := (hit_collider != null) or water_hit
	if hit_collider != null:
		match target_type:
			"npc":
				spawn_impact(hit_pos, hit_normal, "blood")
				_damage_npc_target(hit_collider, damage, n_dir, shooter_tag)
			"player":
				spawn_impact(hit_pos, hit_normal, "blood")
				if hit_collider.has_method("take_damage"):
					hit_collider.call("take_damage", damage, n_dir)
				elif GameState:
					GameState.damage_player(damage)
				if ProcAssets:
					ProcAssets.play_sfx("hit", hit_pos, -2.0)
			"vehicle":
				spawn_impact(hit_pos, hit_normal, "spark")
				_damage_vehicle(hit_collider, damage, hit_pos, shooter_tag)
				if ProcAssets:
					ProcAssets.play_sfx("hit", hit_pos, -4.0)
			_:
				spawn_impact(hit_pos, hit_normal, "spark")
				if hit_collider.has_method("apply_damage"):
					hit_collider.call("apply_damage", damage, n_dir)
				elif hit_collider.has_method("take_damage"):
					hit_collider.call("take_damage", damage, n_dir)
	elif water_hit:
		spawn_impact(hit_pos, Vector3.UP, "spark")
		if ProcAssets:
			ProcAssets.play_sfx("splash", hit_pos, -6.0)

	# 5. Alert nearby NPCs & report shooting crime when witnessed (exempt mission enemies)
	if shooter_tag == "player":
		_alert_world_gunshot(origin, shooter_tag)
		var hit_mission_enemy := false
		if hit_collider is Node:
			var hn := hit_collider as Node
			if hn.is_in_group("mission_enemies") or hn.get_meta("mission_enemy", false):
				hit_mission_enemy = true
		if not hit_mission_enemy and _has_gunshot_witness(origin, tree) and tree != null:
			var ws := tree.get_first_node_in_group("wanted_system")
			if ws and ws.has_method("report_crime"):
				ws.call("report_crime", "shooting", origin)

	return {
		"hit": did_hit,
		"collider": hit_collider,
		"position": hit_pos,
		"normal": hit_normal,
		"target_type": target_type,
		"distance": best_t,
	}


func _has_gunshot_witness(origin: Vector3, tree: SceneTree) -> bool:
	if tree == null:
		return false
	for grp in ["police", "police_vehicles", "npcs"]:
		for w_var in tree.get_nodes_in_group(grp):
			if not is_instance_valid(w_var) or not (w_var is Node3D):
				continue
			var w := w_var as Node3D
			if not w.visible or w.get("is_dead") == true:
				continue
			if w.is_in_group("mission_enemies") or w.get_meta("mission_enemy", false):
				continue
			var radius := 75.0 if grp != "npcs" else 52.0
			if w.global_position.distance_squared_to(origin) <= radius * radius:
				return true
	return false


func spawn_tracer(start_pos: Vector3, end_pos: Vector3, speed: float = 120.0, color: Color = Color("#ffe38f")) -> void:
	_ensure_pools()
	if not ObjectPool:
		return
	var node := ObjectPool.acquire(POOL_TRACER) as _PooledTracer
	if node == null:
		return
	node.launch(start_pos, end_pos, maxf(speed, 25.0), color)


func spawn_muzzle_flash(origin: Vector3, dir: Vector3) -> void:
	_ensure_pools()
	if not ObjectPool:
		return
	var node := ObjectPool.acquire(POOL_MUZZLE) as _PooledMuzzle
	if node == null:
		return
	node.trigger(origin, dir)


func spawn_impact(pos: Vector3, normal: Vector3 = Vector3.UP, kind: String = "spark") -> void:
	_ensure_pools()
	if not ObjectPool:
		return
	var pool_name := POOL_BLOOD if kind == "blood" else POOL_SPARK
	var node := ObjectPool.acquire(pool_name) as _PooledBurst
	if node == null:
		return
	node.burst(pos, normal)


func spawn_explosion(pos: Vector3, radius: float = 6.5, damage: float = 65.0, attacker_tag: String = "world") -> void:
	_ensure_pools()
	if ObjectPool:
		var node := ObjectPool.acquire(POOL_EXPLOSION) as _PooledExplosion
		if node != null:
			node.detonate(pos, radius)
	if ProcAssets:
		ProcAssets.play_sfx("explosion", pos, 2.0)

	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		return

	var r_sq := radius * radius
	for npc_var in tree.get_nodes_in_group("npcs"):
		if not is_instance_valid(npc_var) or not (npc_var is Node3D):
			continue
		var npc := npc_var as Node3D
		if npc.get("is_dead") == true:
			continue
		var d_sq := npc.global_position.distance_squared_to(pos)
		if d_sq <= r_sq:
			var falloff := 1.0 - clampf(sqrt(d_sq) / radius, 0.0, 0.85)
			var dir := (npc.global_position - pos).normalized()
			_damage_npc_target(npc, damage * falloff, dir, attacker_tag)

	for veh_var in tree.get_nodes_in_group("vehicles"):
		if not is_instance_valid(veh_var) or not (veh_var is Node3D):
			continue
		var veh := veh_var as Node3D
		var d_sq := veh.global_position.distance_squared_to(pos)
		if d_sq > 0.2 and d_sq <= r_sq:
			var falloff := 1.0 - clampf(sqrt(d_sq) / radius, 0.0, 0.85)
			_damage_vehicle(veh, damage * 0.65 * falloff, pos, attacker_tag)

	if GameState and is_instance_valid(GameState.player_ref) and not GameState.is_dead:
		var p_dist := GameState.player_ref.global_position.distance_to(pos)
		if p_dist <= radius:
			var falloff := 1.0 - clampf(p_dist / radius, 0.0, 0.85)
			GameState.damage_player(damage * 0.6 * falloff)

	_alert_world_gunshot(pos, attacker_tag, 60.0)


func _alert_world_gunshot(pos: Vector3, shooter_tag: String, alert_radius: float = 42.0) -> void:
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		return
	var r_sq := alert_radius * alert_radius
	for npc_var in tree.get_nodes_in_group("npcs"):
		if not is_instance_valid(npc_var) or not (npc_var is Node3D):
			continue
		var npc := npc_var as Node3D
		if not npc.visible or npc.get("is_dead") == true:
			continue
		if npc.global_position.distance_squared_to(pos) <= r_sq and npc.has_method("alert_gunshot"):
			npc.call("alert_gunshot", pos, shooter_tag)


func _damage_npc_target(target: Object, damage: float, hit_dir: Vector3, shooter_tag: String) -> void:
	if target is NpcActor:
		(target as NpcActor).take_damage(damage, hit_dir, shooter_tag)
	elif target.has_method("apply_damage"):
		target.call("apply_damage", damage, hit_dir)
	elif target.has_method("take_damage"):
		target.call("take_damage", damage, hit_dir)


func _damage_vehicle(veh: Object, damage: float, hit_pos: Vector3, shooter_tag: String) -> void:
	if veh.has_method("apply_damage"):
		veh.call("apply_damage", damage, hit_pos)
	elif veh.has_method("take_damage"):
		veh.call("take_damage", damage)
	elif veh.has_method("damage_hull"):
		veh.call("damage_hull", damage)
	elif veh.get("hull_hp") != null:
		veh.set("hull_hp", maxf(0.0, float(veh.get("hull_hp")) - damage))

	# If player shoots a police vehicle or occupied traffic vehicle, provoke driver/wanted
	if shooter_tag == "player" and veh is Node:
		var vnode := veh as Node
		if vnode.is_in_group("police_vehicles"):
			var tree := get_tree()
			if tree:
				var ws := tree.get_first_node_in_group("wanted_system")
				if ws and ws.has_method("report_crime"):
					ws.call("report_crime", "cop_hit", hit_pos)


func _classify_collider(obj: Object) -> String:
	if obj == null or not (obj is Node):
		return "world"
	var n := obj as Node
	if n.is_in_group("npcs"):
		return "npc"
	if n.is_in_group("player") or (GameState and n == GameState.player_ref):
		return "player"
	if n.is_in_group("vehicles") or n.is_in_group("boats"):
		return "vehicle"
	return "world"


func _same_faction_block(shooter_tag: String, npc: Node3D) -> bool:
	if shooter_tag == "player":
		return false
	var fac := String(npc.get("faction")) if npc.get("faction") != null else ""
	return not fac.is_empty() and fac == shooter_tag


func _segment_sphere_hit(origin: Vector3, n_dir: Vector3, max_t: float, center: Vector3, radius: float) -> float:
	var oc := origin - center
	var b := oc.dot(n_dir)
	var c := oc.length_squared() - radius * radius
	if c <= 0.0:
		return 0.0
	var disc := b * b - c
	if disc < 0.0:
		return -1.0
	var t := -b - sqrt(disc)
	if t >= 0.0 and t <= max_t:
		return t
	return -1.0


func _segment_cylinder_hit(
	origin: Vector3,
	n_dir: Vector3,
	max_t: float,
	base_pos: Vector3,
	radius: float,
	height: float
) -> float:
	var dx := n_dir.x
	var dz := n_dir.z
	var a := dx * dx + dz * dz
	if a < 0.0001:
		var horiz_sq := Vector2(origin.x - base_pos.x, origin.z - base_pos.z).length_squared()
		if horiz_sq <= radius * radius and origin.y >= base_pos.y and origin.y <= base_pos.y + height:
			return 0.0
		return -1.0
	var ox := origin.x - base_pos.x
	var oz := origin.z - base_pos.z
	var b := ox * dx + oz * dz
	var c := ox * ox + oz * oz - radius * radius
	var disc := b * b - a * c
	if disc < 0.0:
		return -1.0
	var t := (-b - sqrt(disc)) / a
	if t < 0.0:
		t = (-b + sqrt(disc)) / a
	if t < 0.0 or t > max_t:
		return -1.0
	var hy := origin.y + n_dir.y * t
	if hy >= base_pos.y - 0.1 and hy <= base_pos.y + height + 0.1:
		return t
	return -1.0


static func _safe_look_basis(dir: Vector3) -> Basis:
	var fwd := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var up_ref := Vector3.UP if absf(fwd.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	return Basis.looking_at(fwd, up_ref)


func _make_tracer_node() -> Node3D:
	var n := _PooledTracer.new()
	n.pool_name = POOL_TRACER
	var mi := MeshInstance3D.new()
	mi.mesh = _shared_meshes["tracer"]
	mi.material_override = (_shared_mats["tracer"] as StandardMaterial3D).duplicate()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	n.mesh_inst = mi
	return n


func _make_muzzle_node() -> Node3D:
	var n := _PooledMuzzle.new()
	n.pool_name = POOL_MUZZLE
	var mat: StandardMaterial3D = (_shared_mats["muzzle"] as StandardMaterial3D).duplicate()
	var core := MeshInstance3D.new()
	core.mesh = _shared_meshes["muzzle"]
	core.material_override = mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(core)

	var fin_a := MeshInstance3D.new()
	fin_a.mesh = _shared_meshes["muzzle_fin"]
	fin_a.material_override = mat
	fin_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(fin_a)

	var fin_b := MeshInstance3D.new()
	fin_b.mesh = _shared_meshes["muzzle_fin"]
	fin_b.material_override = mat
	fin_b.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	fin_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(fin_b)

	var light := OmniLight3D.new()
	light.light_color = Color("#ffbe5c")
	light.light_energy = 2.2
	light.omni_range = 4.5
	light.shadow_enabled = false
	n.add_child(light)

	n.mat = mat
	n.flash_light = light
	return n


func _make_spark_node() -> Node3D:
	return _build_burst_node(POOL_SPARK, _shared_meshes["spark"], _shared_mats["spark"], 6.5, 11.0, 0.25)


func _make_blood_node() -> Node3D:
	return _build_burst_node(POOL_BLOOD, _shared_meshes["blood"], _shared_mats["blood"], 3.8, 13.5, 0.30)


func _build_burst_node(pool_id: String, mesh: Mesh, mat: Material, spread_spd: float, grav: float, dur: float) -> Node3D:
	var n := _PooledBurst.new()
	n.pool_name = pool_id
	n.spread_speed = spread_spd
	n.gravity_acc = grav
	n.duration = dur
	for _i in range(5):
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
		n.parts.append(mi)
	return n


func _make_explosion_node() -> Node3D:
	var n := _PooledExplosion.new()
	n.pool_name = POOL_EXPLOSION
	var core_mat: StandardMaterial3D = (_shared_mats["exp_core"] as StandardMaterial3D).duplicate()
	var smoke_mat: StandardMaterial3D = (_shared_mats["exp_smoke"] as StandardMaterial3D).duplicate()

	var core := MeshInstance3D.new()
	core.mesh = _shared_meshes["explosion"]
	core.material_override = core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(core)

	var smoke_ring: Array[MeshInstance3D] = []
	for i in range(6):
		var sm := MeshInstance3D.new()
		sm.mesh = _shared_meshes["explosion"]
		sm.material_override = smoke_mat
		sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(sm)
		smoke_ring.append(sm)

	var light := OmniLight3D.new()
	light.light_color = Color("#ff7e29")
	light.light_energy = 5.0
	light.omni_range = 14.0
	light.shadow_enabled = false
	n.add_child(light)

	n.core = core
	n.core_mat = core_mat
	n.smoke_mat = smoke_mat
	n.smoke_parts = smoke_ring
	n.flash_light = light
	return n


class _PooledTracer extends Node3D:
	var pool_name: String = ""
	var mesh_inst: MeshInstance3D
	var _vel: Vector3 = Vector3.ZERO
	var _life: float = 0.0
	var _active: bool = false

	func launch(start_pos: Vector3, end_pos: Vector3, speed: float, col: Color) -> void:
		var delta := end_pos - start_pos
		var dist := delta.length()
		if dist < 0.05:
			_life = 0.0
			_active = false
			ObjectPool.release(pool_name, self)
			return
		var dir := delta / dist
		global_position = start_pos + dir * minf(0.65, dist * 0.25)
		basis = ProjectilePool._safe_look_basis(dir)
		_vel = dir * speed
		_life = clampf(dist / speed, 0.025, 0.45)
		_active = true
		if mesh_inst and mesh_inst.material_override is StandardMaterial3D:
			var sm := mesh_inst.material_override as StandardMaterial3D
			sm.albedo_color = col
			sm.emission = col

	func _process(delta: float) -> void:
		if not _active:
			return
		global_position += _vel * delta
		_life -= delta
		if _life <= 0.0:
			_active = false
			ObjectPool.release(pool_name, self)

	func on_pool_release() -> void:
		_active = false
		_life = 0.0


class _PooledMuzzle extends Node3D:
	var pool_name: String = ""
	var mat: StandardMaterial3D
	var flash_light: OmniLight3D
	var _timer: float = 0.0
	var _active: bool = false

	func trigger(origin: Vector3, dir: Vector3) -> void:
		global_position = origin
		basis = ProjectilePool._safe_look_basis(dir)
		rotate_object_local(Vector3.FORWARD, randf() * TAU)
		scale = Vector3.ONE * randf_range(0.75, 1.15)
		_timer = 0.06
		_active = true
		if mat:
			mat.albedo_color.a = 0.95
		if flash_light:
			flash_light.visible = true
			flash_light.light_energy = 2.4

	func _process(delta: float) -> void:
		if not _active:
			return
		_timer -= delta
		var t := clampf(_timer / 0.06, 0.0, 1.0)
		scale = Vector3.ONE * (0.4 + 0.7 * t)
		if mat:
			mat.albedo_color.a = t
		if flash_light:
			flash_light.light_energy = 2.4 * t
		if _timer <= 0.0:
			_active = false
			ObjectPool.release(pool_name, self)

	func on_pool_release() -> void:
		_active = false
		if flash_light:
			flash_light.visible = false


class _PooledBurst extends Node3D:
	var pool_name: String = ""
	var parts: Array[MeshInstance3D] = []
	var spread_speed: float = 6.0
	var gravity_acc: float = 11.0
	var duration: float = 0.25
	var _vels: Array[Vector3] = []
	var _timer: float = 0.0
	var _active: bool = false

	func burst(pos: Vector3, normal: Vector3) -> void:
		global_position = pos
		var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
		_vels.clear()
		for p in parts:
			p.position = Vector3.ZERO
			p.scale = Vector3.ONE
			var jitter := Vector3(randf_range(-1.0, 1.0), randf_range(-0.4, 1.2), randf_range(-1.0, 1.0)).normalized()
			var v := (n * 0.75 + jitter * 0.85).normalized() * randf_range(spread_speed * 0.45, spread_speed)
			_vels.append(v)
			p.basis = ProjectilePool._safe_look_basis(v)
		_timer = duration
		_active = true

	func _process(delta: float) -> void:
		if not _active:
			return
		_timer -= delta
		var t := clampf(_timer / maxf(duration, 0.01), 0.0, 1.0)
		for i in range(parts.size()):
			var v := _vels[i]
			v.y -= gravity_acc * delta
			_vels[i] = v
			parts[i].position += v * delta
			parts[i].scale = Vector3.ONE * maxf(0.15, t)
		if _timer <= 0.0:
			_active = false
			ObjectPool.release(pool_name, self)

	func on_pool_release() -> void:
		_active = false


class _PooledExplosion extends Node3D:
	var pool_name: String = ""
	var core: MeshInstance3D
	var core_mat: StandardMaterial3D
	var smoke_mat: StandardMaterial3D
	var smoke_parts: Array[MeshInstance3D] = []
	var flash_light: OmniLight3D
	var _timer: float = 0.0
	var _duration: float = 0.72
	var _radius: float = 4.5
	var _active: bool = false

	func detonate(pos: Vector3, radius: float) -> void:
		global_position = pos
		_radius = clampf(radius * 0.65, 2.2, 6.5)
		_timer = _duration
		_active = true
		if core:
			core.scale = Vector3.ONE * 0.5
		if core_mat:
			core_mat.albedo_color.a = 0.95
		if smoke_mat:
			smoke_mat.albedo_color.a = 0.78
		for i in range(smoke_parts.size()):
			var ang := float(i) * TAU / float(smoke_parts.size())
			smoke_parts[i].position = Vector3(cos(ang) * 0.6, 0.25, sin(ang) * 0.6)
			smoke_parts[i].scale = Vector3.ONE * 0.45
		if flash_light:
			flash_light.visible = true
			flash_light.light_energy = 5.5

	func _process(delta: float) -> void:
		if not _active:
			return
		_timer -= delta
		var u := 1.0 - clampf(_timer / _duration, 0.0, 1.0)
		if core:
			core.scale = Vector3.ONE * lerpf(0.5, _radius * 0.72, sqrt(u))
		if core_mat:
			core_mat.albedo_color.a = clampf(1.0 - u * 1.45, 0.0, 1.0)
		if smoke_mat:
			smoke_mat.albedo_color.a = clampf(0.82 * (1.0 - u), 0.0, 0.85)
		for i in range(smoke_parts.size()):
			var ang := float(i) * TAU / float(smoke_parts.size())
			var spread := lerpf(0.4, _radius * 0.78, u)
			smoke_parts[i].position = Vector3(cos(ang) * spread, lerpf(0.2, 2.4, u), sin(ang) * spread)
			smoke_parts[i].scale = Vector3.ONE * lerpf(0.45, 1.35, u)
		if flash_light:
			flash_light.light_energy = 5.5 * clampf(1.0 - u * 2.2, 0.0, 1.0)
		if _timer <= 0.0:
			_active = false
			ObjectPool.release(pool_name, self)

	func on_pool_release() -> void:
		_active = false
		if flash_light:
			flash_light.visible = false
