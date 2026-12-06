extends Node

# Automated headless test suite for Bomb Runner gameplay, AI, Arcade, and ENet Multiplayer.
# Run:
#   godot --headless --path . res://tests/TestRunner.tscn
#   godot --headless --path . res://tests/TestRunner.tscn -- --net-host
#   godot --headless --path . res://tests/TestRunner.tscn -- --net-client

var _mode: String = "unit"
var _arena: ArenaController
var _failures: Array[String] = []
var _net_timer: float = 0.0
var _net_stage: int = 0
var _client_got_chat: bool = false
var _client_got_round: bool = false
var _client_got_explosion: bool = false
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
	print("=== BOMB RUNNER UNIT & SIMULATION TESTS ===")

	# 1. Local Battle Initialization & Grid Invariants
	GameConfig.reset_default_local_battle()
	_arena.start_match(GameConfig.match_config)
	_assert(_arena.grid.size() == GameConfig.GRID_W * GameConfig.GRID_H, "Grid has 15x13 = 195 tiles")
	_assert(_arena.get_tile(Vector2i(0, 0)) == GameConfig.TileType.HARD_WALL, "Outer border is HARD_WALL")
	_assert(_arena.get_tile(Vector2i(2, 2)) == GameConfig.TileType.PILLAR, "Even interior cell (2,2) is PILLAR")
	_assert(_arena.get_tile(Vector2i(1, 1)) == GameConfig.TileType.EMPTY, "P1 spawn corner (1,1) is clear")
	_assert(_arena.get_tile(Vector2i(2, 1)) == GameConfig.TileType.EMPTY, "P1 adjacent (2,1) is clear")
	_assert(_arena.get_tile(Vector2i(1, 2)) == GameConfig.TileType.EMPTY, "P1 adjacent (1,2) is clear")
	_assert(_arena.players.size() == 4, "4 combatants created")

	# 2. Bomb Placement, Chain Detonation, Soft Block Destruction, Power-Up Pickup
	_arena.phase = ArenaController.Phase.PLAYING
	var p1 := _arena.players[0]
	p1.max_bombs = 3
	p1.fire_range = 3
	p1.pos = GameConfig.grid_to_world(Vector2i(1, 1))
	_arena.set_tile(Vector2i(3, 1), GameConfig.TileType.SOFT_BLOCK)
	_arena.hidden_powerups[Vector2i(3, 1)] = GameConfig.PowerUpType.KICK
	_arena._try_place_bomb(p1)
	_assert(_arena.bombs.size() == 1, "Bomb placed at (1,1)")
	_assert(p1.active_bombs == 1, "Player active_bombs incremented")

	# Place second bomb at (2,1) for chain detonation test
	p1.pos = GameConfig.grid_to_world(Vector2i(2, 1))
	_arena._try_place_bomb(p1)
	_assert(_arena.bombs.size() == 2, "Second bomb placed at (2,1)")

	# Move p1 safely out of blast line to (1,3)
	p1.pos = GameConfig.grid_to_world(Vector2i(1, 3))
	p1.spawn_invuln = 0.0
	_arena.bombs[0]["fuse"] = 0.01
	_arena._update_bombs(0.02)
	_assert(_arena.bombs.size() == 1, "First bomb detonated")
	_assert(float(_arena.bombs[0]["fuse"]) <= 0.06, "Second bomb triggered for chain reaction")
	_arena._update_bombs(0.1)
	_assert(_arena.bombs.size() == 0, "Chain-detonated second bomb exploded")
	_assert(_arena.get_tile(Vector2i(3, 1)) == GameConfig.TileType.EMPTY, "Soft block at (3,1) destroyed by explosion")
	_assert(_arena.powerups.has(Vector2i(3, 1)), "Hidden KICK power-up revealed at (3,1)")

	# Pick up KICK power-up
	p1.pos = GameConfig.grid_to_world(Vector2i(3, 1))
	_arena._check_powerup_pickup(p1)
	_assert(p1.can_kick, "Player collected KICK power-up")

	# 3. Bomb Kick Sliding Test
	_arena.active_flames.clear()
	_arena.set_tile(Vector2i(4, 1), GameConfig.TileType.EMPTY)
	_arena.set_tile(Vector2i(5, 1), GameConfig.TileType.EMPTY)
	_arena.set_tile(Vector2i(6, 1), GameConfig.TileType.SOFT_BLOCK)
	p1.pos = GameConfig.grid_to_world(Vector2i(3, 1))
	_arena._try_place_bomb(p1)
	var kb: Dictionary = _arena.bombs[0]
	_arena._try_kick_bomb(kb, Vector2i.RIGHT)
	_assert(kb["slide_dir"] == Vector2i.RIGHT, "Bomb kicked rightward")
	for _i in range(30):
		_arena._update_bombs(0.016)
	_assert(kb["cell"] == Vector2i(5, 1) and kb["slide_dir"] == Vector2i.ZERO, "Kicked bomb slid and stopped cleanly at (5,1) before soft block")

	# 4. Sudden Death Block Crush Test
	p1.pos = GameConfig.grid_to_world(Vector2i(1, 1))
	p1.alive = true
	p1.spawn_invuln = 0.0
	_arena._drop_sudden_death_block(Vector2i(1, 1))
	_assert(_arena.get_tile(Vector2i(1, 1)) == GameConfig.TileType.SUDDEN_DEATH, "Sudden death steel block placed")
	_assert(not p1.alive, "Player crushed by sudden death block")

	# 5. 4-Bot AI Stress Simulation (10 seconds simulated @ 60Hz)
	var bot_cfg := GameConfig.match_config.duplicate(true)
	for s in bot_cfg["slots"]:
		s["type"] = "bot"
	_arena.start_match(bot_cfg)
	_arena.phase = ArenaController.Phase.PLAYING
	var initial_bricks := 0
	for t in _arena.grid:
		if t == GameConfig.TileType.SOFT_BLOCK:
			initial_bricks += 1
	var max_bombs_seen := 0
	for _step in range(600):
		if _arena.phase == ArenaController.Phase.PLAYING:
			_arena._step_simulation(1.0 / 60.0)
			max_bombs_seen = maxi(max_bombs_seen, _arena.bombs.size())
	var remaining_bricks := 0
	for t in _arena.grid:
		if t == GameConfig.TileType.SOFT_BLOCK:
			remaining_bricks += 1
	_assert(max_bombs_seen >= 1, "AI bots actively plant bombs (max simultaneous: %d)" % max_bombs_seen)
	_assert(remaining_bricks < initial_bricks, "AI bots destroyed soft blocks (%d -> %d)" % [initial_bricks, remaining_bricks])

	# 6. Arcade Story Mode Test
	GameConfig.setup_arcade_config(1)
	_arena.start_match(GameConfig.match_config)
	_arena.phase = ArenaController.Phase.PLAYING
	_assert(_arena.enemies.size() == 4, "Arcade Stage 1 spawned 4 enemies")
	_assert(_arena.exit_door_cell != Vector2i(-1, -1), "Arcade Stage 1 placed hidden Exit Door")
	# Reveal exit door & eliminate all enemies
	_arena._destroy_soft_block(_arena.exit_door_cell)
	_assert(_arena.exit_door_revealed, "Blasting exit soft block reveals Exit Door")
	for e in _arena.enemies:
		e.alive = false
	_arena._update_arcade(0.016)
	_assert(_arena.exit_door_open, "Defeating all enemies opens Exit Door")
	_arena.players[0].pos = GameConfig.grid_to_world(_arena.exit_door_cell)
	_arena._update_arcade(0.016)
	_assert(_arena.phase == ArenaController.Phase.ROUND_OVER and _arena.players[0].victory_pose, "Stepping on open Exit Door clears Arcade stage")

	print("=== SUMMARY: %d failures ===" % _failures.size())
	get_tree().quit(0 if _failures.is_empty() else 1)


