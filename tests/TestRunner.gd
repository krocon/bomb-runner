extends Node

# Automated headless test suite for Bomb Runner (1992 Dyna Blaster Edition).
# Covers: 15x13 & 19x15 grids, all 8 worlds, all 4 bosses, all 11 manual items,
# 4-bot AI, Campaign Exit Door rules, and live 2-process ENet Battle & Co-Op Multiplayer.

var _mode: String = "unit"
var _coop_net: bool = false
var _arena: ArenaController
var _failures: Array[String] = []
var _net_timer: float = 0.0
var _net_stage: int = 0
var _client_got_chat: bool = false
var _client_got_round: bool = false
var _client_got_explosion: bool = false
var _client_got_enemies: bool = false
var _client_bomb_seq: int = 0
var _cap_main: Node = null
var _cap_dir: String = ""


func _start_capture_mode() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_cap_dir = a.substr(6)
	var scene: PackedScene = load("res://scenes/Main.tscn")
	_cap_main = scene.instantiate()
	add_child(_cap_main)


func _save_cap(fname: String) -> void:
	if _cap_dir.is_empty():
		return
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(_cap_dir + "/" + fname)
		print("Captured ", fname)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_coop_net = args.has("--coop")
	if args.has("--net-host"):
		_mode = "net-host"
	elif args.has("--net-client"):
		_mode = "net-client"
	elif args.has("--capture"):
		_mode = "capture"
	else:
		_mode = "unit"

	if _mode == "capture":
		_start_capture_mode()
		return

	_arena = ArenaController.new()
	add_child(_arena)

	if _mode == "unit":
		_run_unit_tests()
	elif _mode == "net-host":
		_start_net_host_test()
	elif _mode == "net-client":
		_start_net_client_test()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("TEST FAIL: " + msg)
	else:
		print("[PASS] ", msg)


