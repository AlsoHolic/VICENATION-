class_name ChunkStreamer
extends Node3D

## Spatial 160m x 160m chunk streamer managing building/prop visibility,
## LOD visibility ranges, and OccluderInstance3D culling around the active camera/player.

const CHUNK_SIZE: float = 160.0

@export var active_radius_m: float = 640.0
@export var occluder_radius_m: float = 420.0
@export var update_interval_sec: float = 0.20

var target_node: Node3D = null

# Dictionary[Vector2i, Array[Dictionary]]
# Entry shape: { "node": Node3D, "pos": Vector3, "is_occluder": bool }
var _chunks: Dictionary = {}
var _node_to_chunk: Dictionary = {}
var _active_chunk_states: Dictionary = {}
var _last_center_chunk: Vector2i = Vector2i(999999, 999999)
var _last_radius_chunks: int = -1
var _accum: float = 0.0
var _total_registered: int = 0


func _ready() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.use_occlusion_culling = true


func _process(delta: float) -> void:
	_accum += delta
	if _accum < update_interval_sec:
		return
	_accum = 0.0

	var center := _resolve_center_position()
	var cx := int(floor(center.x / CHUNK_SIZE))
	var cz := int(floor(center.z / CHUNK_SIZE))
	var center_chunk := Vector2i(cx, cz)
	var radius_chunks := maxi(1, int(ceil(active_radius_m / CHUNK_SIZE)))

	if center_chunk != _last_center_chunk or radius_chunks != _last_radius_chunks:
		_update_chunks(center_chunk, radius_chunks)


func set_target(node: Node3D) -> void:
	target_node = node
	if is_inside_tree():
		force_update(_resolve_center_position())


func set_draw_distance(meters: float) -> void:
	active_radius_m = clampf(meters, 220.0, 1400.0)
	occluder_radius_m = clampf(active_radius_m * 0.65, 160.0, 720.0)
	_last_radius_chunks = -1
	if is_inside_tree():
		force_update(_resolve_center_position())


func set_active_radius(meters: float) -> void:
	set_draw_distance(meters)


func get_chunk_coord(world_pos: Vector3) -> Vector2i:
	return Vector2i(
		int(floor(world_pos.x / CHUNK_SIZE)),
		int(floor(world_pos.z / CHUNK_SIZE))
	)


