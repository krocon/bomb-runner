class_name CampaignSetup
extends Control

signal start_campaign(config: Dictionary)
signal back_requested()

var _world: int = 1
var _stage: int = 1
var _arena_size: int = GameConfig.ArenaSize.CLASSIC_15X13

var _world_btn: Button
var _stage_btn: Button
var _size_btn: Button
var _info_lbl: Label
var _preview_tex: TextureRect


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	_build_ui()
	_refresh()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.08, 0.14)
	add_child(bg)

	var title := Label.new()
	title.position = Vector2(0, 18)
	title.size = Vector2(640, 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = "1P DYNA BLASTER CAMPAIGN (8 WORLDS)"
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.48, 0.96, 0.56))
	add_child(title)

	var sub := Label.new()
	sub.position = Vector2(0, 50)
	sub.size = Vector2(640, 20)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.text = "64 CLASSIC STAGES + 8 WORLD BOSSES  (1992 EDITION)"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0))
	add_child(sub)

	var panel := PanelContainer.new()
	panel.position = Vector2(90, 86)
	panel.size = Vector2(460, 304)
	panel.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.10, 0.11, 0.19), Color(0.95, 0.74, 0.24)))
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	# Tile strip preview of selected world
	_preview_tex = TextureRect.new()
	_preview_tex.custom_minimum_size = Vector2(360, 44)
	_preview_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vb.add_child(_preview_tex)

	_world_btn = _add_row(vb, "STARTING WORLD:", func():
		_world = (_world % GameConfig.TOTAL_WORLDS) + 1
		_refresh()
	)
	_stage_btn = _add_row(vb, "STARTING STAGE:", func():
		_stage = (_stage % GameConfig.STAGES_PER_WORLD) + 1
		_refresh()
	)
	_size_btn = _add_row(vb, "ARENA GRID SIZE:", func():
		_arena_size = GameConfig.ArenaSize.LARGE_19X15 if _arena_size == GameConfig.ArenaSize.CLASSIC_15X13 else GameConfig.ArenaSize.CLASSIC_15X13
		_refresh()
	)

	_info_lbl = Label.new()
	_info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_info_lbl.add_theme_font_size_override("font_size", 11)
	_info_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44))
	vb.add_child(_info_lbl)

	var back_btn := Button.new()
	back_btn.position = Vector2(90, 412)
	back_btn.size = Vector2(140, 38)
	back_btn.text = "< BACK"
	GameConfig.style_retro_button(back_btn)
	back_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		back_requested.emit()
	)
	add_child(back_btn)

	var start_btn := Button.new()
	start_btn.position = Vector2(340, 412)
	start_btn.size = Vector2(210, 38)
	start_btn.text = "START CAMPAIGN!"
	GameConfig.style_retro_button(start_btn, Color(0.45, 0.96, 0.50))
	start_btn.add_theme_font_size_override("font_size", 14)
	start_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		GameConfig.setup_arcade_config(_world, _stage, _arena_size)
		start_campaign.emit(GameConfig.match_config)
	)
	add_child(start_btn)


func _add_row(parent: VBoxContainer, lbl_txt: String, cb: Callable) -> Button:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	parent.add_child(hb)

	var lbl := Label.new()
	lbl.text = lbl_txt
	lbl.custom_minimum_size = Vector2(150, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	hb.add_child(lbl)

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	GameConfig.style_retro_button(btn)
	btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		cb.call()
	)
	hb.add_child(btn)
	return btn


func _refresh() -> void:
	var tname := GameConfig.get_world_theme(_world)
	_world_btn.text = str(GameConfig.THEME_LABELS.get(tname, "W1: THE WALL"))
	_stage_btn.text = ("STAGE 9: BOSS (%s)" % GameConfig.BOSS_NAMES[GameConfig.WORLD_BOSS_KINDS[_world - 1]]) if _stage == 9 else ("STAGE %d / 8" % _stage)
	_size_btn.text = "CLASSIC 15x13 (1992)" if _arena_size == GameConfig.ArenaSize.CLASSIC_15X13 else "LARGE 19x15 (SPACIOUS)"

	var bname := GameConfig.BOSS_NAMES[GameConfig.WORLD_BOSS_KINDS[_world - 1]]
	_info_lbl.text = "World %d Boss: %s\nDefeat all enemies and enter the flashing blue Exit Door!\nFor 1-4 Player Co-Op Campaign, use NETWORK MULTIPLAYER." % [_world, bname]

	var path := "res://assets/sprites/tiles_%s.png" % tname
	if ResourceLoader.exists(path):
		var at := AtlasTexture.new()
		at.atlas = load(path)
		at.region = Rect2(0, 0, 32 * 5, 32)
		_preview_tex.texture = at