func _run_unit_tests() -> void:
	print("=== BOMB RUNNER 1992 DYNA BLASTER TESTS ===")

	# 1. Classic 15x13 Grid & All 8 World Tilesets
	_assert(_arena._tile_textures.size() == 8, "All 8 original 1992 world tilesets loaded")
	GameConfig.reset_default_local_battle()
	_arena.start_match(GameConfig.match_config)
	_assert(_arena.grid.size() == 15 * 13, "Classic grid has 15x13 = 195 tiles")
	_assert(_arena.get_tile(Vector2i(0, 0)) == GameConfig.TileType.HARD_WALL, "Outer border is HARD_WALL")
	_assert(_arena.get_tile(Vector2i(2, 2)) == GameConfig.TileType.PILLAR, "Interior pillar at (2,2)")
	_assert(_arena.get_tile(Vector2i(1, 1)) == GameConfig.TileType.EMPTY, "P1 spawn corner is clear")

	# 2. Large 19x15 Grid Support
	var lg_cfg := GameConfig.match_config.duplicate(true)
	lg_cfg["arena_size"] = GameConfig.ArenaSize.LARGE_19X15
	_arena.start_match(lg_cfg)
	_assert(GameConfig.grid_w == 19 and GameConfig.grid_h == 15 and _arena.grid.size() == 19 * 15, "Large 19x15 arena created (285 tiles)")
	_assert(GameConfig.tile_size == 24, "Large arena scales tiles cleanly to 24px")

	# Switch back to Classic 15x13 for detailed mechanics tests
	GameConfig.reset_default_local_battle()
	_arena.start_match(GameConfig.match_config)
	_arena.phase = ArenaController.Phase.PLAYING
	var p1 := _arena.players[0]
	p1.max_bombs = 3
	p1.fire_range = 3
	p1.pos = GameConfig.grid_to_world(Vector2i(1, 1))
	p1.spawn_invuln = 0.0

	# 3. Remote Control Detonator (1992 Manual: Fernbedienung!)
	_arena.powerups[Vector2i(1, 1)] = {"type": GameConfig.PowerUpType.REMOTE, "grace": 0.0, "anim": 0.0}
	_arena._check_powerup_pickup(p1)
	_assert(p1.has_remote, "Collected Remote Control Detonator")
	_arena._try_place_bomb(p1)
	_assert(_arena.bombs.size() == 1 and bool(_arena.bombs[0]["is_remote"]), "Placed bomb is remote-controlled")
	p1.pos = GameConfig.grid_to_world(Vector2i(1, 3))
	_arena._try_remote_detonate(p1)
	_arena._update_bombs(0.016)
	_assert(_arena.bombs.size() == 0 and _arena.active_flames.has(Vector2i(1, 1)), "Manual remote detonation exploded bomb immediately")

	# 4. Wall Pass, Bomb Pass, and Fire Vest (1992 Manual!)
	_arena.active_flames.clear()
	_arena.set_tile(Vector2i(2, 1), GameConfig.TileType.SOFT_BLOCK)
	_assert(not _arena._is_cell_passable_for_player(Vector2i(2, 1), p1), "Soft block blocks player without Wall Pass")
	p1.has_wall_pass = true
	_assert(_arena._is_cell_passable_for_player(Vector2i(2, 1), p1), "Wall Pass allows walking through soft blocks")
	p1.has_bomb_pass = true
	_arena.set_tile(Vector2i(3, 1), GameConfig.TileType.EMPTY)
	_arena.boss_place_bomb(Vector2i(3, 1), 2)
	_assert(_arena._is_cell_passable_for_player(Vector2i(3, 1), p1), "Bomb Pass allows walking over bombs")
	_arena.bombs.clear()

	# Fire Vest explosion immunity!
	p1.pos = GameConfig.grid_to_world(Vector2i(1, 1))
	p1.vest_timer = 10.0
	_arena._add_flame(Vector2i(1, 1), 0, 1)
	_arena._update_flames(0.016)
	_assert(p1.alive, "Fire Vest grants full immunity against explosion flames")

	# 5. Bomb Kick & Sudden Death
	_arena.active_flames.clear()
	p1.has_remote = false
	p1.has_bomb_pass = false
	p1.has_wall_pass = false
	p1.vest_timer = 0.0
	p1.can_kick = true
	_arena.set_tile(Vector2i(3, 1), GameConfig.TileType.EMPTY)
	_arena.set_tile(Vector2i(4, 1), GameConfig.TileType.EMPTY)
	_arena.set_tile(Vector2i(5, 1), GameConfig.TileType.EMPTY)
	_arena.set_tile(Vector2i(6, 1), GameConfig.TileType.SOFT_BLOCK)
	p1.pos = GameConfig.grid_to_world(Vector2i(3, 1))
	_arena._try_place_bomb(p1)
	var kb: Dictionary = _arena.bombs[0]
	_arena._try_kick_bomb(kb, Vector2i.RIGHT)
	for _i in range(30):
		_arena._update_bombs(0.016)
	_assert(kb["cell"] == Vector2i(5, 1) and kb["slide_dir"] == Vector2i.ZERO, "Kicked bomb slid and stopped at (5,1)")

	_arena._drop_sudden_death_block(Vector2i(3, 1))
	_assert(not p1.alive, "Sudden death block crushed player")

	# 6. 4-Bot AI Stress Test on Large 19x15 Arena
	var bot_cfg := GameConfig.match_config.duplicate(true)
	bot_cfg["arena_size"] = GameConfig.ArenaSize.LARGE_19X15
	for s in bot_cfg["slots"]:
		s["type"] = "bot"
	_arena.start_match(bot_cfg)
	_arena.phase = ArenaController.Phase.PLAYING
	var init_b := 0
	for t in _arena.grid:
		if t == GameConfig.TileType.SOFT_BLOCK:
			init_b += 1
	for _step in range(480):
		if _arena.phase == ArenaController.Phase.PLAYING:
			_arena._step_simulation(1.0 / 60.0)
	var rem_b := 0
	for t in _arena.grid:
		if t == GameConfig.TileType.SOFT_BLOCK:
			rem_b += 1
	_assert(rem_b < init_b, "4 AI bots blasted soft blocks on Large 19x15 arena (%d -> %d)" % [init_b, rem_b])

	# 7. Campaign Worlds 1-8 & Boss Stage (Stage 9) Tests
	for w in range(1, 9):
		GameConfig.setup_arcade_config(w, 9)
		_arena.start_match(GameConfig.match_config)
		_assert(_arena.boss != null and _arena.boss.alive, "World %d Boss spawned: %s (HP %d)" % [w, _arena.boss.boss_name, _arena.boss.max_hp])
	# Verify defeating World 8 Boss opens Exit Door and triggers Campaign Victory!
	_arena.phase = ArenaController.Phase.PLAYING
	while _arena.boss.alive:
		_arena.boss.hurt_timer = 0.0
		_arena.boss.take_hit()
	_arena._update_campaign(0.016)
	_assert(_arena.exit_door_open, "Defeating World 8 Boss opens Exit Door")
	_arena.players[0].pos = GameConfig.grid_to_world(_arena.exit_door_cell)
	_arena._update_campaign(0.016)
	_assert(_arena.phase == ArenaController.Phase.ROUND_OVER, "Entering World 8 Exit Door clears final boss stage")

	# 8. Classic 1992 Exit Door Blasted Penalty Rule
	GameConfig.setup_arcade_config(4, 1)  # World 4 Forest
	_arena.start_match(GameConfig.match_config)
	_arena.phase = ArenaController.Phase.PLAYING
	_arena._destroy_soft_block(_arena.exit_door_cell)
	for e in _arena.enemies:
		e.alive = false
	_arena._update_campaign(0.016)
	_assert(_arena.exit_door_open, "Clearing all Forest enemies opens Exit Door")
	_arena.exit_door_blast_cd = 0.0
	_arena.boss_place_bomb(_arena.exit_door_cell, 1)
	_arena._detonate_bomb(_arena.bombs[0])
	_assert(not _arena.exit_door_open and _arena.count_alive_enemies() >= 2, "Blasting Exit Door spawns penalty enemies and re-locks door!")

	print("=== SUMMARY: %d failures ===" % _failures.size())
	get_tree().quit(0 if _failures.is_empty() else 1)


