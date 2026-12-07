class_name TitleScreen
extends Control

signal arcade_selected()
signal local_battle_selected()
signal network_selected()
signal how_to_play_selected()
signal settings_selected()
signal quit_selected()

var _anim_t: float = 0.0
var _bomber_textures: Array[Texture2D] = []
var _bomb_tex: Texture2D
var _tile_tex: Texture2D
var _high_score_lbl: Label
var _first_btn: Button


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	for i in range(4):
		var path := "res://assets/sprites/bomber_%d.png" % i
		if ResourceLoader.exists(path):
			_bomber_textures.append(load(path))
	if ResourceLoader.exists("res://assets/sprites/bomb.png"):
		_bomb_tex = load("res://assets/sprites/bomb.png")
	if ResourceLoader.exists("res://assets/sprites/tiles_wall.png"):
		_tile_tex = load("res://assets/sprites/tiles_wall.png")

	_build_ui()


func _process(delta: float) -> void:
	if visible:
		_anim_t += delta
		queue_redraw()


func refresh() -> void:
	if _high_score_lbl != null:
		_high_score_lbl.text = "ARCADE HI-SCORE: %06d     |     F2: CRT   M: MUTE" % GameConfig.high_score
	if _first_btn != null:
		_first_btn.grab_focus()


func _build_ui() -> void:
	# Subtitle beneath custom drawn retro logo
	var sub := Label.new()
	sub.position = Vector2(0, 126)
	sub.size = Vector2(640, 22)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.text = "~ CLASSIC DYNABLASTER ARCADE EDITION ~"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.75, 0.90, 1.0))
	add_child(sub)

	# Centered Menu Panel
	var panel := PanelContainer.new()
	panel.position = Vector2(185, 160)
	panel.size = Vector2(270, 226)
	panel.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.09, 0.10, 0.17, 0.94), Color(0.92, 0.68, 0.22)))
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 7)
	panel.add_child(vb)

	var items := [
		["1P CAMPAIGN (8 WORLDS)", Color(0.45, 0.95, 0.48), func(): arcade_selected.emit()],
		["LOCAL BATTLE (1-2P + CPU)", Color(1.0, 0.82, 0.28), func(): local_battle_selected.emit()],
		["NETWORK (1-4P BATTLE / CO-OP)", Color(0.38, 0.82, 1.0), func(): network_selected.emit()],
		["HOW TO PLAY & 1992 ITEMS", Color(0.86, 0.78, 1.0), func(): how_to_play_selected.emit()],
		["SETTINGS", Color(0.76, 0.80, 0.90), func(): settings_selected.emit()],
		["QUIT GAME", Color(1.0, 0.42, 0.38), func(): quit_selected.emit()],
	]

	for idx in range(items.size()):
		var it = items[idx]
		var b := Button.new()
		b.text = it[0]
		b.custom_minimum_size = Vector2(0, 28)
		GameConfig.style_retro_button(b, it[1])
		b.focus_entered.connect(func(): AudioManager.play_sfx("menu_move"))
		b.pressed.connect(func():
			AudioManager.play_sfx("menu_confirm")
			it[2].call()
		)
		vb.add_child(b)
		if idx == 0:
			_first_btn = b

	var footer_bg := ColorRect.new()
	footer_bg.position = Vector2(0, 450)
	footer_bg.size = Vector2(640, 26)
	footer_bg.color = Color(0.04, 0.05, 0.09, 0.82)
	add_child(footer_bg)

	_high_score_lbl = Label.new()
	_high_score_lbl.position = Vector2(0, 452)
	_high_score_lbl.size = Vector2(640, 22)
	_high_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_high_score_lbl.add_theme_font_size_override("font_size", 10)
	_high_score_lbl.add_theme_color_override("font_color", Color(0.95, 0.86, 0.55))
	add_child(_high_score_lbl)


