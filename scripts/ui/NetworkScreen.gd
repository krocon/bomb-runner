class_name NetworkScreen
extends Control

signal back_requested()

var _connect_view: Control
var _lobby_view: Control

# Connect view widgets
var _name_edit: LineEdit
var _host_port_edit: LineEdit
var _join_ip_edit: LineEdit
var _join_port_edit: LineEdit
var _status_lbl: Label
var _lan_list: VBoxContainer

# Lobby view widgets
var _lobby_header_lbl: Label
var _lobby_ip_lbl: Label
var _slot_panels: Array[Dictionary] = []
var _mode_btn: Button
var _size_btn: Button
var _theme_btn: Button
var _wins_btn: Button
var _time_btn: Button
var _skulls_btn: Button
var _chat_log: RichTextLabel
var _chat_input: LineEdit
var _ready_btn: Button
var _start_btn: Button


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	_build_ui()

	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.chat_received.connect(_on_chat_received)
	NetworkManager.connection_succeeded.connect(_on_connection_succeeded)
	NetworkManager.connection_failed_err.connect(_on_connection_failed)
	NetworkManager.server_disconnected_err.connect(_on_server_disconnected)
	NetworkManager.lan_servers_updated.connect(_on_lan_servers_updated)


func open_screen() -> void:
	_name_edit.text = GameConfig.player_name
	_join_ip_edit.text = GameConfig.last_ip
	_join_port_edit.text = str(GameConfig.last_port)
	_host_port_edit.text = str(GameConfig.last_port)
	if NetworkManager.is_online():
		_show_lobby_view()
		_on_lobby_updated(NetworkManager.lobby_state)
	else:
		_show_connect_view()
		NetworkManager.start_lan_discovery()


func close_screen() -> void:
	NetworkManager.stop_lan_discovery()


func _show_connect_view() -> void:
	_connect_view.visible = true
	_lobby_view.visible = false
	_status_lbl.text = "HOST A ROOM OR JOIN A FRIEND VIA LAN / IP"


func _show_lobby_view() -> void:
	NetworkManager.stop_lan_discovery()
	_connect_view.visible = false
	_lobby_view.visible = true


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.08, 0.14)
	add_child(bg)

	_build_connect_view()
	_build_lobby_view()