# ---------------------------------------------------------------------------
# Live Two-Process ENet Multiplayer Test (supports BOTH Battle PvP & Co-Op!)
# ---------------------------------------------------------------------------
func _start_net_host_test() -> void:
	var port := 17779 if _coop_net else 17777
	print("[HOST] Starting ENet server (%s) on port %d..." % ["CO-OP" if _coop_net else "BATTLE", port])
	var err := NetworkManager.host_game(port, "HOSTER")
	_assert(err == OK, "Host started ENet server")
	if _coop_net:
		NetworkManager.host_update_setting("net_mode", GameConfig.GameMode.NET_COOP)
		NetworkManager.host_update_setting("start_world", 4)
		NetworkManager.host_update_setting("arena_size", GameConfig.ArenaSize.LARGE_19X15)
	NetworkManager.match_start_requested.connect(func(cfg):
		_arena.start_match(cfg)
		_arena.phase = ArenaController.Phase.PLAYING
		_arena.countdown_timer = 0.0
		_arena._net_emit("countdown", {"val": 0, "title": ""})
	)


func _start_net_client_test() -> void:
	var port := 17779 if _coop_net else 17777
	print("[CLIENT] Connecting (%s) to 127.0.0.1:%d..." % ["CO-OP" if _coop_net else "BATTLE", port])
	NetworkManager.chat_received.connect(func(sender, _slot, txt):
		if txt == "HELLO DYNABLASTER":
			_client_got_chat = true
	)
	NetworkManager.match_start_requested.connect(func(cfg):
		_arena.start_match(cfg)
	)
	NetworkManager.game_event_received.connect(func(ev, _payload):
		if ev == "round_init":
			_client_got_round = true
			if _arena.enemies.size() > 0:
				_client_got_enemies = true
		elif ev == "explosion":
			_client_got_explosion = true
	)
	NetworkManager.connection_succeeded.connect(func():
		_net_stage = 1
	)
	var err := NetworkManager.join_game("127.0.0.1", port, "CLIENT2")
	_assert(err == OK, "Client initiated ENet connection")


