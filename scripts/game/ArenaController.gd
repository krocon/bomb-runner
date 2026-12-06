class_name ArenaController
extends Node2D

enum Phase {
	IDLE = 0,
	COUNTDOWN = 1,
	PLAYING = 2,
	ROUND_OVER = 3,
	MATCH_OVER = 4,
}

const BOMB_FUSE: float = 2.4
const FLAME_DURATION: float = 0.45
const BOMB_SLIDE_SPEED: float = 240.0
const HURRY_UP_THRESHOLD: float = 40.0
const SD_INTERVAL: float = 0.52

# Signals for UI/HUD
signal hud_updated(data: Dictionary)
signal banner_changed(title: String, subtitle: String, visible: bool)
signal match_finished(summary: Dictionary)
signal pause_requested()

# Textures
var _tile_textures: Dictionary = {}
var _bomber_textures: Array[Texture2D] = []
var _enemy_texture: Texture2D
var _bomb_texture: Texture2D
var _explosion_texture: Texture2D
var _powerup_texture: Texture2D
var _font: Font

# Match & Round State
var mode: int = GameConfig.GameMode.LOCAL_BATTLE
var theme_name: String = "classic"
var wins_needed: int = 3
var round_duration: int = 120
var skulls_enabled: bool = true
var bot_difficulty: int = GameConfig.BotDifficulty.NORMAL

var phase: int = Phase.IDLE
var round_number: int = 1
var arcade_stage: int = 1
var time_left: float = 120.0
var countdown_timer: float = 0.0
var countdown_last_int: int = 4
var round_over_timer: float = 0.0
var paused: bool = false

# Grid & Entities
var grid: PackedInt32Array = PackedInt32Array()
var players: Array[BomberPlayer] = []
var enemies: Array[ArcadeEnemy] = []
var bombs: Array[Dictionary] = []
var active_flames: Dictionary = {}      # Vector2i -> { piece, timer, duration, owner_slot }
var powerups: Dictionary = {}           # Vector2i -> { type, grace, anim }
var hidden_powerups: Dictionary = {}    # Vector2i -> int (PowerUpType)
var crumbling_bricks: Array[Dictionary] = []  # { cell, timer, duration }
var falling_blocks: Array[Dictionary] = []    # { cell, height }
var popups: Array[Dictionary] = []            # { pos, text, color, timer }

# Arcade exit door
var exit_door_cell: Vector2i = Vector2i(-1, -1)
var exit_door_revealed: bool = false
var exit_door_open: bool = false
var exit_door_blast_cd: float = 0.0

# Sudden Death
var hurry_up_active: bool = false
var sd_spiral: Array[Vector2i] = []
var sd_index: int = 0
var sd_timer: float = 0.0

# Helpers & Juice
var _bot_ai: BotAI = BotAI.new()
var _next_bomb_id: int = 1
var _next_enemy_id: int = 1
var _shake_amount: float = 0.0
var _global_anim: float = 0.0

# Network sync
var _is_net_client: bool = false
var _snapshot_timer: float = 0.0
var _client_input_timer: float = 0.0
var _client_bomb_seq: int = 0
var _client_last_dir: Vector2i = Vector2i.ZERO
var _remote_inputs: Dictionary = {}  # peer_id -> { dir: Vector2i, bomb_seq: int, consumed_seq: int }


func _ready() -> void:
	_load_textures()
	_font = ThemeDB.fallback_font
	_precompute_sd_spiral()

	NetworkManager.client_input_received.connect(_on_net_client_input)
	NetworkManager.state_snapshot_received.connect(_on_net_snapshot)
	NetworkManager.game_event_received.connect(_on_net_game_event)
	multiplayer.peer_disconnected.connect(_on_arena_peer_disconnected)


func _load_textures() -> void:
	for tname in GameConfig.THEME_NAMES:
		var path := "res://assets/sprites/tiles_%s.png" % tname
		if ResourceLoader.exists(path):
			_tile_textures[tname] = load(path)
	_bomber_textures.clear()
	for i in range(4):
		var path := "res://assets/sprites/bomber_%d.png" % i
		if ResourceLoader.exists(path):
			_bomber_textures.append(load(path))
	if ResourceLoader.exists("res://assets/sprites/enemies.png"):
		_enemy_texture = load("res://assets/sprites/enemies.png")
	if ResourceLoader.exists("res://assets/sprites/bomb.png"):
		_bomb_texture = load("res://assets/sprites/bomb.png")
	if ResourceLoader.exists("res://assets/sprites/explosion.png"):
		_explosion_texture = load("res://assets/sprites/explosion.png")
	if ResourceLoader.exists("res://assets/sprites/powerups.png"):
		_powerup_texture = load("res://assets/sprites/powerups.png")


func start_match(cfg: Dictionary) -> void:
	mode = int(cfg.get("mode", GameConfig.GameMode.LOCAL_BATTLE))
	theme_name = str(cfg.get("theme", "classic"))
	wins_needed = int(cfg.get("wins_needed", 3))
	round_duration = int(cfg.get("round_time", 120))
	skulls_enabled = bool(cfg.get("skulls_enabled", true))
	bot_difficulty = int(cfg.get("bot_difficulty", GameConfig.BotDifficulty.NORMAL))
	arcade_stage = int(cfg.get("arcade_stage", 1))
	round_number = 1
	paused = false
	_is_net_client = (mode == GameConfig.GameMode.NET_BATTLE and NetworkManager.is_client())
	_remote_inputs.clear()
	_client_bomb_seq = 0
	_client_last_dir = Vector2i.ZERO

	# Build player roster from slots
	players.clear()
	var slots: Array = cfg.get("slots", [])
	var local_human_count := 0
	for s in slots:
		if s.get("type", "off") == "human" and mode == GameConfig.GameMode.LOCAL_BATTLE:
			local_human_count += 1

	var human_idx := 0
	for s in slots:
		var stype: String = str(s.get("type", "off"))
		if stype != "human" and stype != "bot":
			continue
		var p := BomberPlayer.new()
		p.slot = int(s.get("slot", players.size()))
		p.player_name = str(s.get("name", GameConfig.PLAYER_DEFAULT_NAMES[p.slot]))
		p.is_bot = (stype == "bot")
		p.peer_id = int(s.get("peer_id", 1))
		p.wins = 0
		p.score = 0
		p.lives = 3
		if not p.is_bot:
			if mode == GameConfig.GameMode.LOCAL_BATTLE and local_human_count >= 2:
				p.control_scheme = human_idx  # 0 = WASD, 1 = Arrows
			else:
				p.control_scheme = 2  # Both WASD and Arrows work!
			human_idx += 1
		players.append(p)

	if not _is_net_client:
		_start_round(false)
	else:
		phase = Phase.COUNTDOWN
		banner_changed.emit("CONNECTING...", "SYNCING ARENA", true)
		_emit_hud()


func stop_match() -> void:
	phase = Phase.IDLE
	paused = false
	AudioManager.stop_bgm()
	banner_changed.emit("", "", false)


func set_paused(p: bool) -> void:
	if mode == GameConfig.GameMode.NET_BATTLE:
		return  # Online matches don't pause simulation
	paused = p


func _start_round(keep_arcade_stats: bool) -> void:
	_bot_ai.reset()
	bombs.clear()
	active_flames.clear()
	powerups.clear()
	hidden_powerups.clear()
	crumbling_bricks.clear()
	falling_blocks.clear()
	popups.clear()
	enemies.clear()
	_next_bomb_id = 1
	_next_enemy_id = 1
	hurry_up_active = false
	sd_index = 0
	sd_timer = 0.0
	_shake_amount = 0.0
	exit_door_cell = Vector2i(-1, -1)
	exit_door_revealed = false
	exit_door_open = false
	exit_door_blast_cd = 0.0

	if mode == GameConfig.GameMode.ARCADE:
		theme_name = GameConfig.THEME_NAMES[(arcade_stage - 1) % GameConfig.THEME_NAMES.size()]

	time_left = float(round_duration)
	_generate_grid()

	for p in players:
		p.reset_for_round(GameConfig.SPAWN_TILES[p.slot], keep_arcade_stats)

	if mode == GameConfig.GameMode.ARCADE:
		_spawn_arcade_enemies()

	phase = Phase.COUNTDOWN
	countdown_timer = 2.4
	countdown_last_int = 4

	var title := ("STAGE %d" % arcade_stage) if mode == GameConfig.GameMode.ARCADE else ("ROUND %d" % round_number)
	var sub: String = str(GameConfig.THEME_LABELS.get(theme_name, "CLASSIC"))
	banner_changed.emit(title, sub, true)
	AudioManager.play_bgm("battle")
	_emit_hud()
	queue_redraw()

	if mode == GameConfig.GameMode.NET_BATTLE and NetworkManager.is_host():
		_broadcast_round_init()


