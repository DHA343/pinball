class_name EnemyCrowd
extends Node
## 近接する敵同士の分離移動量を算出し、出口がある場合は出口に近い個体の通行を優先する。

@export_range(0.0, 96.0, 3.0, "suffix:px") var avoidance_gap: float = 24.0
@export_range(0.0, 600.0, 15.0, "suffix:px/s") var separation_speed: float = 105.0
@export_range(0.0, 1.0, 0.05) var stiffness: float = 0.8
@export_range(0.0, 1800.0, 30.0, "suffix:px/s") var max_correction_speed: float = 450.0

var _grid: Dictionary[Vector2i, Array] = {}


func calculate(
	enemies: Array[Enemy],
	delta: float,
	goal: Vector2,
	has_goal: bool = true,
) -> void:
	_grid.clear()
	var active_enemies: Array[Enemy] = []
	var largest_radius := 1.0
	for enemy: Enemy in enemies:
		if not is_instance_valid(enemy) or not enemy.is_active:
			continue
		enemy.set_crowd_motion(Vector2.ZERO)
		active_enemies.append(enemy)
		largest_radius = maxf(largest_radius, enemy.radius)
	if delta <= 0.0 or active_enemies.size() <= 1:
		return

	var cell_size := largest_radius * 2.0 + avoidance_gap
	for index in active_enemies.size():
		var cell := _cell(active_enemies[index].center_position, cell_size)
		if not _grid.has(cell):
			_grid[cell] = []
		_grid[cell].append(index)

	for index in active_enemies.size():
		var cell := _cell(active_enemies[index].center_position, cell_size)
		for x in range(cell.x - 1, cell.x + 2):
			for y in range(cell.y - 1, cell.y + 2):
				for other: int in _grid.get(Vector2i(x, y), []):
					if other > index:
						_separate(
							active_enemies[index],
							active_enemies[other],
							index,
							other,
							delta,
							goal,
							has_goal,
						)

	var max_step := max_correction_speed * delta
	for enemy: Enemy in active_enemies:
		enemy.set_crowd_motion(enemy.get_crowd_motion().limit_length(max_step))


func _separate(
	a: Enemy,
	b: Enemy,
	index_a: int,
	index_b: int,
	delta: float,
	goal: Vector2,
	has_goal: bool,
) -> void:
	var offset := b.center_position - a.center_position
	var distance := offset.length()
	var minimum := a.radius + b.radius
	var avoid := minimum + avoidance_gap
	if distance >= avoid:
		return
	var normal := (
		offset / distance
		if distance > 0.0001
		else Vector2.RIGHT.rotated(deg_to_rad(float((index_a * 73 + index_b * 151) % 360)))
	)
	var correction := maxf(0.0, minimum - distance) * stiffness
	if avoidance_gap > 0.0:
		var proximity := clampf((avoid - distance) / avoidance_gap, 0.0, 1.0)
		correction += separation_speed * proximity * proximity * delta
	var a_moves := a.can_move()
	var b_moves := b.can_move()
	if not a_moves and not b_moves:
		return
	var weight_a := 0.5
	if a_moves != b_moves:
		weight_a = 1.0 if a_moves else 0.0
	elif has_goal and a.get_move_speed() > 0.0 and b.get_move_speed() > 0.0:
		var distance_a := a.center_position.distance_squared_to(goal)
		var distance_b := b.center_position.distance_squared_to(goal)
		var a_first := (
			distance_a < distance_b
			or (
				is_equal_approx(distance_a, distance_b)
				and a.get_instance_id() < b.get_instance_id()
			)
		)
		weight_a = 0.0 if a_first else 1.0
	var motion := normal * correction
	a.add_crowd_motion(-motion * weight_a)
	b.add_crowd_motion(motion * (1.0 - weight_a))


func _cell(point: Vector2, cell_size: float) -> Vector2i:
	return Vector2i(floori(point.x / cell_size), floori(point.y / cell_size))
