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
const REMOTE_BOMB_FUSE: float = 12.0
const FLAME_DURATION: float = 0.45
const BOMB_SLIDE_SPEED_32: float = 240.0
const HURRY_UP_THRESHOLD: float = 40.0
const SD_INTERVAL: float = 0.52

signal hud_updated(data: Dictionary)
signal banner_changed(title: String, subtitle: String, visible: bool)
signal match_finished(summary: Dictionary)
signal pause_requested()

# Textures
var _tile_textures: Dictionary = {}
var _bomber_textures: Array[Texture2D] = []
var _enemy_texture: Texture2D
var _boss_texture: Texture2D
var _bomb_texture: Texture2D
var _explosion_texture: Texture2D
var _powerup_texture: Texture2D
var _font: Font

# Match & Campaign State
var mode: int = GameConfig.GameMode.LOCAL_BATTLE
var theme_name: String = "wall"
var arena_size: int = GameConfig.ArenaSize.CLASSIC_15X13
var wins_needed: int = 3
var round_duration: int = 120
var skulls_enabled: bool = true
var friendly_fire: bool = true
var bot_difficulty: int = GameConfig.BotDifficulty.NORMAL

var phase: int = Phase.IDLE
var round_number: int = 1
var current_world: int = 1     # 1..8 (Original 1992 Dyna Blaster Worlds!)
var stage_in_world: int = 1    # 1..8 regular, 9 = Boss Fight!
var time_left: float = 120.0
var countdown_timer: float = 0.0
var countdown_last_int: int = 4
var round_over_timer: float = 0.0
var paused: bool = false

# Grid & Entities
var grid: PackedInt32Array = PackedInt32Array()
var players: Array[BomberPlayer] = []
var enemies: Array[ArcadeEnemy] = []
var boss: WorldBoss = null
var bombs: Array[Dictionary] = []
var active_flames: Dictionary = {}      # Vector2i -> { piece, timer, duration, owner_slot }
var powerups: Dictionary = {}           # Vector2i -> { type, grace, anim }
var hidden_powerups: Dictionary = {}    # Vector2i -> int (PowerUpType)
var crumbling_bricks: Array[Dictionary] = []
var falling_blocks: Array[Dictionary] = []
var popups: Array[Dictionary] = []

# Campaign Exit Door (authentic flashing blue door!)
var exit_door_cell: Vector2i = Vector2i(-1, -1)
var exit_door_revealed: bool = false
var exit_door_open: bool = false
var exit_door_blast_cd: float = 0.0
var _coop_respawn_timers: Dictionary = {}  # slot -> float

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
var _client_det_seq: int = 0
var _client_last_dir: Vector2i = Vector2i.ZERO
var _client_was_holding_bomb: bool = false
var _client_was_holding_det: bool = false
var _local_was_holding_det: Dictionary = {}
var _remote_inputs: Dictionary = {}  # peer_id -> { dir, bomb_seq, det_seq }


func _ready() -> void:
	_load_textures()
	_font = ThemeDB.fallback_font
	_precompute_sd_spiral()

	NetworkManager.client_input_received.connect(_on_net_client_input)
	NetworkManager.state_snapshot_received.connect(_on_net_snapshot)
	NetworkManager.game_event_received.connect(_on_net_game_event)
	multiplayer.peer_disconnected.connect(_on_arena_peer_disconnected)


func is_campaign_mode() -> bool:
	return mode == GameConfig.GameMode.ARCADE or mode == GameConfig.GameMode.NET_COOP


func is_net_mode() -> bool:
	return mode == GameConfig.GameMode.NET_BATTLE or mode == GameConfig.GameMode.NET_COOP


func is_boss_stage() -> bool:
	return is_campaign_mode() and stage_in_world >= GameConfig.STAGES_PER_WORLD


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
	if ResourceLoader.exists("res://assets/sprites/bosses.png"):
		_boss_texture = load("res://assets/sprites/bosses.png")
	if ResourceLoader.exists("res://assets/sprites/bomb.png"):
		_bomb_texture = load("res://assets/sprites/bomb.png")
	if ResourceLoader.exists("res://assets/sprites/explosion.png"):
		_explosion_texture = load("res://assets/sprites/explosion.png")
	if ResourceLoader.exists("res://assets/sprites/powerups.png"):
		_powerup_texture = load("res://assets/sprites/powerups.png")


func start_match(cfg: Dictionary) -> void:
	mode = int(cfg.get("mode", GameConfig.GameMode.LOCAL_BATTLE))
	arena_size = int(cfg.get("arena_size", GameConfig.ArenaSize.CLASSIC_15X13))
	GameConfig.apply_arena_size(arena_size)
	_precompute_sd_spiral()

	theme_name = str(cfg.get("theme", "wall"))
	if not _tile_textures.has(theme_name):
		theme_name = "wall"
	wins_needed = int(cfg.get("wins_needed", 3))
	round_duration = int(cfg.get("round_time", 180 if is_campaign_mode() else 120))
	skulls_enabled = bool(cfg.get("skulls_enabled", not is_campaign_mode()))
	friendly_fire = bool(cfg.get("friendly_fire", not is_campaign_mode()))
	bot_difficulty = int(cfg.get("bot_difficulty", GameConfig.BotDifficulty.NORMAL))
	current_world = clampi(int(cfg.get("start_world", 1)), 1, GameConfig.TOTAL_WORLDS)
	stage_in_world = clampi(int(cfg.get("start_stage", 1)), 1, GameConfig.STAGES_PER_WORLD)
	round_number = 1
	paused = false
	_is_net_client = (is_net_mode() and NetworkManager.is_client())
	_remote_inputs.clear()
	_client_bomb_seq = 0
	_client_det_seq = 0
	_client_last_dir = Vector2i.ZERO
	_client_was_holding_bomb = false
	_client_was_holding_det = false
	_local_was_holding_det.clear()
	_coop_respawn_timers.clear()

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
				p.control_scheme = human_idx
			else:
				p.control_scheme = 2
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
	boss = null
	AudioManager.stop_bgm()
	banner_changed.emit("", "", false)


func set_paused(p: bool) -> void:
	if is_net_mode():
		return
	paused = p


func _start_round(keep_campaign_stats: bool) -> void:
	_bot_ai.reset()
	bombs.clear()
	active_flames.clear()
	powerups.clear()
	hidden_powerups.clear()
	crumbling_bricks.clear()
	falling_blocks.clear()
	popups.clear()
	enemies.clear()
	boss = null
	_coop_respawn_timers.clear()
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

	if is_campaign_mode():
		theme_name = GameConfig.get_world_theme(current_world)

	time_left = float(round_duration)
	_generate_grid()

	var spawns := GameConfig.get_spawn_tiles()
	for p in players:
		p.reset_for_round(spawns[p.slot], keep_campaign_stats and p.lives > 0)
		if is_campaign_mode() and p.lives <= 0:
			p.alive = false

	if is_campaign_mode():
		if is_boss_stage():
			boss = WorldBoss.new()
			boss.init_boss(current_world)
			exit_door_cell = Vector2i(GameConfig.grid_w / 2, 1)
			exit_door_revealed = true
			exit_door_open = false
		else:
			_spawn_campaign_enemies()

	phase = Phase.COUNTDOWN
	countdown_timer = 2.4
	countdown_last_int = 4

	var title := ""
	var sub: String = str(GameConfig.THEME_LABELS.get(theme_name, "W1: THE WALL"))
	if is_campaign_mode():
		if is_boss_stage():
			title = "WORLD %d BOSS!" % current_world
			sub = "VS  %s" % boss.boss_name
		else:
			title = "WORLD %d - %d" % [current_world, stage_in_world]
	else:
		title = "ROUND %d" % round_number

	banner_changed.emit(title, sub, true)
	AudioManager.play_bgm("hurry" if is_boss_stage() else "battle")
	_emit_hud()
	queue_redraw()

	if is_net_mode() and NetworkManager.is_host():
		_broadcast_round_init()