func _generate_grid() -> void:
	grid.resize(GameConfig.GRID_W * GameConfig.GRID_H)
	grid.fill(GameConfig.TileType.EMPTY)

	# Outer walls & inner pillars
	for y in range(GameConfig.GRID_H):
		for x in range(GameConfig.GRID_W):
			if x == 0 or y == 0 or x == GameConfig.GRID_W - 1 or y == GameConfig.GRID_H - 1:
				set_tile(Vector2i(x, y), GameConfig.TileType.HARD_WALL)
			elif x % 2 == 0 and y % 2 == 0:
				set_tile(Vector2i(x, y), GameConfig.TileType.PILLAR)

	# Keep spawn corners + 2 adjacent cells open so players never spawn trapped
	var protected: Dictionary = {}
	for corner in GameConfig.SPAWN_TILES:
		protected[corner] = true
		var dx := 1 if corner.x == 1 else -1
		var dy := 1 if corner.y == 1 else -1
		protected[corner + Vector2i(dx, 0)] = true
		protected[corner + Vector2i(0, dy)] = true

	var soft_chance := 0.72
	if mode == GameConfig.GameMode.ARCADE:
		soft_chance = clampf(0.46 + float(arcade_stage - 1) * 0.04, 0.46, 0.68)

	var soft_cells: Array[Vector2i] = []
	for y in range(1, GameConfig.GRID_H - 1):
		for x in range(1, GameConfig.GRID_W - 1):
			var c := Vector2i(x, y)
			if get_tile(c) != GameConfig.TileType.EMPTY:
				continue
			if protected.has(c):
				continue
			if randf() < soft_chance:
				set_tile(c, GameConfig.TileType.SOFT_BLOCK)
				soft_cells.append(c)

	soft_cells.shuffle()

	if mode == GameConfig.GameMode.ARCADE:
		# Place Exit Door under a soft block far from player spawn
		for c in soft_cells:
			if c.x + c.y >= 10:
				exit_door_cell = c
				break
		if exit_door_cell == Vector2i(-1, -1) and not soft_cells.is_empty():
			exit_door_cell = soft_cells[0]

		# Hide 3 useful power-ups per stage
		var arcade_pool: Array[int] = [
			GameConfig.PowerUpType.BOMB_UP,
			GameConfig.PowerUpType.FIRE_UP,
			GameConfig.PowerUpType.SPEED_UP if arcade_stage % 2 == 1 else GameConfig.PowerUpType.KICK,
		]
		var placed := 0
		for c in soft_cells:
			if c == exit_door_cell:
				continue
			hidden_powerups[c] = arcade_pool[placed]
			placed += 1
			if placed >= arcade_pool.size():
				break
	else:
		# Battle Mode power-up distribution (~36% of soft blocks)
		var count := int(soft_cells.size() * 0.36)
		for i in range(min(count, soft_cells.size())):
			hidden_powerups[soft_cells[i]] = _roll_battle_powerup()


func _roll_battle_powerup() -> int:
	var r := randf()
	if r < 0.30:
		return GameConfig.PowerUpType.BOMB_UP
	elif r < 0.60:
		return GameConfig.PowerUpType.FIRE_UP
	elif r < 0.78:
		return GameConfig.PowerUpType.SPEED_UP
	elif r < 0.88:
		return GameConfig.PowerUpType.KICK
	elif r < 0.93:
		return GameConfig.PowerUpType.SHIELD
	elif r < 0.96:
		return GameConfig.PowerUpType.FULL_FIRE
	elif skulls_enabled:
		return GameConfig.PowerUpType.SKULL
	return GameConfig.PowerUpType.BOMB_UP


func _spawn_arcade_enemies() -> void:
	var open_cells: Array[Vector2i] = []
	for y in range(1, GameConfig.GRID_H - 1):
		for x in range(1, GameConfig.GRID_W - 1):
			var c := Vector2i(x, y)
			if get_tile(c) == GameConfig.TileType.EMPTY and (c.x + c.y >= 6):
				open_cells.append(c)
	open_cells.shuffle()

	var spawn_list: Array[int] = []
	match arcade_stage:
		1:
			spawn_list = [0, 0, 0, 0]
		2:
			spawn_list = [0, 0, 0, 1, 1]
		3:
			spawn_list = [0, 0, 1, 1, 1, 2]
		_:
			var total := mini(9, 4 + arcade_stage)
			for i in range(total):
				if i < 2:
					spawn_list.append(2)
				elif i < 5:
					spawn_list.append(1)
				else:
					spawn_list.append(0)

	for i in range(mini(spawn_list.size(), open_cells.size())):
		var e := ArcadeEnemy.new()
		e.init_enemy(_next_enemy_id, spawn_list[i], open_cells[i])
		_next_enemy_id += 1
		enemies.append(e)


func _precompute_sd_spiral() -> void:
	sd_spiral.clear()
	var left := 1
	var right := GameConfig.GRID_W - 2
	var top := 1
	var bottom := GameConfig.GRID_H - 2
	while left <= right - 2 and top <= bottom - 2:
		for x in range(left, right + 1):
			sd_spiral.append(Vector2i(x, top))
		top += 1
		for y in range(top, bottom + 1):
			sd_spiral.append(Vector2i(right, y))
		right -= 1
		for x in range(right, left - 1, -1):
			sd_spiral.append(Vector2i(x, bottom))
		bottom -= 1
		for y in range(bottom, top - 1, -1):
			sd_spiral.append(Vector2i(left, y))
		left += 1


func get_upcoming_sudden_death_cells(count: int) -> Array[Vector2i]:
	var res: Array[Vector2i] = []
	for i in range(count):
		var idx := sd_index + i
		if idx < sd_spiral.size():
			res.append(sd_spiral[idx])
	return res


# ---------------------------------------------------------------------------
# Grid helpers
# ---------------------------------------------------------------------------
func get_tile(cell: Vector2i) -> int:
	if cell.x < 0 or cell.x >= GameConfig.GRID_W or cell.y < 0 or cell.y >= GameConfig.GRID_H:
		return GameConfig.TileType.HARD_WALL
	return grid[cell.y * GameConfig.GRID_W + cell.x]


func set_tile(cell: Vector2i, t: int) -> void:
	if cell.x >= 0 and cell.x < GameConfig.GRID_W and cell.y >= 0 and cell.y < GameConfig.GRID_H:
		grid[cell.y * GameConfig.GRID_W + cell.x] = t


func is_tile_walkable(cell: Vector2i) -> bool:
	return get_tile(cell) == GameConfig.TileType.EMPTY


func get_bomb_at(cell: Vector2i) -> Variant:
	for b in bombs:
		if b["cell"] == cell:
			return b
	return null


func is_cell_flaming(cell: Vector2i) -> bool:
	return active_flames.has(cell)


func get_primary_alive_player():
	for p in players:
		if p.alive:
			return p
	return null


# ---------------------------------------------------------------------------
# Main Loop
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if phase == Phase.IDLE:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			pause_requested.emit()
		elif event.keycode == KEY_F2:
			GameConfig.set_crt(not GameConfig.crt_enabled)
		elif event.keycode == KEY_M:
			AudioManager.toggle_mute()


func _physics_process(delta: float) -> void:
	if phase == Phase.IDLE or paused:
		return

	_global_anim += delta
	_shake_amount = maxf(0.0, _shake_amount - delta * 28.0)

	# Visual timers always tick on both host & clients
	_tick_visual_effects(delta)

	if _is_net_client:
		_process_net_client(delta)
		queue_redraw()
		return

	# Authoritative simulation (Offline Arcade / Local Battle / Network Host)
	match phase:
		Phase.COUNTDOWN:
			countdown_timer -= delta
			var cur_int := int(ceil(countdown_timer))
			if cur_int != countdown_last_int and cur_int > 0 and cur_int <= 3:
				countdown_last_int = cur_int
				AudioManager.play_sfx("countdown")
				var t := ("STAGE %d" % arcade_stage) if mode == GameConfig.GameMode.ARCADE else ("ROUND %d" % round_number)
				banner_changed.emit(t, "READY... %d" % cur_int, true)
				_net_emit("countdown", {"val": cur_int, "title": t})
			if countdown_timer <= 0.0:
				phase = Phase.PLAYING
				AudioManager.play_sfx("go")
				banner_changed.emit("", "", false)
				_spawn_popup(GameConfig.grid_to_world(Vector2i(7, 6)), "GO!!", Color(1.0, 0.94, 0.32))
				_net_emit("countdown", {"val": 0, "title": ""})

		Phase.PLAYING:
			_step_simulation(delta)

		Phase.ROUND_OVER:
			for p in players:
				p.tick_timers(delta)
			round_over_timer -= delta
			if round_over_timer <= 0.0:
				_advance_after_round()

		Phase.MATCH_OVER:
			for p in players:
				p.tick_timers(delta)

	if mode == GameConfig.GameMode.NET_BATTLE and NetworkManager.is_host():
		_snapshot_timer += delta
		if _snapshot_timer >= 0.05:  # 20 Hz state snapshots
			_snapshot_timer = 0.0
			_broadcast_snapshot()

	_emit_hud()
	queue_redraw()


