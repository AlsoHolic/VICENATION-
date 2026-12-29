extends Node

## JSON save/load persistence system for VICE NATION.

signal save_completed(ok: bool)
signal load_completed(ok: bool)

const SAVE_PATH: String = "user://vice_nation_save.json"
const SAVE_VERSION: int = 1

var custom_save_path: String = ""


func get_save_path() -> String:
	return custom_save_path if not custom_save_path.is_empty() else SAVE_PATH


func has_save() -> bool:
	return FileAccess.file_exists(get_save_path())


func save_game() -> bool:
	var path := get_save_path()
	var data := GameState.to_save_dict()
	data["version"] = SAVE_VERSION
	data["saved_at"] = Time.get_datetime_string_from_system(true)

	var json_str := JSON.stringify(data, "\t")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("SaveSystem: failed to open %s for writing (err=%d)" % [path, FileAccess.get_open_error()])
		save_completed.emit(false)
		return false
	f.store_string(json_str)
	f.flush()
	f.close()
	save_completed.emit(true)
	return true


func load_game() -> bool:
	var path := get_save_path()
	if not FileAccess.file_exists(path):
		load_completed.emit(false)
		return false

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("SaveSystem: failed to open %s for reading" % path)
		load_completed.emit(false)
		return false
	var text := f.get_as_text()
	f.close()

	var parser := JSON.new()
	var err := parser.parse(text)
	if err != OK or typeof(parser.data) != TYPE_DICTIONARY:
		push_warning("SaveSystem: invalid save JSON at %s" % path)
		load_completed.emit(false)
		return false

	GameState.from_save_dict(parser.data as Dictionary)
	if is_instance_valid(GameState.player_ref):
		GameState.player_ref.global_position = GameState.player_pos
		GameState.player_ref.rotation.y = GameState.player_yaw
	load_completed.emit(true)
	return true


func delete_save() -> bool:
	var path := get_save_path()
	if not FileAccess.file_exists(path):
		return false
	var abs_path := ProjectSettings.globalize_path(path)
	return DirAccess.remove_absolute(abs_path) == OK
