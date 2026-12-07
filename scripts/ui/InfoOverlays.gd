class_name InfoOverlays
extends Control

signal closed()

var _how_to_panel: Control
var _settings_panel: Control

var _name_edit: LineEdit
var _crt_btn: Button
var _mute_btn: Button
var _music_slider: HSlider
var _sfx_slider: HSlider


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	visible = false

	var dim := ColorRect.new()
	dim.set_anchors_preset(PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.04, 0.08, 0.84)
	add_child(dim)

	_build_how_to_play()
	_build_settings()


func show_how_to_play() -> void:
	visible = true
	_how_to_panel.visible = true
	_settings_panel.visible = false


func show_settings() -> void:
	visible = true
	_how_to_panel.visible = false
	_settings_panel.visible = true
	_name_edit.text = GameConfig.player_name
	_crt_btn.text = "ON" if GameConfig.crt_enabled else "OFF"
	_mute_btn.text = "MUTED" if GameConfig.muted else "ON"
	_music_slider.value = GameConfig.music_volume
	_sfx_slider.value = GameConfig.sfx_volume


func hide_all() -> void:
	visible = false
	_how_to_panel.visible = false
	_settings_panel.visible = false
	closed.emit()


func _build_how_to_play() -> void:
	var box := PanelContainer.new()
	box.position = Vector2(24, 14)
	box.size = Vector2(592, 452)
	box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.09, 0.10, 0.17, 0.98), Color(0.95, 0.74, 0.24)))
	add_child(box)
	_how_to_panel = box

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	box.add_child(vb)

	var title := Label.new()
	title.text = "HOW TO PLAY — 1992 DYNA BLASTER MANUAL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.32))
	vb.add_child(title)

	var ctrl := Label.new()
	ctrl.text = "1P / ONLINE: WASD or ARROWS = Move  |  SPACE / ENTER = Bomb  |  F / X / SHIFT = Remote Detonate\n2P LOCAL: P1 = WASD + SPACE (F=Det)  |  P2 = ARROWS + ENTER (BKSP=Det)  |  F2=CRT  M=Mute"
	ctrl.add_theme_font_size_override("font_size", 9)
	ctrl.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0))
	vb.add_child(ctrl)

	var ititle := Label.new()
	ititle.text = "ALL 11 ORIGINAL 1992 POWER-UPS:"
	ititle.add_theme_font_size_override("font_size", 11)
	ititle.add_theme_color_override("font_color", Color(1.0, 0.82, 0.34))
	vb.add_child(ititle)

	var ptex: Texture2D = load("res://assets/sprites/powerups.png") if ResourceLoader.exists("res://assets/sprites/powerups.png") else null
	var items := [
		[0, "BOMB UP", "Carry +1 simultaneous bomb (max 8)."],
		[1, "FIRE UP", "Cross explosion range +1 tile."],
		[2, "FULL FIRE", "Instantly maximizes flame range!"],
		[3, "ROLLER SKATES", "Faster running speed."],
		[7, "REMOTE [F/X]", "Manually detonate placed bombs!"],
		[8, "BOMB PASS", "Walk right through placed bombs."],
		[9, "WALL PASS", "Walk right through soft blocks!"],
		[5, "FIRE VEST", "Temporary full blast immunity!"],
		[10, "1-UP LIFE", "Extra life in 8-World Campaign."],
		[4, "BOMB KICK", "Kick bombs sliding down lanes."],
		[6, "CURSED SKULL", "Random debuff! Bump to pass on."],
	]

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 3)
	vb.add_child(grid)

	for it in items:
		var hb := HBoxContainer.new()
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_theme_constant_override("separation", 5)
		grid.add_child(hb)

		var ico := TextureRect.new()
		ico.custom_minimum_size = Vector2(22, 22)
		ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if ptex != null:
			var at := AtlasTexture.new()
			at.atlas = ptex
			at.region = Rect2(int(it[0]) * 32, 0, 32, 32)
			ico.texture = at
		hb.add_child(ico)

		var lbl := Label.new()
		lbl.text = "%s: %s" % [it[1], it[2]]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 9)
		lbl.add_theme_color_override("font_color", Color(0.90, 0.92, 0.96))
		hb.add_child(lbl)

	var tip := Label.new()
	tip.text = "8 ORIGINAL WORLDS (64 Stages + 8 Bosses: Arion, Bubbles, Warp Man, Black Bomberman)! Play solo or 1-4P Network Co-Op / Battle in Classic 15x13 or Large 19x15 arenas. Watch out: blasting the Exit Door spawns extra foes!"
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	tip.add_theme_font_size_override("font_size", 9)
	tip.add_theme_color_override("font_color", Color(0.64, 0.94, 0.72))
	vb.add_child(tip)

	var close_btn := Button.new()
	close_btn.text = "GOT IT!"
	GameConfig.style_retro_button(close_btn, Color(0.45, 0.96, 0.50))
	close_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		hide_all()
	)
	vb.add_child(close_btn)