func _step_simulation(delta: float) -> void:
	# 1. Timer & Hurry Up
	time_left = maxf(0.0, time_left - delta)
	if exit_door_blast_cd > 0.0:
		exit_door_blast_cd = maxf(0.0, exit_door_blast_cd - delta)

	if mode != GameConfig.GameMode.ARCADE:
		if not hurry_up_active and time_left <= HURRY_UP_THRESHOLD:
			_trigger_hurry_up()
		if hurry_up_active:
			sd_timer -= delta
			if sd_timer <= 0.0 and sd_index < sd_spiral.size():
				sd_timer = SD_INTERVAL
				_drop_sudden_death_block(sd_spiral[sd_index])
				sd_index += 1
	elif time_left <= 0.0:
		# In Arcade, running out of time spawns extra Pass hunters!
		time_left = 30.0
		_spawn_popup(GameConfig.grid_to_world(Vector2i(7, 6)), "TIME UP! HUNTERS!", Color(1.0, 0.35, 0.35))
		AudioManager.play_sfx("hurry")
		_spawn_penalty_enemies(2, ArcadeEnemy.EnemyKind.PASS)

	# 2. Gather inputs & move players
	for p in players:
		p.tick_timers(delta)
		if not p.alive:
			continue

		_gather_player_input(p, delta)

		# Apply Skull curses to input
		var move_dir := p.input_dir
		if p.curse == GameConfig.CurseType.REVERSE:
			move_dir = -move_dir
		if p.curse == GameConfig.CurseType.DIARRHEA:
			p.want_bomb = true

		if move_dir != Vector2i.ZERO:
			p.moving = true
			if move_dir.y > 0:
				p.facing = 0
			elif move_dir.y < 0:
				p.facing = 1
			elif move_dir.x < 0:
				p.facing = 2
			elif move_dir.x > 0:
				p.facing = 3
			_move_player_with_corner_slide(p, move_dir, delta)
		else:
			p.moving = false

		p.render_pos = p.pos
		_update_pass_through_bombs(p)

		if p.want_bomb:
			p.want_bomb = false
			_try_place_bomb(p)

		_check_powerup_pickup(p)

	# 3. Transferable Skull curses on player-to-player contact
	for i in range(players.size()):
		var a := players[i]
		if not a.alive:
			continue
		for j in range(i + 1, players.size()):
			var b := players[j]
			if not b.alive:
				continue
			if a.pos.distance_to(b.pos) < 20.0:
				if a.curse != GameConfig.CurseType.NONE and b.curse == GameConfig.CurseType.NONE and a.curse_transfer_cd <= 0.0:
					b.apply_curse(a.curse, maxf(4.0, a.curse_timer))
					a.curse = GameConfig.CurseType.NONE
					a.curse_timer = 0.0
					a.curse_transfer_cd = 1.0
					_spawn_popup(b.pos, "CURSE PASSED!", Color(0.86, 0.45, 1.0))
					AudioManager.play_sfx("skull")
				elif b.curse != GameConfig.CurseType.NONE and a.curse == GameConfig.CurseType.NONE and b.curse_transfer_cd <= 0.0:
					a.apply_curse(b.curse, maxf(4.0, b.curse_timer))
					b.curse = GameConfig.CurseType.NONE
					b.curse_timer = 0.0
					b.curse_transfer_cd = 1.0
					_spawn_popup(a.pos, "CURSE PASSED!", Color(0.86, 0.45, 1.0))
					AudioManager.play_sfx("skull")

	# 4. Update bombs (fuse & kicked sliding)
	_update_bombs(delta)

	# 5. Update flames & damage checks
	_update_flames(delta)

	# 6. Update powerup grace timers
	for cell in powerups.keys():
		var pu: Dictionary = powerups[cell]
		pu["grace"] = maxf(0.0, float(pu["grace"]) - delta)
		pu["anim"] = float(pu["anim"]) + delta

	# 7. Update Arcade enemies & exit door
	if mode == GameConfig.GameMode.ARCADE:
		_update_arcade(delta)

	# 8. Check win / round-over conditions
	_check_round_end()


# ---------------------------------------------------------------------------
# Input Reading
# ---------------------------------------------------------------------------
func _gather_player_input(p: BomberPlayer, delta: float) -> void:
	if p.is_bot:
		var res := _bot_ai.compute_input(p, self, bot_difficulty, delta)
		p.input_dir = res["dir"]
		p.want_bomb = bool(res["bomb"])
		return

	if mode == GameConfig.GameMode.NET_BATTLE and p.peer_id != 1:
		var ri: Dictionary = _remote_inputs.get(p.peer_id, {})
		p.input_dir = ri.get("dir", Vector2i.ZERO)
		var seq: int = int(ri.get("bomb_seq", 0))
		if seq > p.last_bomb_seq:
			p.last_bomb_seq = seq
			p.want_bomb = true
		else:
			p.want_bomb = false
		return

	# Local human keyboard input
	var inp := _read_local_keyboard(p.control_scheme)
	p.input_dir = inp["dir"]
	p.want_bomb = bool(inp["bomb"])


func _read_local_keyboard(scheme: int) -> Dictionary:
	var dir := Vector2i.ZERO
	var bomb := false

	var use_wasd := (scheme == 0 or scheme == 2)
	var use_arrows := (scheme == 1 or scheme == 2)

	var up := (use_wasd and Input.is_key_pressed(KEY_W)) or (use_arrows and Input.is_key_pressed(KEY_UP))
	var down := (use_wasd and Input.is_key_pressed(KEY_S)) or (use_arrows and Input.is_key_pressed(KEY_DOWN))
	var left := (use_wasd and Input.is_key_pressed(KEY_A)) or (use_arrows and Input.is_key_pressed(KEY_LEFT))
	var right := (use_wasd and Input.is_key_pressed(KEY_D)) or (use_arrows and Input.is_key_pressed(KEY_RIGHT))

	# Prioritize single cardinal axis for crisp grid navigation
	if up and not down:
		dir.y = -1
	elif down and not up:
		dir.y = 1
	if left and not right:
		dir.x = -1
	elif right and not left:
		dir.x = 1

	# If diagonal held, prefer the axis with less alignment error or horizontal
	if dir.x != 0 and dir.y != 0:
		dir.y = 0

	if scheme == 0:
		bomb = Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SHIFT)
	elif scheme == 1:
		bomb = Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER) or Input.is_key_pressed(KEY_BACKSPACE)
	else:
		bomb = Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_Z)

	return {"dir": dir, "bomb": bomb}


# ---------------------------------------------------------------------------
# Authentic Dynablaster Corner-Sliding Movement & Bomb Kicking
# ---------------------------------------------------------------------------
func _move_player_with_corner_slide(p: BomberPlayer, dir: Vector2i, delta: float) -> void:
	var speed := p.get_move_speed()
	var step := speed * delta
	var cur_cell := p.get_grid_cell()
	var cur_center := GameConfig.grid_to_world(cur_cell)

	# Check bomb kick if walking into a solid bomb directly ahead
	var ahead_cell := cur_cell + dir
	var ahead_bomb: Variant = get_bomb_at(ahead_cell)
	if ahead_bomb is Dictionary and not p.pass_through_bombs.has(int(ahead_bomb["id"])):
		var dist_ahead := p.pos.distance_to(GameConfig.grid_to_world(ahead_cell))
		if p.can_kick and dist_ahead < 28.0:
			_try_kick_bomb(ahead_bomb, dir)

	var target := p.pos + Vector2(dir.x * step, dir.y * step)
	if not _collides_solid(target, p):
		p.pos = target
		# Gentle lane-center assist when moving freely
		if dir.x != 0 and absf(p.pos.y - cur_center.y) <= 4.0:
			p.pos.y = move_toward(p.pos.y, cur_center.y, step * 0.5)
		elif dir.y != 0 and absf(p.pos.x - cur_center.x) <= 4.0:
			p.pos.x = move_toward(p.pos.x, cur_center.x, step * 0.5)
		return

	# Blocked: try classic Bomberman corner-sliding!
	if dir.x != 0:
		# Case A: Tile directly ahead is open, we are just vertically misaligned
		if _is_cell_passable_for_player(ahead_cell, p):
			var dy := cur_center.y - p.pos.y
			if absf(dy) > 0.5:
				var slide_y := p.pos.y + signf(dy) * minf(absf(dy), step)
				var slide_pos := Vector2(p.pos.x, slide_y)
				if not _collides_solid(slide_pos, p):
					p.pos = slide_pos
					return
		# Case B: Pillar ahead, but player is biased toward an adjacent open corridor
		var off_y := p.pos.y - cur_center.y
		if absf(off_y) >= 3.0:
			var ny := cur_cell.y + (1 if off_y > 0 else -1)
			var side_ahead := Vector2i(cur_cell.x + dir.x, ny)
			if _is_cell_passable_for_player(Vector2i(cur_cell.x, ny), p) and _is_cell_passable_for_player(side_ahead, p):
				var slide_pos := Vector2(p.pos.x, p.pos.y + signf(off_y) * step)
				if not _collides_solid(slide_pos, p):
					p.pos = slide_pos
					return
	elif dir.y != 0:
		if _is_cell_passable_for_player(ahead_cell, p):
			var dx := cur_center.x - p.pos.x
			if absf(dx) > 0.5:
				var slide_x := p.pos.x + signf(dx) * minf(absf(dx), step)
				var slide_pos := Vector2(slide_x, p.pos.y)
				if not _collides_solid(slide_pos, p):
					p.pos = slide_pos
					return
		var off_x := p.pos.x - cur_center.x
		if absf(off_x) >= 3.0:
			var nx := cur_cell.x + (1 if off_x > 0 else -1)
			var side_ahead := Vector2i(nx, cur_cell.y + dir.y)
			if _is_cell_passable_for_player(Vector2i(nx, cur_cell.y), p) and _is_cell_passable_for_player(side_ahead, p):
				var slide_pos := Vector2(p.pos.x + signf(off_x) * step, p.pos.y)
				if not _collides_solid(slide_pos, p):
					p.pos = slide_pos
					return


