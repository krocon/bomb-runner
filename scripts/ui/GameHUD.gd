class_name GameHUD
extends Control

signal pause_clicked()
signal resume_clicked()
signal rematch_clicked()
signal lobby_clicked()
signal quit_to_menu_clicked()

var _top_left_lbl: Label
var _clock_lbl: Label
var _top_right_lbl: Label
var _mute_btn: Button
var _pause_btn: Button

var _slot_cards: Array[Dictionary] = []  # indexed 0..3
var _bomber_icons: Array[AtlasTexture] = []
var _trophy_tex: Texture2D

var _banner_panel: PanelContainer
var _banner_title: Label
var _banner_sub: Label

var _boss_bar_panel: PanelContainer
var _boss_bar_lbl: Label
var _boss_hp_bar: ProgressBar

var _pause_overlay: ColorRect
var _match_over_overlay: ColorRect
var _mo_title: Label
var _mo_sub: Label
var _mo_rematch_btn: Button
var _mo_lobby_btn: Button


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_load_icons()
	_build_top_bar()
	_build_sidebars()
	_build_boss_bar()
	_build_banner()
	_build_pause_overlay()
	_build_match_over_overlay()


func _load_icons() -> void:
	_bomber_icons.clear()
	for i in range(4):
		var path := "res://assets/sprites/bomber_%d.png" % i
		if ResourceLoader.exists(path):
			var at := AtlasTexture.new()
			at.atlas = load(path)
			at.region = Rect2(0, 0, 32, 32)
			_bomber_icons.append(at)
	if ResourceLoader.exists("res://assets/sprites/trophy.png"):
		_trophy_tex = load("res://assets/sprites/trophy.png")


func _build_top_bar() -> void:
	# Authentic 1992 Dyna Blaster turquoise/cyan arcade top HUD bezel!
	var bar := Panel.new()
	bar.position = Vector2(0, 0)
	bar.size = Vector2(640, 52)
	bar.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.22, 0.74, 0.84, 1.0), Color(0.08, 0.24, 0.34)))
	add_child(bar)

	var left_box := Panel.new()
	left_box.position = Vector2(8, 8)
	left_box.size = Vector2(228, 36)
	left_box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.03, 0.04, 0.06), Color(0.76, 0.92, 0.96)))
	bar.add_child(left_box)

	_top_left_lbl = Label.new()
	_top_left_lbl.set_anchors_preset(PRESET_FULL_RECT)
	_top_left_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_left_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_left_lbl.add_theme_font_size_override("font_size", 12)
	_top_left_lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.88))
	left_box.add_child(_top_left_lbl)

	# Retro pitch-black inset LED clock display (classic 1992 Dyna Blaster look!)
	var clock_box := Panel.new()
	clock_box.position = Vector2(252, 7)
	clock_box.size = Vector2(132, 38)
	clock_box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.02, 0.02, 0.04), Color(0.95, 0.24, 0.22)))
	bar.add_child(clock_box)

	_clock_lbl = Label.new()
	_clock_lbl.set_anchors_preset(PRESET_FULL_RECT)
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock_lbl.text = "02:00"
	_clock_lbl.add_theme_font_size_override("font_size", 20)
	_clock_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	clock_box.add_child(_clock_lbl)

	var right_box := Panel.new()
	right_box.position = Vector2(398, 8)
	right_box.size = Vector2(134, 36)
	right_box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.03, 0.04, 0.06), Color(0.76, 0.92, 0.96)))
	bar.add_child(right_box)

	_top_right_lbl = Label.new()
	_top_right_lbl.set_anchors_preset(PRESET_FULL_RECT)
	_top_right_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_right_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_right_lbl.add_theme_font_size_override("font_size", 11)
	_top_right_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.44))
	right_box.add_child(_top_right_lbl)

	_mute_btn = Button.new()
	_mute_btn.position = Vector2(540, 11)
	_mute_btn.size = Vector2(42, 30)
	_mute_btn.text = "SFX"
	_mute_btn.focus_mode = Control.FOCUS_NONE
	GameConfig.style_retro_button(_mute_btn)
	_mute_btn.add_theme_font_size_override("font_size", 10)
	_mute_btn.pressed.connect(func():
		AudioManager.toggle_mute()
		_refresh_mute_label()
	)
	bar.add_child(_mute_btn)

	_pause_btn = Button.new()
	_pause_btn.position = Vector2(586, 11)
	_pause_btn.size = Vector2(44, 30)
	_pause_btn.text = "II"
	_pause_btn.focus_mode = Control.FOCUS_NONE
	GameConfig.style_retro_button(_pause_btn)
	_pause_btn.add_theme_font_size_override("font_size", 11)
	_pause_btn.pressed.connect(func(): pause_clicked.emit())
	bar.add_child(_pause_btn)


