class_name RouteSteering
extends EnemySteering

const WAYPOINT_REACH_RADIUS: float = 3.0

@export_range(0.0, 600.0, 15.0, "suffix:px/s") var move_speed: float = 120.0
@export_range(0.1, 2.0, 0.1, "suffix:s") var repath_interval: float = 0.5

var _path: PackedVector2Array = PackedVector2Array()
var _path_index: int = 0
var _path_revision: int = -1
var _path_radius: float = -1.0
var _repath_remaining: float = 0.0


func _exit_tree() -> void:
	_disconnect_enemy()


func configure(enemy: Enemy, context: EnemyContext) -> void:
	_disconnect_enemy()
	super.configure(enemy, context)
	if _enemy != null:
		_enemy.damaged.connect(_on_enemy_damaged)


func reset() -> void:
	_path = PackedVector2Array()
	_path_index = 0
	_path_revision = -1
	_path_radius = -1.0
	_repath_remaining = 0.0


func compute_desired_velocity(delta: float) -> Vector2:
	if (
		move_speed <= 0.0
		or _enemy == null
		or _context == null
		or _context.navigation == null
		or not _context.has_exit
	):
		return Vector2.ZERO

	var navigation := _context.navigation
	var radius := _enemy.radius
	if not navigation.is_ready_for(radius):
		navigation.prepare(radius)
		return Vector2.ZERO

	_repath_remaining -= delta
	var center := _enemy.center_position
	var needs_repath := (
		_repath_remaining <= 0.0
		or _path_revision != navigation.revision
		or not is_equal_approx(_path_radius, radius)
	)
	if needs_repath:
		_path = navigation.find_path(center, _context.exit_target, radius)
		_path_index = 0
		_path_revision = navigation.revision
		_path_radius = radius
		_repath_remaining = repath_interval

	var reach_distance := maxf(WAYPOINT_REACH_RADIUS, move_speed * delta * 1.1)
	while _path_index < _path.size() and center.distance_to(_path[_path_index]) <= reach_distance:
		_path_index += 1
	if _path_index < _path.size():
		return center.direction_to(_path[_path_index]) * move_speed
	return Vector2.ZERO


func get_max_speed() -> float:
	return move_speed


func _on_enemy_damaged(result: HitResult) -> void:
	if result.staggered or not result.knockback_velocity.is_zero_approx():
		_repath_remaining = 0.0


func _disconnect_enemy() -> void:
	if is_instance_valid(_enemy):
		_enemy.damaged.disconnect(_on_enemy_damaged)
	_enemy = null