func _is_cell_passable_for_player(cell: Vector2i, p: BomberPlayer) -> bool:
	if not is_tile_walkable(cell):
		return false
	var b: Variant = get_bomb_at(cell)
	if b is Dictionary and not p.pass_through_bombs.has(int(b["id"])):
		return false
	return true


func _collides_solid(test_pos: Vector2, p: BomberPlayer) -> bool:
	var h := BomberPlayer.HITBOX_HALF
	var corners := [
		test_pos + Vector2(-h, -h),
		test_pos + Vector2(h, -h),
		test_pos + Vector2(-h, h),
		test_pos + Vector2(h, h),
	]
	for pt in corners:
		var c := GameConfig.world_to_grid(pt)
		if not _is_cell_passable_for_player(c, p):
			return true
	return false


func _update_pass_through_bombs(p: BomberPlayer) -> void:
	if p.pass_through_bombs.is_empty():
		return
	var h := BomberPlayer.HITBOX_HALF
	var keep: Array[int] = []
	for bid in p.pass_through_bombs:
		var found = null
		for b in bombs:
			if int(b["id"]) == bid:
				found = b
				break
		if found == null:
			continue
		var bpos: Vector2 = found["pos"]
		if absf(p.pos.x - bpos.x) < (16.0 + h) and absf(p.pos.y - bpos.y) < (16.0 + h):
			keep.append(bid)
	p.pass_through_bombs = keep


# ---------------------------------------------------------------------------
# Bombs & Explosions
# ---------------------------------------------------------------------------
func _try_place_bomb(p: BomberPlayer) -> void:
	if p.active_bombs >= p.max_bombs:
		return
	var cell := p.get_grid_cell()
	if not is_tile_walkable(cell):
		return
	if get_bomb_at(cell) != null:
		return

	var bid := _next_bomb_id
	_next_bomb_id += 1
	var b := {
		"id": bid,
		"owner_slot": p.slot,
		"cell": cell,
		"pos": GameConfig.grid_to_world(cell),
		"range": p.get_effective_fire_range(),
		"fuse": BOMB_FUSE,
		"slide_dir": Vector2i.ZERO,
		"anim": 0.0,
	}
	bombs.append(b)
	p.active_bombs += 1

	# Allow any player currently overlapping this tile to step off it smoothly
	for other in players:
		if other.alive and other.pos.distance_to(b["pos"]) < 26.0:
			other.pass_through_bombs.append(bid)

	AudioManager.play_sfx("bomb_place", 0.08)
	_net_emit("bomb_placed", {"id": bid, "cx": cell.x, "cy": cell.y, "range": b["range"], "owner": p.slot})


func _try_kick_bomb(b: Dictionary, dir: Vector2i) -> void:
	if b["slide_dir"] != Vector2i.ZERO:
		return
	var next_cell: Vector2i = b["cell"] + dir
	if not is_tile_walkable(next_cell) or get_bomb_at(next_cell) != null or _is_actor_blocking_cell(next_cell):
		return
	b["slide_dir"] = dir
	AudioManager.play_sfx("kick", 0.08)
	_net_emit("bomb_kicked", {"id": int(b["id"]), "dx": dir.x, "dy": dir.y})


func _is_actor_blocking_cell(cell: Vector2i) -> bool:
	for p in players:
		if p.alive and p.get_grid_cell() == cell:
			return true
	for e in enemies:
		if e.alive and e.get_grid_cell() == cell:
			return true
	return false


func _update_bombs(delta: float) -> void:
	var to_detonate: Array[Dictionary] = []

	for b in bombs:
		b["anim"] = float(b["anim"]) + delta
		b["fuse"] = float(b["fuse"]) - delta

		# Sliding kicked bomb movement
		var sdir: Vector2i = b["slide_dir"]
		if sdir != Vector2i.ZERO:
			var step := BOMB_SLIDE_SPEED * delta
			var next_pos: Vector2 = b["pos"] + Vector2(sdir.x * step, sdir.y * step)
			var lead_pt := next_pos + Vector2(sdir.x * 15.0, sdir.y * 15.0)
			var lead_cell := GameConfig.world_to_grid(lead_pt)
			var cur_cell: Vector2i = b["cell"]
			var blocked := false
			if lead_cell != cur_cell:
				if not is_tile_walkable(lead_cell):
					blocked = true
				else:
					var other_b: Variant = get_bomb_at(lead_cell)
					if other_b is Dictionary and int(other_b["id"]) != int(b["id"]):
						blocked = true
					elif _is_actor_blocking_cell(lead_cell):
						blocked = true
			if blocked:
				b["pos"] = GameConfig.grid_to_world(cur_cell)
				b["slide_dir"] = Vector2i.ZERO
			else:
				b["pos"] = next_pos
				b["cell"] = GameConfig.world_to_grid(next_pos)
				if is_cell_flaming(b["cell"]):
					b["fuse"] = 0.0

		if float(b["fuse"]) <= 0.0:
			to_detonate.append(b)

	for b in to_detonate:
		if bombs.has(b):
			_detonate_bomb(b)


func _detonate_bomb(b: Dictionary) -> void:
	bombs.erase(b)
	var owner_slot: int = int(b["owner_slot"])
	for p in players:
		if p.slot == owner_slot:
			p.active_bombs = maxi(0, p.active_bombs - 1)
			break

	var origin: Vector2i = b["cell"]
	var rng: int = int(b["range"])
	var flame_cells: Array = []
	var broken_bricks: Array = []

	_add_flame(origin, 0, owner_slot)
	flame_cells.append([origin.x, origin.y, 0])

	var arm_dirs := [
		[Vector2i.UP, 2, 3],
		[Vector2i.DOWN, 2, 4],
		[Vector2i.LEFT, 1, 5],
		[Vector2i.RIGHT, 1, 6],
	]

	for arm in arm_dirs:
		var d: Vector2i = arm[0]
		var mid_piece: int = arm[1]
		var tip_piece: int = arm[2]
		for step in range(1, rng + 1):
			var c := origin + d * step
			var tile := get_tile(c)
			if tile == GameConfig.TileType.HARD_WALL or tile == GameConfig.TileType.PILLAR or tile == GameConfig.TileType.SUDDEN_DEATH:
				break
			if tile == GameConfig.TileType.SOFT_BLOCK:
				_destroy_soft_block(c)
				broken_bricks.append([c.x, c.y])
				break

			var piece := tip_piece if step == rng else mid_piece
			_add_flame(c, piece, owner_slot)
			flame_cells.append([c.x, c.y, piece])

			# Chain-detonate other bombs!
			var other_b: Variant = get_bomb_at(c)
			if other_b is Dictionary:
				other_b["fuse"] = minf(float(other_b["fuse"]), 0.06)

			# Burn exposed power-up if past spawn grace
			if powerups.has(c) and float(powerups[c]["grace"]) <= 0.0:
				powerups.erase(c)
				_net_emit("powerup_burn", {"cx": c.x, "cy": c.y})

			# Arcade Exit Door penalty if blasted while exposed
			if mode == GameConfig.GameMode.ARCADE and exit_door_revealed and c == exit_door_cell and exit_door_blast_cd <= 0.0:
				exit_door_blast_cd = 2.0
				_spawn_penalty_enemies(2, ArcadeEnemy.EnemyKind.ONEAL)
				_spawn_popup(GameConfig.grid_to_world(c), "DOOR BLASTED!", Color(1.0, 0.4, 0.3))

	_shake_amount = minf(7.5, _shake_amount + 4.5)
	AudioManager.play_sfx("explosion", 0.1)
	_net_emit("explosion", {"id": int(b["id"]), "flames": flame_cells, "bricks": broken_bricks})