# ---------------------------------------------------------------------------
# Live Two-Process ENet Client-Server Multiplayer Integration Test
# ---------------------------------------------------------------------------
func _start_net_host_test() -> void:
	print("[HOST] Starting ENet server on port 17777...")
	var err := NetworkManager.host_game(17777, "HOSTER")
	_assert(err == OK, "Host started ENet server on 17777")
	NetworkManager.match_start_requested.connect(func(cfg):
		_arena.start_match(cfg)
		_arena.phase = ArenaController.Phase.PLAYING
		_arena.countdown_timer = 0.0
		_arena._net_emit("countdown", {"val": 0, "title": ""})
	)


func _start_net_client_test() -> void:
	print("[CLIENT] Connecting to 127.0.0.1:17777...")
	NetworkManager.chat_received.connect(func(sender, _slot, txt):
		print("[CLIENT] Chat: ", sender, ": ", txt)
		if txt == "HELLO DYNABLASTER":
			_client_got_chat = true
	)
	NetworkManager.match_start_requested.connect(func(cfg):
		print("[CLIENT] Match started!")
		_arena.start_match(cfg)
	)
	NetworkManager.game_event_received.connect(func(ev, _payload):
		if ev == "round_init":
			_client_got_round = true
			print("[CLIENT] Received round_init!")
		elif ev == "explosion":
			_client_got_explosion = true
			print("[CLIENT] Received explosion event from host!")
	)
	NetworkManager.connection_succeeded.connect(func():
		print("[CLIENT] Connected to server!")
		_net_stage = 1
	)
	var err := NetworkManager.join_game("127.0.0.1", 17777, "CLIENT2")
	_assert(err == OK, "Client initiated ENet connection")


