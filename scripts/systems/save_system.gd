extends Node

## JSON save/load persistence system for VICE NATION.

signal save_completed(ok: bool)
signal load_completed(ok: bool)

const SAVE_PATH: String = "user://vice_nation_save.json"
const SETTINGS_PATH: String = "user://settings.cfg"
const SAVE_VERSION: int = 2

var custom_save_path: String = ""
var custom_settings_path: String = ""


func _ready() -> void:
	load_settings()


func get_save_path() -> String:
	return custom_save_path if not custom_save_path.is_empty() else SAVE_PATH


func get_settings_path() -> String:
	return custom_settings_path if not custom_settings_path.is_empty() else SETTINGS_PATH


func has_save() -> bool:
	return FileAccess.file_exists(get_save_path())


func save_settings() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "quality_preset", GameState.quality_preset)
	cfg.set_value("input", "touch_enabled", GameState.touch_enabled)
	cfg.set_value("audio", "master_volume", GameState.master_volume)
	cfg.set_value("audio", "music_volume", GameState.music_volume)
	cfg.set_value("audio", "sfx_volume", GameState.sfx_volume)
	cfg.set_value("audio", "ambience_volume", GameState.ambience_volume)
	cfg.set_value("audio", "vehicle_volume", GameState.vehicle_volume)
	cfg.set_value("audio", "ui_volume", GameState.ui_volume)
	cfg.set_value("camera", "mode", GameState.camera_mode)
	var err := cfg.save(get_settings_path())
	return err == OK


func load_settings() -> bool:
	var path := get_settings_path()
	if not FileAccess.file_exists(path):
		GameState.apply_audio_volumes()
		return false
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		push_warning("SaveSystem: invalid settings.cfg at %s" % path)
		GameState.apply_audio_volumes()
		return false
	var qp := String(cfg.get_value("display", "quality_preset", GameState.quality_preset))
	if CityData.QUALITY_PRESETS.has(qp):
		GameState.quality_preset = qp
	GameState.touch_enabled = bool(cfg.get_value("input", "touch_enabled", GameState.touch_enabled))
	GameState.master_volume = clampf(float(cfg.get_value("audio", "master_volume", GameState.master_volume)), 0.0, 1.0)
	GameState.music_volume = clampf(float(cfg.get_value("audio", "music_volume", GameState.music_volume)), 0.0, 1.0)
	GameState.sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", GameState.sfx_volume)), 0.0, 1.0)
	GameState.ambience_volume = clampf(float(cfg.get_value("audio", "ambience_volume", GameState.ambience_volume)), 0.0, 1.0)
	GameState.vehicle_volume = clampf(float(cfg.get_value("audio", "vehicle_volume", GameState.vehicle_volume)), 0.0, 1.0)
	GameState.ui_volume = clampf(float(cfg.get_value("audio", "ui_volume", GameState.ui_volume)), 0.0, 1.0)
	var cm := String(cfg.get_value("camera", "mode", GameState.camera_mode))
	if cm == "third_person" or cm == "first_person":
		GameState.camera_mode = cm
	GameState.apply_audio_volumes()
	GameState.emit_settings()
	return true


func save_game() -> bool:
	var path := get_save_path()
	var tmp_path := path + ".tmp"
	var data := GameState.to_save_dict()
	data["version"] = SAVE_VERSION
	data["saved_at"] = Time.get_datetime_string_from_system(true)

	var json_str := JSON.stringify(data, "\t")
	var target_path := path if OS.has_feature("web") else tmp_path
	var f := FileAccess.open(target_path, FileAccess.WRITE)
	if f == null:
		push_warning("SaveSystem: failed to open %s for writing (err=%d)" % [target_path, FileAccess.get_open_error()])
		save_completed.emit(false)
		return false
	f.store_string(json_str)
	f.flush()
	f.close()

	if not OS.has_feature("web"):
		var dir := DirAccess.open("user://")
		var abs_tmp := ProjectSettings.globalize_path(tmp_path)
		var abs_dst := ProjectSettings.globalize_path(path)
		var ren_err := DirAccess.rename_absolute(abs_tmp, abs_dst)
		if ren_err != OK:
			var wf := FileAccess.open(path, FileAccess.WRITE)
			if wf == null:
				save_completed.emit(false)
				return false
			wf.store_string(json_str)
			wf.flush()
			wf.close()
			if dir != null and FileAccess.file_exists(tmp_path):
				DirAccess.remove_absolute(abs_tmp)

	save_settings()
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
	GameState.apply_audio_volumes()
	if is_instance_valid(GameState.player_ref):
		GameState.player_ref.global_position = GameState.player_pos
		GameState.player_ref.rotation.y = GameState.player_yaw
	load_completed.emit(true)
	return true


func delete_save() -> bool:
	var path := get_save_path()
	if not FileAccess.file_exists(path):
		return false
	if OS.has_feature("web"):
		var dir := DirAccess.open("user://")
		if dir != null:
			var rel := path.trim_prefix("user://")
			return dir.remove(rel) == OK
		return false
	var abs_path := ProjectSettings.globalize_path(path)
	return DirAccess.remove_absolute(abs_path) == OK