func _add_flame(cell: Vector2i, piece: int, owner_slot: int) -> void:
	# Center piece takes visual precedence if overlapping
	var final_piece := piece
	if active_flames.has(cell) and int(active_flames[cell]["piece"]) == 0:
		final_piece = 0
	active_flames[cell] = {
		"piece": final_piece,
		"timer": FLAME_DURATION,
		"duration": FLAME_DURATION,
		"owner_slot": owner_slot,
	}


func _destroy_soft_block(cell: Vector2i) -> void:
	set_tile(cell, GameConfig.TileType.EMPTY)
	crumbling_bricks.append({"cell": cell, "timer": 0.36, "duration": 0.36})

	if mode == GameConfig.GameMode.ARCADE and cell == exit_door_cell:
		exit_door_revealed = true
		exit_door_blast_cd = 0.65
		_spawn_popup(GameConfig.grid_to_world(cell), "EXIT FOUND!", Color(0.45, 0.95, 1.0))

	if hidden_powerups.has(cell):
		var ptype: int = int(hidden_powerups[cell])
		hidden_powerups.erase(cell)
		powerups[cell] = {"type": ptype, "grace": 0.55, "anim": 0.0}
		_net_emit("powerup_spawn", {"cx": cell.x, "cy": cell.y, "type": ptype})


func _update_flames(delta: float) -> void:
	for cell in active_flames.keys().duplicate():
		var f: Dictionary = active_flames[cell]
		f["timer"] = float(f["timer"]) - delta
		if float(f["timer"]) <= 0.0:
			active_flames.erase(cell)
			continue

		# Check lethal flame contact (active during first 82% of flame lifetime)
		if float(f["timer"]) > float(f["duration"]) * 0.18:
			for p in players:
				if p.alive and p.spawn_invuln <= 0.0 and p.get_grid_cell() == cell:
					if p.shield_timer > 0.0:
						p.shield_timer = 0.0
						p.spawn_invuln = 0.7
						_spawn_popup(p.pos, "SHIELD SAVED!", Color(0.55, 0.85, 1.0))
						AudioManager.play_sfx("kick")
					else:
						_kill_player(p, "BLASTED")
			if mode == GameConfig.GameMode.ARCADE:
				for e in enemies:
					if e.alive and e.get_grid_cell() == cell:
						e.alive = false
						e.death_timer = 0.0
						AudioManager.play_sfx("death", 0.2)
						if not players.is_empty():
							players[0].score += e.get_score_value()
							GameConfig.update_high_score(players[0].score)
						_spawn_popup(e.pos, "+%d" % e.get_score_value(), Color(1.0, 0.94, 0.4))


# ---------------------------------------------------------------------------
# Power-Ups
# ---------------------------------------------------------------------------
func _check_powerup_pickup(p: BomberPlayer) -> void:
	var cell := p.get_grid_cell()
	if not powerups.has(cell):
		return
	var pu: Dictionary = powerups[cell]
	var ptype: int = int(pu["type"])
	powerups.erase(cell)

	var label := ""
	var col := Color(1.0, 0.95, 0.4)
	match ptype:
		GameConfig.PowerUpType.BOMB_UP:
			p.max_bombs = mini(BomberPlayer.MAX_BOMBS_CAP, p.max_bombs + 1)
			label = "+1 BOMB"
			col = Color(0.45, 0.78, 1.0)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.FIRE_UP:
			p.fire_range = mini(BomberPlayer.MAX_FIRE_CAP, p.fire_range + 1)
			label = "FIRE UP!"
			col = Color(1.0, 0.56, 0.25)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.FULL_FIRE:
			p.fire_range = BomberPlayer.MAX_FIRE_CAP
			label = "MAX FIRE!!"
			col = Color(1.0, 0.86, 0.22)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.SPEED_UP:
			p.speed_level = mini(BomberPlayer.MAX_SPEED_LEVEL, p.speed_level + 1)
			label = "SPEED UP!"
			col = Color(0.35, 0.96, 0.96)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.KICK:
			p.can_kick = true
			label = "BOMB KICK!"
			col = Color(0.45, 0.96, 0.48)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.SHIELD:
			p.shield_timer = 14.0
			label = "SHIELD!"
			col = Color(0.65, 0.82, 1.0)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.SKULL:
			var curse_id := (randi() % 5) + 1
			p.apply_curse(curse_id, 9.0)
			var cnames := ["", "SNAIL PACE!", "HYPER RUN!", "BOMB SPAM!", "TINY FLAME!", "CONFUSED!"]
			label = cnames[curse_id]
			col = Color(0.86, 0.42, 1.0)
			AudioManager.play_sfx("skull")

	if mode == GameConfig.GameMode.ARCADE:
		p.score += 150
		GameConfig.update_high_score(p.score)

	_spawn_popup(p.pos, label, col)
	_net_emit("powerup_pickup", {"cx": cell.x, "cy": cell.y, "slot": p.slot, "label": label, "is_skull": ptype == GameConfig.PowerUpType.SKULL})


# ---------------------------------------------------------------------------
# Sudden Death
# ---------------------------------------------------------------------------
func _trigger_hurry_up() -> void:
	hurry_up_active = true
	sd_timer = 1.2
	AudioManager.play_sfx("hurry")
	AudioManager.play_bgm("hurry")
	_spawn_popup(GameConfig.grid_to_world(Vector2i(7, 6)), "HURRY UP!!", Color(1.0, 0.28, 0.22))
	_net_emit("hurry_up", {})


func _drop_sudden_death_block(cell: Vector2i) -> void:
	set_tile(cell, GameConfig.TileType.SUDDEN_DEATH)
	falling_blocks.append({"cell": cell, "height": 52.0})
	powerups.erase(cell)
	hidden_powerups.erase(cell)
	active_flames.erase(cell)

	# Crush any bomb on this tile
	var b: Variant = get_bomb_at(cell)
	if b is Dictionary:
		bombs.erase(b)
		for p in players:
			if p.slot == int(b["owner_slot"]):
				p.active_bombs = maxi(0, p.active_bombs - 1)
				break

	# Crush any player on this tile!
	for p in players:
		if p.alive and p.get_grid_cell() == cell:
			_kill_player(p, "CRUSHED")

	_shake_amount = minf(5.0, _shake_amount + 2.2)
	AudioManager.play_sfx("block_drop", 0.06)
	_net_emit("sd_block", {"cx": cell.x, "cy": cell.y})


# ---------------------------------------------------------------------------
# Arcade Mode Updates
# ---------------------------------------------------------------------------
func _update_arcade(delta: float) -> void:
	var alive_enemies := 0
	for e in enemies:
		e.update_enemy(delta, self)
		if e.alive:
			alive_enemies += 1
			for p in players:
				if p.alive and p.spawn_invuln <= 0.0 and p.pos.distance_to(e.pos) < 20.0:
					if p.shield_timer > 0.0:
						p.shield_timer = 0.0
						p.spawn_invuln = 0.9
						_spawn_popup(p.pos, "SHIELD SAVED!", Color(0.55, 0.85, 1.0))
						AudioManager.play_sfx("kick")
					else:
						_kill_player(p, "CAUGHT")

	if alive_enemies == 0 and not exit_door_open:
		exit_door_open = true
		if exit_door_revealed:
			_spawn_popup(GameConfig.grid_to_world(exit_door_cell), "EXIT OPEN!", Color(0.4, 1.0, 0.8))
			AudioManager.play_sfx("powerup")

	if exit_door_open and exit_door_revealed and not players.is_empty():
		var p := players[0]
		if p.alive and p.get_grid_cell() == exit_door_cell:
			# Stage clear!
			var time_bonus := int(time_left) * 10
			p.score += 500 + time_bonus
			GameConfig.update_high_score(p.score)
			p.victory_pose = true
			phase = Phase.ROUND_OVER
			round_over_timer = 3.0
			AudioManager.stop_bgm()
			AudioManager.play_sfx("win")
			banner_changed.emit("STAGE %d CLEAR!" % arcade_stage, "BONUS +%d   SCORE %d" % [500 + time_bonus, p.score], true)


