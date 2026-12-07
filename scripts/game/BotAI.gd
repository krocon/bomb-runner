class_name BotAI
extends RefCounted

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

var _think_timers: Dictionary = {}  # slot -> float
var _cached_dir: Dictionary = {}    # slot -> Vector2i
var _bomb_cd: Dictionary = {}       # slot -> float


func reset() -> void:
	_think_timers.clear()
	_cached_dir.clear()
	_bomb_cd.clear()


func compute_input(player: BomberPlayer, arena, difficulty: int, delta: float) -> Dictionary:
	var slot := player.slot
	var bcd: float = float(_bomb_cd.get(slot, 0.0))
	if bcd > 0.0:
		_bomb_cd[slot] = maxf(0.0, bcd - delta)

	var think_interval := 0.14 if difficulty == GameConfig.BotDifficulty.EASY else (0.08 if difficulty == GameConfig.BotDifficulty.NORMAL else 0.04)
	var t: float = float(_think_timers.get(slot, 0.0)) - delta
	if t > 0.0:
		_think_timers[slot] = t
		return {"dir": _cached_dir.get(slot, Vector2i.ZERO), "bomb": false}

	_think_timers[slot] = think_interval

	var danger := _build_danger_grid(arena)
	var cell := player.get_grid_cell()
	var want_bomb := false
	var move_dir := Vector2i.ZERO

	# 1. SURVIVAL FIRST: if standing in danger, BFS to nearest safe tile!
	if _is_danger(danger, cell):
		move_dir = _bfs_first_step(cell, arena, danger, func(c: Vector2i) -> bool:
			return not _is_danger(danger, c), true)
		_cached_dir[slot] = move_dir
		return {"dir": move_dir, "bomb": false}

	# 2. OPPORTUNISTIC KILL OR BLOCK CLEAR: check if planting a bomb RIGHT HERE is great & safe
	var can_plant: bool = player.active_bombs < player.max_bombs and arena.get_bomb_at(cell) == null and float(_bomb_cd.get(slot, 0.0)) <= 0.0
	if can_plant and _has_good_bomb_target(player, cell, arena):
		if _can_escape_after_bomb(cell, player.get_effective_fire_range(), arena, danger):
			# Easy bots occasionally hesitate
			var plant_chance := 0.55 if difficulty == GameConfig.BotDifficulty.EASY else (0.85 if difficulty == GameConfig.BotDifficulty.NORMAL else 0.98)
			if randf() < plant_chance:
				want_bomb = true
				_bomb_cd[slot] = 0.75 if difficulty == GameConfig.BotDifficulty.EASY else 0.45
				# Immediately start moving toward escape!
				var sim_danger := danger.duplicate()
				_mark_bomb_blast(sim_danger, cell, player.get_effective_fire_range(), arena)
				move_dir = _bfs_first_step(cell, arena, sim_danger, func(c: Vector2i) -> bool:
					return not _is_danger(sim_danger, c), true)
				_cached_dir[slot] = move_dir
				return {"dir": move_dir, "bomb": want_bomb}

	# 3. COLLECT NEARBY BENEFICIAL POWER-UPS (safely!)
	move_dir = _bfs_first_step(cell, arena, danger, func(c: Vector2i) -> bool:
		var pu = arena.powerups.get(c, null)
		return pu != null and int(pu.get("type", 0)) != GameConfig.PowerUpType.SKULL, false, 7)
	if move_dir != Vector2i.ZERO:
		_cached_dir[slot] = move_dir
		return {"dir": move_dir, "bomb": false}

	# 4. HUNT OPPONENT OR APPROACH SOFT BLOCKS (along safe tiles only!)
	var target_dir := _bfs_first_step(cell, arena, danger, func(c: Vector2i) -> bool:
		if c == cell:
			return false
		return _has_good_bomb_target(player, c, arena), false, 14)

	if target_dir != Vector2i.ZERO:
		move_dir = target_dir
	else:
		# Move toward arena center (safe from sudden death perimeter)
		var center := Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)
		var best_dist := 999
		for d in DIRS:
			var nc := cell + d
			if _is_walkable_for_bot(nc, arena, false) and not _is_danger(danger, nc):
				var dist := absi(nc.x - center.x) + absi(nc.y - center.y)
				if dist < best_dist:
					best_dist = dist
					move_dir = d

	# Align smoothly when turning corners
	_cached_dir[slot] = move_dir
	return {"dir": move_dir, "bomb": want_bomb}