func _build_connect_view() -> void:
	_connect_view = Control.new()
	_connect_view.set_anchors_preset(PRESET_FULL_RECT)
	add_child(_connect_view)

	var title := Label.new()
	title.position = Vector2(0, 12)
	title.size = Vector2(640, 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = "NETWORK MULTIPLAYER (LAN / ONLINE)"
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.42, 0.85, 1.0))
	_connect_view.add_child(title)

	# Player Name Bar
	var name_bar := PanelContainer.new()
	name_bar.position = Vector2(24, 48)
	name_bar.size = Vector2(592, 42)
	name_bar.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.10, 0.12, 0.20), Color(0.50, 0.62, 0.82)))
	_connect_view.add_child(name_bar)

	var nhb := HBoxContainer.new()
	nhb.add_theme_constant_override("separation", 10)
	name_bar.add_child(nhb)

	var nlbl := Label.new()
	nlbl.text = "YOUR BOMBER NAME:"
	nlbl.add_theme_font_size_override("font_size", 12)
	nlbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.42))
	nhb.add_child(nlbl)

	_name_edit = LineEdit.new()
	_name_edit.max_length = 10
	_name_edit.custom_minimum_size = Vector2(180, 0)
	_name_edit.text = GameConfig.player_name
	nhb.add_child(_name_edit)

	var ip_hint := Label.new()
	ip_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ip_hint.text = "LAN IP: %s" % NetworkManager.get_lan_ips()[0]
	ip_hint.add_theme_font_size_override("font_size", 11)
	ip_hint.add_theme_color_override("font_color", Color(0.65, 0.92, 0.72))
	nhb.add_child(ip_hint)

	# Left Panel: HOST + JOIN DIRECT
	var left := VBoxContainer.new()
	left.position = Vector2(24, 100)
	left.size = Vector2(286, 294)
	left.add_theme_constant_override("separation", 10)
	_connect_view.add_child(left)

	# HOST CARD
	var host_card := PanelContainer.new()
	host_card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.11, 0.13, 0.21), Color(0.95, 0.72, 0.24)))
	left.add_child(host_card)
	var hvb := VBoxContainer.new()
	hvb.add_theme_constant_override("separation", 8)
	host_card.add_child(hvb)

	var htitle := Label.new()
	htitle.text = "HOST A NEW MATCH"
	htitle.add_theme_font_size_override("font_size", 13)
	htitle.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34))
	hvb.add_child(htitle)

	var hrow := HBoxContainer.new()
	hvb.add_child(hrow)
	var hpl := Label.new()
	hpl.text = "PORT:"
	hpl.custom_minimum_size = Vector2(60, 0)
	hrow.add_child(hpl)
	_host_port_edit = LineEdit.new()
	_host_port_edit.text = "7777"
	_host_port_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(_host_port_edit)

	var host_btn := Button.new()
	host_btn.text = "CREATE LOBBY"
	GameConfig.style_retro_button(host_btn, Color(0.42, 0.96, 0.46))
	host_btn.pressed.connect(_on_host_pressed)
	hvb.add_child(host_btn)

	# JOIN DIRECT CARD
	var join_card := PanelContainer.new()
	join_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	join_card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.11, 0.13, 0.21), Color(0.40, 0.78, 1.0)))
	left.add_child(join_card)
	var jvb := VBoxContainer.new()
	jvb.add_theme_constant_override("separation", 8)
	join_card.add_child(jvb)

	var jtitle := Label.new()
	jtitle.text = "JOIN BY IP ADDRESS"
	jtitle.add_theme_font_size_override("font_size", 13)
	jtitle.add_theme_color_override("font_color", Color(0.45, 0.86, 1.0))
	jvb.add_child(jtitle)

	var jrow1 := HBoxContainer.new()
	jvb.add_child(jrow1)
	var jil := Label.new()
	jil.text = "HOST IP:"
	jil.custom_minimum_size = Vector2(64, 0)
	jrow1.add_child(jil)
	_join_ip_edit = LineEdit.new()
	_join_ip_edit.text = "127.0.0.1"
	_join_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jrow1.add_child(_join_ip_edit)

	var jrow2 := HBoxContainer.new()
	jvb.add_child(jrow2)
	var jpl := Label.new()
	jpl.text = "PORT:"
	jpl.custom_minimum_size = Vector2(64, 0)
	jrow2.add_child(jpl)
	_join_port_edit = LineEdit.new()
	_join_port_edit.text = "7777"
	_join_port_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jrow2.add_child(_join_port_edit)

	var join_btn := Button.new()
	join_btn.text = "CONNECT TO HOST"
	GameConfig.style_retro_button(join_btn, Color(0.42, 0.84, 1.0))
	join_btn.pressed.connect(_on_join_pressed)
	jvb.add_child(join_btn)

	# Right Panel: LAN AUTO-DISCOVERY
	var lan_card := PanelContainer.new()
	lan_card.position = Vector2(322, 100)
	lan_card.size = Vector2(294, 294)
	lan_card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.10, 0.12, 0.19), Color(0.45, 0.86, 0.54)))
	_connect_view.add_child(lan_card)

	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 6)
	lan_card.add_child(lvb)

	var ltitle := Label.new()
	ltitle.text = "LAN GAMES (AUTO-SCAN)"
	ltitle.add_theme_font_size_override("font_size", 13)
	ltitle.add_theme_color_override("font_color", Color(0.50, 0.96, 0.56))
	lvb.add_child(ltitle)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lvb.add_child(scroll)

	_lan_list = VBoxContainer.new()
	_lan_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_lan_list)

	var empty_lbl := Label.new()
	empty_lbl.text = "Scanning local network...\nStart a Host on another PC\nor second window to see it here!"
	empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	empty_lbl.add_theme_font_size_override("font_size", 10)
	empty_lbl.add_theme_color_override("font_color", Color(0.65, 0.70, 0.82))
	_lan_list.add_child(empty_lbl)

	# Status + Back button
	_status_lbl = Label.new()
	_status_lbl.position = Vector2(24, 400)
	_status_lbl.size = Vector2(592, 20)
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	_connect_view.add_child(_status_lbl)

	var back_btn := Button.new()
	back_btn.position = Vector2(24, 426)
	back_btn.size = Vector2(140, 36)
	back_btn.text = "< BACK"
	GameConfig.style_retro_button(back_btn)
	back_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_move")
		NetworkManager.stop_lan_discovery()
		back_requested.emit()
	)
	_connect_view.add_child(back_btn)