func _build_sidebars() -> void:
	# Match HUD corners directly to spawn corners:
	# Slot 0 (1,1)=top-left, Slot 1 (13,11)=bottom-right, Slot 2 (13,1)=top-right, Slot 3 (1,11)=bottom-left
	var positions := [
		Vector2(4, 60),
		Vector2(564, 268),
		Vector2(564, 60),
		Vector2(4, 268),
	]
	_slot_cards.clear()
	for i in range(4):
		var card := Panel.new()
		card.position = positions[i]
		card.size = Vector2(72, 196)
		card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.10, 0.11, 0.18, 0.96), GameConfig.PLAYER_COLORS[i] * 0.72))
		add_child(card)

		var name_lbl := Label.new()
		name_lbl.position = Vector2(3, 6)
		name_lbl.size = Vector2(66, 18)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.clip_text = true
		name_lbl.add_theme_font_size_override("font_size", 10)
		name_lbl.add_theme_color_override("font_color", GameConfig.PLAYER_COLORS[i])
		card.add_child(name_lbl)

		var portrait := TextureRect.new()
		portrait.position = Vector2(14, 26)
		portrait.size = Vector2(44, 44)
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if i < _bomber_icons.size():
			portrait.texture = _bomber_icons[i]
		card.add_child(portrait)

		var wins_lbl := Label.new()
		wins_lbl.position = Vector2(3, 74)
		wins_lbl.size = Vector2(66, 22)
		wins_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wins_lbl.add_theme_font_size_override("font_size", 12)
		wins_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.30))
		card.add_child(wins_lbl)

		var stats_lbl := Label.new()
		stats_lbl.position = Vector2(5, 100)
		stats_lbl.size = Vector2(62, 68)
		stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stats_lbl.add_theme_font_size_override("font_size", 10)
		stats_lbl.add_theme_color_override("font_color", Color(0.84, 0.88, 0.95))
		card.add_child(stats_lbl)

		var badge_lbl := Label.new()
		badge_lbl.position = Vector2(3, 170)
		badge_lbl.size = Vector2(66, 20)
		badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge_lbl.add_theme_font_size_override("font_size", 9)
		card.add_child(badge_lbl)

		_slot_cards.append({
			"panel": card,
			"name": name_lbl,
			"portrait": portrait,
			"wins": wins_lbl,
			"stats": stats_lbl,
			"badge": badge_lbl,
		})


func _build_boss_bar() -> void:
	_boss_bar_panel = PanelContainer.new()
	_boss_bar_panel.position = Vector2(180, 56)
	_boss_bar_panel.size = Vector2(280, 26)
	_boss_bar_panel.visible = false
	_boss_bar_panel.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.14, 0.05, 0.08, 0.92), Color(1.0, 0.36, 0.28)))
	add_child(_boss_bar_panel)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	_boss_bar_panel.add_child(hb)

	_boss_bar_lbl = Label.new()
	_boss_bar_lbl.text = "BOSS"
	_boss_bar_lbl.add_theme_font_size_override("font_size", 10)
	_boss_bar_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36))
	hb.add_child(_boss_bar_lbl)

	_boss_hp_bar = ProgressBar.new()
	_boss_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_hp_bar.custom_minimum_size = Vector2(0, 12)
	_boss_hp_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.24, 0.22)
	_boss_hp_bar.add_theme_stylebox_override("fill", fill)
	hb.add_child(_boss_hp_bar)


func _build_banner() -> void:
	_banner_panel = PanelContainer.new()
	_banner_panel.position = Vector2(150, 198)
	_banner_panel.size = Vector2(340, 86)
	_banner_panel.visible = false
	_banner_panel.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.08, 0.08, 0.14, 0.93), Color(1.0, 0.80, 0.25)))
	add_child(_banner_panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_panel.add_child(vbox)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 22)
	_banner_title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.38))
	vbox.add_child(_banner_title)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 12)
	_banner_sub.add_theme_color_override("font_color", Color(0.92, 0.94, 1.0))
	vbox.add_child(_banner_sub)