func _spawn_penalty_enemies(count: int, kind: int) -> void:
	var candidates: Array[Vector2i] = []
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for d in dirs:
		var c: Vector2i = exit_door_cell + d
		if is_tile_walkable(c):
			candidates.append(c)
	if candidates.is_empty() and exit_door_cell != Vector2i(-1, -1):
		candidates.append(exit_door_cell)
	for i in range(count):
		if candidates.is_empty():
			break
		var e := ArcadeEnemy.new()
		e.init_enemy(_next_enemy_id, kind, candidates[i % candidates.size()])
		_next_enemy_id += 1
		enemies.append(e)


# ---------------------------------------------------------------------------
# Kills & Round / Match Flow
# ---------------------------------------------------------------------------
func _kill_player(p: BomberPlayer, reason: String) -> void:
	if not p.alive:
		return
	p.alive = false
	p.death_timer = 0.0
	AudioManager.play_sfx("death")
	_spawn_popup(p.pos, reason + "!", Color(1.0, 0.32, 0.32))
	_net_emit("player_died", {"slot": p.slot, "reason": reason})


func _check_round_end() -> void:
	if phase != Phase.PLAYING:
		return

	if mode == GameConfig.GameMode.ARCADE:
		if not players.is_empty() and not players[0].alive:
			var p := players[0]
			p.lives -= 1
			phase = Phase.ROUND_OVER
			round_over_timer = 2.6
			AudioManager.stop_bgm()
			AudioManager.play_sfx("draw")
			if p.lives > 0:
				banner_changed.emit("YOU DIED!", "LIVES LEFT: %d" % p.lives, true)
			else:
				banner_changed.emit("GAME OVER", "FINAL SCORE: %d" % p.score, true)
		return

	# Battle Mode (Local or Network)
	var alive_players: Array[BomberPlayer] = []
	for p in players:
		if p.alive:
			alive_players.append(p)

	if alive_players.size() <= 1:
		phase = Phase.ROUND_OVER
		round_over_timer = 3.0
		AudioManager.stop_bgm()
		if alive_players.size() == 1:
			var winner: BomberPlayer = alive_players[0]
			winner.wins += 1
			winner.victory_pose = true
			AudioManager.play_sfx("win")
			var sub := "%d / %d TROPHIES" % [winner.wins, wins_needed]
			banner_changed.emit("%s WINS!" % winner.player_name, sub, true)
			_net_emit("round_over", {"winner_slot": winner.slot, "title": "%s WINS!" % winner.player_name, "sub": sub, "wins": winner.wins})
		else:
			AudioManager.play_sfx("draw")
			banner_changed.emit("DRAW GAME!", "DOUBLE KO!", true)
			_net_emit("round_over", {"winner_slot": -1, "title": "DRAW GAME!", "sub": "DOUBLE KO!", "wins": 0})


func _advance_after_round() -> void:
	if mode == GameConfig.GameMode.ARCADE:
		var p := players[0]
		if p.lives <= 0:
			phase = Phase.MATCH_OVER
			match_finished.emit({
				"mode": mode,
				"title": "GAME OVER",
				"subtitle": "STAGE %d  -  SCORE: %d  (BEST: %d)" % [arcade_stage, p.score, GameConfig.high_score],
				"winner_slot": -1,
			})
		elif p.alive:
			# Cleared stage -> advance!
			arcade_stage += 1
			_start_round(true)
		else:
			# Retry stage with remaining lives
			_start_round(false)
		return

	# Battle mode: check if someone reached wins_needed
	for p in players:
		if p.wins >= wins_needed:
			phase = Phase.MATCH_OVER
			var summary := {
				"mode": mode,
				"title": "%s IS CHAMPION!" % p.player_name,
				"subtitle": "WON %d TROPHIES IN %d ROUNDS" % [p.wins, round_number],
				"winner_slot": p.slot,
			}
			_net_emit("match_over", summary)
			match_finished.emit(summary)
			return

	round_number += 1
	_start_round(false)


# ---------------------------------------------------------------------------
# Visual Effects & Juice
# ---------------------------------------------------------------------------
func _tick_visual_effects(delta: float) -> void:
	for i in range(crumbling_bricks.size() - 1, -1, -1):
		crumbling_bricks[i]["timer"] = float(crumbling_bricks[i]["timer"]) - delta
		if float(crumbling_bricks[i]["timer"]) <= 0.0:
			crumbling_bricks.remove_at(i)

	for i in range(falling_blocks.size() - 1, -1, -1):
		falling_blocks[i]["height"] = maxf(0.0, float(falling_blocks[i]["height"]) - delta * 260.0)
		if float(falling_blocks[i]["height"]) <= 0.0:
			falling_blocks.remove_at(i)

	for i in range(popups.size() - 1, -1, -1):
		popups[i]["timer"] = float(popups[i]["timer"]) - delta
		popups[i]["pos"] = popups[i]["pos"] + Vector2(0, -24.0 * delta)
		if float(popups[i]["timer"]) <= 0.0:
			popups.remove_at(i)


func _spawn_popup(world_pos: Vector2, text: String, color: Color) -> void:
	popups.append({"pos": world_pos + Vector2(0, -14), "text": text, "color": color, "timer": 1.1})


func _emit_hud() -> void:
	var p_stats: Array = []
	for p in players:
		p_stats.append({
			"slot": p.slot,
			"name": p.player_name,
			"is_bot": p.is_bot,
			"alive": p.alive,
			"wins": p.wins,
			"max_bombs": p.max_bombs,
			"fire_range": p.fire_range,
			"speed_level": p.speed_level,
			"can_kick": p.can_kick,
			"shield": p.shield_timer > 0.0,
			"curse": p.curse,
			"score": p.score,
			"lives": p.lives,
		})
	hud_updated.emit({
		"mode": mode,
		"round": round_number,
		"stage": arcade_stage,
		"wins_needed": wins_needed,
		"time_left": time_left,
		"hurry_up": hurry_up_active,
		"enemies_left": enemies.filter(func(e): return e.alive).size(),
		"players": p_stats,
	})


# ---------------------------------------------------------------------------
# Network Sync (Host & Client)
# ---------------------------------------------------------------------------
func _net_emit(event_type: String, payload: Dictionary) -> void:
	if mode == GameConfig.GameMode.NET_BATTLE and NetworkManager.is_host():
		NetworkManager.broadcast_game_event(event_type, payload)


func _broadcast_round_init() -> void:
	var p_meta: Array = []
	for p in players:
		p_meta.append(p.to_net_array())
	_net_emit("round_init", {
		"round": round_number,
		"theme": theme_name,
		"time_left": time_left,
		"grid": Array(grid),
		"players": p_meta,
	})


func _broadcast_snapshot() -> void:
	var p_arr: Array = []
	for p in players:
		p_arr.append(p.to_net_array())
	var b_arr: Array = []
	for b in bombs:
		b_arr.append([
			int(b["id"]),
			int(round(b["pos"].x)),
			int(round(b["pos"].y)),
			b["cell"].x,
			b["cell"].y,
			int(round(float(b["fuse"]) * 20.0)),
		])
	NetworkManager.broadcast_state_snapshot({
		"ph": phase,
		"t": int(round(time_left * 10.0)),
		"p": p_arr,
		"b": b_arr,
	})


func _on_arena_peer_disconnected(peer_id: int) -> void:
	if mode != GameConfig.GameMode.NET_BATTLE or not NetworkManager.is_host():
		return
	for p in players:
		if not p.is_bot and p.peer_id == peer_id:
			p.is_bot = true
			p.player_name = "BOT " + GameConfig.PLAYER_DEFAULT_NAMES[p.slot]
			_spawn_popup(p.pos, "BOT TAKEOVER", Color(1.0, 0.78, 0.3))
			break


func _on_net_client_input(peer_id: int, move_dir: Vector2i, bomb_seq: int) -> void:
	if not _remote_inputs.has(peer_id):
		_remote_inputs[peer_id] = {"dir": Vector2i.ZERO, "bomb_seq": 0}
	_remote_inputs[peer_id]["dir"] = move_dir
	if bomb_seq > int(_remote_inputs[peer_id]["bomb_seq"]):
		_remote_inputs[peer_id]["bomb_seq"] = bomb_seq