func _build_lobby_view() -> void:
	_lobby_view = Control.new()
	_lobby_view.set_anchors_preset(PRESET_FULL_RECT)
	_lobby_view.visible = false
	add_child(_lobby_view)

	_lobby_header_lbl = Label.new()
	_lobby_header_lbl.position = Vector2(20, 10)
	_lobby_header_lbl.size = Vector2(360, 28)
	_lobby_header_lbl.text = "MULTIPLAYER LOBBY"
	_lobby_header_lbl.add_theme_font_size_override("font_size", 19)
	_lobby_header_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.30))
	_lobby_view.add_child(_lobby_header_lbl)

	_lobby_ip_lbl = Label.new()
	_lobby_ip_lbl.position = Vector2(370, 14)
	_lobby_ip_lbl.size = Vector2(250, 22)
	_lobby_ip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lobby_ip_lbl.add_theme_font_size_override("font_size", 11)
	_lobby_ip_lbl.add_theme_color_override("font_color", Color(0.55, 0.96, 0.62))
	_lobby_view.add_child(_lobby_ip_lbl)

	# 4 Player Slots Row
	var hbox := HBoxContainer.new()
	hbox.position = Vector2(20, 44)
	hbox.size = Vector2(600, 146)
	hbox.add_theme_constant_override("separation", 8)
	_lobby_view.add_child(hbox)

	_slot_panels.clear()
	for i in range(4):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.11, 0.12, 0.20), GameConfig.PLAYER_COLORS[i] * 0.85))
		hbox.add_child(card)

		var vb := VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.add_theme_constant_override("separation", 4)
		card.add_child(vb)

		var name_lbl := Label.new()
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.clip_text = true
		name_lbl.add_theme_font_size_override("font_size", 11)
		name_lbl.add_theme_color_override("font_color", GameConfig.PLAYER_COLORS[i])
		vb.add_child(name_lbl)

		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(48, 48)
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var path := "res://assets/sprites/bomber_%d.png" % i
		if ResourceLoader.exists(path):
			var at := AtlasTexture.new()
			at.atlas = load(path)
			at.region = Rect2(0, 0, 32, 32)
			portrait.texture = at
		vb.add_child(portrait)

		var type_btn := Button.new()
		GameConfig.style_retro_button(type_btn)
		type_btn.add_theme_font_size_override("font_size", 10)
		type_btn.pressed.connect(func():
			if NetworkManager.is_host():
				AudioManager.play_sfx("menu_move")
				NetworkManager.host_cycle_slot(i)
		)
		vb.add_child(type_btn)

		var rdy_lbl := Label.new()
		rdy_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rdy_lbl.add_theme_font_size_override("font_size", 10)
		vb.add_child(rdy_lbl)

		_slot_panels.append({
			"name": name_lbl,
			"portrait": portrait,
			"btn": type_btn,
			"ready": rdy_lbl,
		})

	# Middle row: Settings (left) + Chat (right)
	var opt_card := PanelContainer.new()
	opt_card.position = Vector2(20, 198)
	opt_card.size = Vector2(265, 212)
	opt_card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.10, 0.11, 0.18), Color(0.55, 0.62, 0.78)))
	_lobby_view.add_child(opt_card)

	var ovb := VBoxContainer.new()
	ovb.add_theme_constant_override("separation", 5)
	opt_card.add_child(ovb)

	var otitle := Label.new()
	otitle.text = "MATCH SETTINGS"
	otitle.add_theme_font_size_override("font_size", 11)
	otitle.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36))
	ovb.add_child(otitle)

	_mode_btn = _make_lobby_opt(ovb, _cycle_net_mode)
	_size_btn = _make_lobby_opt(ovb, _cycle_net_size)
	_theme_btn = _make_lobby_opt(ovb, _cycle_net_theme)
	_wins_btn = _make_lobby_opt(ovb, _cycle_net_wins)
	_time_btn = _make_lobby_opt(ovb, _cycle_net_time)
	_skulls_btn = _make_lobby_opt(ovb, _cycle_net_skulls)

	# Chat panel
	var chat_card := PanelContainer.new()
	chat_card.position = Vector2(295, 198)
	chat_card.size = Vector2(325, 212)
	chat_card.add_theme_stylebox_override("panel", GameConfig.make_retro_panel(Color(0.09, 0.10, 0.16), Color(0.45, 0.75, 0.96)))
	_lobby_view.add_child(chat_card)

	var cvb := VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 6)
	chat_card.add_child(cvb)

	var ctitle := Label.new()
	ctitle.text = "LOBBY CHAT"
	ctitle.add_theme_font_size_override("font_size", 11)
	ctitle.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	cvb.add_child(ctitle)

	_chat_log = RichTextLabel.new()
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.scroll_following = true
	_chat_log.bbcode_enabled = true
	_chat_log.add_theme_font_size_override("normal_font_size", 10)
	cvb.add_child(_chat_log)

	var crow := HBoxContainer.new()
	cvb.add_child(crow)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Type message..."
	_chat_input.max_length = 60
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.text_submitted.connect(_on_chat_submit)
	crow.add_child(_chat_input)

	var send_btn := Button.new()
	send_btn.text = "SEND"
	GameConfig.style_retro_button(send_btn)
	send_btn.add_theme_font_size_override("font_size", 10)
	send_btn.pressed.connect(func(): _on_chat_submit(_chat_input.text))
	crow.add_child(send_btn)

	# Bottom Lobby Action Bar
	var leave_btn := Button.new()
	leave_btn.position = Vector2(20, 422)
	leave_btn.size = Vector2(150, 38)
	leave_btn.text = "LEAVE LOBBY"
	GameConfig.style_retro_button(leave_btn, Color(1.0, 0.42, 0.36))
	leave_btn.pressed.connect(_on_leave_lobby)
	_lobby_view.add_child(leave_btn)

	_ready_btn = Button.new()
	_ready_btn.position = Vector2(430, 422)
	_ready_btn.size = Vector2(190, 38)
	_ready_btn.text = "TOGGLE READY"
	GameConfig.style_retro_button(_ready_btn, Color(0.45, 0.90, 1.0))
	_ready_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		NetworkManager.rpc_id(1, "rpc_toggle_ready")
	)
	_lobby_view.add_child(_ready_btn)

	_start_btn = Button.new()
	_start_btn.position = Vector2(410, 422)
	_start_btn.size = Vector2(210, 38)
	_start_btn.text = "START MATCH!"
	GameConfig.style_retro_button(_start_btn, Color(0.42, 0.96, 0.46))
	_start_btn.add_theme_font_size_override("font_size", 15)
	_start_btn.pressed.connect(func():
		AudioManager.play_sfx("menu_confirm")
		if not NetworkManager.host_start_match():
			_append_chat("SYSTEM", Color(1.0, 0.4, 0.35), "Need at least 2 players or bots!")
	)
	_lobby_view.add_child(_start_btn)