func _build_pause_overlay() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.set_anchors_preset(PRESET_FULL_RECT)
	_pause_overlay.color = Color(0.03, 0.03, 0.07, 0.72)
	_pause_overlay.visible = false
	add_child(_pause_overlay)

	var box := PanelContainer.new()
	box.position = Vector2(190, 145)
	box.size = Vector2(260, 190)
	box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.11, 0.12, 0.20, 0.98), Color(0.95, 0.74, 0.26)))
	_pause_overlay.add_child(box)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 10)
	box.add_child(vb)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	vb.add_child(title)

	var resume_btn := Button.new()
	resume_btn.text = "RESUME"
	GameConfig.style_retro_button(resume_btn)
	resume_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		resume_clicked.emit()
	)
	vb.add_child(resume_btn)

	var crt_btn := Button.new()
	crt_btn.text = "TOGGLE CRT (F2)"
	GameConfig.style_retro_button(crt_btn)
	crt_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		GameConfig.set_crt(not GameConfig.crt_enabled)
	)
	vb.add_child(crt_btn)

	var quit_btn := Button.new()
	quit_btn.text = "EXIT TO MENU"
	GameConfig.style_retro_button(quit_btn, Color(1.0, 0.40, 0.35))
	quit_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		quit_to_menu_clicked.emit()
	)
	vb.add_child(quit_btn)


func _build_match_over_overlay() -> void:
	_match_over_overlay = ColorRect.new()
	_match_over_overlay.set_anchors_preset(PRESET_FULL_RECT)
	_match_over_overlay.color = Color(0.03, 0.03, 0.07, 0.78)
	_match_over_overlay.visible = false
	add_child(_match_over_overlay)

	var box := PanelContainer.new()
	box.position = Vector2(140, 130)
	box.size = Vector2(360, 215)
	box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.11, 0.12, 0.21, 0.98), Color(1.0, 0.82, 0.26)))
	_match_over_overlay.add_child(box)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 10)
	box.add_child(vb)

	_mo_title = Label.new()
	_mo_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mo_title.add_theme_font_size_override("font_size", 20)
	_mo_title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.36))
	vb.add_child(_mo_title)

	_mo_sub = Label.new()
	_mo_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mo_sub.add_theme_font_size_override("font_size", 12)
	_mo_sub.add_theme_color_override("font_color", Color(0.88, 0.92, 1.0))
	vb.add_child(_mo_sub)

	_mo_rematch_btn = Button.new()
	_mo_rematch_btn.text = "PLAY AGAIN"
	GameConfig.style_retro_button(_mo_rematch_btn, Color(0.45, 0.96, 0.48))
	_mo_rematch_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		rematch_clicked.emit()
	)
	vb.add_child(_mo_rematch_btn)

	_mo_lobby_btn = Button.new()
	_mo_lobby_btn.text = "RETURN TO LOBBY"
	GameConfig.style_retro_button(_mo_lobby_btn, Color(0.45, 0.82, 1.0))
	_mo_lobby_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		lobby_clicked.emit()
	)
	vb.add_child(_mo_lobby_btn)

	var menu_btn := Button.new()
	menu_btn.text = "MAIN MENU"
	GameConfig.style_retro_button(menu_btn)
	menu_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		quit_to_menu_clicked.emit()
	)
	vb.add_child(menu_btn)


func _refresh_mute_label() -> void:
	_mute_btn.text = "MUTE" if GameConfig.muted else "SFX"