func _generate_grid() -> void:
	var gw := GameConfig.grid_w
	var gh := GameConfig.grid_h
	grid.resize(gw * gh)
	grid.fill(GameConfig.TileType.EMPTY)

	for y in range(gh):
		for x in range(gw):
			if x == 0 or y == 0 or x == gw - 1 or y == gh - 1:
				set_tile(Vector2i(x, y), GameConfig.TileType.HARD_WALL)
			elif x % 2 == 0 and y % 2 == 0:
				set_tile(Vector2i(x, y), GameConfig.TileType.PILLAR)

	var protected: Dictionary = {}
	for corner in GameConfig.get_spawn_tiles():
		protected[corner] = true
		var dx := 1 if corner.x == 1 else -1
		var dy := 1 if corner.y == 1 else -1
		protected[corner + Vector2i(dx, 0)] = true
		protected[corner + Vector2i(0, dy)] = true

	# Boss stage keeps the central battle chamber clear for epic boss movement!
	if is_boss_stage():
		var cx := gw / 2
		var cy := gh / 2
		for yy in range(cy - 2, cy + 3):
			for xx in range(cx - 2, cx + 3):
				protected[Vector2i(xx, yy)] = true
		protected[Vector2i(cx, 1)] = true

	var soft_chance := 0.70
	if is_boss_stage():
		soft_chance = 0.24
	elif is_campaign_mode():
		soft_chance = clampf(0.44 + float(current_world - 1) * 0.03 + float(stage_in_world - 1) * 0.015, 0.44, 0.68)

	var soft_cells: Array[Vector2i] = []
	for y in range(1, gh - 1):
		for x in range(1, gw - 1):
			var c := Vector2i(x, y)
			if get_tile(c) != GameConfig.TileType.EMPTY or protected.has(c):
				continue
			if randf() < soft_chance:
				set_tile(c, GameConfig.TileType.SOFT_BLOCK)
				soft_cells.append(c)

	soft_cells.shuffle()

	if is_campaign_mode() and not is_boss_stage():
		# Place Exit Door under a soft block far from P1 spawn
		for c in soft_cells:
			if c.x + c.y >= 10:
				exit_door_cell = c
				break
		if exit_door_cell == Vector2i(-1, -1) and not soft_cells.is_empty():
			exit_door_cell = soft_cells[0]

		# Authentic 1992 Dyna Blaster Campaign Power-Up Pool per Stage!
		var special_pool: Array[int] = [
			GameConfig.PowerUpType.REMOTE,
			GameConfig.PowerUpType.BOMB_PASS,
			GameConfig.PowerUpType.WALL_PASS,
			GameConfig.PowerUpType.VEST,
			GameConfig.PowerUpType.KICK,
			GameConfig.PowerUpType.EXTRA_LIFE,
		]
		var stage_special: int = special_pool[(current_world * 3 + stage_in_world) % special_pool.size()]
		var campaign_items: Array[int] = [
			GameConfig.PowerUpType.BOMB_UP,
			GameConfig.PowerUpType.FIRE_UP,
			GameConfig.PowerUpType.SPEED_UP,
			stage_special,
		]
		# More players in Co-Op -> add extra Bomb/Fire upgrades so everyone powers up!
		for _extra in range(maxi(0, players.size() - 1)):
			campaign_items.append(GameConfig.PowerUpType.BOMB_UP)
			campaign_items.append(GameConfig.PowerUpType.FIRE_UP)

		var placed := 0
		for c in soft_cells:
			if c == exit_door_cell:
				continue
			hidden_powerups[c] = campaign_items[placed]
			placed += 1
			if placed >= campaign_items.size():
				break
	elif is_boss_stage():
		# Hide a few tactical upgrades (Fire Vest, Bomb Up, Fire Up) in the boss arena!
		var boss_items: Array[int] = [GameConfig.PowerUpType.BOMB_UP, GameConfig.PowerUpType.FIRE_UP, GameConfig.PowerUpType.VEST, GameConfig.PowerUpType.SPEED_UP]
		for i in range(mini(boss_items.size(), soft_cells.size())):
			hidden_powerups[soft_cells[i]] = boss_items[i]
	else:
		# Battle Mode power-up distribution (~36% of soft blocks)
		var count := int(soft_cells.size() * 0.36)
		for i in range(mini(count, soft_cells.size())):
			hidden_powerups[soft_cells[i]] = _roll_battle_powerup()


func _roll_battle_powerup() -> int:
	var r := randf()
	if r < 0.27:
		return GameConfig.PowerUpType.BOMB_UP
	elif r < 0.54:
		return GameConfig.PowerUpType.FIRE_UP
	elif r < 0.70:
		return GameConfig.PowerUpType.SPEED_UP
	elif r < 0.79:
		return GameConfig.PowerUpType.KICK
	elif r < 0.84:
		return GameConfig.PowerUpType.REMOTE
	elif r < 0.88:
		return GameConfig.PowerUpType.BOMB_PASS
	elif r < 0.91:
		return GameConfig.PowerUpType.WALL_PASS
	elif r < 0.94:
		return GameConfig.PowerUpType.VEST
	elif r < 0.96:
		return GameConfig.PowerUpType.FULL_FIRE
	elif skulls_enabled:
		return GameConfig.PowerUpType.SKULL
	return GameConfig.PowerUpType.BOMB_UP


func _spawn_campaign_enemies() -> void:
	var spawns := GameConfig.get_spawn_tiles()
	var active_spawns: Array[Vector2i] = []
	for p in players:
		active_spawns.append(spawns[p.slot])

	var open_cells: Array[Vector2i] = []
	for y in range(1, GameConfig.grid_h - 1):
		for x in range(1, GameConfig.grid_w - 1):
			var c := Vector2i(x, y)
			if get_tile(c) != GameConfig.TileType.EMPTY:
				continue
			var far_enough := true
			for sp in active_spawns:
				if absi(c.x - sp.x) + absi(c.y - sp.y) < 4:
					far_enough = false
					break
			if far_enough:
				open_cells.append(c)
	open_cells.shuffle()

	# Authentic 8-World Enemy Roster Progression (scales slightly for Co-Op team size!)
	var base_count := mini(10, 4 + (current_world / 2) + (stage_in_world / 3) + maxi(0, players.size() - 1))
	var pool: Array[int] = []
	match current_world:
		1:
			pool = [0, 0, 0, 1]
		2:
			pool = [0, 0, 1, 1, 2]
		3:
			pool = [1, 1, 2, 3]
		4:
			pool = [1, 2, 2, 3, 4]
		5:
			pool = [2, 3, 3, 4]
		6:
			pool = [2, 3, 4, 4, 5]
		7:
			pool = [3, 4, 4, 5]
		_:
			pool = [3, 4, 5, 5]

	for i in range(mini(base_count, open_cells.size())):
		var kind: int = pool[i % pool.size()]
		var e := ArcadeEnemy.new()
		e.init_enemy(_next_enemy_id, kind, open_cells[i])
		_next_enemy_id += 1
		enemies.append(e)


func _precompute_sd_spiral() -> void:
	sd_spiral.clear()
	var left := 1
	var right := GameConfig.grid_w - 2
	var top := 1
	var bottom := GameConfig.grid_h - 2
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
# Grid & Actor Helpers
# ---------------------------------------------------------------------------
func get_tile(cell: Vector2i) -> int:
	if cell.x < 0 or cell.x >= GameConfig.grid_w or cell.y < 0 or cell.y >= GameConfig.grid_h:
		return GameConfig.TileType.HARD_WALL
	return grid[cell.y * GameConfig.grid_w + cell.x]


func set_tile(cell: Vector2i, t: int) -> void:
	if cell.x >= 0 and cell.x < GameConfig.grid_w and cell.y >= 0 and cell.y < GameConfig.grid_h:
		grid[cell.y * GameConfig.grid_w + cell.x] = t


func is_tile_walkable(cell: Vector2i) -> bool:
	return get_tile(cell) == GameConfig.TileType.EMPTY


func get_bomb_at(cell: Vector2i) -> Variant:
	for b in bombs:
		if b["cell"] == cell:
			return b
	return null


func is_cell_flaming(cell: Vector2i) -> bool:
	return active_flames.has(cell)


func get_nearest_alive_player(from_pos: Vector2):
	var best = null
	var best_d := 1e9
	for p in players:
		if p.alive:
			var d := p.pos.distance_squared_to(from_pos)
			if d < best_d:
				best_d = d
				best = p
	return best


