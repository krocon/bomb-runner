class_name LocalBattleSetup
extends Control

signal start_local_match(config: Dictionary)
signal back_requested()

var _slot_modes: Array[String] = ["human", "bot", "bot", "bot"]  # "human", "bot", "off"
var _slot_btns: Array[Button] = []
var _slot_sub_lbls: Array[Label] = []

var _theme_idx: int = 0
var _arena_size: int = GameConfig.ArenaSize.CLASSIC_15X13
var _wins_choices: Array[int] = [1, 2, 3, 5]
var _wins_idx: int = 2
var _time_choices: Array[int] = [90, 120, 180]
var _time_idx: int = 1
var _diff_idx: int = 1
var _skulls_on: bool = true

var _theme_btn: Button
var _size_btn: Button
var _wins_btn: Button
var _time_btn: Button
var _diff_btn: Button
var _skulls_btn: Button
var _warn_lbl: Label


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	_build_ui()
	_refresh_labels()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(PRESET_FULL_RECT)
	bg.color = Color(0.07, 0.08, 0.14)
	add_child(bg)

	var header := Label.new()
	header.position = Vector2(0, 14)
	header.size = Vector2(640, 34)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.text = "LOCAL BATTLE SETUP"
	header.add_theme_font_size_override("font_size", 24)
	header.add_theme_color_override("font_color", Color(1.0, 0.86, 0.28))
	add_child(header)

	# 4 Bomber Slot Cards
	var hbox := HBoxContainer.new()
	hbox.position = Vector2(24, 58)
	hbox.size = Vector2(592, 168)
	hbox.add_theme_constant_override("separation", 10)
	add_child(hbox)

	for i in range(4):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.11, 0.12, 0.20), GameConfig.PLAYER_COLORS[i] * 0.85))
		hbox.add_child(card)

		var vb := VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.add_theme_constant_override("separation", 6)
		card.add_child(vb)

		var title := Label.new()
		title.text = "P%d  %s" % [i + 1, GameConfig.PLAYER_DEFAULT_NAMES[i]]
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 12)
		title.add_theme_color_override("font_color", GameConfig.PLAYER_COLORS[i])
		vb.add_child(title)

		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(56, 56)
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var path := "res://assets/sprites/bomber_%d.png" % i
		if ResourceLoader.exists(path):
			var at := AtlasTexture.new()
			at.atlas = load(path)
			at.region = Rect2(0, 0, 32, 32)
			portrait.texture = at
		vb.add_child(portrait)

		var btn := Button.new()
		GameConfig.style_retro_button(btn)
		btn.pressed.connect(_cycle_slot.bind(i))
		vb.add_child(btn)
		_slot_btns.append(btn)

		var sub := Label.new()
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.add_theme_font_size_override("font_size", 9)
		sub.add_theme_color_override("font_color", Color(0.76, 0.82, 0.94))
		vb.add_child(sub)
		_slot_sub_lbls.append(sub)

	# Match Settings Panel
	var opts := PanelContainer.new()
	opts.position = Vector2(24, 240)
	opts.size = Vector2(592, 146)
	opts.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.10, 0.11, 0.18), Color(0.55, 0.60, 0.76)))
	add_child(opts)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	opts.add_child(grid)

	_theme_btn = _add_opt_row(grid, "ARENA WORLD:", func():
		_theme_idx = (_theme_idx + 1) % GameConfig.THEME_NAMES.size()
		_refresh_labels()
	)
	_size_btn = _add_opt_row(grid, "ARENA SIZE:", func():
		_arena_size = GameConfig.ArenaSize.LARGE_19X15 if _arena_size == GameConfig.ArenaSize.CLASSIC_15X13 else GameConfig.ArenaSize.CLASSIC_15X13
		_refresh_labels()
	)
	_wins_btn = _add_opt_row(grid, "TROPHIES TO WIN:", func():
		_wins_idx = (_wins_idx + 1) % _wins_choices.size()
		_refresh_labels()
	)
	_time_btn = _add_opt_row(grid, "ROUND TIME:", func():
		_time_idx = (_time_idx + 1) % _time_choices.size()
		_refresh_labels()
	)
	_diff_btn = _add_opt_row(grid, "CPU DIFFICULTY:", func():
		_diff_idx = (_diff_idx + 1) % 3
		_refresh_labels()
	)
	_skulls_btn = _add_opt_row(grid, "CURSED SKULLS:", func():
		_skulls_on = not _skulls_on
		_refresh_labels()
	)

	_warn_lbl = Label.new()
	_warn_lbl.position = Vector2(24, 394)
	_warn_lbl.size = Vector2(592, 20)
	_warn_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warn_lbl.add_theme_font_size_override("font_size", 11)
	_warn_lbl.add_theme_color_override("font_color", Color(1.0, 0.42, 0.35))
	add_child(_warn_lbl)

	# Bottom Buttons
	var back_btn := Button.new()
	back_btn.position = Vector2(24, 422)
	back_btn.size = Vector2(140, 38)
	back_btn.text = "< BACK"
	GameConfig.style_retro_button(back_btn)
	back_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		back_requested.emit()
	)
	add_child(back_btn)

	var start_btn := Button.new()
	start_btn.position = Vector2(406, 422)
	start_btn.size = Vector2(210, 38)
	start_btn.text = "START BATTLE!"
	GameConfig.style_retro_button(start_btn, Color(0.42, 0.96, 0.46))
	start_btn.add_theme_font_size_override("font_size", 15)
	start_btn.pressed.connect(_on_start_pressed)
	add_child(start_btn)


