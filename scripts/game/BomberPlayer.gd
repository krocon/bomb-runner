class_name BomberPlayer
extends RefCounted

const BASE_SPEED_32: float = 96.0
const SPEED_STEP_32: float = 13.0
const MAX_SPEED_LEVEL: int = 6
const MAX_BOMBS_CAP: int = 8
const MAX_FIRE_CAP: int = 8

var slot: int = 0
var player_name: String = "BOMBER"
var is_bot: bool = false
var peer_id: int = 1
var control_scheme: int = 0  # 0 = WASD+Space, 1 = Arrows+Enter, 2 = Both (solo/net)

var pos: Vector2 = Vector2.ZERO
var render_pos: Vector2 = Vector2.ZERO
var facing: int = 0  # 0=Down, 1=Up, 2=Left, 3=Right
var moving: bool = false
var anim_timer: float = 0.0

var alive: bool = true
var death_timer: float = 0.0
var victory_pose: bool = false
var spawn_invuln: float = 0.0

# Gameplay stats (Full 1992 Dyna Blaster Manual!)
var max_bombs: int = 1
var active_bombs: int = 0
var fire_range: int = 2
var speed_level: int = 1
var can_kick: bool = false
var has_remote: bool = false      # Fernbedienung: manual bomb detonation
var has_bomb_pass: bool = false   # Bombe mit Markierung: walk over bombs
var has_wall_pass: bool = false   # Wand mit Markierung: walk through soft blocks
var vest_timer: float = 0.0       # Jacke: full explosion immunity

# Skull curse
var curse: int = GameConfig.CurseType.NONE
var curse_timer: float = 0.0
var curse_transfer_cd: float = 0.0

# Bombs the player is currently overlapping after placing them
var pass_through_bombs: Array[int] = []

# Persistent match/campaign tracking
var wins: int = 0
var score: int = 0
var lives: int = 3

# Network / input state
var input_dir: Vector2i = Vector2i.ZERO
var want_bomb: bool = false
var want_detonate: bool = false
var last_bomb_seq: int = 0
var last_det_seq: int = 0


func reset_for_round(spawn_cell: Vector2i, keep_campaign_stats: bool = false) -> void:
	pos = GameConfig.grid_to_world(spawn_cell)
	render_pos = pos
	facing = 0
	moving = false
	anim_timer = 0.0
	alive = true
	death_timer = 0.0
	victory_pose = false
	spawn_invuln = 0.5
	active_bombs = 0
	pass_through_bombs.clear()
	curse = GameConfig.CurseType.NONE
	curse_timer = 0.0
	curse_transfer_cd = 0.0
	input_dir = Vector2i.ZERO
	want_bomb = false
	want_detonate = false
	if not keep_campaign_stats:
		max_bombs = 1
		fire_range = 2
		speed_level = 1
		can_kick = false
		has_remote = false
		has_bomb_pass = false
		has_wall_pass = false
		vest_timer = 0.0


func get_tile_scale() -> float:
	return float(GameConfig.tile_size) / 32.0


func get_hitbox_half() -> float:
	return 11.0 * get_tile_scale()


func get_move_speed() -> float:
	var scale := get_tile_scale()
	if curse == GameConfig.CurseType.SLOW:
		return 56.0 * scale
	if curse == GameConfig.CurseType.HYPER_SPEED:
		return 196.0 * scale
	return (BASE_SPEED_32 + float(speed_level - 1) * SPEED_STEP_32) * scale


func get_effective_fire_range() -> int:
	if curse == GameConfig.CurseType.SHORT_FLAME:
		return 1
	return fire_range


func get_grid_cell() -> Vector2i:
	return GameConfig.world_to_grid(pos)


func apply_curse(new_curse: int, duration: float = 9.0) -> void:
	curse = new_curse
	curse_timer = duration
	curse_transfer_cd = 0.75


func tick_timers(delta: float) -> void:
	if spawn_invuln > 0.0:
		spawn_invuln = maxf(0.0, spawn_invuln - delta)
	if vest_timer > 0.0:
		vest_timer = maxf(0.0, vest_timer - delta)
	if curse_transfer_cd > 0.0:
		curse_transfer_cd = maxf(0.0, curse_transfer_cd - delta)
	if curse != GameConfig.CurseType.NONE:
		curse_timer -= delta
		if curse_timer <= 0.0:
			curse = GameConfig.CurseType.NONE
			curse_timer = 0.0
	if not alive:
		death_timer += delta
	elif moving or victory_pose:
		anim_timer += delta
	else:
		anim_timer = 0.0


func to_net_array() -> Array:
	var flags := 0
	if moving:
		flags |= 1
	if alive:
		flags |= 2
	if victory_pose:
		flags |= 4
	if can_kick:
		flags |= 8
	if has_remote:
		flags |= 16
	if has_bomb_pass:
		flags |= 32
	if has_wall_pass:
		flags |= 64
	return [
		slot,
		int(round(pos.x)),
		int(round(pos.y)),
		facing,
		flags,
		int(round(death_timer * 20.0)),
		max_bombs,
		fire_range,
		speed_level,
		int(round(vest_timer * 10.0)),
		curse,
		wins,
		lives,
		score,
	]


func apply_net_array(a: Array) -> void:
	if a.size() < 14:
		return
	var target := Vector2(float(a[1]), float(a[2]))
	if pos.distance_to(target) > 64.0:
		pos = target
		render_pos = target
	else:
		pos = target
	facing = int(a[3])
	var flags: int = int(a[4])
	moving = (flags & 1) != 0
	alive = (flags & 2) != 0
	victory_pose = (flags & 4) != 0
	can_kick = (flags & 8) != 0
	has_remote = (flags & 16) != 0
	has_bomb_pass = (flags & 32) != 0
	has_wall_pass = (flags & 64) != 0
	death_timer = float(a[5]) / 20.0
	max_bombs = int(a[6])
	fire_range = int(a[7])
	speed_level = int(a[8])
	vest_timer = float(a[9]) / 10.0
	curse = int(a[10])
	wins = int(a[11])
	lives = int(a[12])
	score = int(a[13])