func count_alive_enemies() -> int:
	var n := 0
	for e in enemies:
		if e.alive:
			n += 1
	return n


# Boss helper callbacks
func spawn_boss_minion(near_cell: Vector2i, kind: int) -> void:
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.ZERO]
	for d in dirs:
		var c: Vector2i = near_cell + d
		if is_tile_walkable(c):
			var e := ArcadeEnemy.new()
			e.init_enemy(_next_enemy_id, kind, c)
			_next_enemy_id += 1
			enemies.append(e)
			return


func pick_boss_warp_cell() -> Vector2i:
	var best := Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)
	var cands: Array[Vector2i] = []
	for y in range(1, GameConfig.grid_h - 1):
		for x in range(1, GameConfig.grid_w - 1):
			var c := Vector2i(x, y)
			if is_tile_walkable(c) and get_bomb_at(c) == null and not is_cell_flaming(c):
				var safe := true
				for p in players:
					if p.alive and absi(p.get_grid_cell().x - c.x) + absi(p.get_grid_cell().y - c.y) < 3:
						safe = false
						break
				if safe:
					cands.append(c)
	if not cands.is_empty():
		best = cands[randi() % cands.size()]
	return best


func emit_boss_popup(world_pos: Vector2, text: String, col: Color) -> void:
	_spawn_popup(world_pos, text, col)
	_net_emit("popup", {"x": world_pos.x, "y": world_pos.y, "text": text, "r": col.r, "g": col.g, "b": col.b})


func boss_place_bomb(cell: Vector2i, blast_range: int) -> void:
	if not is_tile_walkable(cell) or get_bomb_at(cell) != null:
		return
	var bid := _next_bomb_id
	_next_bomb_id += 1
	bombs.append({
		"id": bid,
		"owner_slot": -1,  # Boss-owned bomb!
		"cell": cell,
		"pos": GameConfig.grid_to_world(cell),
		"range": blast_range,
		"fuse": 2.2,
		"is_remote": false,
		"slide_dir": Vector2i.ZERO,
		"anim": 0.0,
	})
	AudioManager.play_sfx("bomb_place", 0.1)
	_net_emit("bomb_placed", {"id": bid, "cx": cell.x, "cy": cell.y, "range": blast_range, "owner": -1})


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
	_tick_visual_effects(delta)

	if _is_net_client:
		_process_net_client(delta)
		queue_redraw()
		return

	match phase:
		Phase.COUNTDOWN:
			countdown_timer -= delta
			var cur_int := int(ceil(countdown_timer))
			if cur_int != countdown_last_int and cur_int > 0 and cur_int <= 3:
				countdown_last_int = cur_int
				AudioManager.play_sfx("countdown")
				var t := _get_stage_title()
				banner_changed.emit(t, "READY... %d" % cur_int, true)
				_net_emit("countdown", {"val": cur_int, "title": t})
			if countdown_timer <= 0.0:
				phase = Phase.PLAYING
				AudioManager.play_sfx("go")
				banner_changed.emit("", "", false)
				_spawn_popup(GameConfig.grid_to_world(Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)), "GO!!", Color(1.0, 0.94, 0.32))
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

	if is_net_mode() and NetworkManager.is_host():
		_snapshot_timer += delta
		if _snapshot_timer >= 0.05:
			_snapshot_timer = 0.0
			_broadcast_snapshot()

	_emit_hud()
	queue_redraw()


func _get_stage_title() -> String:
	if is_campaign_mode():
		if is_boss_stage():
			return "WORLD %d BOSS!" % current_world
		return "WORLD %d - %d" % [current_world, stage_in_world]
	return "ROUND %d" % round_number


func _step_simulation(delta: float) -> void:
	time_left = maxf(0.0, time_left - delta)
	if exit_door_blast_cd > 0.0:
		exit_door_blast_cd = maxf(0.0, exit_door_blast_cd - delta)

	if not is_campaign_mode():
		if not hurry_up_active and time_left <= HURRY_UP_THRESHOLD:
			_trigger_hurry_up()
		if hurry_up_active:
			sd_timer -= delta
			if sd_timer <= 0.0 and sd_index < sd_spiral.size():
				sd_timer = SD_INTERVAL
				_drop_sudden_death_block(sd_spiral[sd_index])
				sd_index += 1
	elif time_left <= 0.0:
		time_left = 30.0
		emit_boss_popup(GameConfig.grid_to_world(Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)), "TIME UP! PONTANS!", Color(1.0, 0.35, 0.35))
		AudioManager.play_sfx("hurry")
		_spawn_penalty_enemies(2, ArcadeEnemy.EnemyKind.PONTAN)

	# Co-Op mid-stage respawn for teammates who still have lives left
	if mode == GameConfig.GameMode.NET_COOP:
		var spawns := GameConfig.get_spawn_tiles()
		for slot_k in _coop_respawn_timers.keys().duplicate():
			_coop_respawn_timers[slot_k] = float(_coop_respawn_timers[slot_k]) - delta
			if float(_coop_respawn_timers[slot_k]) <= 0.0:
				_coop_respawn_timers.erase(slot_k)
				for p in players:
					if p.slot == int(slot_k) and not p.alive and p.lives > 0:
						p.reset_for_round(spawns[p.slot], false)
						p.spawn_invuln = 2.0
						emit_boss_popup(p.pos, "RESPAWN!", GameConfig.PLAYER_COLORS[p.slot])
						break

	for p in players:
		p.tick_timers(delta)
		if not p.alive:
			continue

		_gather_player_input(p, delta)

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

		if p.want_detonate:
			p.want_detonate = false
			if p.has_remote:
				_try_remote_detonate(p)

		_check_powerup_pickup(p)

	# Transferable Skull curses
	var touch_dist := float(GameConfig.tile_size) * 0.62
	for i in range(players.size()):
		var a := players[i]
		if not a.alive:
			continue
		for j in range(i + 1, players.size()):
			var b := players[j]
			if not b.alive:
				continue
			if a.pos.distance_to(b.pos) < touch_dist:
				if a.curse != GameConfig.CurseType.NONE and b.curse == GameConfig.CurseType.NONE and a.curse_transfer_cd <= 0.0:
					b.apply_curse(a.curse, maxf(4.0, a.curse_timer))
					a.curse = GameConfig.CurseType.NONE
					a.curse_timer = 0.0
					a.curse_transfer_cd = 1.0
					emit_boss_popup(b.pos, "CURSE PASSED!", Color(0.86, 0.45, 1.0))
					AudioManager.play_sfx("skull")
				elif b.curse != GameConfig.CurseType.NONE and a.curse == GameConfig.CurseType.NONE and b.curse_transfer_cd <= 0.0:
					a.apply_curse(b.curse, maxf(4.0, b.curse_timer))
					b.curse = GameConfig.CurseType.NONE
					b.curse_timer = 0.0
					b.curse_transfer_cd = 1.0
					emit_boss_popup(a.pos, "CURSE PASSED!", Color(0.86, 0.45, 1.0))
					AudioManager.play_sfx("skull")

	_update_bombs(delta)
	_update_flames(delta)

	for cell in powerups.keys():
		var pu: Dictionary = powerups[cell]
		pu["grace"] = maxf(0.0, float(pu["grace"]) - delta)
		pu["anim"] = float(pu["anim"]) + delta

	if is_campaign_mode():
		_update_campaign(delta)

	_check_round_end()


# ---------------------------------------------------------------------------
# Input Reading
# ---------------------------------------------------------------------------
func _gather_player_input(p: BomberPlayer, delta: float) -> void:
	if p.is_bot:
		var res := _bot_ai.compute_input(p, self, bot_difficulty, delta)
		p.input_dir = res["dir"]
		p.want_bomb = bool(res["bomb"])
		p.want_detonate = false
		return

	if is_net_mode() and p.peer_id != 1:
		var ri: Dictionary = _remote_inputs.get(p.peer_id, {})
		p.input_dir = ri.get("dir", Vector2i.ZERO)
		var bseq: int = int(ri.get("bomb_seq", 0))
		if bseq > p.last_bomb_seq:
			p.last_bomb_seq = bseq
			p.want_bomb = true
		else:
			p.want_bomb = false
		var dseq: int = int(ri.get("det_seq", 0))
		if dseq > p.last_det_seq:
			p.last_det_seq = dseq
			p.want_detonate = true
		else:
			p.want_detonate = false
		return

	var inp := _read_local_keyboard(p.control_scheme)
	p.input_dir = inp["dir"]
	p.want_bomb = bool(inp["bomb"])
	var det_held := bool(inp["detonate"])
	var prev_det := bool(_local_was_holding_det.get(p.slot, false))
	p.want_detonate = det_held and not prev_det
	_local_was_holding_det[p.slot] = det_held