func _make_lobby_opt(parent: VBoxContainer, cb: Callable) -> Button:
	var btn := Button.new()
	GameConfig.style_retro_button(btn)
	btn.add_theme_font_size_override("font_size", 10)
	btn.pressed.connect(func():
		if NetworkManager.is_host():
			AudioManager.play_sfx("menu_move")
			cb.call()
	)
	parent.add_child(btn)
	return btn


func _save_name_and_net_prefs() -> void:
	var clean := _name_edit.text.strip_edges().to_upper().left(10)
	if clean.is_empty():
		clean = "BOMBER"
	GameConfig.player_name = clean
	GameConfig.last_ip = _join_ip_edit.text.strip_edges()
	var p := int(_join_port_edit.text)
	if p >= 1024 and p <= 65535:
		GameConfig.last_port = p
	GameConfig.save_settings()


func _on_host_pressed() -> void:
	_save_name_and_net_prefs()
	var port := clampi(int(_host_port_edit.text), 1024, 65535)
	AudioManager.play_sfx("menu_confirm")
	var err := NetworkManager.host_game(port, GameConfig.player_name)
	if err != OK:
		_status_lbl.text = "FAILED TO HOST ON PORT %d (IN USE?)" % port
		AudioManager.play_sfx("skull")
		return
	_chat_log.clear()
	_append_chat("SYSTEM", Color(0.55, 0.96, 0.60), "Lobby created! Share LAN IP %s:%d" % [NetworkManager.get_lan_ips()[0], port])
	_show_lobby_view()