func _draw() -> void:
	# Authentic 1992 Dyna Blaster Title Screen Landscape: Blue Sky, Distant Hills, Castle, Pine Forest & Shimmering Lake!
	draw_rect(Rect2(0, 0, 640, 480), Color(0.36, 0.45, 0.84))

	# Distant misty blue mountain hills
	for hx in range(0, 640, 4):
		var h1 := 240.0 + sin(float(hx) * 0.014) * 26.0 + cos(float(hx) * 0.031) * 12.0
		draw_rect(Rect2(hx, h1, 4, 240), Color(0.14, 0.46, 0.62))

	# Classic 1992 Medieval Castle silhouette in the center background!
	var cx := 230.0
	draw_rect(Rect2(cx, 152, 180, 128), Color(0.56, 0.56, 0.62))
	draw_rect(Rect2(cx + 2, 154, 176, 124), Color(0.46, 0.45, 0.52))
	# Castle towers + turquoise pointed roofs + fluttering red flags!
	var towers := [[240.0, 120.0, 26.0], [278.0, 102.0, 30.0], [332.0, 102.0, 30.0], [374.0, 120.0, 26.0]]
	for tw in towers:
		var tx: float = tw[0]
		var ty: float = tw[1]
		var tw_w: float = tw[2]
		draw_rect(Rect2(tx, ty, tw_w, 160), Color(0.58, 0.57, 0.64))
		draw_rect(Rect2(tx + tw_w - 6, ty, 6, 160), Color(0.36, 0.35, 0.42))
		# Pointed teal spire roof
		var roof := PackedVector2Array([Vector2(tx - 3, ty), Vector2(tx + tw_w + 3, ty), Vector2(tx + tw_w * 0.5, ty - 26)])
		draw_colored_polygon(roof, Color(0.14, 0.54, 0.60))
		# Fluttering red flag
		var wave := sin(_anim_t * 6.0 + tx * 0.1) * 2.0
		draw_rect(Rect2(tx + tw_w * 0.5, ty - 38, 2, 14), Color(0.9, 0.9, 0.95))
		draw_rect(Rect2(tx + tw_w * 0.5 + 2, ty - 38 + wave * 0.4, 10, 6), Color(0.92, 0.18, 0.16))

	# Lush pine forest hills flanking the castle
	for px_i in range(0, 640, 16):
		var edge_dist := absf(float(px_i) - 320.0)
		var tree_top := 284.0 - clampf((edge_dist - 60.0) * 0.28, 0.0, 62.0) + sin(float(px_i) * 0.25) * 8.0
		var tri := PackedVector2Array([Vector2(px_i - 10, 360), Vector2(px_i + 26, 360), Vector2(px_i + 8, tree_top)])
		draw_colored_polygon(tri, Color(0.06, 0.46, 0.10))
		var tri_hi := PackedVector2Array([Vector2(px_i - 4, 355), Vector2(px_i + 18, 355), Vector2(px_i + 7, tree_top + 6)])
		draw_colored_polygon(tri_hi, Color(0.14, 0.64, 0.16))

	# Shimmering blue lake + sandy shoreline at bottom
	draw_rect(Rect2(0, 356, 640, 56), Color(0.20, 0.56, 0.92))
	for ry in range(362, 408, 8):
		var rx_off := int(_anim_t * 28.0 + float(ry) * 3.0) % 64
		for rx in range(-64, 640, 64):
			draw_rect(Rect2(rx + rx_off, ry, 24, 2), Color(0.48, 0.80, 1.0, 0.65))

	if _tile_tex != null:
		# Grass path for marching Bombers + stone footer strip
		for x in range(20):
			draw_texture_rect_region(_tile_tex, Rect2(x * 32, 412, 32, 32), Rect2(0, 0, 32, 32))
			draw_texture_rect_region(_tile_tex, Rect2(x * 32, 444, 32, 36), Rect2(2 * 32, 0, 32, 32), Color(0.45, 0.48, 0.62))

	# Classic bold pixel-arcade logo plate (fiery red-gold 1992 Dyna Blaster style!)
	var logo_rect := Rect2(84, 34, 472, 76)
	draw_rect(logo_rect, Color(0.10, 0.08, 0.16, 0.92))
	draw_rect(logo_rect, Color(0.98, 0.68, 0.18), false, 3.0)
	draw_rect(Rect2(88, 38, 464, 68), Color(0.58, 0.24, 0.12), false, 2.0)

	var font := ThemeDB.fallback_font
	var bob := sin(_anim_t * 4.0) * 2.5
	var title := "BOMB RUNNER"
	var ty := 90.0 + bob
	draw_string(font, Vector2(88, ty + 4), title, HORIZONTAL_ALIGNMENT_CENTER, 472, 44, Color(0.18, 0.04, 0.06))
	draw_string(font, Vector2(86, ty + 2), title, HORIZONTAL_ALIGNMENT_CENTER, 472, 44, Color(0.92, 0.28, 0.08))
	draw_string(font, Vector2(84, ty), title, HORIZONTAL_ALIGNMENT_CENTER, 472, 44, Color(1.0, 0.90, 0.24))

	if _bomb_tex != null:
		var bf := int(_anim_t * 8.0) % 4
		draw_texture_rect_region(_bomb_tex, Rect2(102, 50, 42, 42), Rect2(bf * 32, 0, 32, 32))
		draw_texture_rect_region(_bomb_tex, Rect2(496, 50, 42, 42), Rect2(((bf + 2) % 4) * 32, 0, 32, 32))

	# Animated parade of all 4 chibi Bombers marching along the grass strip!
	var step := int(_anim_t * 8.0) % 4
	for i in range(_bomber_textures.size()):
		var bx := fmod(_anim_t * 58.0 + float(i) * 140.0, 700.0) - 40.0
		draw_texture_rect_region(_bomber_textures[i], Rect2(Vector2(bx, 404).round(), Vector2(36, 36)), Rect2(step * 32, 3 * 32, 32, 32))
		if i == 0 and _bomb_tex != null:
			var bf := int(_anim_t * 10.0) % 4
			draw_texture_rect_region(_bomb_tex, Rect2(Vector2(bx - 34.0, 412).round(), Vector2(28, 28)), Rect2(bf * 32, 0, 32, 32))