func _read_local_keyboard(scheme: int) -> Dictionary:
	var dir := Vector2i.ZERO
	var bomb := false
	var detonate := false

	var use_wasd := (scheme == 0 or scheme == 2)
	var use_arrows := (scheme == 1 or scheme == 2)

	var up := (use_wasd and Input.is_key_pressed(KEY_W)) or (use_arrows and Input.is_key_pressed(KEY_UP))
	var down := (use_wasd and Input.is_key_pressed(KEY_S)) or (use_arrows and Input.is_key_pressed(KEY_DOWN))
	var left := (use_wasd and Input.is_key_pressed(KEY_A)) or (use_arrows and Input.is_key_pressed(KEY_LEFT))
	var right := (use_wasd and Input.is_key_pressed(KEY_D)) or (use_arrows and Input.is_key_pressed(KEY_RIGHT))

	if up and not down:
		dir.y = -1
	elif down and not up:
		dir.y = 1
	if left and not right:
		dir.x = -1
	elif right and not left:
		dir.x = 1
	if dir.x != 0 and dir.y != 0:
		dir.y = 0

	if scheme == 0:
		bomb = Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_E)
		detonate = Input.is_key_pressed(KEY_F) or Input.is_key_pressed(KEY_Q)
	elif scheme == 1:
		bomb = Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER)
		detonate = Input.is_key_pressed(KEY_BACKSPACE) or Input.is_key_pressed(KEY_SHIFT)
	else:
		bomb = Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_Z)
		detonate = Input.is_key_pressed(KEY_F) or Input.is_key_pressed(KEY_X) or Input.is_key_pressed(KEY_SHIFT)

	return {"dir": dir, "bomb": bomb, "detonate": detonate}


# ---------------------------------------------------------------------------
# Corner-Sliding Movement, Wall Pass, Bomb Pass, Bomb Kicking
# ---------------------------------------------------------------------------
func _move_player_with_corner_slide(p: BomberPlayer, dir: Vector2i, delta: float) -> void:
	var speed := p.get_move_speed()
	var step := speed * delta
	var cur_cell := p.get_grid_cell()
	var cur_center := GameConfig.grid_to_world(cur_cell)
	var ts := float(GameConfig.tile_size)

	# Check bomb kick if walking into a solid bomb directly ahead
	var ahead_cell := cur_cell + dir
	var ahead_bomb: Variant = get_bomb_at(ahead_cell)
	if ahead_bomb is Dictionary and not p.has_bomb_pass and not p.pass_through_bombs.has(int(ahead_bomb["id"])):
		var dist_ahead := p.pos.distance_to(GameConfig.grid_to_world(ahead_cell))
		if p.can_kick and dist_ahead < ts * 0.88:
			_try_kick_bomb(ahead_bomb, dir)

	var target := p.pos + Vector2(dir.x * step, dir.y * step)
	if not _collides_solid(target, p):
		p.pos = target
		var nudge_tol := ts * 0.13
		if dir.x != 0 and absf(p.pos.y - cur_center.y) <= nudge_tol:
			p.pos.y = move_toward(p.pos.y, cur_center.y, step * 0.5)
		elif dir.y != 0 and absf(p.pos.x - cur_center.x) <= nudge_tol:
			p.pos.x = move_toward(p.pos.x, cur_center.x, step * 0.5)
		return

	if dir.x != 0:
		if _is_cell_passable_for_player(ahead_cell, p):
			var dy := cur_center.y - p.pos.y
			if absf(dy) > 0.5:
				var slide_y := p.pos.y + signf(dy) * minf(absf(dy), step)
				var slide_pos := Vector2(p.pos.x, slide_y)
				if not _collides_solid(slide_pos, p):
					p.pos = slide_pos
					return
		var off_y := p.pos.y - cur_center.y
		if absf(off_y) >= 2.5:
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
		if absf(off_x) >= 2.5:
			var nx := cur_cell.x + (1 if off_x > 0 else -1)
			var side_ahead := Vector2i(nx, cur_cell.y + dir.y)
			if _is_cell_passable_for_player(Vector2i(nx, cur_cell.y), p) and _is_cell_passable_for_player(side_ahead, p):
				var slide_pos := Vector2(p.pos.x + signf(off_x) * step, p.pos.y)
				if not _collides_solid(slide_pos, p):
					p.pos = slide_pos
					return


func _is_cell_passable_for_player(cell: Vector2i, p: BomberPlayer) -> bool:
	var t := get_tile(cell)
	if t == GameConfig.TileType.HARD_WALL or t == GameConfig.TileType.PILLAR or t == GameConfig.TileType.SUDDEN_DEATH:
		return false
	if t == GameConfig.TileType.SOFT_BLOCK and not p.has_wall_pass:
		return false
	if not p.has_bomb_pass:
		var b: Variant = get_bomb_at(cell)
		if b is Dictionary and not p.pass_through_bombs.has(int(b["id"])):
			return false
	return true


func _collides_solid(test_pos: Vector2, p: BomberPlayer) -> bool:
	var h := p.get_hitbox_half()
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
	var h := p.get_hitbox_half()
	var half_t := float(GameConfig.tile_size) * 0.5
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
		if absf(p.pos.x - bpos.x) < (half_t + h) and absf(p.pos.y - bpos.y) < (half_t + h):
			keep.append(bid)
	p.pass_through_bombs = keep


# ---------------------------------------------------------------------------
# Bombs, Remote Control Detonator & Explosions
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
		"fuse": REMOTE_BOMB_FUSE if p.has_remote else BOMB_FUSE,
		"is_remote": p.has_remote,
		"slide_dir": Vector2i.ZERO,
		"anim": 0.0,
	}
	bombs.append(b)
	p.active_bombs += 1

	var overlap_d := float(GameConfig.tile_size) * 0.82
	for other in players:
		if other.alive and other.pos.distance_to(b["pos"]) < overlap_d:
			other.pass_through_bombs.append(bid)

	AudioManager.play_sfx("bomb_place", 0.08)
	_net_emit("bomb_placed", {"id": bid, "cx": cell.x, "cy": cell.y, "range": b["range"], "owner": p.slot, "rem": p.has_remote})


func _try_remote_detonate(p: BomberPlayer) -> void:
	for b in bombs:
		if int(b["owner_slot"]) == p.slot and bool(b.get("is_remote", false)):
			b["fuse"] = 0.0
			return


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
	if boss != null and boss.alive and boss.get_grid_cell() == cell:
		return true
	return false


func _update_bombs(delta: float) -> void:
	var to_detonate: Array[Dictionary] = []
	var slide_spd := BOMB_SLIDE_SPEED_32 * (float(GameConfig.tile_size) / 32.0)
	var lead_d := float(GameConfig.tile_size) * 0.47

	for b in bombs:
		b["anim"] = float(b["anim"]) + delta
		b["fuse"] = float(b["fuse"]) - delta

		var sdir: Vector2i = b["slide_dir"]
		if sdir != Vector2i.ZERO:
			var step := slide_spd * delta
			var next_pos: Vector2 = b["pos"] + Vector2(sdir.x * step, sdir.y * step)
			var lead_pt := next_pos + Vector2(sdir.x * lead_d, sdir.y * lead_d)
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
	_check_exit_door_blasted(origin)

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

			var other_b: Variant = get_bomb_at(c)
			if other_b is Dictionary:
				other_b["fuse"] = minf(float(other_b["fuse"]), 0.06)

			if powerups.has(c) and float(powerups[c]["grace"]) <= 0.0:
				powerups.erase(c)
				_net_emit("powerup_burn", {"cx": c.x, "cy": c.y})

			# Classic 1992 Manual Rule: Blasting the Exit Door spawns extra enemies AND re-locks it!
			_check_exit_door_blasted(c)

	_shake_amount = minf(7.5, _shake_amount + 4.5)
	AudioManager.play_sfx("explosion", 0.1)
	_net_emit("explosion", {"id": int(b["id"]), "flames": flame_cells, "bricks": broken_bricks})