func _on_join_pressed() -> void:
	_save_name_and_net_prefs()
	var ip := _join_ip_edit.text.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	var port := clampi(int(_join_port_edit.text), 1024, 65535)
	_join_server(ip, port)


func _join_server(ip: String, port: int) -> void:
	AudioManager.play_sfx("menu_confirm")
	_status_lbl.text = "CONNECTING TO %s:%d ..." % [ip, port]
	var err := NetworkManager.join_game(ip, port, GameConfig.player_name)
	if err != OK:
		_status_lbl.text = "COULD NOT START CONNECTION TO %s:%d" % [ip, port]


func _on_leave_lobby() -> void:
	AudioManager.play_sfx("menu_move")
	NetworkManager.close_network()
	_show_connect_view()
	NetworkManager.start_lan_discovery()


func _on_connection_succeeded() -> void:
	_chat_log.clear()
	_append_chat("SYSTEM", Color(0.55, 0.92, 1.0), "Connected to host!")
	_show_lobby_view()


func _on_connection_failed(reason: String) -> void:
	_show_connect_view()
	_status_lbl.text = reason
	AudioManager.play_sfx("skull")


func _on_server_disconnected() -> void:
	if visible:
		_show_connect_view()
		_status_lbl.text = "DISCONNECTED FROM HOST"
		NetworkManager.start_lan_discovery()


func _on_lan_servers_updated(servers: Array) -> void:
	for child in _lan_list.get_children():
		child.queue_free()

	if servers.is_empty():
		var empty := Label.new()
		empty.text = "Scanning local network...\nNo LAN rooms found yet."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD
		empty.add_theme_font_size_override("font_size", 10)
		empty.add_theme_color_override("font_color", Color(0.65, 0.70, 0.82))
		_lan_list.add_child(empty)
		return

	for srv in servers:
		var ip: String = str(srv.get("ip", "127.0.0.1"))
		var port: int = int(srv.get("port", 7777))
		var hname: String = str(srv.get("host_name", "HOST"))
		var pl: int = int(srv.get("players", 1))
		var mp: int = int(srv.get("max_players", 4))
		var in_game: bool = bool(srv.get("in_game", false))

		var btn := Button.new()
		var rmode := str(srv.get("mode", "BATTLE"))
		btn.text = "[%s] %s (%d/%d) [%s]%s" % [rmode, hname, pl, mp, ip, " IN GAME" if in_game else ""]
		btn.disabled = in_game
		GameConfig.style_retro_button(btn, Color(0.45, 0.96, 0.55))
		btn.add_theme_font_size_override("font_size", 10)
		btn.pressed.connect(func():
			_save_name_and_net_prefs()
			_join_server(ip, port)
		)
		_lan_list.add_child(btn)


