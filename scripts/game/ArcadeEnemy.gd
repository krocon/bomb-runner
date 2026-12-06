class_name ArcadeEnemy
extends RefCounted

enum EnemyKind {
	VALCOM = 0,  # Orange balloon: slow wanderer
	ONEAL = 1,   # Teal onion: chases in line of sight
	PASS = 2,    # Purple stalker: fast & smart hunter
}

const SPEEDS: Array[float] = [56.0, 76.0, 102.0]
const SCORE_VALUES: Array[int] = [100, 200, 400]

var id: int = 0
var kind: int = EnemyKind.VALCOM
var pos: Vector2 = Vector2.ZERO
var dir: Vector2i = Vector2i.RIGHT
var alive: bool = true
var death_timer: float = 0.0
var anim_timer: float = 0.0
var turn_cooldown: float = 0.0


func init_enemy(enemy_id: int, enemy_kind: int, cell: Vector2i) -> void:
	id = enemy_id
	kind = clampi(enemy_kind, 0, 2)
	pos = GameConfig.grid_to_world(cell)
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	dir = dirs[randi() % dirs.size()]
	alive = true
	death_timer = 0.0
	anim_timer = randf() * 2.0
	turn_cooldown = 0.0


func get_speed() -> float:
	return SPEEDS[kind]


func get_score_value() -> int:
	return SCORE_VALUES[kind]


func get_grid_cell() -> Vector2i:
	return GameConfig.world_to_grid(pos)


func update_enemy(delta: float, arena) -> void:
	if not alive:
		death_timer += delta
		return

	anim_timer += delta
	turn_cooldown = maxf(0.0, turn_cooldown - delta)

	var cell := get_grid_cell()
	var center := GameConfig.grid_to_world(cell)
	var dist_to_center := pos.distance_to(center)

	# Decide direction when passing tile center or blocked
	var next_cell := cell + dir
	var blocked: bool = not _can_enter(next_cell, arena)

	if blocked or (dist_to_center < 3.0 and turn_cooldown <= 0.0):
		if dist_to_center < 4.0:
			pos = center
		var chosen := _choose_direction(cell, arena, blocked)
		if chosen != Vector2i.ZERO:
			dir = chosen
			turn_cooldown = 0.22
		else:
			return

	var step := get_speed() * delta
	var target := pos + Vector2(dir.x * step, dir.y * step)
	var target_cell := GameConfig.world_to_grid(target + Vector2(dir.x * 13.0, dir.y * 13.0))
	if _can_enter(target_cell, arena):
		pos = target
		# Keep centered on corridor axis
		if dir.x != 0:
			pos.y = move_toward(pos.y, center.y, step)
		elif dir.y != 0:
			pos.x = move_toward(pos.x, center.x, step)
	else:
		pos = center
		dir = _choose_direction(cell, arena, true)


func _can_enter(cell: Vector2i, arena) -> bool:
	if not arena.is_tile_walkable(cell):
		return false
	if arena.get_bomb_at(cell) != null:
		return false
	return true


func _choose_direction(cell: Vector2i, arena, force_change: bool) -> Vector2i:
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	var valid: Array[Vector2i] = []
	for d in dirs:
		if _can_enter(cell + d, arena):
			valid.append(d)

	if valid.is_empty():
		return Vector2i.ZERO

	# Avoid walking straight into active flames or imminent bombs (for O'Neal and Pass)
	if kind >= EnemyKind.ONEAL:
		var safe_valid: Array[Vector2i] = []
		for d in valid:
			var nc := cell + d
			if not arena.is_cell_flaming(nc):
				safe_valid.append(d)
		if not safe_valid.is_empty():
			valid = safe_valid

	# Target player tracking
	var player = arena.get_primary_alive_player()
	if player != null and kind >= EnemyKind.ONEAL:
		var p_cell: Vector2i = player.get_grid_cell()
		# Line-of-sight chase for O'Neal & Pass
		if p_cell.x == cell.x or p_cell.y == cell.y:
			var chase_dir := Vector2i(signi(p_cell.x - cell.x), signi(p_cell.y - cell.y))
			if valid.has(chase_dir):
				return chase_dir
		# Pass actively closes Manhattan distance at intersections
		if kind == EnemyKind.PASS and randf() < 0.78:
			var best_d := valid[0]
			var best_dist := 9999
			for d in valid:
				var nc := cell + d
				var dist := absi(nc.x - p_cell.x) + absi(nc.y - p_cell.y)
				if dist < best_dist:
					best_dist = dist
					best_d = d
			return best_d

	# Valcom / wandering: prefer continuing straight unless forced or at a 3+ intersection
	if not force_change and valid.has(dir):
		if valid.size() <= 2 or randf() < 0.65:
			return dir

	# Avoid immediate U-turn if other options exist
	var non_reverse: Array[Vector2i] = []
	for d in valid:
		if d != -dir:
			non_reverse.append(d)
	if not non_reverse.is_empty():
		return non_reverse[randi() % non_reverse.size()]
	return valid[randi() % valid.size()]