func _check_exit_door_blasted(c: Vector2i) -> void:
	if is_campaign_mode() and not is_boss_stage() and exit_door_revealed and c == exit_door_cell and exit_door_blast_cd <= 0.0:
		exit_door_blast_cd = 2.0
		exit_door_open = false
		_spawn_penalty_enemies(2, ArcadeEnemy.EnemyKind.ONIL)
		emit_boss_popup(GameConfig.grid_to_world(c), "DOOR BLASTED!", Color(1.0, 0.4, 0.3))
		_net_emit("exit_update", {"cx": exit_door_cell.x, "cy": exit_door_cell.y, "rev": exit_door_revealed, "open": exit_door_open})


func _add_flame(cell: Vector2i, piece: int, owner_slot: int) -> void:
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

	if is_campaign_mode() and not is_boss_stage() and cell == exit_door_cell:
		exit_door_revealed = true
		exit_door_blast_cd = 0.65
		emit_boss_popup(GameConfig.grid_to_world(cell), "EXIT FOUND!", Color(0.45, 0.95, 1.0))
		_net_emit("exit_update", {"cx": exit_door_cell.x, "cy": exit_door_cell.y, "rev": exit_door_revealed, "open": exit_door_open})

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

		if float(f["timer"]) > float(f["duration"]) * 0.18:
			var owner_slot: int = int(f.get("owner_slot", -1))
			for p in players:
				if p.alive and p.spawn_invuln <= 0.0 and p.get_grid_cell() == cell:
					# Fire Vest (1992 Manual: Jacke!) grants full explosion immunity!
					if p.vest_timer > 0.0:
						continue
					# Co-Op friendly fire protection (other teammates' bombs won't kill you if FF is OFF)
					if mode == GameConfig.GameMode.NET_COOP and not friendly_fire and owner_slot >= 0 and owner_slot != p.slot:
						continue
					_kill_player(p, "BLASTED")

			if is_campaign_mode():
				for e in enemies:
					if e.alive and e.get_grid_cell() == cell:
						e.alive = false
						e.death_timer = 0.0
						AudioManager.play_sfx("death", 0.2)
						_award_campaign_score(owner_slot, e.get_score_value())
						emit_boss_popup(e.pos, "+%d" % e.get_score_value(), Color(1.0, 0.94, 0.4))

				if boss != null and boss.alive and boss.get_grid_cell() == cell and owner_slot >= 0:
					if boss.take_hit():
						AudioManager.play_sfx("explosion", 0.15)
						_shake_amount = minf(9.0, _shake_amount + 5.0)
						if boss.alive:
							emit_boss_popup(boss.pos, "BOSS HIT! (%d/%d)" % [boss.hp, boss.max_hp], Color(1.0, 0.65, 0.25))
						else:
							_award_campaign_score(owner_slot, 2000)
							emit_boss_popup(boss.pos, "%s DEFEATED! +2000" % boss.boss_name, Color(1.0, 0.92, 0.30))
							AudioManager.play_sfx("win")


func _award_campaign_score(owner_slot: int, pts: int) -> void:
	for p in players:
		if p.slot == owner_slot or (owner_slot < 0 and p.slot == 0):
			p.score += pts
			GameConfig.update_high_score(p.score)
			return
	if not players.is_empty():
		players[0].score += pts
		GameConfig.update_high_score(players[0].score)


# ---------------------------------------------------------------------------
# All 11 Original 1992 Manual Power-Ups!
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
			label = "ROLLER SKATES!"
			col = Color(0.35, 0.96, 0.96)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.KICK:
			p.can_kick = true
			label = "BOMB KICK!"
			col = Color(0.45, 0.96, 0.48)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.VEST:
			p.vest_timer = 14.0
			label = "FIRE VEST!"
			col = Color(0.65, 0.86, 1.0)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.REMOTE:
			p.has_remote = true
			label = "REMOTE [F/X]!"
			col = Color(1.0, 0.48, 0.72)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.BOMB_PASS:
			p.has_bomb_pass = true
			label = "BOMB PASS!"
			col = Color(0.48, 0.88, 1.0)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.WALL_PASS:
			p.has_wall_pass = true
			label = "WALL PASS!"
			col = Color(0.95, 0.72, 0.44)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.EXTRA_LIFE:
			if is_campaign_mode():
				p.lives += 1
				label = "1-UP LIFE!"
			else:
				p.max_bombs = mini(BomberPlayer.MAX_BOMBS_CAP, p.max_bombs + 1)
				p.fire_range = mini(BomberPlayer.MAX_FIRE_CAP, p.fire_range + 1)
				label = "SUPER BONUS!"
			col = Color(0.42, 1.0, 0.65)
			AudioManager.play_sfx("powerup")
		GameConfig.PowerUpType.SKULL:
			var curse_id := (randi() % 5) + 1
			p.apply_curse(curse_id, 9.0)
			var cnames := ["", "SNAIL PACE!", "HYPER RUN!", "BOMB SPAM!", "TINY FLAME!", "CONFUSED!"]
			label = cnames[curse_id]
			col = Color(0.86, 0.42, 1.0)
			AudioManager.play_sfx("skull")

	if is_campaign_mode():
		p.score += 150
		GameConfig.update_high_score(p.score)

	_spawn_popup(p.pos, label, col)
	_net_emit("powerup_pickup", {"cx": cell.x, "cy": cell.y, "slot": p.slot, "label": label, "is_skull": ptype == GameConfig.PowerUpType.SKULL})


# ---------------------------------------------------------------------------
# Sudden Death (Battle Modes)
# ---------------------------------------------------------------------------
func _trigger_hurry_up() -> void:
	hurry_up_active = true
	sd_timer = 1.2
	AudioManager.play_sfx("hurry")
	AudioManager.play_bgm("hurry")
	_spawn_popup(GameConfig.grid_to_world(Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)), "HURRY UP!!", Color(1.0, 0.28, 0.22))
	_net_emit("hurry_up", {})


func _drop_sudden_death_block(cell: Vector2i) -> void:
	set_tile(cell, GameConfig.TileType.SUDDEN_DEATH)
	falling_blocks.append({"cell": cell, "height": 52.0})
	powerups.erase(cell)
	hidden_powerups.erase(cell)
	active_flames.erase(cell)

	var b: Variant = get_bomb_at(cell)
	if b is Dictionary:
		bombs.erase(b)
		for p in players:
			if p.slot == int(b["owner_slot"]):
				p.active_bombs = maxi(0, p.active_bombs - 1)
				break

	for p in players:
		if p.alive and p.get_grid_cell() == cell:
			_kill_player(p, "CRUSHED")

	_shake_amount = minf(5.0, _shake_amount + 2.2)
	AudioManager.play_sfx("block_drop", 0.06)
	_net_emit("sd_block", {"cx": cell.x, "cy": cell.y})