func _on_lobby_updated(state: Dictionary) -> void:
	if state.is_empty():
		return
	var host := NetworkManager.is_host()
	_lobby_header_lbl.text = "HOSTING LOBBY" if host else "JOINED: %s" % str(state.get("host_name", "HOST"))
	if host:
		_lobby_ip_lbl.text = "IP: %s:%d" % [NetworkManager.get_lan_ips()[0], int(state.get("port", 7777))]
	else:
		_lobby_ip_lbl.text = "CONNECTED"

	var slots: Array = state.get("slots", [])
	for i in range(mini(4, slots.size())):
		var s: Dictionary = slots[i]
		var card: Dictionary = _slot_panels[i]
		var stype: String = str(s.get("type", "off"))
		card["name"].text = str(s.get("name", ""))
		card["portrait"].modulate = Color.WHITE if (stype == "human" or stype == "bot") else Color(0.3, 0.3, 0.35, 0.5)

		var btn: Button = card["btn"]
		match stype:
			"human":
				btn.text = "HOST" if i == 0 else "HUMAN"
				btn.disabled = true
			"bot":
				btn.text = "CPU BOT"
				btn.disabled = not host
			"open":
				btn.text = "OPEN SLOT"
				btn.disabled = not host
			_:
				btn.text = "CLOSED"
				btn.disabled = not host

		var rlbl: Label = card["ready"]
		if stype == "human":
			var rdy := bool(s.get("ready", false))
			rlbl.text = "READY!" if rdy else "WAITING..."
			rlbl.add_theme_color_override("font_color", Color(0.45, 0.96, 0.50) if rdy else Color(1.0, 0.80, 0.32))
		elif stype == "bot":
			rlbl.text = "AI READY"
			rlbl.add_theme_color_override("font_color", Color(0.68, 0.78, 0.96))
		else:
			rlbl.text = ""

	var is_coop := int(state.get("net_mode", GameConfig.GameMode.NET_BATTLE)) == GameConfig.GameMode.NET_COOP
	var asize := int(state.get("arena_size", GameConfig.ArenaSize.CLASSIC_15X13))
	_mode_btn.text = "MODE: CO-OP (1-4P)" if is_coop else "MODE: BATTLE PvP"
	_size_btn.text = "GRID: CLASSIC 15x13" if asize == GameConfig.ArenaSize.CLASSIC_15X13 else "GRID: LARGE 19x15"

	if is_coop:
		var sw := int(state.get("start_world", 1))
		_theme_btn.text = "WORLD: %s" % str(GameConfig.THEME_LABELS.get(GameConfig.get_world_theme(sw), "W1"))
		_wins_btn.text = "FRIENDLY FIRE: %s" % ("ON" if bool(state.get("friendly_fire", false)) else "OFF")
		_time_btn.visible = false
		_skulls_btn.visible = false
	else:
		var tname: String = str(state.get("theme", "wall"))
		_theme_btn.text = "ARENA: %s" % str(GameConfig.THEME_LABELS.get(tname, "W1: THE WALL"))
		_wins_btn.text = "TROPHIES: %d" % int(state.get("wins_needed", 3))
		_time_btn.text = "TIME: %d SEC" % int(state.get("round_time", 120))
		_skulls_btn.text = "SKULLS: %s" % ("ON" if bool(state.get("skulls_enabled", true)) else "OFF")
		_time_btn.visible = true
		_skulls_btn.visible = true

	_mode_btn.disabled = not host
	_size_btn.disabled = not host
	_theme_btn.disabled = not host
	_wins_btn.disabled = not host
	_time_btn.disabled = not host
	_skulls_btn.disabled = not host

	_start_btn.visible = host
	_ready_btn.visible = not host


