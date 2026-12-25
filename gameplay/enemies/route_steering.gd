class_name RouteSteering
extends EnemySteering

const WAYPOINT_REACH_RADIUS: float = 3.0

@export_range(0.0, 600.0, 15.0, "suffix:px/s") var move_speed: float = 120.0
@export_range(0.1, 2.0, 0.1, "suffix:s") var repath_interval: float = 0.5

var _path: PackedVector2Array = PackedVector2Array()
var _path_index: int = 0
var _path_revision: int = -1
var _repath_remaining: float = 0.0


func reset() -> void:
	_path = PackedVector2Array()
	_path_index = 0
	_path_revision = -1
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

	_repath_remaining -= delta
	var center := _enemy.center_position
	var navigation := _context.navigation
	if _repath_remaining <= 0.0 or _path_revision != navigation.revision:
		_path = navigation.find_path(center, _context.exit_target, _enemy.radius)
		_path_index = 0
		_path_revision = navigation.revision
		_repath_remaining = repath_interval

	var reach_distance := maxf(WAYPOINT_REACH_RADIUS, move_speed * delta * 1.1)
	while _path_index < _path.size() and center.distance_to(_path[_path_index]) <= reach_distance:
		_path_index += 1
	if _path_index < _path.size():
		return center.direction_to(_path[_path_index]) * move_speed
	return Vector2.ZERO


func get_max_speed() -> float:
	return move_speed


func on_staggered() -> void:
	_repath_remaining = 0.0