# ---------------------------------------------------------------------------
# Campaign & Boss Updates (1P Arcade & 1-4P Network Co-Op!)
# ---------------------------------------------------------------------------
func _update_campaign(delta: float) -> void:
	var touch_r := float(GameConfig.tile_size) * 0.62
	var alive_enemies := 0
	for e in enemies:
		e.update_enemy(delta, self)
		if e.alive:
			alive_enemies += 1
			for p in players:
				if p.alive and p.spawn_invuln <= 0.0 and p.pos.distance_to(e.pos) < touch_r:
					_kill_player(p, "CAUGHT")

	if boss != null and boss.alive:
		boss.update_boss(delta, self)
		for p in players:
			if p.alive and p.spawn_invuln <= 0.0 and p.pos.distance_to(boss.pos) < float(GameConfig.tile_size) * 0.85:
				_kill_player(p, "CRUSHED")

	var boss_dead := (boss == null) or (not boss.alive)
	if alive_enemies == 0 and boss_dead and not exit_door_open:
		exit_door_open = true
		if exit_door_revealed:
			emit_boss_popup(GameConfig.grid_to_world(exit_door_cell), "EXIT OPEN!", Color(0.4, 1.0, 0.8))
			AudioManager.play_sfx("powerup")
			_net_emit("exit_update", {"cx": exit_door_cell.x, "cy": exit_door_cell.y, "rev": exit_door_revealed, "open": exit_door_open})

	if exit_door_open and exit_door_revealed:
		for p in players:
			if p.alive and p.get_grid_cell() == exit_door_cell:
				var time_bonus := int(time_left) * 10
				for pl in players:
					if pl.alive:
						pl.score += 500 + time_bonus
						pl.victory_pose = true
						GameConfig.update_high_score(pl.score)
				phase = Phase.ROUND_OVER
				round_over_timer = 3.0
				AudioManager.stop_bgm()
				AudioManager.play_sfx("win")
				var title := ("WORLD %d CLEAR!" % current_world) if is_boss_stage() else ("STAGE %d-%d CLEAR!" % [current_world, stage_in_world])
				var sub := "TIME BONUS +%d" % (500 + time_bonus)
				banner_changed.emit(title, sub, true)
				_net_emit("round_over", {"winner_slot": p.slot, "title": title, "sub": sub, "wins": 0})
				return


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
# Kills & Round / Campaign Progression
# ---------------------------------------------------------------------------
func _kill_player(p: BomberPlayer, reason: String) -> void:
	if not p.alive:
		return
	p.alive = false
	p.death_timer = 0.0
	if is_campaign_mode():
		p.lives = maxi(0, p.lives - 1)
		if mode == GameConfig.GameMode.NET_COOP and p.lives > 0:
			_coop_respawn_timers[p.slot] = 2.6
	AudioManager.play_sfx("death")
	_spawn_popup(p.pos, reason + "!", Color(1.0, 0.32, 0.32))
	_net_emit("player_died", {"slot": p.slot, "reason": reason})


func _check_round_end() -> void:
	if phase != Phase.PLAYING:
		return

	if is_campaign_mode():
		var any_alive := false
		var any_lives_left := false
		for p in players:
			if p.alive:
				any_alive = true
			if p.lives > 0:
				any_lives_left = true

		# In 1P Arcade, dying ends the attempt immediately; in Co-Op, only when ALL alive teammates are down!
		if not any_alive:
			phase = Phase.ROUND_OVER
			round_over_timer = 2.6
			AudioManager.stop_bgm()
			AudioManager.play_sfx("draw")
			var title := "TRY AGAIN!" if any_lives_left else "GAME OVER"
			var best_score := 0
			for p in players:
				best_score = maxi(best_score, p.score)
			var sub := ("LIVES LEFT: %d" % players[0].lives) if (mode == GameConfig.GameMode.ARCADE and any_lives_left) else ("TEAM SCORE: %d" % best_score)
			banner_changed.emit(title, sub, true)
			_net_emit("round_over", {"winner_slot": -1, "title": title, "sub": sub, "wins": 0})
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
	if is_campaign_mode():
		var any_alive := false
		var any_lives := false
		var total_score := 0
		for p in players:
			if p.alive:
				any_alive = true
			if p.lives > 0:
				any_lives = true
			total_score += p.score

		if any_alive:
			# Cleared stage! Advance to next stage or next world!
			if stage_in_world < GameConfig.STAGES_PER_WORLD:
				stage_in_world += 1
				_start_round(true)
			elif current_world < GameConfig.TOTAL_WORLDS:
				current_world += 1
				stage_in_world = 1
				_start_round(true)
			else:
				# Beat World 8 Boss (Black Bomberman) — Complete 1992 Campaign Victory!
				phase = Phase.MATCH_OVER
				var summary := {
					"mode": mode,
					"title": "CONGRATULATIONS! CAMPAIGN CLEAR!",
					"subtitle": "ALL 8 WORLDS & BLACK BOMBERMAN DEFEATED!  SCORE: %d" % total_score,
					"winner_slot": 0,
				}
				_net_emit("match_over", summary)
				match_finished.emit(summary)
		elif any_lives:
			# Retry stage with remaining lives
			_start_round(false)
		else:
			phase = Phase.MATCH_OVER
			var summary := {
				"mode": mode,
				"title": "GAME OVER",
				"subtitle": "WORLD %d-%d  -  SCORE: %d  (BEST: %d)" % [current_world, stage_in_world, total_score, GameConfig.high_score],
				"winner_slot": -1,
			}
			_net_emit("match_over", summary)
			match_finished.emit(summary)
		return

	# Battle mode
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
# Visual Effects & HUD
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
	popups.append({"pos": world_pos + Vector2(0, -14), "text": text, "color": color, "timer": 1.15})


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
			"has_remote": p.has_remote,
			"has_bomb_pass": p.has_bomb_pass,
			"has_wall_pass": p.has_wall_pass,
			"vest": p.vest_timer > 0.0,
			"curse": p.curse,
			"score": p.score,
			"lives": p.lives,
		})
	var boss_info: Dictionary = {}
	if boss != null and boss.alive:
		boss_info = {"name": boss.boss_name, "hp": boss.hp, "max_hp": boss.max_hp}
	hud_updated.emit({
		"mode": mode,
		"round": round_number,
		"world": current_world,
		"stage": stage_in_world,
		"wins_needed": wins_needed,
		"time_left": time_left,
		"hurry_up": hurry_up_active,
		"enemies_left": count_alive_enemies(),
		"boss": boss_info,
		"players": p_stats,
	})


# ---------------------------------------------------------------------------
# Network Sync (Host & Client for BOTH Battle & 1-4P Co-Op Campaign!)
# ---------------------------------------------------------------------------
func _net_emit(event_type: String, payload: Dictionary) -> void:
	if is_net_mode() and NetworkManager.is_host():
		NetworkManager.broadcast_game_event(event_type, payload)


func _broadcast_round_init() -> void:
	var p_meta: Array = []
	for p in players:
		p_meta.append(p.to_net_array())
	var e_meta: Array = []
	for e in enemies:
		e_meta.append(e.to_net_array())
	_net_emit("round_init", {
		"round": round_number,
		"world": current_world,
		"stage": stage_in_world,
		"theme": theme_name,
		"arena_size": arena_size,
		"time_left": time_left,
		"grid": Array(grid),
		"players": p_meta,
		"enemies": e_meta,
		"boss": boss.to_net_array() if boss != null else [],
		"ex": exit_door_cell.x,
		"ey": exit_door_cell.y,
		"erev": exit_door_revealed,
		"eopen": exit_door_open,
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
			1 if bool(b.get("is_remote", false)) else 0,
		])
	var snap := {
		"ph": phase,
		"t": int(round(time_left * 10.0)),
		"p": p_arr,
		"b": b_arr,
	}
	if is_campaign_mode():
		var e_arr: Array = []
		for e in enemies:
			if e.alive or e.death_timer < 0.6:
				e_arr.append(e.to_net_array())
		snap["e"] = e_arr
		if boss != null:
			snap["bo"] = boss.to_net_array()
	NetworkManager.broadcast_state_snapshot(snap)


func _on_arena_peer_disconnected(peer_id: int) -> void:
	if not is_net_mode() or not NetworkManager.is_host():
		return
	for p in players:
		if not p.is_bot and p.peer_id == peer_id:
			if mode == GameConfig.GameMode.NET_BATTLE:
				p.is_bot = true
				p.player_name = "BOT " + GameConfig.PLAYER_DEFAULT_NAMES[p.slot]
				emit_boss_popup(p.pos, "BOT TAKEOVER", Color(1.0, 0.78, 0.3))
			else:
				p.alive = false
				p.lives = 0
				emit_boss_popup(p.pos, "DISCONNECTED", Color(1.0, 0.5, 0.3))
			break


func _on_net_client_input(peer_id: int, move_dir: Vector2i, bomb_seq: int, det_seq: int) -> void:
	if not _remote_inputs.has(peer_id):
		_remote_inputs[peer_id] = {"dir": Vector2i.ZERO, "bomb_seq": 0, "det_seq": 0}
	_remote_inputs[peer_id]["dir"] = move_dir
	if bomb_seq > int(_remote_inputs[peer_id]["bomb_seq"]):
		_remote_inputs[peer_id]["bomb_seq"] = bomb_seq
	if det_seq > int(_remote_inputs[peer_id]["det_seq"]):
		_remote_inputs[peer_id]["det_seq"] = det_seq