func _cycle_net_mode() -> void:
	var cur := int(NetworkManager.lobby_state.get("net_mode", GameConfig.GameMode.NET_BATTLE))
	var nxt := GameConfig.GameMode.NET_COOP if cur == GameConfig.GameMode.NET_BATTLE else GameConfig.GameMode.NET_BATTLE
	NetworkManager.host_update_setting("net_mode", nxt)


func _cycle_net_size() -> void:
	var cur := int(NetworkManager.lobby_state.get("arena_size", GameConfig.ArenaSize.CLASSIC_15X13))
	var nxt := GameConfig.ArenaSize.LARGE_19X15 if cur == GameConfig.ArenaSize.CLASSIC_15X13 else GameConfig.ArenaSize.CLASSIC_15X13
	NetworkManager.host_update_setting("arena_size", nxt)


func _cycle_net_theme() -> void:
	var is_coop := int(NetworkManager.lobby_state.get("net_mode", GameConfig.GameMode.NET_BATTLE)) == GameConfig.GameMode.NET_COOP
	if is_coop:
		var sw := (int(NetworkManager.lobby_state.get("start_world", 1)) % GameConfig.TOTAL_WORLDS) + 1
		NetworkManager.host_update_setting("start_world", sw)
	else:
		var cur := str(NetworkManager.lobby_state.get("theme", "wall"))
		var idx := (GameConfig.THEME_NAMES.find(cur) + 1) % GameConfig.THEME_NAMES.size()
		NetworkManager.host_update_setting("theme", GameConfig.THEME_NAMES[idx])


func _cycle_net_wins() -> void:
	var is_coop := int(NetworkManager.lobby_state.get("net_mode", GameConfig.GameMode.NET_BATTLE)) == GameConfig.GameMode.NET_COOP
	if is_coop:
		var ff := bool(NetworkManager.lobby_state.get("friendly_fire", false))
		NetworkManager.host_update_setting("friendly_fire", not ff)
	else:
		var choices := [1, 2, 3, 5]
		var cur := int(NetworkManager.lobby_state.get("wins_needed", 3))
		var idx := (choices.find(cur) + 1) % choices.size()
		NetworkManager.host_update_setting("wins_needed", choices[idx])


func _cycle_net_time() -> void:
	var choices := [90, 120, 180]
	var cur := int(NetworkManager.lobby_state.get("round_time", 120))
	var idx := (choices.find(cur) + 1) % choices.size()
	NetworkManager.host_update_setting("round_time", choices[idx])


func _cycle_net_skulls() -> void:
	var cur := bool(NetworkManager.lobby_state.get("skulls_enabled", true))
	NetworkManager.host_update_setting("skulls_enabled", not cur)


func _on_chat_submit(text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty():
		return
	_chat_input.text = ""
	if NetworkManager.is_online():
		NetworkManager.rpc_id(1, "rpc_send_chat", clean)


func _on_chat_received(sender: String, slot_idx: int, text: String) -> void:
	var col := Color(0.60, 0.92, 0.65)
	if slot_idx >= 0 and slot_idx < GameConfig.PLAYER_COLORS.size():
		col = GameConfig.PLAYER_COLORS[slot_idx]
	_append_chat(sender, col, text)


func _append_chat(sender: String, col: Color, text: String) -> void:
	_chat_log.append_text("[color=#%s][b]%s:[/b][/color] %s\n" % [col.to_html(false), sender, text])