func _build_danger_grid(arena) -> Dictionary:
	var danger: Dictionary = {}  # Vector2i -> true
	# Active explosions
	for cell in arena.active_flames.keys():
		danger[cell] = true
	# All active bombs & their blast rays
	for b in arena.bombs:
		_mark_bomb_blast(danger, b["cell"], int(b["range"]), arena)
		# Also mark path of kicked sliding bombs
		var sdir: Vector2i = b.get("slide_dir", Vector2i.ZERO)
		if sdir != Vector2i.ZERO:
			var c: Vector2i = b["cell"]
			for _i in range(5):
				c += sdir
				if not arena.is_tile_walkable(c):
					break
				danger[c] = true
	# Next 3 upcoming sudden-death cells
	if arena.hurry_up_active:
		for c in arena.get_upcoming_sudden_death_cells(3):
			danger[c] = true
	return danger


func _mark_bomb_blast(danger: Dictionary, origin: Vector2i, blast_range: int, arena) -> void:
	danger[origin] = true
	for d in DIRS:
		for step in range(1, blast_range + 1):
			var c := origin + d * step
			if not GameConfig.is_inside_playable(c):
				break
			var t: int = arena.get_tile(c)
			if t == GameConfig.TileType.HARD_WALL or t == GameConfig.TileType.PILLAR or t == GameConfig.TileType.SUDDEN_DEATH:
				break
			danger[c] = true
			if t == GameConfig.TileType.SOFT_BLOCK:
				break


func _is_danger(danger: Dictionary, cell: Vector2i) -> bool:
	return danger.has(cell)


func _has_good_bomb_target(player: BomberPlayer, cell: Vector2i, arena) -> bool:
	var rng := player.get_effective_fire_range()
	# Check if any opponent is in blast line of sight
	for other in arena.players:
		if other.slot == player.slot or not other.alive:
			continue
		var oc: Vector2i = other.get_grid_cell()
		if oc == cell:
			return true
		if oc.x == cell.x and absi(oc.y - cell.y) <= rng:
			if _clear_line(cell, oc, arena):
				return true
		if oc.y == cell.y and absi(oc.x - cell.x) <= rng:
			if _clear_line(cell, oc, arena):
				return true
	# Check if any adjacent tile is a soft block
	for d in DIRS:
		if arena.get_tile(cell + d) == GameConfig.TileType.SOFT_BLOCK:
			return true
	return false


func _clear_line(a: Vector2i, b: Vector2i, arena) -> bool:
	var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var cur := a + step
	while cur != b:
		if arena.get_tile(cur) != GameConfig.TileType.EMPTY:
			return false
		cur += step
	return true


func _can_escape_after_bomb(bomb_cell: Vector2i, blast_range: int, arena, existing_danger: Dictionary) -> bool:
	var sim_danger := existing_danger.duplicate()
	_mark_bomb_blast(sim_danger, bomb_cell, blast_range, arena)
	# BFS up to depth 5 to see if a safe cell exists
	var queue: Array = [[bomb_cell, 0]]
	var visited: Dictionary = {bomb_cell: true}
	while not queue.is_empty():
		var item: Array = queue.pop_front()
		var cur: Vector2i = item[0]
		var dist: int = item[1]
		if cur != bomb_cell and not _is_danger(sim_danger, cur):
			return true
		if dist >= 5:
			continue
		for d in DIRS:
			var nc := cur + d
			if visited.has(nc):
				continue
			if _is_walkable_for_bot(nc, arena, false) and not arena.is_cell_flaming(nc):
				visited[nc] = true
				queue.append([nc, dist + 1])
	return false


func _is_walkable_for_bot(cell: Vector2i, arena, allow_bomb_tile: bool) -> bool:
	if not arena.is_tile_walkable(cell):
		return false
	if not allow_bomb_tile and arena.get_bomb_at(cell) != null:
		return false
	return true


func _bfs_first_step(start: Vector2i, arena, danger: Dictionary, goal_fn: Callable, allow_through_danger: bool, max_depth: int = 12) -> Vector2i:
	var queue: Array = []
	var visited: Dictionary = {start: true}
	var shuffled_dirs: Array[Vector2i] = DIRS.duplicate()
	shuffled_dirs.shuffle()

	for d: Vector2i in shuffled_dirs:
		var nc: Vector2i = start + d
		if not _is_walkable_for_bot(nc, arena, false):
			continue
		if arena.is_cell_flaming(nc):
			continue
		if not allow_through_danger and _is_danger(danger, nc):
			continue
		if goal_fn.call(nc):
			return d
		visited[nc] = true
		queue.append([nc, d, 1])

	while not queue.is_empty():
		var item: Array = queue.pop_front()
		var cur: Vector2i = item[0]
		var first_dir: Vector2i = item[1]
		var dist: int = item[2]
		if dist >= max_depth:
			continue
		for d in DIRS:
			var nc := cur + d
			if visited.has(nc):
				continue
			if not _is_walkable_for_bot(nc, arena, false):
				continue
			if arena.is_cell_flaming(nc):
				continue
			if not allow_through_danger and _is_danger(danger, nc):
				continue
			if goal_fn.call(nc):
				return first_dir
			visited[nc] = true
			queue.append([nc, first_dir, dist + 1])

	return Vector2i.ZERO