func _process_net_client(delta: float) -> void:
	var inp := _read_local_keyboard(2)
	var dir: Vector2i = inp["dir"]
	var bomb_pressed: bool = bool(inp["bomb"])
	var det_pressed: bool = bool(inp["detonate"])
	var send_now := false

	if bomb_pressed and phase == Phase.PLAYING:
		if not _client_was_holding_bomb:
			_client_bomb_seq += 1
			send_now = true
		_client_was_holding_bomb = true
	else:
		_client_was_holding_bomb = false

	if det_pressed and phase == Phase.PLAYING:
		if not _client_was_holding_det:
			_client_det_seq += 1
			send_now = true
		_client_was_holding_det = true
	else:
		_client_was_holding_det = false

	if dir != _client_last_dir:
		_client_last_dir = dir
		send_now = true

	_client_input_timer += delta
	if send_now or _client_input_timer >= 0.05:
		_client_input_timer = 0.0
		NetworkManager.send_client_input(dir, _client_bomb_seq, _client_det_seq)

	for p in players:
		p.render_pos = p.render_pos.lerp(p.pos, minf(1.0, delta * 18.0))
		if p.alive and (p.moving or p.victory_pose):
			p.anim_timer += delta
		elif not p.alive:
			p.death_timer += delta
	for e in enemies:
		e.render_pos = e.render_pos.lerp(e.pos, minf(1.0, delta * 16.0))
		e.anim_timer += delta
	if boss != null:
		boss.render_pos = boss.render_pos.lerp(boss.pos, minf(1.0, delta * 16.0))
		boss.anim_timer += delta
	for b in bombs:
		b["anim"] = float(b.get("anim", 0.0)) + delta
	for cell in active_flames.keys().duplicate():
		active_flames[cell]["timer"] = float(active_flames[cell]["timer"]) - delta
		if float(active_flames[cell]["timer"]) <= 0.0:
			active_flames.erase(cell)
	for cell in powerups.keys():
		powerups[cell]["anim"] = float(powerups[cell].get("anim", 0.0)) + delta

	_emit_hud()


func _on_net_snapshot(snap: Dictionary) -> void:
	if not _is_net_client:
		return
	phase = int(snap.get("ph", phase))
	time_left = float(snap.get("t", int(time_left * 10.0))) / 10.0

	for pa in snap.get("p", []):
		if not (pa is Array) or pa.size() < 14:
			continue
		var slot: int = int(pa[0])
		for p in players:
			if p.slot == slot:
				p.apply_net_array(pa)
				break

	var b_arr: Array = snap.get("b", [])
	var seen_ids: Dictionary = {}
	for ba in b_arr:
		if not (ba is Array) or ba.size() < 7:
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
			existing["is_remote"] = int(ba[6]) != 0
		else:
			bombs.append({
				"id": bid,
				"cell": Vector2i(int(ba[3]), int(ba[4])),
				"pos": Vector2(float(ba[1]), float(ba[2])),
				"fuse": float(ba[5]) / 20.0,
				"is_remote": int(ba[6]) != 0,
				"anim": 0.0,
			})
	for i in range(bombs.size() - 1, -1, -1):
		if not seen_ids.has(int(bombs[i]["id"])):
			bombs.remove_at(i)

	if snap.has("e"):
		var e_seen: Dictionary = {}
		for ea in snap["e"]:
			if not (ea is Array) or ea.size() < 6:
				continue
			var eid: int = int(ea[0])
			e_seen[eid] = true
			var ex_e: ArcadeEnemy = null
			for e in enemies:
				if e.id == eid:
					ex_e = e
					break
			if ex_e == null:
				ex_e = ArcadeEnemy.new()
				ex_e.id = eid
				ex_e.pos = Vector2(float(ea[2]), float(ea[3]))
				ex_e.render_pos = ex_e.pos
				enemies.append(ex_e)
			ex_e.apply_net_array(ea)
		for i in range(enemies.size() - 1, -1, -1):
			if not e_seen.has(enemies[i].id):
				enemies.remove_at(i)

	if snap.has("bo"):
		var bo: Array = snap["bo"]
		if bo.size() >= 8:
			if boss == null:
				boss = WorldBoss.new()
				boss.pos = Vector2(float(bo[2]), float(bo[3]))
				boss.render_pos = boss.pos
			boss.apply_net_array(bo)


func _on_net_game_event(event_type: String, payload: Dictionary) -> void:
	if not _is_net_client:
		return
	match event_type:
		"round_init":
			round_number = int(payload.get("round", 1))
			current_world = int(payload.get("world", 1))
			stage_in_world = int(payload.get("stage", 1))
			theme_name = str(payload.get("theme", "wall"))
			arena_size = int(payload.get("arena_size", GameConfig.ArenaSize.CLASSIC_15X13))
			GameConfig.apply_arena_size(arena_size)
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
			enemies.clear()
			boss = null
			hurry_up_active = false
			exit_door_cell = Vector2i(int(payload.get("ex", -1)), int(payload.get("ey", -1)))
			exit_door_revealed = bool(payload.get("erev", false))
			exit_door_open = bool(payload.get("eopen", false))

			for pa in payload.get("players", []):
				if not (pa is Array) or pa.size() < 14:
					continue
				var slot: int = int(pa[0])
				for p in players:
					if p.slot == slot:
						p.apply_net_array(pa)
						p.render_pos = p.pos
						break

			for ea in payload.get("enemies", []):
				if ea is Array and ea.size() >= 6:
					var e := ArcadeEnemy.new()
					e.apply_net_array(ea)
					e.render_pos = e.pos
					enemies.append(e)

			var bo: Array = payload.get("boss", [])
			if bo.size() >= 8:
				boss = WorldBoss.new()
				boss.apply_net_array(bo)
				boss.render_pos = boss.pos

			phase = Phase.COUNTDOWN
			AudioManager.play_bgm("hurry" if is_boss_stage() else "battle")
			banner_changed.emit(_get_stage_title(), str(GameConfig.THEME_LABELS.get(theme_name, "W1: THE WALL")), true)

		"countdown":
			var val: int = int(payload.get("val", 0))
			if val > 0:
				AudioManager.play_sfx("countdown")
				banner_changed.emit(str(payload.get("title", "")), "READY... %d" % val, true)
			else:
				phase = Phase.PLAYING
				AudioManager.play_sfx("go")
				banner_changed.emit("", "", false)
				_spawn_popup(GameConfig.grid_to_world(Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)), "GO!!", Color(1.0, 0.94, 0.32))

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
				_add_flame(Vector2i(int(fl[0]), int(fl[1])), int(fl[2]), 0)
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
			powerups.erase(Vector2i(int(payload["cx"]), int(payload["cy"])))

		"exit_update":
			exit_door_cell = Vector2i(int(payload.get("cx", -1)), int(payload.get("cy", -1)))
			exit_door_revealed = bool(payload.get("rev", false))
			exit_door_open = bool(payload.get("open", false))
			if exit_door_open:
				AudioManager.play_sfx("powerup")

		"popup":
			var col := Color(float(payload.get("r", 1.0)), float(payload.get("g", 0.9)), float(payload.get("b", 0.4)))
			_spawn_popup(Vector2(float(payload.get("x", 320.0)), float(payload.get("y", 240.0))), str(payload.get("text", "")), col)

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
			_spawn_popup(GameConfig.grid_to_world(Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)), "HURRY UP!!", Color(1.0, 0.28, 0.22))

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
						if not is_campaign_mode():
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
			_spawn_popup(GameConfig.grid_to_world(Vector2i(GameConfig.grid_w / 2, 2)), "%s LEFT" % pname, Color(1.0, 0.7, 0.3))