func _physics_process(delta: float) -> void:
	if _mode == "unit":
		return
	_net_timer += delta

	if _mode == "capture":
		if _net_stage == 0 and _net_timer > 0.4:
			_save_cap("01_title.png")
			_cap_main._show_local_setup()
			_net_stage = 1
		elif _net_stage == 1 and _net_timer > 0.7:
			_save_cap("02_local_setup.png")
			_cap_main._show_network()
			_net_stage = 2
		elif _net_stage == 2 and _net_timer > 1.0:
			_save_cap("03_network.png")
			GameConfig.reset_default_local_battle()
			for s in GameConfig.match_config["slots"]:
				s["type"] = "bot"
			_cap_main._start_match(GameConfig.match_config)
			_cap_main._arena.phase = ArenaController.Phase.PLAYING
			_cap_main._arena.countdown_timer = 0.0
			_cap_main._hud.set_banner("", "", false)
			for _i in range(210):
				_cap_main._arena._step_simulation(1.0 / 60.0)
			_cap_main._arena.queue_redraw()
			_net_stage = 3
		elif _net_stage == 3 and _net_timer > 1.3:
			_save_cap("04_battle_arena.png")
			GameConfig.setup_arcade_config(1)
			_cap_main._start_match(GameConfig.match_config)
			_cap_main._arena.phase = ArenaController.Phase.PLAYING
			_cap_main._arena.countdown_timer = 0.0
			_cap_main._hud.set_banner("", "", false)
			_cap_main._arena.queue_redraw()
			_net_stage = 4
		elif _net_stage == 4 and _net_timer > 1.6:
			_save_cap("05_arcade.png")
			get_tree().quit(0)
		return

	if _mode == "net-host":
		# Wait for client to join slot 1
		if _net_stage == 0:
			var s1: Dictionary = NetworkManager.lobby_state["slots"][1]
			if s1["type"] == "human":
				print("[HOST] Client joined slot 1: ", s1["name"])
				_net_stage = 1
		elif _net_stage == 1 and _net_timer > 1.2:
			print("[HOST] Starting multiplayer match!")
			_assert(NetworkManager.host_start_match(), "Host started ENet match")
			_net_stage = 2
		elif _net_stage == 2:
			# Check if client's bomber moved or dropped a bomb
			if _arena.players.size() >= 2:
				var c_player := _arena.players[1]
				if not _arena.bombs.is_empty():
					for b in _arena.bombs:
						if int(b["owner_slot"]) == c_player.slot:
							print("[HOST] Authoritatively spawned client's bomb! Speeding fuse...")
							b["fuse"] = minf(float(b["fuse"]), 0.1)
							_net_stage = 3
							break
		elif _net_stage == 3 and _net_timer > 3.5:
			print("[HOST] PASS - Multiplayer server test complete!")
			NetworkManager.close_network()
			get_tree().quit(0)
		if _net_timer > 8.0:
			push_error("[HOST] TIMEOUT at stage %d" % _net_stage)
			NetworkManager.close_network()
			get_tree().quit(1)

	elif _mode == "net-client":
		if _net_stage == 1 and _net_timer > 0.6:
			NetworkManager.rpc_id(1, "rpc_toggle_ready")
			NetworkManager.rpc_id(1, "rpc_send_chat", "HELLO DYNABLASTER")
			_net_stage = 2
		elif _net_stage == 2 and _client_got_round:
			# Send client movement & bomb drop input to host!
			_client_bomb_seq += 1
			NetworkManager.send_client_input(Vector2i.LEFT, _client_bomb_seq)
			_net_stage = 3
		elif _net_stage == 3 and _client_got_explosion:
			_assert(_client_got_chat, "Client received relayed lobby chat")
			_assert(_client_got_round, "Client received authoritative round_init grid")
			_assert(_client_got_explosion, "Client received authoritative explosion event from its bomb")
			print("[CLIENT] PASS - Multiplayer client test complete!")
			NetworkManager.close_network()
			get_tree().quit(0 if _failures.is_empty() else 1)
		if _net_timer > 8.0:
			push_error("[CLIENT] TIMEOUT at stage %d (chat=%s round=%s exp=%s)" % [_net_stage, _client_got_chat, _client_got_round, _client_got_explosion])
			NetworkManager.close_network()
			get_tree().quit(1)