func _build_settings() -> void:
	var box := PanelContainer.new()
	box.position = Vector2(140, 96)
	box.size = Vector2(360, 286)
	box.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.09, 0.10, 0.17, 0.98), Color(0.95, 0.74, 0.24)))
	add_child(box)
	_settings_panel = box

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	box.add_child(vb)

	var title := Label.new()
	title.text = "SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.32))
	vb.add_child(title)

	# Name
	var r1 := HBoxContainer.new()
	vb.add_child(r1)
	var l1 := Label.new()
	l1.text = "PLAYER NAME:"
	l1.custom_minimum_size = Vector2(130, 0)
	r1.add_child(l1)
	_name_edit = LineEdit.new()
	_name_edit.max_length = 10
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(_name_edit)

	# CRT
	var r2 := HBoxContainer.new()
	vb.add_child(r2)
	var l2 := Label.new()
	l2.text = "CRT SCANLINES:"
	l2.custom_minimum_size = Vector2(130, 0)
	r2.add_child(l2)
	_crt_btn = Button.new()
	_crt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	GameConfig.style_retro_button(_crt_btn)
	_crt_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		GameConfig.set_crt(not GameConfig.crt_enabled)
		_crt_btn.text = "ON" if GameConfig.crt_enabled else "OFF"
	)
	r2.add_child(_crt_btn)

	# Sound Mute
	var r3 := HBoxContainer.new()
	vb.add_child(r3)
	var l3 := Label.new()
	l3.text = "AUDIO:"
	l3.custom_minimum_size = Vector2(130, 0)
	r3.add_child(l3)
	_mute_btn = Button.new()
	_mute_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	GameConfig.style_retro_button(_mute_btn)
	_mute_btn.pressed.connect(func():
		AudioManager.toggle_mute()
		_mute_btn.text = "MUTED" if GameConfig.muted else "ON"
	)
	r3.add_child(_mute_btn)

	# Music Volume
	var r4 := HBoxContainer.new()
	vb.add_child(r4)
	var l4 := Label.new()
	l4.text = "MUSIC VOLUME:"
	l4.custom_minimum_size = Vector2(130, 0)
	r4.add_child(l4)
	_music_slider = HSlider.new()
	_music_slider.min_value = 0.0
	_music_slider.max_value = 1.0
	_music_slider.step = 0.05
	_music_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_music_slider.value_changed.connect(func(v):
		GameConfig.music_volume = v
		AudioManager.apply_volumes()
	)
	r4.add_child(_music_slider)

	# SFX Volume
	var r5 := HBoxContainer.new()
	vb.add_child(r5)
	var l5 := Label.new()
	l5.text = "SFX VOLUME:"
	l5.custom_minimum_size = Vector2(130, 0)
	r5.add_child(l5)
	_sfx_slider = HSlider.new()
	_sfx_slider.min_value = 0.0
	_sfx_slider.max_value = 1.0
	_sfx_slider.step = 0.05
	_sfx_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sfx_slider.value_changed.connect(func(v):
		GameConfig.sfx_volume = v
		AudioManager.apply_volumes()
	)
	r5.add_child(_sfx_slider)

	var save_btn := Button.new()
	save_btn.text = "SAVE & CLOSE"
	GameConfig.style_retro_button(save_btn, Color(0.45, 0.96, 0.50))
	save_btn.pressed.connect(func():
		var clean := _name_edit.text.strip_edges().to_upper().left(10)
		if not clean.is_empty():
			GameConfig.player_name = clean
		GameConfig.save_settings()
		AudioManager.play_sfx("menu_confirm")
		hide_all()
	)
	vb.add_child(save_btn)
