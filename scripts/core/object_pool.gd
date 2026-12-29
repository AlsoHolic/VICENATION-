extends Node

## Reusable node object pool for projectiles, impact bursts, NPCs, and traffic.

var _free: Dictionary = {}       # pool_name -> Array[Node]
var _active: Dictionary = {}     # pool_name -> Array[Node]
var _factories: Dictionary = {}  # pool_name -> Callable
var _parents: Dictionary = {}    # pool_name -> Node


func register_factory(pool_name: String, factory: Callable, prewarm_count: int = 0, parent: Node = null) -> void:
	_factories[pool_name] = factory
	if parent != null:
		_parents[pool_name] = parent
	if not _free.has(pool_name):
		_free[pool_name] = []
	if not _active.has(pool_name):
		_active[pool_name] = []
	for _i in range(prewarm_count):
		var obj: Node = factory.call()
		if obj != null:
			_attach_and_deactivate(pool_name, obj)
			_free[pool_name].append(obj)


func register_scene(pool_name: String, scene: PackedScene, prewarm_count: int = 0, parent: Node = null) -> void:
	register_factory(pool_name, func(): return scene.instantiate(), prewarm_count, parent)


func acquire(pool_name: String, fallback_factory: Callable = Callable()) -> Node:
	if not _free.has(pool_name):
		_free[pool_name] = []
	if not _active.has(pool_name):
		_active[pool_name] = []

	var obj: Node = null
	var free_list: Array = _free[pool_name]
	while not free_list.is_empty():
		var cand: Variant = free_list.pop_back()
		if is_instance_valid(cand):
			obj = cand
			break

	if obj == null:
		if _factories.has(pool_name):
			obj = _factories[pool_name].call()
		elif fallback_factory.is_valid():
			obj = fallback_factory.call()

	if obj == null:
		return null

	_attach_and_activate(pool_name, obj)
	_active[pool_name].append(obj)
	return obj


func release(pool_name: String, obj: Node) -> void:
	if not is_instance_valid(obj):
		return
	if _active.has(pool_name):
		_active[pool_name].erase(obj)
	if not _free.has(pool_name):
		_free[pool_name] = []
	if obj.has_method("on_pool_release"):
		obj.call("on_pool_release")
	_deactivate_node(obj)
	if not _free[pool_name].has(obj):
		_free[pool_name].append(obj)


func release_all(pool_name: String) -> void:
	if not _active.has(pool_name):
		return
	var list: Array = _active[pool_name].duplicate()
	for obj in list:
		release(pool_name, obj)


func clear_pool(pool_name: String) -> void:
	for arr_dict in [_free, _active]:
		if arr_dict.has(pool_name):
			for obj in arr_dict[pool_name]:
				if is_instance_valid(obj):
					obj.queue_free()
			arr_dict.erase(pool_name)
	_factories.erase(pool_name)
	_parents.erase(pool_name)


func clear_all() -> void:
	for k in _free.keys():
		clear_pool(k)


func get_stats() -> Dictionary:
	var out := {}
	for k in _free.keys():
		out[k] = {
			"free": _free[k].size(),
			"active": _active.get(k, []).size(),
		}
	return out


func _attach_and_deactivate(pool_name: String, obj: Node) -> void:
	var parent: Node = _parents.get(pool_name, null)
	if is_instance_valid(parent) and obj.get_parent() == null:
		parent.add_child(obj)
	_deactivate_node(obj)


func _attach_and_activate(pool_name: String, obj: Node) -> void:
	var parent: Node = _parents.get(pool_name, null)
	if is_instance_valid(parent) and obj.get_parent() == null:
		parent.add_child(obj)
	obj.process_mode = Node.PROCESS_MODE_INHERIT
	obj.set_process(true)
	obj.set_physics_process(true)
	if obj is Node3D:
		(obj as Node3D).visible = true
	elif obj is CanvasItem:
		(obj as CanvasItem).visible = true
	if obj.has_method("on_pool_acquire"):
		obj.call("on_pool_acquire")


func _deactivate_node(obj: Node) -> void:
	if obj is Node3D:
		(obj as Node3D).visible = false
	elif obj is CanvasItem:
		(obj as CanvasItem).visible = false
	obj.set_process(false)
	obj.set_physics_process(false)
	obj.process_mode = Node.PROCESS_MODE_DISABLED