func _process_net_client(delta: float) -> void:
	# Send local keyboard input to host
	var inp := _read_local_keyboard(2)
	var dir: Vector2i = inp["dir"]
	var bomb_pressed: bool = bool(inp["bomb"])
	var send_now := false
	if bomb_pressed and phase == Phase.PLAYING:
		# Edge-detect bomb press locally so holding space doesn't spam sequences
		if not _client_was_holding_bomb:
			_client_bomb_seq += 1
			send_now = true
		_client_was_holding_bomb = true
	else:
		_client_was_holding_bomb = false

	if dir != _client_last_dir:
		_client_last_dir = dir
		send_now = true

	_client_input_timer += delta
	if send_now or _client_input_timer >= 0.05:
		_client_input_timer = 0.0
		NetworkManager.send_client_input(dir, _client_bomb_seq)

	# Smoothly interpolate player sprites & tick local animations
	for p in players:
		p.render_pos = p.render_pos.lerp(p.pos, minf(1.0, delta * 18.0))
		if p.alive and (p.moving or p.victory_pose):
			p.anim_timer += delta
		elif not p.alive:
			p.death_timer += delta
	for b in bombs:
		b["anim"] = float(b.get("anim", 0.0)) + delta
	for cell in active_flames.keys().duplicate():
		active_flames[cell]["timer"] = float(active_flames[cell]["timer"]) - delta
		if float(active_flames[cell]["timer"]) <= 0.0:
			active_flames.erase(cell)
	for cell in powerups.keys():
		powerups[cell]["anim"] = float(powerups[cell].get("anim", 0.0)) + delta

	_emit_hud()

var _client_was_holding_bomb: bool = false


func _on_net_snapshot(snap: Dictionary) -> void:
	if not _is_net_client:
		return
	phase = int(snap.get("ph", phase))
	time_left = float(snap.get("t", int(time_left * 10.0))) / 10.0

	var p_arr: Array = snap.get("p", [])
	for pa in p_arr:
		if not (pa is Array) or pa.size() < 15:
			continue
		var slot: int = int(pa[0])
		for p in players:
			if p.slot == slot:
				p.apply_net_array(pa)
				break

	# Sync bomb positions cleanly
	var b_arr: Array = snap.get("b", [])
	var seen_ids: Dictionary = {}
	for ba in b_arr:
		if not (ba is Array) or ba.size() < 6:
			continue
		var bid: int = int(ba[0])
		seen_ids[bid] = true
		var existing = null
		for b in bombs:
			if int(b["id"]) == bid:
				existing = b
				break
		if existing != null:
			existing["pos"] = Vector2(float(ba[1]), float(ba[2]))
			existing["cell"] = Vector2i(int(ba[3]), int(ba[4]))
			existing["fuse"] = float(ba[5]) / 20.0
		else:
			bombs.append({
				"id": bid,
				"cell": Vector2i(int(ba[3]), int(ba[4])),
				"pos": Vector2(float(ba[1]), float(ba[2])),
				"fuse": float(ba[5]) / 20.0,
				"anim": 0.0,
			})
	for i in range(bombs.size() - 1, -1, -1):
		if not seen_ids.has(int(bombs[i]["id"])):
			bombs.remove_at(i)


func _on_net_game_event(event_type: String, payload: Dictionary) -> void:
	if not _is_net_client:
		return
	match event_type:
		"round_init":
			round_number = int(payload.get("round", 1))
			theme_name = str(payload.get("theme", "classic"))
			time_left = float(payload.get("time_left", round_duration))
			var g_arr: Array = payload.get("grid", [])
			grid.resize(g_arr.size())
			for i in range(g_arr.size()):
				grid[i] = int(g_arr[i])
			bombs.clear()
			active_flames.clear()
			powerups.clear()
			crumbling_bricks.clear()
			falling_blocks.clear()
			popups.clear()
			hurry_up_active = false
			for pa in payload.get("players", []):
				if not (pa is Array) or pa.size() < 15:
					continue
				var slot: int = int(pa[0])
				for p in players:
					if p.slot == slot:
						p.apply_net_array(pa)
						p.render_pos = p.pos
						break
			phase = Phase.COUNTDOWN
			AudioManager.play_bgm("battle")
			banner_changed.emit("ROUND %d" % round_number, GameConfig.THEME_LABELS.get(theme_name, "CLASSIC"), true)

		"countdown":
			var val: int = int(payload.get("val", 0))
			if val > 0:
				AudioManager.play_sfx("countdown")
				banner_changed.emit(str(payload.get("title", "")), "READY... %d" % val, true)
			else:
				phase = Phase.PLAYING
				AudioManager.play_sfx("go")
				banner_changed.emit("", "", false)
				_spawn_popup(GameConfig.grid_to_world(Vector2i(7, 6)), "GO!!", Color(1.0, 0.94, 0.32))

		"bomb_placed":
			AudioManager.play_sfx("bomb_place", 0.08)

		"bomb_kicked":
			AudioManager.play_sfx("kick", 0.08)

		"explosion":
			var bid: int = int(payload.get("id", -1))
			for i in range(bombs.size() - 1, -1, -1):
				if int(bombs[i]["id"]) == bid:
					bombs.remove_at(i)
					break
			for fl in payload.get("flames", []):
				var c := Vector2i(int(fl[0]), int(fl[1]))
				_add_flame(c, int(fl[2]), 0)
			for br in payload.get("bricks", []):
				var c := Vector2i(int(br[0]), int(br[1]))
				set_tile(c, GameConfig.TileType.EMPTY)
				crumbling_bricks.append({"cell": c, "timer": 0.36, "duration": 0.36})
			_shake_amount = minf(7.5, _shake_amount + 4.5)
			AudioManager.play_sfx("explosion", 0.1)

		"powerup_spawn":
			var c := Vector2i(int(payload["cx"]), int(payload["cy"]))
			powerups[c] = {"type": int(payload["type"]), "grace": 0.0, "anim": 0.0}

		"powerup_pickup":
			var c := Vector2i(int(payload["cx"]), int(payload["cy"]))
			powerups.erase(c)
			var is_skull := bool(payload.get("is_skull", false))
			AudioManager.play_sfx("skull" if is_skull else "powerup")
			_spawn_popup(GameConfig.grid_to_world(c), str(payload.get("label", "")), Color(0.86, 0.42, 1.0) if is_skull else Color(1.0, 0.95, 0.4))

		"powerup_burn":
			var c := Vector2i(int(payload["cx"]), int(payload["cy"]))
			powerups.erase(c)

		"player_died":
			var slot: int = int(payload.get("slot", -1))
			AudioManager.play_sfx("death")
			for p in players:
				if p.slot == slot:
					p.alive = false
					p.death_timer = 0.0
					_spawn_popup(p.pos, str(payload.get("reason", "OUT")) + "!", Color(1.0, 0.32, 0.32))
					break

		"hurry_up":
			hurry_up_active = true
			AudioManager.play_sfx("hurry")
			AudioManager.play_bgm("hurry")
			_spawn_popup(GameConfig.grid_to_world(Vector2i(7, 6)), "HURRY UP!!", Color(1.0, 0.28, 0.22))

		"sd_block":
			var c := Vector2i(int(payload["cx"]), int(payload["cy"]))
			set_tile(c, GameConfig.TileType.SUDDEN_DEATH)
			falling_blocks.append({"cell": c, "height": 52.0})
			powerups.erase(c)
			active_flames.erase(c)
			_shake_amount = minf(5.0, _shake_amount + 2.2)
			AudioManager.play_sfx("block_drop", 0.06)

		"round_over":
			phase = Phase.ROUND_OVER
			AudioManager.stop_bgm()
			var wslot: int = int(payload.get("winner_slot", -1))
			if wslot >= 0:
				AudioManager.play_sfx("win")
				for p in players:
					if p.slot == wslot:
						p.wins = int(payload.get("wins", p.wins + 1))
						p.victory_pose = true
						break
			else:
				AudioManager.play_sfx("draw")
			banner_changed.emit(str(payload.get("title", "")), str(payload.get("sub", "")), true)

		"match_over":
			phase = Phase.MATCH_OVER
			match_finished.emit(payload)

		"peer_left":
			var pname: String = str(payload.get("name", "PLAYER"))
			_spawn_popup(GameConfig.grid_to_world(Vector2i(7, 2)), "%s LEFT" % pname, Color(1.0, 0.7, 0.3))


