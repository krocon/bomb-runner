class_name ArcadeEnemy
extends RefCounted

enum EnemyKind {
	BALLOM = 0,  # Orange balloon: slow wanderer (100 pts)
	ONIL = 1,    # Teal onion: chases in line of sight (200 pts)
	MINVO = 2,   # Pink spiky hopper: brisk hunter (400 pts)
	DORIA = 3,   # Blue ghost slime: passes through soft blocks! (600 pts)
	PASS = 4,    # Purple tiger: fast smart chaser (800 pts)
	PONTAN = 5,  # Golden star: fast wall-passer! (1000 pts)
}

const SPEEDS_32: Array[float] = [54.0, 74.0, 88.0, 62.0, 104.0, 110.0]
const SCORE_VALUES: Array[int] = [100, 200, 400, 600, 800, 1000]

var id: int = 0
var kind: int = EnemyKind.BALLOM
var pos: Vector2 = Vector2.ZERO
var render_pos: Vector2 = Vector2.ZERO
var dir: Vector2i = Vector2i.RIGHT
var alive: bool = true
var death_timer: float = 0.0
var anim_timer: float = 0.0
var turn_cooldown: float = 0.0


func init_enemy(enemy_id: int, enemy_kind: int, cell: Vector2i) -> void:
	id = enemy_id
	kind = clampi(enemy_kind, 0, 5)
	pos = GameConfig.grid_to_world(cell)
	render_pos = pos
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	dir = dirs[randi() % dirs.size()]
	alive = true
	death_timer = 0.0
	anim_timer = randf() * 2.0
	turn_cooldown = 0.0


func can_pass_soft_blocks() -> bool:
	return kind == EnemyKind.DORIA or kind == EnemyKind.PONTAN


func get_speed() -> float:
	return SPEEDS_32[kind] * (float(GameConfig.tile_size) / 32.0)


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
			render_pos = pos
			return

	var step := get_speed() * delta
	var lead := float(GameConfig.tile_size) * 0.41
	var target := pos + Vector2(dir.x * step, dir.y * step)
	var target_cell := GameConfig.world_to_grid(target + Vector2(dir.x * lead, dir.y * lead))
	if _can_enter(target_cell, arena):
		pos = target
		if dir.x != 0:
			pos.y = move_toward(pos.y, center.y, step)
		elif dir.y != 0:
			pos.x = move_toward(pos.x, center.x, step)
	else:
		pos = center
		dir = _choose_direction(cell, arena, true)
	render_pos = pos


func _can_enter(cell: Vector2i, arena) -> bool:
	if not GameConfig.is_inside_playable(cell):
		return false
	var t: int = arena.get_tile(cell)
	if t == GameConfig.TileType.HARD_WALL or t == GameConfig.TileType.PILLAR or t == GameConfig.TileType.SUDDEN_DEATH:
		return false
	if t == GameConfig.TileType.SOFT_BLOCK and not can_pass_soft_blocks():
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

	if kind >= EnemyKind.ONIL:
		var safe_valid: Array[Vector2i] = []
		for d in valid:
			if not arena.is_cell_flaming(cell + d):
				safe_valid.append(d)
		if not safe_valid.is_empty():
			valid = safe_valid

	var player = arena.get_nearest_alive_player(pos)
	if player != null and kind >= EnemyKind.ONIL:
		var p_cell: Vector2i = player.get_grid_cell()
		if p_cell.x == cell.x or p_cell.y == cell.y:
			var chase_dir := Vector2i(signi(p_cell.x - cell.x), signi(p_cell.y - cell.y))
			if valid.has(chase_dir):
				return chase_dir
		if kind >= EnemyKind.MINVO and randf() < (0.55 if kind == EnemyKind.MINVO else 0.78):
			var best_d := valid[0]
			var best_dist := 9999
			for d in valid:
				var nc := cell + d
				var dist := absi(nc.x - p_cell.x) + absi(nc.y - p_cell.y)
				if dist < best_dist:
					best_dist = dist
					best_d = d
			return best_d

	if not force_change and valid.has(dir):
		if valid.size() <= 2 or randf() < 0.65:
			return dir

	var non_reverse: Array[Vector2i] = []
	for d in valid:
		if d != -dir:
			non_reverse.append(d)
	if not non_reverse.is_empty():
		return non_reverse[randi() % non_reverse.size()]
	return valid[randi() % valid.size()]


func to_net_array() -> Array:
	return [id, kind, int(round(pos.x)), int(round(pos.y)), 1 if alive else 0, int(round(death_timer * 20.0))]


func apply_net_array(a: Array) -> void:
	if a.size() < 6:
		return
	id = int(a[0])
	kind = int(a[1])
	var target := Vector2(float(a[2]), float(a[3]))
	if pos.distance_to(target) > 64.0:
		pos = target
		render_pos = target
	else:
		pos = target
	alive = int(a[4]) != 0
	death_timer = float(a[5]) / 20.0
