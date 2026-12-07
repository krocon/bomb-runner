class_name WorldBoss
extends RefCounted

# Authentic 1992 Dyna Blaster World Bosses:
# 0 = ARION (Worlds 1 & 3): Blue dragon-serpent, phases over bombs, speeds up when hurt
# 1 = BUBBLES (Worlds 2 & 5): Blue armored crab, spawns Minvo/Ballom minions & charges
# 2 = WARP MAN (Worlds 4 & 6): Blue cyclops, teleports around arena & summons helpers
# 3 = BLACK BOMBERMAN (Worlds 7 & 8): Caped rival who actively lays high-range bombs!

var kind: int = 0
var world_num: int = 1
var boss_name: String = "ARION"
var pos: Vector2 = Vector2.ZERO
var render_pos: Vector2 = Vector2.ZERO
var dir: Vector2i = Vector2i.LEFT

var hp: int = 4
var max_hp: int = 4
var alive: bool = true
var hurt_timer: float = 0.0
var anim_timer: float = 0.0
var action_timer: float = 3.0
var turn_cooldown: float = 0.0


func init_boss(w_num: int) -> void:
	world_num = clampi(w_num, 1, GameConfig.TOTAL_WORLDS)
	kind = GameConfig.WORLD_BOSS_KINDS[world_num - 1]
	boss_name = GameConfig.BOSS_NAMES[kind]
	max_hp = 4 + (world_num / 2)  # Scales from 4 HP (W1) up to 8 HP (W8 Black Bomberman!)
	hp = max_hp
	alive = true
	hurt_timer = 0.0
	anim_timer = 0.0
	action_timer = 3.2
	turn_cooldown = 0.0
	var center_cell := Vector2i(GameConfig.grid_w / 2, GameConfig.grid_h / 2)
	if center_cell.x % 2 == 0:
		center_cell.x += 1
	if center_cell.y % 2 == 0:
		center_cell.y += 1
	pos = GameConfig.grid_to_world(center_cell)
	render_pos = pos
	dir = Vector2i.LEFT


func get_grid_cell() -> Vector2i:
	return GameConfig.world_to_grid(pos)


func get_speed() -> float:
	var scale := float(GameConfig.tile_size) / 32.0
	var enraged := hp <= max_hp / 2
	var base := 72.0
	match kind:
		0:  # Arion speeds up significantly when angry!
			base = 112.0 if enraged else 78.0
		1:  # Bubbles
			base = 96.0 if enraged else 66.0
		2:  # Warp Man
			base = 88.0 if enraged else 68.0
		3:  # Black Bomberman
			base = 118.0 if enraged else 96.0
	return base * scale


func take_hit() -> bool:
	if not alive or hurt_timer > 0.0:
		return false
	hp -= 1
	hurt_timer = 1.15
	if hp <= 0:
		hp = 0
		alive = false
	return true


func update_boss(delta: float, arena) -> void:
	if not alive:
		return
	anim_timer += delta
	if hurt_timer > 0.0:
		hurt_timer = maxf(0.0, hurt_timer - delta)
	turn_cooldown = maxf(0.0, turn_cooldown - delta)
	action_timer -= delta

	# Special Boss Abilities
	if action_timer <= 0.0:
		match kind:
			0:  # Arion burst dash
				action_timer = 3.5
			1:  # Bubbles spawns a minion if fewer than 3 active
				action_timer = 5.5
				if arena.count_alive_enemies() < 3:
					arena.spawn_boss_minion(get_grid_cell(), ArcadeEnemy.EnemyKind.MINVO if world_num >= 5 else ArcadeEnemy.EnemyKind.BALLOM)
			2:  # Warp Man teleports to a random open cell away from players!
				action_timer = 4.2
				var target_cell: Vector2i = arena.pick_boss_warp_cell()
				pos = GameConfig.grid_to_world(target_cell)
				render_pos = pos
				arena.emit_boss_popup(pos, "WARP!", Color(0.62, 0.72, 1.0))
				if arena.count_alive_enemies() < 2:
					arena.spawn_boss_minion(target_cell, ArcadeEnemy.EnemyKind.ONIL)
			3:  # Black Bomberman drops high-range bombs!
				action_timer = 2.0 if hp <= max_hp / 2 else 2.8
				arena.boss_place_bomb(get_grid_cell(), 4 if world_num >= 8 else 3)

	# Movement across arena
	var cell := get_grid_cell()
	var center := GameConfig.grid_to_world(cell)
	var dist_to_center := pos.distance_to(center)
	var next_cell := cell + dir
	var blocked := not _can_enter(next_cell, arena)

	if blocked or (dist_to_center < 3.5 and turn_cooldown <= 0.0):
		if dist_to_center < 4.5:
			pos = center
		var chosen := _choose_direction(cell, arena, blocked)
		if chosen != Vector2i.ZERO:
			dir = chosen
			turn_cooldown = 0.20
		else:
			render_pos = pos
			return

	var step := get_speed() * delta
	var lead := float(GameConfig.tile_size) * 0.42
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
	if t != GameConfig.TileType.EMPTY:
		return false
	# Arion (0) can phase right over bombs just like original 1992 Dyna Blaster!
	if kind != 0 and arena.get_bomb_at(cell) != null:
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

	# Avoid walking straight into active fire
	var safe: Array[Vector2i] = []
	for d in valid:
		if not arena.is_cell_flaming(cell + d):
			safe.append(d)
	if not safe.is_empty():
		valid = safe

	var player = arena.get_nearest_alive_player(pos)
	if player != null and randf() < 0.72:
		var pc: Vector2i = player.get_grid_cell()
		var best_d := valid[0]
		var best_dist := 9999
		for d in valid:
			var nc := cell + d
			var dist := absi(nc.x - pc.x) + absi(nc.y - pc.y)
			if dist < best_dist:
				best_dist = dist
				best_d = d
		return best_d

	if not force_change and valid.has(dir) and randf() < 0.6:
		return dir
	return valid[randi() % valid.size()]


func to_net_array() -> Array:
	return [
		kind,
		world_num,
		int(round(pos.x)),
		int(round(pos.y)),
		hp,
		max_hp,
		1 if alive else 0,
		int(round(hurt_timer * 20.0)),
	]


func apply_net_array(a: Array) -> void:
	if a.size() < 8:
		return
	kind = int(a[0])
	world_num = int(a[1])
	boss_name = GameConfig.BOSS_NAMES[clampi(kind, 0, 3)]
	var target := Vector2(float(a[2]), float(a[3]))
	if pos.distance_to(target) > 64.0:
		pos = target
		render_pos = target
	else:
		pos = target
	hp = int(a[4])
	max_hp = int(a[5])
	alive = int(a[6]) != 0
	hurt_timer = float(a[7]) / 20.0
