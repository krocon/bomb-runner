extends Node

const PLAYER_COUNT: int = 4
const STAGES_PER_WORLD: int = 9  # 8 regular stages + stage 9 Boss fight (8x9 = 72 stages!)
const TOTAL_WORLDS: int = 8

enum GameMode {
	ARCADE = 0,
	LOCAL_BATTLE = 1,
	NET_BATTLE = 2,
	NET_COOP = 3,
}

enum ArenaSize {
	CLASSIC_15X13 = 0,  # Authentic 1992 Dyna Blaster single-screen arena (15x13, 32px tiles)
	LARGE_19X15 = 1,    # Spacious 4-player arena (19x15, 24px tiles)
}

enum TileType {
	EMPTY = 0,
	HARD_WALL = 1,
	PILLAR = 2,
	SOFT_BLOCK = 3,
	SUDDEN_DEATH = 4,
}

enum PowerUpType {
	BOMB_UP = 0,
	FIRE_UP = 1,
	FULL_FIRE = 2,
	SPEED_UP = 3,
	KICK = 4,
	VEST = 5,         # 1992 Manual: Jacke (Explosion immunity!)
	SKULL = 6,        # Classic Battle Skull curses
	REMOTE = 7,       # 1992 Manual: Fernbedienung (Manual detonate!)
	BOMB_PASS = 8,    # 1992 Manual: Bombe mit Markierung (Walk through bombs!)
	WALL_PASS = 9,    # 1992 Manual: Wand mit Markierung (Walk through soft blocks!)
	EXTRA_LIFE = 10,  # 1992 Manual: Spielfigur (1-UP!)
}

enum CurseType {
	NONE = 0,
	SLOW = 1,
	HYPER_SPEED = 2,
	DIARRHEA = 3,
	SHORT_FLAME = 4,
	REVERSE = 5,
}

enum BotDifficulty {
	EASY = 0,
	NORMAL = 1,
	HARD = 2,
}

# Active grid geometry (updated dynamically via apply_arena_size)
var grid_w: int = 15
var grid_h: int = 13
var tile_size: int = 32
var arena_origin: Vector2 = Vector2(80.0, 56.0)

const PLAYER_COLORS: Array[Color] = [
	Color(0.95, 0.96, 1.0),    # White
	Color(0.75, 0.72, 0.88),   # Black/Gold
	Color(1.0, 0.36, 0.36),    # Red
	Color(0.32, 0.76, 1.0),    # Blue
]

const PLAYER_DEFAULT_NAMES: Array[String] = [
	"WHITE",
	"BLACK",
	"RED",
	"BLUE",
]

# All 8 Original 1992 Dyna Blaster Worlds!
const THEME_NAMES: Array[String] = [
	"wall",
	"mountains",
	"river",
	"forest",
	"lava",
	"castle1",
	"castle2",
	"final",
]

const THEME_LABELS: Dictionary = {
	"wall": "W1: THE WALL",
	"mountains": "W2: ROCK MOUNTAINS",
	"river": "W3: RIVER",
	"forest": "W4: FOREST",
	"lava": "W5: LAVA CAVE",
	"castle1": "W6: CASTLE PART I",
	"castle2": "W7: CASTLE PART II",
	"final": "W8: FINAL CHAMBER",
}

# Authentic Boss mapping per World (0=Arion, 1=Bubbles, 2=Warp Man, 3=Black Bomberman)
const WORLD_BOSS_KINDS: Array[int] = [0, 1, 0, 2, 1, 2, 3, 3]
const BOSS_NAMES: Array[String] = [
	"ARION",
	"BUBBLES",
	"WARP MAN",
	"BLACK BOMBERMAN",
]

const SETTINGS_PATH: String = "user://settings.cfg"

# Persistent user settings
var player_name: String = "BOMBER"
var crt_enabled: bool = true
var muted: bool = false
var music_volume: float = 0.75
var sfx_volume: float = 0.85
var last_ip: String = "127.0.0.1"
var last_port: int = 7777
var high_score: int = 0

# Active match configuration
var match_config: Dictionary = {}

signal crt_toggled(enabled: bool)


func _ready() -> void:
	_load_settings()
	apply_arena_size(ArenaSize.CLASSIC_15X13)
	reset_default_local_battle()


func apply_arena_size(size_id: int) -> void:
	if size_id == ArenaSize.LARGE_19X15:
		grid_w = 19
		grid_h = 15
		tile_size = 24
		arena_origin = Vector2(92.0, 84.0)
	else:
		grid_w = 15
		grid_h = 13
		tile_size = 32
		arena_origin = Vector2(80.0, 56.0)


func get_spawn_tiles() -> Array[Vector2i]:
	return [
		Vector2i(1, 1),
		Vector2i(grid_w - 2, grid_h - 2),
		Vector2i(grid_w - 2, 1),
		Vector2i(1, grid_h - 2),
	]


