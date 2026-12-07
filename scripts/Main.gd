extends Node

var _arena: ArenaController
var _hud: GameHUD
var _title: TitleScreen
var _campaign_setup: CampaignSetup
var _local_setup: LocalBattleSetup
var _network_screen: NetworkScreen
var _info_overlays: InfoOverlays
var _crt_rect: ColorRect

var _in_game: bool = false


func _ready() -> void:
	# Background fill behind arena
	var bg_layer := CanvasLayer.new()
	bg_layer.layer = -10
	add_child(bg_layer)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.07, 0.11)
	bg_layer.add_child(bg)

	# Arena simulation & renderer
	_arena = ArenaController.new()
	_arena.visible = false
	add_child(_arena)

	# UI Layer
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	_hud = GameHUD.new()
	_hud.visible = false
	ui_layer.add_child(_hud)

	_title = TitleScreen.new()
	ui_layer.add_child(_title)

	_campaign_setup = CampaignSetup.new()
	_campaign_setup.visible = false
	ui_layer.add_child(_campaign_setup)

	_local_setup = LocalBattleSetup.new()
	_local_setup.visible = false
	ui_layer.add_child(_local_setup)

	_network_screen = NetworkScreen.new()
	_network_screen.visible = false
	ui_layer.add_child(_network_screen)

	_info_overlays = InfoOverlays.new()
	ui_layer.add_child(_info_overlays)

	# CRT Scanline Layer (topmost, click-through)
	var crt_layer := CanvasLayer.new()
	crt_layer.layer = 50
	add_child(crt_layer)
	_crt_rect = ColorRect.new()
	_crt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists("res://assets/shaders/crt.gdshader"):
		var mat := ShaderMaterial.new()
		mat.shader = load("res://assets/shaders/crt.gdshader")
		_crt_rect.material = mat
	_crt_rect.visible = GameConfig.crt_enabled
	crt_layer.add_child(_crt_rect)

	_connect_signals()
	_show_title()


func _connect_signals() -> void:
	GameConfig.crt_toggled.connect(func(en: bool): _crt_rect.visible = en)

	# Title signals
	_title.arcade_selected.connect(_show_campaign_setup)
	_title.local_battle_selected.connect(_show_local_setup)
	_title.network_selected.connect(_show_network)
	_title.how_to_play_selected.connect(func(): _info_overlays.show_how_to_play())
	_title.settings_selected.connect(func(): _info_overlays.show_settings())
	_title.quit_selected.connect(func(): get_tree().quit())

	# Campaign setup signals
	_campaign_setup.back_requested.connect(_show_title)
	_campaign_setup.start_campaign.connect(_start_match)

	# Local setup signals
	_local_setup.back_requested.connect(_show_title)
	_local_setup.start_local_match.connect(_start_match)

	# Network signals
	_network_screen.back_requested.connect(_show_title)
	NetworkManager.match_start_requested.connect(_start_match)
	NetworkManager.return_to_lobby_requested.connect(_return_to_network_lobby)
	NetworkManager.server_disconnected_err.connect(_on_net_disconnected_midgame)

	# Arena <-> HUD signals
	_arena.hud_updated.connect(_hud.update_hud)
	_arena.banner_changed.connect(_hud.set_banner)
	_arena.match_finished.connect(_hud.show_match_over)
	_arena.pause_requested.connect(_toggle_pause)

	_hud.pause_clicked.connect(_toggle_pause)
	_hud.resume_clicked.connect(func(): _set_pause(false))
	_hud.rematch_clicked.connect(_on_rematch)
	_hud.lobby_clicked.connect(func(): NetworkManager.host_return_to_lobby())
	_hud.quit_to_menu_clicked.connect(_quit_to_title)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2 and not _in_game:
			GameConfig.set_crt(not GameConfig.crt_enabled)
		elif event.keycode == KEY_M and not _in_game:
			AudioManager.toggle_mute()
		elif event.keycode == KEY_ESCAPE and _info_overlays.visible:
			_info_overlays.hide_all()


func _show_title() -> void:
	_in_game = false
	_arena.stop_match()
	_arena.visible = false
	_hud.visible = false
	_hud.hide_overlays()
	_campaign_setup.visible = false
	_local_setup.visible = false
	_network_screen.visible = false
	_network_screen.close_screen()
	_title.visible = true
	_title.refresh()
	AudioManager.play_bgm("title")


func _show_campaign_setup() -> void:
	_title.visible = false
	_local_setup.visible = false
	_network_screen.visible = false
	_network_screen.close_screen()
	_campaign_setup.visible = true


func _show_local_setup() -> void:
	_title.visible = false
	_campaign_setup.visible = false
	_network_screen.visible = false
	_network_screen.close_screen()
	_local_setup.visible = true


func _show_network() -> void:
	_title.visible = false
	_campaign_setup.visible = false
	_local_setup.visible = false
	_network_screen.visible = true
	_network_screen.open_screen()


func _start_arcade() -> void:
	GameConfig.setup_arcade_config(1, 1)
	_start_match(GameConfig.match_config)


func _start_match(cfg: Dictionary) -> void:
	_in_game = true
	_title.visible = false
	_campaign_setup.visible = false
	_local_setup.visible = false
	_network_screen.visible = false
	_info_overlays.visible = false
	_hud.hide_overlays()
	_hud.visible = true
	_arena.visible = true
	_arena.start_match(cfg)


func _toggle_pause() -> void:
	if not _in_game:
		return
	if _arena.phase == ArenaController.Phase.MATCH_OVER:
		return
	_set_pause(not _arena.paused)


func _set_pause(p: bool) -> void:
	if _arena.is_net_mode():
		_hud.set_pause_visible(p)
		return
	_arena.set_paused(p)
	_hud.set_pause_visible(p)


func _on_rematch() -> void:
	_hud.hide_overlays()
	if _arena.is_net_mode():
		if NetworkManager.is_host():
			NetworkManager.host_start_match()
	elif _arena.mode == GameConfig.GameMode.ARCADE:
		_start_match(GameConfig.match_config)
	else:
		_start_match(GameConfig.match_config)


func _return_to_network_lobby() -> void:
	_in_game = false
	_arena.stop_match()
	_arena.visible = false
	_hud.visible = false
	_hud.hide_overlays()
	_network_screen.visible = true
	_network_screen.open_screen()
	AudioManager.play_bgm("title")


func _quit_to_title() -> void:
	if NetworkManager.is_online():
		NetworkManager.close_network()
	_show_title()


func _on_net_disconnected_midgame() -> void:
	if _in_game:
		_in_game = false
		_arena.stop_match()
		_arena.visible = false
		_hud.visible = false
		_hud.hide_overlays()
		_network_screen.visible = true
		_network_screen.open_screen()
		AudioManager.play_bgm("title")
