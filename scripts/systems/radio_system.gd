class_name RadioSystem
extends Node

## In-vehicle radio tuner cycling 3 original procedural CC0 music loops from ProcAssets
## plus Radio Off when inside any car, truck, bike, or boat.

var _player: AudioStreamPlayer
var _playing_idx: int = -1


func _ready() -> void:
	add_to_group("radio_system")
	_player = AudioStreamPlayer.new()
	_player.name = "VehicleRadioPlayer"
	_player.bus = "Music"
	add_child(_player)

	if GameState:
		if not GameState.vehicle_state_changed.is_connected(_on_vehicle_state_changed):
			GameState.vehicle_state_changed.connect(_on_vehicle_state_changed)
		if not GameState.radio_changed.is_connected(_on_radio_changed):
			GameState.radio_changed.connect(_on_radio_changed)
		if not GameState.settings_changed.is_connected(_sync_volume):
			GameState.settings_changed.connect(_sync_volume)
		if not GameState.game_mode_changed.is_connected(_on_mode_changed):
			GameState.game_mode_changed.connect(_on_mode_changed)

	_sync_volume()


func _exit_tree() -> void:
	if _player != null and is_instance_valid(_player):
		_player.stop()
		_player.stream = null


func _unhandled_input(event: InputEvent) -> void:
	if not GameState or GameState.in_menu or GameState.is_paused:
		return
	if GameState.in_vehicle and event.is_action_pressed("radio"):
		cycle_station()
		get_viewport().set_input_as_handled()


func cycle_station() -> void:
	if not GameState:
		return
	GameState.set_radio(GameState.radio_station + 1)
	if ProcAssets:
		ProcAssets.play_sfx("ui_click")


func _on_vehicle_state_changed(_in_veh: bool, _veh: Node) -> void:
	_refresh_playback()


func _on_radio_changed(_idx: int, _name: String) -> void:
	_refresh_playback()


func _on_mode_changed(_in_menu: bool, _paused: bool) -> void:
	_refresh_playback()


func _sync_volume() -> void:
	if not _player or not GameState:
		return
	# Music/Master bus attenuation is handled by AudioServer via GameState.apply_audio_volumes()
	_player.volume_db = -5.2


func _refresh_playback() -> void:
	if not _player or not GameState:
		return
	var should_play := GameState.in_vehicle and not GameState.in_menu and not GameState.is_paused and GameState.radio_station < 3
	if not should_play:
		if _player.playing:
			_player.stop()
		_playing_idx = -1
		return

	_sync_volume()
	var idx := clampi(GameState.radio_station, 0, 2)
	if _playing_idx != idx or not _player.playing:
		_playing_idx = idx
		if ProcAssets:
			_player.stream = ProcAssets.get_radio_stream(idx)
			_player.play()