func register_node(node: Node3D, world_pos: Vector3 = Vector3.INF, apply_lod: bool = true, lod_end: float = 440.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	var pos := world_pos
	if pos == Vector3.INF:
		pos = node.global_position if node.is_inside_tree() else node.position

	if apply_lod:
		_apply_visibility_range_recursive(node, lod_end)

	var chunk_key := get_chunk_coord(pos)
	if not _chunks.has(chunk_key):
		_chunks[chunk_key] = []

	var iid := node.get_instance_id()
	if _node_to_chunk.has(iid):
		return

	var is_occ := node is OccluderInstance3D
	var entries: Array = _chunks[chunk_key]
	entries.append({
		"node": node,
		"pos": pos,
		"is_occluder": is_occ,
	})
	_node_to_chunk[iid] = chunk_key
	_total_registered += 1

	if _last_center_chunk.x != 999999:
		var should_show := _is_chunk_active(chunk_key, _last_center_chunk, maxi(1, int(ceil(active_radius_m / CHUNK_SIZE))))
		node.visible = should_show


func register_chunk_node(node: Node3D, world_pos: Vector3 = Vector3.INF) -> void:
	register_node(node, world_pos, true, 440.0)


func register_building(node: Node3D, bounds_size: Vector3 = Vector3(20.0, 24.0, 20.0), add_occluder: bool = true, lod_end: float = 540.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	var pos := node.global_position if node.is_inside_tree() else node.position
	if add_occluder and bounds_size.y >= 12.0 and not _has_occluder_child(node):
		var occ := OccluderInstance3D.new()
		occ.name = "ChunkOccluder"
		var box := BoxOccluder3D.new()
		box.size = Vector3(
			maxf(4.0, bounds_size.x * 0.86),
			maxf(6.0, bounds_size.y * 0.88),
			maxf(4.0, bounds_size.z * 0.86)
		)
		occ.occluder = box
		occ.position = Vector3(0.0, bounds_size.y * 0.46, 0.0)
		node.add_child(occ)

	register_node(node, pos, true, lod_end)


func register_occluder(occ: OccluderInstance3D, world_pos: Vector3 = Vector3.INF) -> void:
	register_node(occ, world_pos, false, 480.0)


func unregister_node(node: Node3D) -> void:
	if node == null:
		return
	var iid := node.get_instance_id()
	if not _node_to_chunk.has(iid):
		return
	var chunk_key: Vector2i = _node_to_chunk[iid]
	_node_to_chunk.erase(iid)
	if _chunks.has(chunk_key):
		var arr: Array = _chunks[chunk_key]
		for i in range(arr.size() - 1, -1, -1):
			if arr[i]["node"] == node:
				arr.remove_at(i)
				_total_registered = maxi(0, _total_registered - 1)
				break


func force_update(center_pos: Vector3) -> void:
	var center_chunk := get_chunk_coord(center_pos)
	var radius_chunks := maxi(1, int(ceil(active_radius_m / CHUNK_SIZE)))
	_update_chunks(center_chunk, radius_chunks, true)


func get_stats() -> Dictionary:
	var active_count := 0
	for k in _active_chunk_states.keys():
		if _active_chunk_states[k]:
			active_count += 1
	return {
		"total_chunks": _chunks.size(),
		"active_chunks": active_count,
		"registered_nodes": _total_registered,
		"active_radius_m": active_radius_m,
	}


func _resolve_center_position() -> Vector3:
	if target_node != null and is_instance_valid(target_node) and target_node.is_inside_tree():
		return target_node.global_position
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		var pref: Variant = gs.get("player_ref")
		if pref is Node3D and is_instance_valid(pref) and pref.is_inside_tree():
			return (pref as Node3D).global_position
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_3d()
		if cam != null and is_instance_valid(cam):
			return cam.global_position
	return Vector3.ZERO


func _is_chunk_active(chunk_key: Vector2i, center_chunk: Vector2i, radius_chunks: int) -> bool:
	var dx := absi(chunk_key.x - center_chunk.x)
	var dz := absi(chunk_key.y - center_chunk.y)
	return dx <= radius_chunks and dz <= radius_chunks


func _update_chunks(center_chunk: Vector2i, radius_chunks: int, force_all: bool = false) -> void:
	_last_center_chunk = center_chunk
	_last_radius_chunks = radius_chunks
	var occ_chunks := maxi(1, int(ceil(occluder_radius_m / CHUNK_SIZE)))

	for chunk_key in _chunks.keys():
		var active := _is_chunk_active(chunk_key, center_chunk, radius_chunks)
		var prev: Variant = _active_chunk_states.get(chunk_key, null)
		if not force_all and prev != null and prev == active:
			continue
		_active_chunk_states[chunk_key] = active

		var occ_active := active and (
			absi(chunk_key.x - center_chunk.x) <= occ_chunks
			and absi(chunk_key.y - center_chunk.y) <= occ_chunks
		)
		var entries: Array = _chunks[chunk_key]
		for i in range(entries.size() - 1, -1, -1):
			var entry: Dictionary = entries[i]
			var node: Node3D = entry["node"]
			if node == null or not is_instance_valid(node):
				entries.remove_at(i)
				continue
			if entry["is_occluder"]:
				node.visible = occ_active
			else:
				node.visible = active


func _apply_visibility_range_recursive(root: Node, lod_end: float) -> void:
	if root is GeometryInstance3D:
		var gi := root as GeometryInstance3D
		if gi.visibility_range_end <= 0.0:
			gi.visibility_range_end = lod_end
			gi.visibility_range_end_margin = 18.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	for child in root.get_children():
		if child is Node:
			_apply_visibility_range_recursive(child, lod_end)


func _has_occluder_child(node: Node) -> bool:
	for child in node.get_children():
		if child is OccluderInstance3D:
			return true
	return false