# ---------------------------------------------------------------------------
# Crisp 16-Bit Pixel-Art Renderer
# ---------------------------------------------------------------------------
func _draw() -> void:
	if phase == Phase.IDLE or grid.is_empty():
		return

	var shake := Vector2.ZERO
	if _shake_amount > 0.2:
		shake = Vector2(randf_range(-_shake_amount, _shake_amount), randf_range(-_shake_amount, _shake_amount)).round()

	var origin := GameConfig.ARENA_ORIGIN + shake
	var ts := float(GameConfig.TILE_SIZE)
	var tile_tex: Texture2D = _tile_textures.get(theme_name, _tile_textures.get("classic", null))
	if tile_tex == null:
		return

	# Subtle dark arcade bevel frame around the 480x416 arena
	draw_rect(Rect2(origin - Vector2(3, 3), Vector2(GameConfig.GRID_W * ts + 6, GameConfig.GRID_H * ts + 6)), Color(0.05, 0.05, 0.08))
	draw_rect(Rect2(origin - Vector2(2, 2), Vector2(GameConfig.GRID_W * ts + 4, GameConfig.GRID_H * ts + 4)), Color(0.55, 0.45, 0.22), false, 2.0)

	# 1. Floor + Walls + Soft Blocks
	for y in range(GameConfig.GRID_H):
		for x in range(GameConfig.GRID_W):
			var c := Vector2i(x, y)
			var dest := Rect2(origin + Vector2(x * ts, y * ts), Vector2(ts, ts))
			var t := get_tile(c)

			# Always draw floor underneath empty tiles (with classic Dynablaster drop shadow if block above!)
			if t == GameConfig.TileType.EMPTY:
				var above := get_tile(Vector2i(x, y - 1))
				var floor_idx := 1 if above != GameConfig.TileType.EMPTY else 0
				draw_texture_rect_region(tile_tex, dest, Rect2(floor_idx * 32, 0, 32, 32))
			elif t == GameConfig.TileType.HARD_WALL:
				draw_texture_rect_region(tile_tex, dest, Rect2(2 * 32, 0, 32, 32))
			elif t == GameConfig.TileType.PILLAR:
				draw_texture_rect_region(tile_tex, dest, Rect2(3 * 32, 0, 32, 32))
			elif t == GameConfig.TileType.SOFT_BLOCK:
				draw_texture_rect_region(tile_tex, dest, Rect2(4 * 32, 0, 32, 32))
			elif t == GameConfig.TileType.SUDDEN_DEATH:
				# Check if currently falling in
				var fall_h := 0.0
				for fb in falling_blocks:
					if fb["cell"] == c:
						fall_h = float(fb["height"])
						break
				if fall_h > 0.0:
					draw_texture_rect_region(tile_tex, dest, Rect2(0, 0, 32, 32))
					draw_rect(Rect2(dest.position + Vector2(4, 4), Vector2(24, 24)), Color(0, 0, 0, 0.45))
					var drop_rect := Rect2(dest.position - Vector2(0, fall_h), Vector2(ts, ts))
					draw_texture_rect_region(tile_tex, drop_rect, Rect2(8 * 32, 0, 32, 32))
				else:
					draw_texture_rect_region(tile_tex, dest, Rect2(8 * 32, 0, 32, 32))

	# 2. Arcade Exit Door
	if mode == GameConfig.GameMode.ARCADE and exit_door_revealed and exit_door_cell != Vector2i(-1, -1):
		var ddest := Rect2(origin + Vector2(exit_door_cell.x * ts, exit_door_cell.y * ts), Vector2(ts, ts))
		var didx := 10 if exit_door_open else 9
		draw_texture_rect_region(tile_tex, ddest, Rect2(didx * 32, 0, 32, 32))

	# 3. Crumbling Bricks
	for cb in crumbling_bricks:
		var c: Vector2i = cb["cell"]
		var prog := 1.0 - (float(cb["timer"]) / float(cb["duration"]))
		var frame := clampi(int(prog * 3.0), 0, 2)  # tile indices 5, 6, 7
		var dest := Rect2(origin + Vector2(c.x * ts, c.y * ts), Vector2(ts, ts))
		draw_texture_rect_region(tile_tex, dest, Rect2((5 + frame) * 32, 0, 32, 32))

	# 4. Power-Ups (shimmering retro tiles)
	if _powerup_texture != null:
		for c in powerups.keys():
			var pu: Dictionary = powerups[c]
			var ptype: int = int(pu["type"])
			var shimmer: int = 1 if int(float(pu["anim"]) * 6.0) % 2 == 0 else 0
			var bob := sin(float(pu["anim"]) * 6.0) * 1.5
			var dest := Rect2(origin + Vector2(c.x * ts, c.y * ts + bob).round(), Vector2(ts, ts))
			draw_texture_rect_region(_powerup_texture, dest, Rect2(ptype * 32, shimmer * 32, 32, 32))

	# 5. Bombs
	if _bomb_texture != null:
		for b in bombs:
			var f_left: float = float(b.get("fuse", 2.0))
			var pulse_rate := 14.0 if f_left < 0.7 else 7.0
			var frame := int(float(b.get("anim", 0.0)) * pulse_rate) % 4
			var bpos: Vector2 = b["pos"] + shake - Vector2(16, 16)
			var mod := Color(1.0, 0.72, 0.65) if (f_left < 0.55 and frame % 2 == 0) else Color.WHITE
			draw_texture_rect_region(_bomb_texture, Rect2(bpos.round(), Vector2(32, 32)), Rect2(frame * 32, 0, 32, 32), mod)

	# 6. Explosions
	if _explosion_texture != null:
		for c in active_flames.keys():
			var fl: Dictionary = active_flames[c]
			var prog := 1.0 - (float(fl["timer"]) / float(fl["duration"]))
			var row := clampi(int(prog * 4.0), 0, 3)
			var piece := int(fl["piece"])
			var dest := Rect2(origin + Vector2(c.x * ts, c.y * ts), Vector2(ts, ts))
			draw_texture_rect_region(_explosion_texture, dest, Rect2(piece * 32, row * 32, 32, 32))

	# 7. Arcade Enemies (Y-sorted with players below)
	var draw_list: Array = []
	for e in enemies:
		if not e.alive and e.death_timer > 0.5:
			continue
		draw_list.append({"y": e.pos.y, "kind": "enemy", "ref": e})
	for p in players:
		if not p.alive and p.death_timer > 0.75:
			continue
		draw_list.append({"y": p.render_pos.y, "kind": "player", "ref": p})

	draw_list.sort_custom(func(a, b): return float(a["y"]) < float(b["y"]))

	for item in draw_list:
		if item["kind"] == "enemy" and _enemy_texture != null:
			var e: ArcadeEnemy = item["ref"]
			var col_idx: int
			if e.alive:
				col_idx = int(e.anim_timer * 6.0) % 4
			else:
				col_idx = 4 if e.death_timer < 0.24 else 5
			var ep := (e.pos + shake - Vector2(16, 18)).round()
			draw_texture_rect_region(_enemy_texture, Rect2(ep, Vector2(32, 32)), Rect2(col_idx * 32, e.kind * 32, 32, 32))
		elif item["kind"] == "player":
			var p: BomberPlayer = item["ref"]
			if p.slot >= _bomber_textures.size():
				continue
			var tex: Texture2D = _bomber_textures[p.slot]
			var row := p.facing
			var col_idx := 0
			if not p.alive:
				row = 4
				col_idx = clampi(int(p.death_timer / 0.16), 0, 3)
			elif p.victory_pose:
				row = 5
				col_idx = int(p.anim_timer * 6.0) % 2
			elif p.moving:
				col_idx = int(p.anim_timer * 10.0) % 4

			var mod := Color.WHITE
			if p.curse != GameConfig.CurseType.NONE and int(_global_anim * 12.0) % 2 == 0:
				mod = Color(0.88, 0.55, 1.0)
			elif p.spawn_invuln > 0.0 and int(_global_anim * 16.0) % 2 == 0:
				mod = Color(1.0, 1.0, 1.0, 0.55)

			var pp := (p.render_pos + shake - Vector2(16, 20)).round()
			draw_texture_rect_region(tex, Rect2(pp, Vector2(32, 32)), Rect2(col_idx * 32, row * 32, 32, 32), mod)

			# Shield aura ring
			if p.alive and p.shield_timer > 0.0:
				var ring_col := Color(0.45, 0.84, 1.0, 0.72) if (p.shield_timer > 3.0 or int(_global_anim * 12.0) % 2 == 0) else Color(0.45, 0.84, 1.0, 0.25)
				draw_arc(p.render_pos + shake - Vector2(0, 4), 15.0, 0.0, TAU, 24, ring_col, 2.0)

			# Small floating player tag above remote/human players in Battle
			if p.alive and mode != GameConfig.GameMode.ARCADE and not p.is_bot:
				var tag := p.player_name.left(6)
				var tpos := (p.render_pos + shake + Vector2(-18, -22)).round()
				draw_string(_font, tpos + Vector2(1, 1), tag, HORIZONTAL_ALIGNMENT_CENTER, 36, 8, Color(0, 0, 0, 0.85))
				draw_string(_font, tpos, tag, HORIZONTAL_ALIGNMENT_CENTER, 36, 8, GameConfig.PLAYER_COLORS[p.slot])

	# 8. Floating Retro Popups
	for pop in popups:
		var alpha := clampf(float(pop["timer"]) / 0.4, 0.0, 1.0)
		var col: Color = pop["color"]
		col.a = alpha
		var shadow := Color(0, 0, 0, alpha * 0.9)
		var pos: Vector2 = pop["pos"]
		var txt: String = pop["text"]
		draw_string(_font, pos + Vector2(-49, 1), txt, HORIZONTAL_ALIGNMENT_CENTER, 100, 10, shadow)
		draw_string(_font, pos + Vector2(-50, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 100, 10, col)