func _add_opt_row(grid: GridContainer, label_text: String, cb: Callable) -> Button:
	var hb := HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(hb)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(126, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.88, 0.96))
	hb.add_child(lbl)

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	GameConfig.style_retro_button(btn)
	btn.add_theme_font_size_override("font_size", 11)
	btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		cb.call()
	)
	hb.add_child(btn)
	return btn


func _cycle_slot(idx: int) -> void:
	AudioManager.play_sfx("menu_move")
	# Slots 0 & 1 can be Human (P1 / P2), Bot, or Off (Slot 0 stays Human or Bot)
	# Slots 2 & 3 can be Bot or Off
	if idx == 0:
		_slot_modes[0] = "bot" if _slot_modes[0] == "human" else "human"
	elif idx == 1:
		match _slot_modes[1]:
			"bot":
				_slot_modes[1] = "human"
			"human":
				_slot_modes[1] = "off"
			_:
				_slot_modes[1] = "bot"
	else:
		_slot_modes[idx] = "off" if _slot_modes[idx] == "bot" else "bot"
	_refresh_labels()


func _refresh_labels() -> void:
	var humans := 0
	for m in _slot_modes:
		if m == "human":
			humans += 1

	var h_idx := 0
	for i in range(4):
		var m := _slot_modes[i]
		match m:
			"human":
				_slot_btns[i].text = "HUMAN"
				if humans == 1:
					_slot_sub_lbls[i].text = "WASD/ARROWS + SPACE"
				elif h_idx == 0:
					_slot_sub_lbls[i].text = "WASD + SPACE"
				else:
					_slot_sub_lbls[i].text = "ARROWS + ENTER"
				h_idx += 1
			"bot":
				_slot_btns[i].text = "CPU BOT"
				_slot_sub_lbls[i].text = "AI BOMBER"
			_:
				_slot_btns[i].text = "OFF"
				_slot_sub_lbls[i].text = "EMPTY"

	var tname: String = GameConfig.THEME_NAMES[_theme_idx]
	_theme_btn.text = GameConfig.THEME_LABELS[tname]
	_size_btn.text = "CLASSIC 15x13" if _arena_size == GameConfig.ArenaSize.CLASSIC_15X13 else "LARGE 19x15"
	_wins_btn.text = "%d" % _wins_choices[_wins_idx]
	_time_btn.text = "%d SEC" % _time_choices[_time_idx]
	var dnames := ["EASY", "NORMAL", "HARD"]
	_diff_btn.text = dnames[_diff_idx]
	_skulls_btn.text = "ON" if _skulls_on else "OFF"
	_warn_lbl.text = ""


func _on_start_pressed() -> void:
	var active := 0
	var slots: Array = []
	var h_num := 0
	for i in range(4):
		var m := _slot_modes[i]
		if m != "off":
			active += 1
		var sname := ""
		if m == "human":
			sname = GameConfig.player_name if h_num == 0 else "PLAYER 2"
			h_num += 1
		elif m == "bot":
			sname = "CPU " + GameConfig.PLAYER_DEFAULT_NAMES[i]
		slots.append({
			"slot": i,
			"type": m,
			"name": sname,
			"peer_id": 1,
			"ready": true,
			"control": i,
		})

	if active < 2:
		_warn_lbl.text = "NEED AT LEAST 2 BOMBERS TO START BATTLE!"
		AudioManager.play_sfx("skull")
		return

	AudioManager.play_sfx("menu_confirm")
	var cfg := {
		"mode": GameConfig.GameMode.LOCAL_BATTLE,
		"theme": GameConfig.THEME_NAMES[_theme_idx],
		"arena_size": _arena_size,
		"wins_needed": _wins_choices[_wins_idx],
		"round_time": _time_choices[_time_idx],
		"skulls_enabled": _skulls_on,
		"friendly_fire": true,
		"bot_difficulty": _diff_idx,
		"start_world": 1,
		"start_stage": 1,
		"slots": slots,
	}
	GameConfig.match_config = cfg
	start_local_match.emit(cfg)