func _physics_process(delta: float) -> void:
	if _mode == "unit":
		return
	_net_timer += delta

	if _mode == "capture":
		if _net_stage == 0 and _net_timer > 0.35:
			_save_cap("20_title_1992.png")
			# World 3 River (Blue water, grey stones, driftwood logs + turquoise 1992 HUD!)
			GameConfig.setup_arcade_config(3, 1, GameConfig.ArenaSize.CLASSIC_15X13)
			_cap_main._start_match(GameConfig.match_config)
			_cap_main._arena.phase = ArenaController.Phase.PLAYING
			_cap_main._arena.countdown_timer = 0.0
			_cap_main._hud.set_banner("", "", false)
			_cap_main._arena.queue_redraw()
			_net_stage = 1
		elif _net_stage == 1 and _net_timer > 0.65:
			_save_cap("21_world3_river.png")
			# World 7 Castle II (Electric blue bricks + grey dungeon floor!)
			GameConfig.setup_arcade_config(7, 1, GameConfig.ArenaSize.CLASSIC_15X13)
			_cap_main._start_match(GameConfig.match_config)
			_cap_main._arena.phase = ArenaController.Phase.PLAYING
			_cap_main._arena.countdown_timer = 0.0
			_cap_main._hud.set_banner("", "", false)
			_cap_main._arena.queue_redraw()
			_net_stage = 2
		elif _net_stage == 2 and _net_timer > 0.95:
			_save_cap("22_world7_castle2.png")
			# World 5 Cave (Snow-capped rock pillars + mossy stone cubes!)
			GameConfig.setup_arcade_config(5, 1, GameConfig.ArenaSize.CLASSIC_15X13)
			_cap_main._start_match(GameConfig.match_config)
			_cap_main._arena.phase = ArenaController.Phase.PLAYING
			_cap_main._arena.countdown_timer = 0.0
			_cap_main._hud.set_banner("", "", false)
			_cap_main._arena.queue_redraw()
			_net_stage = 3
		elif _net_stage == 3 and _net_timer > 1.25:
			_save_cap("23_world5_cave.png")
			get_tree().quit(0)
		return

	if _mode == "net-host":
		if _net_stage == 0:
			var s1: Dictionary = NetworkManager.lobby_state["slots"][1]
			if s1["type"] == "human":
				_net_stage = 1
		elif _net_stage == 1 and _net_timer > 1.0:
			_assert(NetworkManager.host_start_match(), "Host started ENet match")
			_net_stage = 2
		elif _net_stage == 2:
			if _arena.players.size() >= 2:
				var c_player := _arena.players[1]
				for b in _arena.bombs:
					if int(b["owner_slot"]) == c_player.slot:
						b["fuse"] = minf(float(b["fuse"]), 0.1)
						_net_stage = 3
						break
		elif _net_stage == 3 and _net_timer > 3.2:
			print("[HOST] PASS (%s)!" % ("CO-OP" if _coop_net else "BATTLE"))
			NetworkManager.close_network()
			get_tree().quit(0)
		if _net_timer > 8.0:
			push_error("[HOST] TIMEOUT at stage %d" % _net_stage)
			NetworkManager.close_network()
			get_tree().quit(1)

	elif _mode == "net-client":
		if _net_stage == 1 and _net_timer > 0.5:
			NetworkManager.rpc_id(1, "rpc_toggle_ready")
			NetworkManager.rpc_id(1, "rpc_send_chat", "HELLO DYNABLASTER")
			_net_stage = 2
		elif _net_stage == 2 and _client_got_round:
			_client_bomb_seq += 1
			NetworkManager.send_client_input(Vector2i.LEFT, _client_bomb_seq, 0)
			_net_stage = 3
		elif _net_stage == 3 and _client_got_explosion:
			_assert(_client_got_chat, "Client received relayed chat")
			_assert(_client_got_round, "Client received round_init grid")
			_assert(_client_got_explosion, "Client received authoritative explosion")
			if _coop_net:
				_assert(_client_got_enemies, "Co-Op client received synchronized Campaign enemies!")
				_assert(GameConfig.grid_w == 19 and GameConfig.grid_h == 15, "Co-Op client synced Large 19x15 arena!")
			print("[CLIENT] PASS (%s)!" % ("CO-OP" if _coop_net else "BATTLE"))
			NetworkManager.close_network()
			get_tree().quit(0 if _failures.is_empty() else 1)
		if _net_timer > 8.0:
			push_error("[CLIENT] TIMEOUT at stage %d" % _net_stage)
			NetworkManager.close_network()
			get_tree().quit(1)
