class_name EnemyCrowd
extends Node
## 近接する敵同士の分離移動量を算出し、出口がある場合は出口に近い個体の通行を優先する。

@export var exit_target: Marker2D
@export_range(0.0, 96.0, 3.0, "suffix:px") var avoidance_gap: float = 24.0
@export_range(0.0, 600.0, 15.0, "suffix:px/s") var separation_speed: float = 105.0
@export_range(0.0, 1.0, 0.05) var stiffness: float = 0.8
@export_range(0.0, 1800.0, 30.0, "suffix:px/s") var max_correction_speed: float = 450.0


func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return
	var enemies := Enemy.get_active(get_tree())
	if enemies.is_empty():
		return
	for enemy in enemies:
		enemy.prepare(delta)
	var has_goal := is_instance_valid(exit_target)
	var goal := exit_target.global_position if has_goal else Vector2.ZERO
	var crowd_motions := calculate(enemies, delta, goal, has_goal)
	for index in enemies.size():
		enemies[index].advance(delta, crowd_motions[index])


func calculate(
	enemies: Array[Enemy],
	delta: float,
	goal: Vector2,
	has_goal: bool = true,
) -> PackedVector2Array:
	var motions := PackedVector2Array()
	motions.resize(enemies.size())
	if delta <= 0.0 or enemies.size() <= 1:
		return motions

	var active_indices: PackedInt32Array = PackedInt32Array()
	var largest_radius := 1.0
	for index in enemies.size():
		var enemy := enemies[index]
		if not is_instance_valid(enemy) or not enemy.is_active:
			continue
		active_indices.append(index)
		largest_radius = maxf(largest_radius, enemy.radius)
	if active_indices.size() <= 1:
		return motions

	var cell_size := largest_radius * 2.0 + avoidance_gap
	var grid: Dictionary[Vector2i, Array] = {}
	var cells: Array[Vector2i] = []
	cells.resize(active_indices.size())
	for active_pos in active_indices.size():
		var enemy := enemies[active_indices[active_pos]]
		var cell := _cell(enemy.center_position, cell_size)
		cells[active_pos] = cell
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(active_pos)

	for active_pos in active_indices.size():
		var cell := cells[active_pos]
		var index_a := active_indices[active_pos]
		for x in range(cell.x - 1, cell.x + 2):
			for y in range(cell.y - 1, cell.y + 2):
				for other_pos: int in grid.get(Vector2i(x, y), []):
					if other_pos > active_pos:
						var index_b := active_indices[other_pos]
						_separate(
							enemies[index_a],
							enemies[index_b],
							index_a,
							index_b,
							active_pos,
							other_pos,
							delta,
							goal,
							has_goal,
							motions,
						)

	var max_step := max_correction_speed * delta
	for index in active_indices:
		motions[index] = motions[index].limit_length(max_step)
	return motions


func _separate(
	a: Enemy,
	b: Enemy,
	index_a: int,
	index_b: int,
	order_a: int,
	order_b: int,
	delta: float,
	goal: Vector2,
	has_goal: bool,
	motions: PackedVector2Array,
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
		else Vector2.RIGHT.rotated(deg_to_rad(float((order_a * 73 + order_b * 151) % 360)))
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
	motions[index_a] -= motion * weight_a
	motions[index_b] += motion * (1.0 - weight_a)


func _cell(point: Vector2, cell_size: float) -> Vector2i:
	return Vector2i(floori(point.x / cell_size), floori(point.y / cell_size))
