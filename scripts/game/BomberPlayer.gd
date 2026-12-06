class_name BomberPlayer
extends RefCounted

const BASE_SPEED: float = 96.0
const SPEED_STEP: float = 13.0
const MAX_SPEED_LEVEL: int = 6
const MAX_BOMBS_CAP: int = 8
const MAX_FIRE_CAP: int = 8
const HITBOX_HALF: float = 11.0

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

# Gameplay stats
var max_bombs: int = 1
var active_bombs: int = 0
var fire_range: int = 2
var speed_level: int = 1
var can_kick: bool = false
var shield_timer: float = 0.0

# Skull curse
var curse: int = GameConfig.CurseType.NONE
var curse_timer: float = 0.0
var curse_transfer_cd: float = 0.0

# Bombs the player is currently overlapping after placing them
var pass_through_bombs: Array[int] = []

# Persistent match/arcade tracking
var wins: int = 0
var score: int = 0
var lives: int = 3

# Network / input state
var input_dir: Vector2i = Vector2i.ZERO
var want_bomb: bool = false
var last_bomb_seq: int = 0


func reset_for_round(spawn_cell: Vector2i, keep_arcade_stats: bool = false) -> void:
	pos = GameConfig.grid_to_world(spawn_cell)
	render_pos = pos
	facing = 0
	moving = false
	anim_timer = 0.0
	alive = true
	death_timer = 0.0
	victory_pose = false
	spawn_invuln = 0.4
	active_bombs = 0
	pass_through_bombs.clear()
	curse = GameConfig.CurseType.NONE
	curse_timer = 0.0
	curse_transfer_cd = 0.0
	input_dir = Vector2i.ZERO
	want_bomb = false
	if not keep_arcade_stats:
		max_bombs = 1
		fire_range = 2
		speed_level = 1
		can_kick = false
		shield_timer = 0.0


func get_move_speed() -> float:
	if curse == GameConfig.CurseType.SLOW:
		return 56.0
	if curse == GameConfig.CurseType.HYPER_SPEED:
		return 196.0
	return BASE_SPEED + float(speed_level - 1) * SPEED_STEP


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
	if shield_timer > 0.0:
		shield_timer = maxf(0.0, shield_timer - delta)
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
	return [
		slot,
		int(round(pos.x)),
		int(round(pos.y)),
		facing,
		1 if moving else 0,
		1 if alive else 0,
		int(round(death_timer * 20.0)),
		1 if victory_pose else 0,
		max_bombs,
		fire_range,
		speed_level,
		1 if can_kick else 0,
		int(round(shield_timer * 10.0)),
		curse,
		wins,
	]


func apply_net_array(a: Array) -> void:
	if a.size() < 15:
		return
	var target := Vector2(float(a[1]), float(a[2]))
	if pos.distance_to(target) > 64.0:
		pos = target
		render_pos = target
	else:
		pos = target
	facing = int(a[3])
	moving = int(a[4]) != 0
	alive = int(a[5]) != 0
	death_timer = float(a[6]) / 20.0
	victory_pose = int(a[7]) != 0
	max_bombs = int(a[8])
	fire_range = int(a[9])
	speed_level = int(a[10])
	can_kick = int(a[11]) != 0
	shield_timer = float(a[12]) / 10.0
	curse = int(a[13])
	wins = int(a[14])