func update_hud(data: Dictionary) -> void:
	_refresh_mute_label()
	var m: int = int(data.get("mode", 0))
	var tleft: float = float(data.get("time_left", 0.0))
	var mins := int(tleft) / 60
	var secs := int(tleft) % 60
	_clock_lbl.text = "%02d:%02d" % [mins, secs]

	var hurry := bool(data.get("hurry_up", false))
	if hurry:
		var flash := (Time.get_ticks_msec() / 220) % 2 == 0
		_clock_lbl.add_theme_color_override("font_color", Color(1.0, 0.25, 0.22) if flash else Color(1.0, 0.85, 0.3))
	else:
		_clock_lbl.add_theme_color_override("font_color", Color(0.98, 0.96, 0.85))

	var is_campaign := (m == GameConfig.GameMode.ARCADE or m == GameConfig.GameMode.NET_COOP)
	var w: int = int(data.get("world", 1))
	var st: int = int(data.get("stage", 1))
	var stage_lbl := "BOSS" if st >= GameConfig.STAGES_PER_WORLD else str(st)

	if m == GameConfig.GameMode.ARCADE:
		_top_left_lbl.text = "ARCADE  W%d-%s" % [w, stage_lbl]
		_top_right_lbl.text = "FOES: %d" % int(data.get("enemies_left", 0))
	elif m == GameConfig.GameMode.NET_COOP:
		_top_left_lbl.text = "CO-OP   W%d-%s" % [w, stage_lbl]
		_top_right_lbl.text = "FOES: %d" % int(data.get("enemies_left", 0))
	elif m == GameConfig.GameMode.NET_BATTLE:
		_top_left_lbl.text = "ONLINE  RND %d" % int(data.get("round", 1))
		_top_right_lbl.text = "FIRST TO %d" % int(data.get("wins_needed", 3))
	else:
		_top_left_lbl.text = "BATTLE  RND %d" % int(data.get("round", 1))
		_top_right_lbl.text = "FIRST TO %d" % int(data.get("wins_needed", 3))

	var boss_info: Dictionary = data.get("boss", {})
	if not boss_info.is_empty():
		_boss_bar_panel.visible = true
		_boss_bar_lbl.text = str(boss_info.get("name", "BOSS"))
		_boss_hp_bar.max_value = float(boss_info.get("max_hp", 4))
		_boss_hp_bar.value = float(boss_info.get("hp", 0))
	else:
		_boss_bar_panel.visible = false

	var by_slot: Dictionary = {}
	for ps in data.get("players", []):
		by_slot[int(ps["slot"])] = ps

	for i in range(4):
		var card: Dictionary = _slot_cards[i]
		if not by_slot.has(i):
			card["panel"].visible = false
			continue
		card["panel"].visible = true
		var ps: Dictionary = by_slot[i]
		card["name"].text = str(ps["name"])
		var alive: bool = bool(ps["alive"])
		card["portrait"].modulate = Color.WHITE if alive else Color(0.35, 0.35, 0.40, 0.65)

		if is_campaign:
			card["wins"].text = "HP x%d" % int(ps["lives"])
			card["stats"].text = "SCR %d\nB:%d F:%d\nSPD:%d" % [
				int(ps["score"]),
				int(ps["max_bombs"]),
				int(ps["fire_range"]),
				int(ps["speed_level"]),
			]
		else:
			card["wins"].text = "WIN: %d" % int(ps["wins"])
			card["stats"].text = "BOMB: %d\nFIRE: %d\nSPD:  %d" % [
				int(ps["max_bombs"]),
				int(ps["fire_range"]),
				int(ps["speed_level"]),
			]

		var badge: Label = card["badge"]
		if not alive:
			badge.text = "K.O."
			badge.add_theme_color_override("font_color", Color(1.0, 0.32, 0.32))
		elif int(ps["curse"]) != GameConfig.CurseType.NONE:
			badge.text = "CURSED!"
			badge.add_theme_color_override("font_color", Color(0.88, 0.45, 1.0))
		elif bool(ps.get("vest", false)):
			badge.text = "VEST!"
			badge.add_theme_color_override("font_color", Color(1.0, 0.88, 0.34))
		elif bool(ps.get("has_remote", false)):
			badge.text = "REMOTE"
			badge.add_theme_color_override("font_color", Color(1.0, 0.52, 0.78))
		elif bool(ps.get("has_wall_pass", false)):
			badge.text = "WALLPASS"
			badge.add_theme_color_override("font_color", Color(0.95, 0.74, 0.45))
		elif bool(ps.get("has_bomb_pass", false)):
			badge.text = "BOMBPASS"
			badge.add_theme_color_override("font_color", Color(0.48, 0.88, 1.0))
		elif bool(ps["can_kick"]):
			badge.text = "KICK"
			badge.add_theme_color_override("font_color", Color(0.45, 0.96, 0.50))
		elif bool(ps["is_bot"]):
			badge.text = "CPU"
			badge.add_theme_color_override("font_color", Color(0.66, 0.70, 0.80))
		else:
			badge.text = "READY"
			badge.add_theme_color_override("font_color", Color(0.75, 0.92, 0.75))


func set_banner(title: String, subtitle: String, show_it: bool) -> void:
	_banner_title.text = title
	_banner_sub.text = subtitle
	_banner_panel.visible = show_it


func set_pause_visible(show_it: bool) -> void:
	_pause_overlay.visible = show_it


func show_match_over(summary: Dictionary) -> void:
	_banner_panel.visible = false
	_pause_overlay.visible = false
	_mo_title.text = str(summary.get("title", "MATCH OVER"))
	_mo_sub.text = str(summary.get("subtitle", ""))
	var is_net := int(summary.get("mode", 0)) == GameConfig.GameMode.NET_BATTLE or int(summary.get("mode", 0)) == GameConfig.GameMode.NET_COOP
	_mo_rematch_btn.visible = (not is_net) or NetworkManager.is_host()
	_mo_lobby_btn.visible = is_net and NetworkManager.is_host()
	_match_over_overlay.visible = true


func hide_overlays() -> void:
	_banner_panel.visible = false
	_boss_bar_panel.visible = false
	_pause_overlay.visible = false
	_match_over_overlay.visible = false