func get_world_theme(world_num: int) -> String:
	var idx := clampi(world_num - 1, 0, THEME_NAMES.size() - 1)
	return THEME_NAMES[idx]


func reset_default_local_battle() -> void:
	match_config = {
		"mode": GameMode.LOCAL_BATTLE,
		"theme": "wall",
		"arena_size": ArenaSize.CLASSIC_15X13,
		"wins_needed": 3,
		"round_time": 120,
		"skulls_enabled": true,
		"friendly_fire": true,
		"bot_difficulty": BotDifficulty.NORMAL,
		"start_world": 1,
		"start_stage": 1,
		"slots": [
			{"slot": 0, "type": "human", "name": player_name, "peer_id": 1, "ready": true, "control": 0},
			{"slot": 1, "type": "bot", "name": "BOT BLACK", "peer_id": 0, "ready": true, "control": -1},
			{"slot": 2, "type": "bot", "name": "BOT RED", "peer_id": 0, "ready": true, "control": -1},
			{"slot": 3, "type": "bot", "name": "BOT BLUE", "peer_id": 0, "ready": true, "control": -1},
		],
	}


func setup_arcade_config(world_num: int = 1, stage_in_world: int = 1, arena_sz: int = ArenaSize.CLASSIC_15X13) -> void:
	match_config = {
		"mode": GameMode.ARCADE,
		"theme": get_world_theme(world_num),
		"arena_size": arena_sz,
		"wins_needed": 1,
		"round_time": 180,
		"skulls_enabled": false,
		"friendly_fire": false,
		"bot_difficulty": BotDifficulty.NORMAL,
		"start_world": clampi(world_num, 1, TOTAL_WORLDS),
		"start_stage": clampi(stage_in_world, 1, STAGES_PER_WORLD),
		"slots": [
			{"slot": 0, "type": "human", "name": player_name, "peer_id": 1, "ready": true, "control": 0},
			{"slot": 1, "type": "off", "name": "", "peer_id": 0, "ready": false, "control": -1},
			{"slot": 2, "type": "off", "name": "", "peer_id": 0, "ready": false, "control": -1},
			{"slot": 3, "type": "off", "name": "", "peer_id": 0, "ready": false, "control": -1},
		],
	}


func grid_to_world(cell: Vector2i) -> Vector2:
	return arena_origin + Vector2(cell.x * tile_size + tile_size * 0.5, cell.y * tile_size + tile_size * 0.5)


func world_to_grid(pos: Vector2) -> Vector2i:
	var local: Vector2 = pos - arena_origin
	return Vector2i(int(floor(local.x / tile_size)), int(floor(local.y / tile_size)))


func is_inside_playable(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.x <= grid_w - 2 and cell.y >= 1 and cell.y <= grid_h - 2


func set_crt(enabled: bool) -> void:
	crt_enabled = enabled
	save_settings()
	crt_toggled.emit(crt_enabled)


func update_high_score(score: int) -> void:
	if score > high_score:
		high_score = score
		save_settings()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		player_name = str(cfg.get_value("user", "player_name", "BOMBER")).strip_edges().to_upper().left(10)
		if player_name.is_empty():
			player_name = "BOMBER"
		crt_enabled = bool(cfg.get_value("video", "crt_enabled", true))
		muted = bool(cfg.get_value("audio", "muted", false))
		music_volume = clampf(float(cfg.get_value("audio", "music_volume", 0.75)), 0.0, 1.0)
		sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.85)), 0.0, 1.0)
		last_ip = str(cfg.get_value("network", "last_ip", "127.0.0.1"))
		last_port = int(cfg.get_value("network", "last_port", 7777))
		high_score = int(cfg.get_value("arcade", "high_score", 0))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("user", "player_name", player_name)
	cfg.set_value("video", "crt_enabled", crt_enabled)
	cfg.set_value("audio", "muted", muted)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("network", "last_ip", last_ip)
	cfg.set_value("network", "last_port", last_port)
	cfg.set_value("arcade", "high_score", high_score)
	cfg.save(SETTINGS_PATH)


func make_retro_panel(bg: Color = Color(0.11, 0.12, 0.19, 0.96), border: Color = Color(0.86, 0.66, 0.24)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func style_retro_button(btn: Button, accent: Color = Color(0.92, 0.68, 0.22)) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.16, 0.18, 0.28)
	normal.border_color = Color(0.46, 0.50, 0.64)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(2)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5

	var hover := normal.duplicate()
	hover.bg_color = Color(0.24, 0.27, 0.40)
	hover.border_color = accent

	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.10, 0.12, 0.20)
	pressed.border_color = Color(1.0, 0.92, 0.55)

	var disabled := normal.duplicate()
	disabled.bg_color = Color(0.10, 0.10, 0.14)
	disabled.border_color = Color(0.24, 0.26, 0.32)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_color_override("font_color", Color(0.96, 0.96, 0.98))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.45))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.45))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.80, 0.25))
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.46, 0.52))
	btn.add_theme_font_size_override("font_size", 13)