# ---------------------------------------------------------------------------
# Crisp 16-Bit Pixel-Art Renderer (supports 15x13 & 19x15!)
# ---------------------------------------------------------------------------
func _draw() -> void:
	if phase == Phase.IDLE or grid.is_empty():
		return

	var shake := Vector2.ZERO
	if _shake_amount > 0.2:
		shake = Vector2(randf_range(-_shake_amount, _shake_amount), randf_range(-_shake_amount, _shake_amount)).round()

	var gw := GameConfig.grid_w
	var gh := GameConfig.grid_h
	var ts := float(GameConfig.tile_size)
	var origin := GameConfig.arena_origin + shake
	var tile_tex: Texture2D = _tile_textures.get(theme_name, _tile_textures.get("wall", null))
	if tile_tex == null:
		return

	draw_rect(Rect2(origin - Vector2(3, 3), Vector2(gw * ts + 6, gh * ts + 6)), Color(0.05, 0.05, 0.08))
	draw_rect(Rect2(origin - Vector2(2, 2), Vector2(gw * ts + 4, gh * ts + 4)), Color(0.55, 0.45, 0.22), false, 2.0)

	# 1. Floor + Walls + Soft Blocks
	for y in range(gh):
		for x in range(gw):
			var c := Vector2i(x, y)
			var dest := Rect2(origin + Vector2(x * ts, y * ts), Vector2(ts, ts))
			var t := get_tile(c)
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
				var fall_h := 0.0
				for fb in falling_blocks:
					if fb["cell"] == c:
						fall_h = float(fb["height"])
						break
				if fall_h > 0.0:
					draw_texture_rect_region(tile_tex, dest, Rect2(0, 0, 32, 32))
					draw_rect(Rect2(dest.position + Vector2(3, 3), Vector2(ts - 6, ts - 6)), Color(0, 0, 0, 0.45))
					draw_texture_rect_region(tile_tex, Rect2(dest.position - Vector2(0, fall_h), Vector2(ts, ts)), Rect2(8 * 32, 0, 32, 32))
				else:
					draw_texture_rect_region(tile_tex, dest, Rect2(8 * 32, 0, 32, 32))

	# 2. Flashing Blue Exit Door (1992 Manual!)
	if is_campaign_mode() and exit_door_revealed and exit_door_cell != Vector2i(-1, -1):
		var ddest := Rect2(origin + Vector2(exit_door_cell.x * ts, exit_door_cell.y * ts), Vector2(ts, ts))
		var didx := 10 if exit_door_open else 9
		var mod := Color.WHITE
		if exit_door_open and int(_global_anim * 8.0) % 2 == 0:
			mod = Color(1.15, 1.15, 1.3)
		draw_texture_rect_region(tile_tex, ddest, Rect2(didx * 32, 0, 32, 32), mod)

	# 3. Crumbling Bricks
	for cb in crumbling_bricks:
		var c: Vector2i = cb["cell"]
		var prog := 1.0 - (float(cb["timer"]) / float(cb["duration"]))
		var frame := clampi(int(prog * 3.0), 0, 2)
		var dest := Rect2(origin + Vector2(c.x * ts, c.y * ts), Vector2(ts, ts))
		draw_texture_rect_region(tile_tex, dest, Rect2((5 + frame) * 32, 0, 32, 32))

	# 4. Power-Ups (all 11 types!)
	if _powerup_texture != null:
		for c in powerups.keys():
			var pu: Dictionary = powerups[c]
			var ptype: int = int(pu["type"])
			var shimmer: int = 1 if int(float(pu["anim"]) * 6.0) % 2 == 0 else 0
			var bob := sin(float(pu["anim"]) * 6.0) * 1.5
			var dest := Rect2(origin + Vector2(c.x * ts, c.y * ts + bob).round(), Vector2(ts, ts))
			draw_texture_rect_region(_powerup_texture, dest, Rect2(ptype * 32, shimmer * 32, 32, 32))

	# 5. Bombs (Remote bombs get a pulsing crimson antenna tint!)
	if _bomb_texture != null:
		for b in bombs:
			var f_left: float = float(b.get("fuse", 2.0))
			var is_rem: bool = bool(b.get("is_remote", false))
			var pulse_rate := 14.0 if (f_left < 0.7 and not is_rem) else 7.0
			var frame := int(float(b.get("anim", 0.0)) * pulse_rate) % 4
			var bpos: Vector2 = b["pos"] + shake - Vector2(ts * 0.5, ts * 0.5)
			var mod := Color.WHITE
			if is_rem:
				mod = Color(1.0, 0.75, 0.92) if frame % 2 == 0 else Color(0.88, 0.92, 1.0)
			elif f_left < 0.55 and frame % 2 == 0:
				mod = Color(1.0, 0.68, 0.62)
			draw_texture_rect_region(_bomb_texture, Rect2(bpos.round(), Vector2(ts, ts)), Rect2(frame * 32, 0, 32, 32), mod)

	# 6. Explosions
	if _explosion_texture != null:
		for c in active_flames.keys():
			var fl: Dictionary = active_flames[c]
			var prog := 1.0 - (float(fl["timer"]) / float(fl["duration"]))
			var row := clampi(int(prog * 4.0), 0, 3)
			var piece := int(fl["piece"])
			var dest := Rect2(origin + Vector2(c.x * ts, c.y * ts), Vector2(ts, ts))
			draw_texture_rect_region(_explosion_texture, dest, Rect2(piece * 32, row * 32, 32, 32))

	# 7. Y-Sorted Actors (Enemies, Boss, Players)
	var draw_list: Array = []
	for e in enemies:
		if not e.alive and e.death_timer > 0.5:
			continue
		draw_list.append({"y": e.render_pos.y, "kind": "enemy", "ref": e})
	if boss != null and boss.alive:
		draw_list.append({"y": boss.render_pos.y, "kind": "boss", "ref": boss})
	for p in players:
		if not p.alive and p.death_timer > 0.75:
			continue
		draw_list.append({"y": p.render_pos.y, "kind": "player", "ref": p})

	draw_list.sort_custom(func(a, b): return float(a["y"]) < float(b["y"]))

	for item in draw_list:
		if item["kind"] == "enemy" and _enemy_texture != null:
			var e: ArcadeEnemy = item["ref"]
			var col_idx: int = (int(e.anim_timer * 6.0) % 4) if e.alive else (4 if e.death_timer < 0.24 else 5)
			var ep := (e.render_pos + shake - Vector2(ts * 0.5, ts * 0.56)).round()
			draw_texture_rect_region(_enemy_texture, Rect2(ep, Vector2(ts, ts)), Rect2(col_idx * 32, e.kind * 32, 32, 32))
		elif item["kind"] == "boss" and _boss_texture != null:
			var bo: WorldBoss = item["ref"]
			var bframe: int = 3 if (bo.hurt_timer > 0.0 and int(_global_anim * 16.0) % 2 == 0) else (int(bo.anim_timer * 6.0) % 3)
			var bsize := ts * 1.5
			var bp := (bo.render_pos + shake - Vector2(bsize * 0.5, bsize * 0.58)).round()
			draw_texture_rect_region(_boss_texture, Rect2(bp, Vector2(bsize, bsize)), Rect2(bframe * 48, bo.kind * 48, 48, 48))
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
			elif p.has_wall_pass and get_tile(p.get_grid_cell()) == GameConfig.TileType.SOFT_BLOCK:
				mod = Color(0.75, 1.0, 0.95, 0.80)

			var pp := (p.render_pos + shake - Vector2(ts * 0.5, ts * 0.62)).round()
			draw_texture_rect_region(tex, Rect2(pp, Vector2(ts, ts)), Rect2(col_idx * 32, row * 32, 32, 32), mod)

			# Fire Vest golden aura!
			if p.alive and p.vest_timer > 0.0:
				var ring_col := Color(1.0, 0.88, 0.32, 0.82) if (p.vest_timer > 3.0 or int(_global_anim * 12.0) % 2 == 0) else Color(1.0, 0.88, 0.32, 0.25)
				draw_arc(p.render_pos + shake - Vector2(0, ts * 0.12), ts * 0.48, 0.0, TAU, 24, ring_col, 2.0)

			if p.alive and not p.is_bot and players.size() > 1:
				var tag := p.player_name.left(6)
				var tpos := (p.render_pos + shake + Vector2(-18, -ts * 0.68)).round()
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
		draw_string(_font, pos + Vector2(-59, 1), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 10, shadow)
		draw_string(_font, pos + Vector2(-60, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 10, col)
