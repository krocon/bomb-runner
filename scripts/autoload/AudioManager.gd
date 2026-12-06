extends Node

const BGM_PATHS: Dictionary = {
	"title": "res://assets/audio/bgm_title.wav",
	"battle": "res://assets/audio/bgm_battle.wav",
	"hurry": "res://assets/audio/bgm_hurry.wav",
}

const SFX_PATHS: Dictionary = {
	"bomb_place": "res://assets/audio/sfx_bomb_place.wav",
	"explosion": "res://assets/audio/sfx_explosion.wav",
	"powerup": "res://assets/audio/sfx_powerup.wav",
	"skull": "res://assets/audio/sfx_skull.wav",
	"kick": "res://assets/audio/sfx_kick.wav",
	"death": "res://assets/audio/sfx_death.wav",
	"hurry": "res://assets/audio/sfx_hurry.wav",
	"win": "res://assets/audio/sfx_win.wav",
	"draw": "res://assets/audio/sfx_draw.wav",
	"menu_move": "res://assets/audio/sfx_menu_move.wav",
	"menu_confirm": "res://assets/audio/sfx_menu_confirm.wav",
	"countdown": "res://assets/audio/sfx_countdown.wav",
	"go": "res://assets/audio/sfx_go.wav",
	"block_drop": "res://assets/audio/sfx_block_drop.wav",
}

var _bgm_streams: Dictionary = {}
var _sfx_streams: Dictionary = {}
var _bgm_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_index: int = 0
var _current_bgm: String = ""
var _should_loop_bgm: bool = false


func _ready() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = "Music"
	_bgm_player.finished.connect(_on_bgm_finished)
	add_child(_bgm_player)

	for i in range(10):
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_sfx_pool.append(p)

	_preload_audio()
	apply_volumes()


func _exit_tree() -> void:
	stop_bgm()
	if _bgm_player != null:
		_bgm_player.stream = null
	for p in _sfx_pool:
		p.stop()
		p.stream = null
	_bgm_streams.clear()
	_sfx_streams.clear()


func _preload_audio() -> void:
	for k in BGM_PATHS.keys():
		var path: String = BGM_PATHS[k]
		if ResourceLoader.exists(path):
			var stream = load(path)
			if stream is AudioStreamWAV:
				stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
				stream.loop_begin = 0
				stream.loop_end = int(stream.data.size() / 2)
			_bgm_streams[k] = stream

	for k in SFX_PATHS.keys():
		var path: String = SFX_PATHS[k]
		if ResourceLoader.exists(path):
			_sfx_streams[k] = load(path)


func apply_volumes() -> void:
	var master_idx := AudioServer.get_bus_index("Master")
	var music_idx := AudioServer.get_bus_index("Music")
	var sfx_idx := AudioServer.get_bus_index("SFX")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, GameConfig.muted)
	if music_idx >= 0:
		AudioServer.set_bus_volume_db(music_idx, linear_to_db(maxf(0.001, GameConfig.music_volume * 0.6)))
	if sfx_idx >= 0:
		AudioServer.set_bus_volume_db(sfx_idx, linear_to_db(maxf(0.001, GameConfig.sfx_volume)))


func toggle_mute() -> void:
	GameConfig.muted = not GameConfig.muted
	apply_volumes()
	GameConfig.save_settings()


func play_bgm(track_name: String) -> void:
	if _current_bgm == track_name and _bgm_player.playing:
		return
	if not _bgm_streams.has(track_name):
		return
	_current_bgm = track_name
	_should_loop_bgm = true
	_bgm_player.stream = _bgm_streams[track_name]
	_bgm_player.play()


func stop_bgm() -> void:
	_should_loop_bgm = false
	_current_bgm = ""
	_bgm_player.stop()


func _on_bgm_finished() -> void:
	if _should_loop_bgm and _bgm_player.stream != null:
		_bgm_player.play()


func play_sfx(sfx_name: String, pitch_jitter: float = 0.0) -> void:
	if GameConfig.muted:
		return
	if not _sfx_streams.has(sfx_name):
		return
	var p: AudioStreamPlayer = _sfx_pool[_sfx_index]
	_sfx_index = (_sfx_index + 1) % _sfx_pool.size()
	p.stream = _sfx_streams[sfx_name]
	if pitch_jitter > 0.0:
		p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	else:
		p.pitch_scale = 1.0
	p.play()
